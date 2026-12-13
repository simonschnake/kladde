local inline_tokens = require("kladde.inline_tokens")
local emphasis = require("kladde.emphasis")
local positions = require("kladde.positions")
local lpeg = require("lpeg")
local nodes = require("kladde.nodes")
local math_parser = require("kladde.math")
local links = require("kladde.links")
local footnotes = require("kladde.footnotes")
local placeholders = require("kladde.tokens")
local spans = require("kladde.spans")
local character_references = require("kladde.character_references")

local type diagnostics = require("kladde.diagnostics")
local type Issue = diagnostics.Issue
local type Inline = nodes.Inline

local type Locate = positions.Locate

local record Options
	locate: Locate
	allow_display: boolean
	disable_links: boolean
	link_label: boolean
	disable_footnotes: boolean
	resolve_footnote: function(string): nodes.Footnote
	resolve_reference: function(string): links.Reference
end

local P, R, S, C, Ct, V, Cp, Cmt = lpeg.P, lpeg.R, lpeg.S, lpeg.C, lpeg.Ct, lpeg.V, lpeg.Cp, lpeg.Cmt

local newline = P("\n")
-- Placeholder frames: no key or command name may run into a placeholder.
local marker = S(placeholders.markers)
-- A line break needs text before it on its line: \\ with no line before it
-- stops LaTeX. Two or more spaces or a backslash end such a line, before a
-- line that continues the paragraph.
local function follows_text(subject: string, index: integer): boolean
	while subject:byte(index) == 32 do index = index - 1 end
	return index > 0 and subject:byte(index) ~= 10
end
local continues = #(S(" \t") ^ 0 * (P(1) - newline))
local trailing_spaces = Cmt(P(" ") ^ 2 * newline * continues, function(subject: string, after: integer): boolean
	return follows_text(subject, after - 2)
end)
local backslash_break = Cmt(P("\\") * newline * continues, function(subject: string, after: integer): boolean
	return follows_text(subject, after - 3)
end)
local escape = S("@$`*\\&[") + P("_") + P("~~") + trailing_spaces

local grammar: {string | integer: lpeg.Pattern} = {}

--------------------
-- Citation
--------------------

-- A key as in Pandoc: letters, digits and underscores, with punctuation
-- only inside it, so "(@key)" and "@key." end before the bracket or stop.
-- Keys never hold %, #, &, $ or ~, which would break the TeX argument, nor
-- run into the placeholder of a comment right after them (@key<!-- -->).
local comment_token = P("KLADDECOMMENT") * P("X") ^ 0 * R("09") ^ 1 * P("END")
local key_character = (R("az", "AZ", "09") + P("_") + R("\128\255")) - comment_token
grammar.cite_key = C(key_character ^ 1 * (S(":.-+?<>/") ^ 1 * key_character ^ 1) ^ 0)

-- A bracketed group of citations separated by semicolons, each with an
-- optional prefix before its @, - before the @ to leave out the author,
-- and an optional locator after the key: [see @a, p. 3; -@b]. Citations
-- may also follow each other with only commas or spaces: [@a, @b].
local group_text = P(1) - S("@;[]`") - marker
grammar.citation_item = Ct(C(P(";") ^ -1) * C(group_text ^ 0) * P("@") * V("cite_key") * C(group_text ^ 0))

local function citation_item(prefix: string, key: string, suffix: string): nodes.CitationItem
	local suppress_author = prefix:sub(-1) == "-"
	if suppress_author then prefix = prefix:sub(1, -2) end
	-- The @ starts a word: name@example.org in a bracket cites nothing.
	if prefix:find("%S$") then return nil end
	local function clean(text: string): string
		text = text:gsub("%s+", " "):gsub("^[ ,]+", ""):gsub("[ ,;]+$", "")
		return text ~= "" and text or nil
	end
	return { key = key, prefix = clean(prefix), locator = clean(suffix), suppress_author = suppress_author }
end

grammar.paren_citation = Cmt(P("[") * Ct(V("citation_item") * (V("citation_item")) ^ 0)
	* (P(";") * S(" \n,") ^ 0) ^ 0 * P("]"),
	function(_: string, after: integer, parts: {{string}}): integer | boolean, Inline
		local items: {nodes.CitationItem} = {}
		for index, part in ipairs(parts) do
			-- Without a semicolon, only commas and spaces (and the - of the
			-- next citation) may come between two citations.
			local next_part = parts[index + 1]
			if next_part and next_part[1] == "" then
				if part[4]:sub(-1) == "-" then part[4], next_part[2] = part[4]:sub(1, -2), "-" end
				if part[4]:find("[^%s,]") then return false end
			end
			local item = citation_item(part[2], part[3], part[4])
			if not item then return false end
			items[index] = item
		end
		return after, nodes.paren_citation(items)
	end)

-- As in Pandoc, an @ right after a letter or digit is no citation, so an
-- e-mail address such as name@example.com stays text.
grammar.citation_at = Cmt(P("@"), function(subject: string, after: integer): boolean
	local previous = subject:byte(after - 2)
	return not previous or not (previous >= 128 or string.char(previous):match("%w") ~= nil)
end)

grammar.citation = V("citation_at") * V("cite_key") / function(t: string): Inline
	return nodes.citation(t)
end

--------------------
-- Verbatim
--------------------

-- A single-backtick span holding exactly one TeX command stays raw TeX.
local command_only: {string | integer: lpeg.Pattern} = {}
command_only.command = P("\\") * (1 - S("{[ `") - marker) ^ 1 * (V("brace") + V("bracket")) ^ 0 * -1
command_only.brace = P("{") * (V("brace") + V("bracket") + (P(1) - S("{}[]"))) ^ 0 * P("}")
command_only.bracket = P("[") * (V("brace") + V("bracket") + (P(1) - S("{}[]"))) ^ 0 * P("]")
command_only[1] = V("command")
local raw_command = P(command_only)

-- Code spans follow spans.code_end, the rule every pass shares: n backticks
-- up to the next run of exactly n.
grammar.code_span = Cmt(Cp() * P("`"), function(subject: string, _: integer, start: integer): integer | boolean, string, integer
	local finish = spans.code_end(subject, start)
	if not finish then return false end
	local run = spans.run_length(subject, start)
	return finish + 1, subject:sub(start + run, finish - run), run
end) / function(content: string, run: integer): Inline
	if run == 1 and raw_command:match(content) then
		return nodes.latex_cmd(content)
	end
	-- As in CommonMark: line endings become spaces, and one space is stripped
	-- on each side when both are there (so a span can hold a lone backtick).
	content = content:gsub("\n", " ")
	if content:match("^ .* $") and content:find("[^ ]") then
		content = content:sub(2, -2)
	end
	return nodes.verbatim(content)
end

--------------------
-- Latex Command
--------------------


-- Markdown escapes for punctuation that means nothing (or only something in
-- math or tabbing) to TeX. Escapes TeX shares, such as \# or \_, stay raw
-- TeX, as do \- (hyphenation), \[ (display math) and the accent commands.
local markdown_escapes: {string: boolean} = {
	["*"] = true, ["+"] = true, ["<"] = true, [">"] = true, ["|"] = true, ["?"] = true,
}

-- Raw TeX: a command with its arguments exactly as spans.command_end (and so
-- every scanner) delimits it, or a control symbol such as \] or \\ on its own.
grammar.latex_cmd = Cmt(Cp() * P("\\"), function(subject: string, _: integer, start: integer): integer | boolean, Inline
	local finish = spans.command_end(subject, start)
	if finish then return finish + 1, nodes.latex_cmd(subject:sub(start, finish)) end
	local symbol = subject:sub(start + 1, start + 1)
	-- A backslash with nothing to escape, at the end of a heading or before
	-- a placeholder, would escape a brace the writer adds after it.
	if symbol == "" or placeholders.markers:find(symbol, 1, true) then
		return start + 1, nodes.literal("\\")
	end
	-- \`{e} is the grave accent; otherwise \` is a literal backtick.
	if markdown_escapes[symbol] or (symbol == "`" and subject:sub(start + 2, start + 2) ~= "{") then
		return start + 2, nodes.literal(symbol)
	end
	return start + 2, nodes.latex_cmd(subject:sub(start, start + 1))
end)

-- A backslash or two spaces at the end of a line break the line, unless the
-- paragraph ends there. \\ is consumed as a pair by latex_cmd first.
grammar.line_break = (backslash_break + trailing_spaces) / function(): Inline
	return nodes.line_break()
end

-- An HTML character reference (&ouml;, &#246;, &#xF6;) is the character it
-- names and never markup: &#42; is an asterisk, not emphasis.
grammar.entity = Cmt(Cp() * P("&"), function(subject: string, _: integer, start: integer): integer | boolean, Inline
	local characters, after = character_references.at(subject, start)
	if characters then return after, nodes.literal(characters) end
	return false
end)

--------------------
-- Formatting
--------------------

-- Only a pair of tildes strikes through; a longer run stays literal.
grammar.run = C(P("*") ^ 1 + P("_") ^ 1 + P("~") ^ 2) / function(t: string): Inline
	return nodes.text(t)
end

--------------------
-- Text
--------------------

grammar.text = C((P(1) - escape) ^ 1) / function(t: string): Inline
	return nodes.text(t)
end

--------------------
-- Inner
--------------------

grammar.final_elements = V("paren_citation") + V("citation") + V("code_span") + V("line_break") + V("latex_cmd") + V("entity")
grammar.elements = V("final_elements") + V("run")

-- A special character that starts no construct (an unclosed `*`, a trailing
-- backslash) stays literal instead of failing the whole paragraph.
grammar.stray = C(P("`") ^ 1 + S("@$*\\_[~&")) / function(t: string): Inline
	return nodes.text(t)
end

-- Capture delimiters too, including nested emphasis and opaque code spans.
for _, rule in ipairs({ "elements", "text", "stray" }) do
	grammar[rule] = Cp() * grammar[rule] * Cp() / function(first: integer, node: Inline, after: integer): Inline
		positions.offsets[node] = { first = first, last = after - 1 }
		return node
	end
end

grammar[1] = Ct((V("elements") + V("text") + V("stray")) ^ 0)
local inline_pattern = P(grammar) * -1

-- Join neighbouring text nodes, e.g. around a literal stray character.
local function merge_text(list: {Inline}): {Inline}
	local merged: {Inline} = {}
	for _, node in ipairs(list) do
		local previous = merged[#merged]
		if node is nodes.Text and previous and previous is nodes.Text then
			local combined = nodes.text(previous.content .. node.content)
			local left, right = positions.ranges[previous], positions.ranges[node]
			if left and right then
				positions.set(combined, { start = left.start, finish = right.finish })
			else
				positions.set(combined, left or right)
			end
			merged[#merged] = combined
		else
			merged[#merged + 1] = node
		end
	end
	return merged
end

local function parse_inlines(str: string, options?: Options): {Inline}, {Issue}
	options = options or {}
	local function offset_locator(start: integer, locate: Locate): Locate
		if not locate then return nil end
		return function(position: integer): integer, integer
			return locate(start + position - 1)
		end
	end
	local footnote_protected, footnote_tokens, footnote_warnings = footnotes.protect(str, options.resolve_footnote,
		function(content: string, position: integer): {Inline}, {Issue}
			return parse_inlines(content, { disable_footnotes = true, resolve_reference = options.resolve_reference,
				locate = offset_locator(position, options.locate) })
		end, options.disable_footnotes)
	local locate_after_footnotes = inline_tokens.locator(footnote_protected, footnote_tokens, options.locate)
	local link_protected, link_tokens, link_warnings = links.protect(footnote_protected,
		function(label: string, position: integer): {Inline}, {Issue}
			return parse_inlines(label, { allow_display = false, disable_links = true, link_label = true,
				disable_footnotes = true, locate = offset_locator(position, locate_after_footnotes) })
		end, { disable_links = options.disable_links, link_label = options.link_label,
			resolve_reference = options.resolve_reference,
			line_at = function(position: integer): integer
				local line = locate_after_footnotes and locate_after_footnotes(position)
				return line
			end })
	local locate_after_links = inline_tokens.locator(link_protected, link_tokens, locate_after_footnotes)
	local protected, math_tokens, math_warnings = math_parser.protect_inlines(link_protected, { allow_display = options.allow_display })
	local locate = inline_tokens.locator(protected, math_tokens, locate_after_links)
	local warnings: {Issue} = {}
	for _, warning in ipairs(math_warnings) do
		if locate_after_links then warning.line, warning.column = locate_after_links(warning.position) end
		warnings[#warnings + 1] = warning
	end
	for _, warning in ipairs(link_warnings) do warnings[#warnings + 1] = warning end
	for _, warning in ipairs(footnote_warnings) do
		if not warning.line and warning.position and options.locate then
			warning.line, warning.column = options.locate(warning.position)
			for _, token in ipairs(footnote_tokens) do
				if token.source_start == warning.position then
					positions.ranges[warning] = positions.ranges[token.node]
					break
				end
			end
		end
		warnings[#warnings + 1] = warning
	end
	-- Text and stray characters take whatever no construct does, so the
	-- grammar always matches.
	local parsed = assert(inline_pattern:match(protected) as {Inline}, "inline grammar did not match")
	local unmatched: {Inline}
	parsed, unmatched = emphasis.resolve(protected, parsed)
	local expanded = inline_tokens.expand(inline_tokens.expand(
		inline_tokens.expand(parsed, math_tokens, true), link_tokens), footnote_tokens)
	if locate then
		-- Paragraphs keep synthetic leading newlines for the writer.
		local first = protected:find("[^\n]") or 1
		local last = #(protected:gsub("\n+$", ""))
		nodes.walk(expanded, function(node: nodes.Any): boolean
			local span = positions.offsets[node]
			if not span then return false end
			positions.offsets[node] = nil
			local start = math.max(first, span.first)
			local finish = math.min(last, span.last)
			if start <= finish then positions.locate(node, start, finish, locate) end
			-- A recursively parsed label may still contain an outer
			-- footnote token. Its later slices need this label's locator.
			if options.link_label and node is nodes.Text and node.content:find(placeholders.pattern) then
				span.locate = locate
				positions.offsets[node] = span
			end
			return true
		end)
	end
	for _, node in ipairs(unmatched) do
		local delimiter = (node as nodes.Text).content
		local warning: Issue = { category = "emphasis", kind = "unclosed", delimiter = delimiter,
			message = "unmatched delimiter " .. delimiter .. " kept literal; check the spaces around it" }
		local range = positions.ranges[node]
		if range then
			positions.ranges[warning] = range
			warning.line, warning.column = range.start.line, range.start.column
		end
		warnings[#warnings + 1] = warning
	end
	return merge_text(expanded), warnings
end

return parse_inlines
