local inline_tokens = require("kladde.inline_tokens")
-- Recognize links before math/formatting, keeping destinations opaque.
local autolinks = require("kladde.autolinks")
local character_references = require("kladde.character_references")
local placeholders = require("kladde.tokens")
local spans = require("kladde.spans")
local nodes = require("kladde.nodes")
local attributes = require("kladde.attributes")

local type Match = autolinks.Match
local type Inline = nodes.Inline

-- The target of a link reference definition.
local record Reference
	destination: string
	title: string
end

local record Options
	disable_links: boolean
	link_label: boolean
	-- Looks up a normalized reference label (see links.normalize_label).
	resolve_reference: function(string): Reference
	line_at: function(integer): integer
end

local type Token = inline_tokens.Token

-- An image attribute error carries its source line when parsed in a document.
local record ImageError
	line: integer
	message: string
end

-- Types are exported as aliases: nested records would emit runtime tables.
local record links
	type Token = Token
	type ImageError = ImageError
	type Reference = Reference
	protected_end: function(source: string, position: integer): integer
	closing_bracket: function(source: string, position: integer, single_line?: boolean): integer
end

local punctuation = "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"

-- Backslash escapes and character references in a destination or title, in
-- one pass, so that an escaped ampersand starts no reference.
local function unescape(value: string): string
	local parts, index = {}, 1
	while true do
		local start = value:find("[\\&]", index)
		if not start then break end
		parts[#parts + 1] = value:sub(index, start - 1)
		local escaped = value:sub(start + 1, start + 1)
		local characters, after = character_references.at(value, start)
		if value:sub(start, start) == "\\" and escaped ~= "" and punctuation:find(escaped, 1, true) then
			parts[#parts + 1], index = escaped, start + 2
		elseif characters then
			parts[#parts + 1], index = characters, after
		else
			parts[#parts + 1], index = value:sub(start, start), start + 1
		end
	end
	parts[#parts + 1] = value:sub(index)
	return table.concat(parts)
end

-- Skip code, complete math and raw TeX command arguments during link scanning.
-- The rules live in spans, which every pass shares.
local function protected_end(source: string, position: integer): integer
	local character = source:sub(position, position)
	if character == "`" and not spans.is_escaped(source, position) then
		return spans.code_or_run_end(source, position)
	end
	local opening, closing = spans.math_span(source, position)
	if opening then
		-- An unclosed delimiter is skipped as a whole, as the math pass does.
		return closing and closing + #spans.math_closer(opening) - 1 or position + #opening - 1
	end
	if character == "\\" then
		local command = spans.command_end(source, position)
		if command then return command end
		if punctuation:find(source:sub(position + 1, position + 1), 1, true) then
			return position + 1
		end
	end
	return nil
end

-- The ] that closes the [ at position: brackets nest, and code, math and raw
-- TeX are skipped whole. Nil when there is none, when the nesting is deeper
-- than any document needs, or, with single_line, when a line ends first.
local function closing_bracket(source: string, position: integer, single_line?: boolean): integer
	local index, depth = position + 1, 1
	while index <= #source do
		local character = source:sub(index, index)
		local last = protected_end(source, index)
		if single_line and character == "\n" then return nil end
		-- An autolink binds tighter than brackets: [a<https://x?](b)> holds no
		-- closing bracket.
		local autolink = not last and character == "<" and autolinks.match(source, index)
		if last then
			index = last
		elseif autolink then
			index = autolink.finish
		elseif character == "[" then
			depth = depth + 1
			if depth > 128 then return nil end
		elseif character == "]" then
			depth = depth - 1
			if depth == 0 then return index end
		end
		index = index + 1
	end
	return nil
end

local function spaces(source: string, index: integer): integer, boolean
	local start, lines = index, 0
	while source:sub(index, index):match("[ \t\r\n]") do
		if source:sub(index, index) == "\n" then lines = lines + 1 end
		index = index + 1
	end
	if lines > 1 then return nil end
	return index, index > start
end

-- Recover a malformed inline-link candidate as literal source, without hiding
-- following formatting after an unclosed destination.
-- Returns the end of the candidate and the index of its closing label bracket.
local function malformed_end(source: string, position: integer): integer, integer
	if source:sub(position, position) ~= "[" then return nil end
	-- Only the bracket that closes this label counts; a later "](" on the
	-- line belongs to another candidate.
	local label_end = closing_bracket(source, position, true)
	if not label_end or source:sub(label_end + 1, label_end + 1) ~= "(" then return nil end
	local finish = source:find(")", label_end + 2, true)
	local newline = source:find("\n", label_end + 2, true)
	if finish and (not newline or finish < newline) then return finish, label_end end
	local space = source:find("[ \t\r\n]", label_end + 2)
	return space and space - 1 or #source, label_end
end

-- The source of a construct that is not a link here, with the part after the
-- label as literal characters so URL characters cannot break the TeX.
local function literal_suffix(source: string, first: integer, last: integer): Inline
	local kept: {Inline} = {}
	local text = source:sub(first, last)
	local index = 1
	while index <= #text do
		local character = text:sub(index, index)
		local token_end = placeholders.markers:sub(1, 1) == character and text:find(placeholders.markers:sub(2, 2), index, true)
		if token_end then
			-- A placeholder of an earlier pass stays whole, so it is still expanded.
			kept[#kept + 1] = nodes.text(text:sub(index, token_end))
			index = token_end + 1
		else
			-- A character reference is still the character it names.
			local characters, after = character_references.at(text, index)
			kept[#kept + 1] = nodes.literal(characters or character)
			index = after or index + 1
		end
	end
	return nodes.other(kept)
end

local function suffix(source: string, start: integer): Match
	local index = spaces(source, start)
	if not index then return nil end
	local first, last = index, index - 1
	if source:sub(index, index) == "<" then
		first, index = index + 1, index + 1
		while index <= #source do
			local c = source:sub(index, index)
			if c == "\\" and punctuation:find(source:sub(index + 1, index + 1), 1, true) then
				index = index + 2
			elseif c == ">" then break
			elseif c == "<" or c == "\n" or c == "\r" then return nil
			else index = index + 1 end
		end
		if source:sub(index, index) ~= ">" then return nil end
		last, index = index - 1, index + 1
	else
		local depth = 0
		while index <= #source do
			local c = source:sub(index, index)
			if c == "\\" and punctuation:find(source:sub(index + 1, index + 1), 1, true) then
				index = index + 2
			elseif c == "(" then
				depth, index = depth + 1, index + 1
				if depth > 128 then return nil end
			elseif c == ")" and depth > 0 then depth, index = depth - 1, index + 1
			elseif c == ")" or c:match("[%z\1-\32\127]") then break
			elseif c == "<" or c == ">" then return nil
			else index = index + 1 end
		end
		if depth ~= 0 then return nil end
		last = index - 1
	end
	local destination = unescape(source:sub(first, last))
	local separated: boolean
	index, separated = spaces(source, index)
	if not index then return nil end
	local title: string
	local quote = source:sub(index, index)
	if separated and (quote == '"' or quote == "'" or quote == "(") then
		local finish = quote == "(" and ")" or quote
		local title_start = index + 1
		index = title_start
		while index <= #source do
			local c = source:sub(index, index)
			if c == "\\" and punctuation:find(source:sub(index + 1, index + 1), 1, true) then index = index + 2
			elseif c == finish then break
			elseif quote == "(" and c == "(" then return nil
			else index = index + 1 end
		end
		if source:sub(index, index) ~= finish then return nil end
		local raw = source:sub(title_start, index - 1)
		if raw:find("\n[ \t\r]*\n") then return nil end
		title = unescape(raw)
		index = spaces(source, index + 1)
	end
	if not index or source:sub(index, index) ~= ")" then return nil end
	return { destination = destination, title = title, finish = index }
end

-- Unicode case folding for the scripts documents use: Latin-1, Latin
-- Extended-A, Greek and Cyrillic capitals fold to small letters, and ß and ẞ
-- to "ss", as CommonMark's label matching asks.
local function fold(code: integer): string
	if code < 128 then return string.char(code):lower() end
	if code == 0xDF or code == 0x1E9E then return "ss" end
	if (code >= 0xC0 and code <= 0xDE and code ~= 0xD7)
		or (code >= 0x391 and code <= 0x3AB and code ~= 0x3A2)
		or (code >= 0x410 and code <= 0x42F) then
		return utf8.char(code + 0x20)
	end
	if code >= 0x400 and code <= 0x40F then return utf8.char(code + 0x50) end
	if code == 0x178 then return utf8.char(0xFF) end
	if code >= 0x100 and code <= 0x17F and code ~= 0x130 and code ~= 0x131 and code ~= 0x138 and code ~= 0x149 then
		-- Pairs of capital and small letter; from Ĺ to Ň the capital is odd.
		local odd_capital = (code >= 0x139 and code <= 0x148) or (code >= 0x179 and code <= 0x17E)
		if (code % 2 == 1) == odd_capital then return utf8.char(code + 1) end
	end
	if code == 0x3C2 then return utf8.char(0x3C3) end
	return utf8.char(code)
end

-- Reference labels match case-insensitively, with whitespace runs collapsed.
function links.normalize_label(label: string): string
	local collapsed = label:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	if not utf8.len(collapsed) then return collapsed:lower() end
	local folded: {string} = {}
	for _, code in utf8.codes(collapsed) do folded[#folded + 1] = fold(math.tointeger(code)) end
	return table.concat(folded)
end

-- A link reference definition, [label]: destination "title", in text that
-- holds nothing else; label, destination and title may each start on a new
-- line. Returns the normalized label and its target, or nil.
function links.definition(line: string): string, Reference
	local indent, rest = line:match("^( *)(%[.*)$")
	if not rest or #indent > 3 or rest:sub(2, 2) == "^" then return nil end
	local index = 2
	while index <= #rest do
		local c = rest:sub(index, index)
		if c == "\\" then index = index + 2
		elseif c == "[" then return nil
		elseif c == "]" then break
		else index = index + 1 end
	end
	if rest:sub(index, index + 1) ~= "]:" then return nil end
	local label = rest:sub(2, index - 1)
	if not label:find("%S") or #label > 999 then return nil end
	-- The inline-link suffix parser reads "destination title)", so close the
	-- line with a parenthesis that must be the one it stops at.
	local destination_start = rest:find("%S", index + 2)
	if not destination_start then return nil end
	local closed = rest:gsub("%s+$", "") .. ")"
	local result = suffix(closed, index + 2)
	if not result or result.finish ~= #closed then return nil end
	if result.destination == "" and rest:sub(destination_start, destination_start + 1) ~= "<>" then return nil end
	return links.normalize_label(label), { destination = result.destination, title = result.title }
end

-- After a label: [label](destination), [label][reference], [label][] or the
-- shortcut [label]. References only match a definition from resolve.
local function reference_suffix(source: string, position: integer, label_end: integer,
	resolve: function(string): Reference): Match
	local label = source:sub(position + 1, label_end - 1)
	local key, finish = label, label_end
	if source:sub(label_end + 1, label_end + 1) == "[" then
		-- A reference may hold escaped brackets: [text][a\[b].
		local close = spans.find_unescaped(source, "]", label_end + 2)
		local reference = close and source:sub(label_end + 2, close - 1)
		local bracket = reference and spans.find_unescaped(reference, "[", 1)
		if reference and not bracket and not reference:find("\n") then
			if reference:find("%S") then key = reference end
			finish = close
		end
	end
	if not key:find("%S") then return nil end
	local target = resolve(links.normalize_label(key))
	if not target then return nil end
	return { destination = target.destination, title = target.title, label = label,
		kind = "inline", label_end = label_end, finish = finish }
end

function links.match(source: string, position: integer, resolve?: function(string): Reference): Match
	if source:sub(position, position) == "<" then
		return autolinks.match(source, position)
	end
	if source:sub(position, position) ~= "[" then return nil end
	local index = closing_bracket(source, position)
	if not index then return nil end
	-- [label]{.name}: a span, when the braces hold attributes with a class.
	if source:sub(index + 1, index + 1) == "{" then
		local close = source:find("[}\n]", index + 2)
		local parsed = close and source:sub(close, close) == "}" and attributes.parse(source:sub(index + 2, close - 1))
		if parsed and #parsed.classes > 0 then
			return { label = source:sub(position + 1, index - 1), kind = "span", label_end = index, finish = close,
				classes = parsed.classes, overlay = parsed.overlay }
		end
	end
	local result = source:sub(index + 1, index + 1) == "(" and suffix(source, index + 2)
	if not result then
		return resolve and reference_suffix(source, position, index, resolve) or nil
	end
	result.label, result.kind, result.label_end = source:sub(position + 1, index - 1), "inline", index
	return result
end

-- Image paths go to \includegraphics, which takes local files only; TeX
-- metacharacters would break its argument.
-- The description of an image, ![description](path), as plain text for
-- \includegraphics[alt=...]: without placeholders, emphasis and code marks.
function links.image_alt(label: string): string
	local text = label:gsub(placeholders.pattern, ""):gsub("[*`]", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	return text ~= "" and text or nil
end

function links.image_path(destination: string): boolean
	return destination ~= "" and not destination:match("^[%a][%w+.-]*:")
		and not destination:find("[%%#{}\\%^~]")
end



-- Whether a link label holds a link (not an image or a span): link text
-- cannot, so the inner link wins and the outer brackets stay text.
-- Code, math and TeX arguments are skipped as in links.protect.
local function holds_link(label: string, resolve: function(string): Reference): boolean
	local index = 1
	while index <= #label do
		local last = protected_end(label, index)
		if last then
			index = last + 1
		else
			if label:sub(index, index) == "[" and not spans.is_escaped(label, index)
				and label:sub(index - 1, index - 1) ~= "!" then
				local match = links.match(label, index, resolve)
				if match and match.kind ~= "span" then return true end
			end
			index = index + 1
		end
	end
	return false
end

-- Label warnings come from the inline parser and are passed through unchanged.
function links.protect<W>(source: string, parse_label: function(string, integer): ({Inline}, {W}), options?: Options): string, {Token}, {W}
	options = options or {}
	local prefix = placeholders.prefix(source, "L")
	local paren_prefix = placeholders.prefix(source, placeholders.PAREN)
	local tokens: {Token} = {}
	local output: {string} = {}
	local warnings: {W} = {}
	local index = 1
	local function add(node: Inline, first: integer, last: integer, token_prefix?: string)
		local token = placeholders.make(token_prefix or prefix, #tokens + 1)
		tokens[#tokens + 1] = { token = token, node = node, source_start = first, source_end = last }
		output[#output + 1] = token
	end
	-- For a candidate that is not a link here, scanning continues inside its
	-- label (so nested constructs are handled) and its "](destination" part,
	-- registered by start index, is kept as literal characters.
	local literal_until: {integer: integer} = {}
	while index <= #source do
		local literal_end = literal_until[index]
		local last = not literal_end and protected_end(source, index)
		local match = not literal_end and not last and links.match(source, index, options.resolve_reference)
		local malformed, malformed_label: integer, integer
		if not literal_end and not last and not match then malformed, malformed_label = malformed_end(source, index) end
		if literal_end then
			-- "(destination)" text gets a placeholder of its own kind (see
			-- tokens.is_paren); "[reference]" text does not.
			add(literal_suffix(source, index, literal_end), index, literal_end,
				source:sub(index, index) == "(" and paren_prefix or nil)
			index = literal_end + 1
		elseif match and match.kind == "span" then
			local content, label_warnings = parse_label(match.label, index + 1)
			for _, warning in ipairs(label_warnings) do warnings[#warnings + 1] = warning end
			add(nodes.span(match.classes, match.overlay, content), index, match.finish)
			index = match.finish + 1
		elseif match then
			local image = index > 1 and source:sub(index - 1, index - 1) == "!" and not spans.is_escaped(source, index - 1)
				and output[#output] == "!" and match.kind == "inline"
			if image and links.image_path(match.destination) then
				-- The "!" was copied as a character of its own.
				output[#output] = nil
				local braces = source:match("^{([^}\n]*)}", match.finish + 1)
				local size: attributes.Size
				local problem: string
				if braces then size, problem = attributes.image_size(braces) end
				if problem then
					local image_error: ImageError = { line = options.line_at and options.line_at(index - 1),
						message = problem }
					error(image_error, 0)
				end
				local finish = match.finish + (size and #braces + 2 or 0)
				add(nodes.inline_image(match.destination, size, links.image_alt(match.label)), index - 1, finish)
				index = finish + 1
			elseif not image and not options.disable_links and match.kind == "inline"
				and holds_link(match.label, options.resolve_reference) then
				-- [text [inner](a)](b): the outer brackets and "(b)" are text.
				output[#output + 1] = source:sub(index, index)
				index = index + 1
			elseif image or options.disable_links then
				-- Not a link here (an image, or a link inside a link label).
				output[#output + 1] = source:sub(index, index)
				-- A shortcut reference ([label]) has nothing after its label to
				-- keep: an end before the start would loop on the same index.
				if match.finish > match.label_end then literal_until[match.label_end + 1] = match.finish end
				index = index + 1
			else
				local content: {Inline} = { nodes.text(match.label) }
				if match.kind == "inline" then
					local label_warnings: {W}
					content, label_warnings = parse_label(match.label, index + 1)
					for _, warning in ipairs(label_warnings) do warnings[#warnings + 1] = warning end
				end
				add(nodes.link(match.destination, content, match.title, match.kind), index, match.finish)
				index = match.finish + 1
			end
		elseif malformed then
			-- A broken link: the label stays inline text.
			output[#output + 1] = source:sub(index, index)
			literal_until[malformed_label + 1] = malformed
			index = index + 1
		elseif options.link_label and not (last and source:sub(index, index + 1) == "\\(") and source:sub(index, index) == "\\" and punctuation:find(source:sub(index + 1, index + 1), 1, true) then
			add(nodes.literal(source:sub(index + 1, index + 1)), index, index + 1)
			index = index + 2
		elseif last then
			output[#output + 1] = source:sub(index, last)
			index = last + 1
		else
			output[#output + 1] = source:sub(index, index)
			index = index + 1
		end
	end
	return table.concat(output), tokens, warnings
end

-- Keep diagnostic line/column offsets while hiding destinations and titles.
function links.mask_destinations(source: string): string
	local output: {string} = {}
	local index = 1
	while index <= #source do
		local last = protected_end(source, index)
		local match = not last and links.match(source, index)
		if match then
			output[#output + 1] = source:sub(index, match.label_end)
			output[#output + 1] = source:sub(match.label_end + 1, match.finish):gsub("[^\r\n]", " ")
			index = match.finish + 1
		elseif last then output[#output + 1], index = source:sub(index, last), last + 1
		else output[#output + 1], index = source:sub(index, index), index + 1 end
	end
	return table.concat(output)
end

-- detokenize handles TeX metacharacters even inside previously read arguments.
-- Uchar is expandable in LuaTeX and preserves otherwise unrepresentable bytes.
function links.tex_destination(value: string): string
	local output: {string} = {}
	local start = 1
	for index = 1, #value do
		local c = value:sub(index, index)
		if c:find("[%%#{}\\%^]") then
			if index > start then output[#output + 1] = "\\detokenize{" .. value:sub(start, index - 1) .. "}" end
			output[#output + 1] = (c == "%" or c == "#") and "\\" .. c or "\\Uchar" .. c:byte() .. " "
			start = index + 1
		end
	end
	if start <= #value then output[#output + 1] = "\\detokenize{" .. value:sub(start) .. "}" end
	return table.concat(output)
end

-- Shared by inline extensions so code, math and TeX stay opaque.
links.protected_end = protected_end
links.closing_bracket = closing_bracket

return links
