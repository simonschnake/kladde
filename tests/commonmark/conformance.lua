-- CommonMark conformance: every example of the spec (tests/commonmark/spec.lua)
-- is converted by Kladde and compared with the spec's HTML. Neither side is
-- compared as text: both are reduced to one canonical form of block and inline
-- markers (paragraphs, headings, lists, emphasis, code, links, ...) with
-- whitespace normalized, built from the expected HTML on one side and from
-- the parsed Kladde AST on the other.
--
--   lua tests/commonmark/conformance.lua           report, check for regressions
--   lua tests/commonmark/conformance.lua --update  rewrite passing.txt and report.md
--   lua tests/commonmark/conformance.lua --show N  both canonical forms of example N
--
-- passing.txt lists the examples that pass; make test fails when one of them
-- stops passing. report.md summarizes each spec section.

local conformance = {}

local DIR = "tests/commonmark/"

-- Spec sections that Kladde deliberately does not follow as a whole, with
-- the reason (see "Differences from CommonMark" in manual/markdown.md). Their failing
-- examples are listed in EXAMPLE_DEVIATIONS like all others.
conformance.DEVIATIONS = {
	["Indented code blocks"] = "indentation is ordinary text; LaTeX bodies are often indented",
	["HTML blocks"] = "HTML has no meaning in LaTeX output",
	["Raw HTML"] = "HTML has no meaning in LaTeX output",
}

local function range(first, last)
	local numbers = {}
	for number = first, last do numbers[#numbers + 1] = number end
	return numbers
end

local function join(...)
	local numbers = {}
	for _, list in ipairs({ ... }) do table.move(list, 1, #list, #numbers + 1, numbers) end
	return numbers
end

-- Every failing example, with the deliberate deviation (manual/markdown.md,
-- "Differences from CommonMark") it fails for. A failing example not listed is
-- open: a difference to CommonMark that is not intended. The check reports
-- a listed example that passes, so the lists stay true.
conformance.EXAMPLE_DEVIATIONS = {
	{ reason = "HTML has no meaning in LaTeX output",
		examples = join({ 21, 31 }, range(148, 191), { 201, 344, 475, 476, 477, 491, 494, 524, 536 },
			range(613, 617), { 623 }, range(627, 631), { 642, 643 }) },
	{ reason = "four spaces of indentation (or a tab) are ordinary text, not an indented code block",
		examples = join({ 1, 2, 3, 5, 6, 7, 8, 18, 36, 48, 49, 69, 70, 85, 87, 100 }, { 107 }, range(110, 112),
			range(114, 118), { 134, 211, 225, 231, 236, 252, 253, 254, 257, 264, 270, 271, 272, 273, 274, 278,
			286, 287, 288, 289, 290, 309, 313 }) },
	{ reason = "a --- line under text is a rule or slide break, not a setext heading",
		examples = { 59, 80, 83, 84, 86, 89, 90, 91, 95, 96, 102, 103, 141, 300 } },
	{ reason = "a backslash before punctuation that means something in TeX keeps its TeX meaning",
		examples = { 12, 14, 15, 106, 493, 545, 563, 592, 593, 632 } },
	{ reason = "an @ after punctuation starts a citation", examples = { 606 } },
}

local deviation_of = {}
for _, deviation in ipairs(conformance.EXAMPLE_DEVIATIONS) do
	for _, number in ipairs(deviation.examples) do deviation_of[number] = deviation end
end

--------------------
-- Canonical form
--------------------

local BLOCK_TAGS = { p = true, hr = true, ul = true, ol = true, li = true, blockquote = true, pre = true, br = true,
	h1 = true, h2 = true, h3 = true, h4 = true, h5 = true, h6 = true }

-- Text never contains a marker: angle brackets become guillemet-like signs.
local function escape(text)
	return (text:gsub("<", "\226\128\185"):gsub(">", "\226\128\186"))
end

-- Preformatted content keeps its whitespace through normalization.
local function preformatted(text)
	text = text:gsub("\n+$", "")
	return (escape(text):gsub("\n", "\226\143\142"):gsub(" ", "\194\183"):gsub("\t", "\226\135\165"))
end

local function decode_entities(text)
	return (text:gsub("&(#?)([%w]+);", function(hash, name)
		if hash == "#" then
			local code = name:match("^[xX](%x+)$") and tonumber(name:sub(2), 16) or tonumber(name)
			if code and code > 0 and code < 0x110000 then return utf8.char(code) end
			return nil
		end
		local named = { amp = "&", lt = "<", gt = ">", quot = '"' }
		return named[name]
	end))
end

local function decode_percent(text)
	return (text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

local function href(destination)
	return escape(decode_percent(decode_entities(destination)))
end

local function normalize(canonical)
	canonical = canonical:gsub("%s+", " ")
	canonical = canonical:gsub(" ?(</?(%a[%w]*)[^>]*>) ?", function(tag, name)
		if BLOCK_TAGS[name] then return tag end
	end)
	return (canonical:gsub("^ ", ""):gsub(" $", ""))
end

-- The expected HTML of an example in canonical form.
function conformance.html_canonical(html)
	local out = {}
	local index = 1
	while index <= #html do
		local first, last, closing, name, attributes = html:find("^<(/?)(%a[%w]*)([^>]*)>", index)
		if first then
			name = name:lower()
			if name == "pre" and closing == "" then
				local finish = html:find("</pre>", last + 1, true) or #html + 1
				local inner = html:sub(last + 1, finish - 1):gsub("^<code[^>]*>", ""):gsub("</code>$", "")
				out[#out + 1] = "<pre>" .. preformatted(decode_entities(inner)) .. "</pre>"
				index = finish + #"</pre>"
			elseif name == "code" and closing == "" then
				local finish = html:find("</code>", last + 1, true) or #html + 1
				out[#out + 1] = "<code>" .. escape(decode_entities(html:sub(last + 1, finish - 1))) .. "</code>"
				index = finish + #"</code>"
			else
				if name == "a" and closing == "" then
					out[#out + 1] = "<a " .. href(attributes:match('href="([^"]*)"') or "") .. ">"
				elseif name == "img" then
					out[#out + 1] = "<img " .. href(attributes:match('src="([^"]*)"') or "") .. ">"
				elseif BLOCK_TAGS[name] or name == "em" or name == "strong" or name == "a" or name == "del" then
					out[#out + 1] = "<" .. closing .. name .. ">"
				else
					out[#out + 1] = "{html}"
				end
				index = last + 1
			end
		elseif html:sub(index, index) == "<" then
			-- Comments, processing instructions, declarations.
			local finish = html:find(">", index + 1, true) or #html
			out[#out + 1] = "{html}"
			index = finish + 1
		else
			local finish = (html:find("<", index, true) or #html + 1) - 1
			out[#out + 1] = escape(decode_entities(html:sub(index, finish)))
			index = finish + 1
		end
	end
	return normalize(table.concat(out))
end

-- TeX control symbols that print exactly the character CommonMark shows.
local TEX_SYMBOLS = { ["\\#"] = "#", ["\\$"] = "$", ["\\%"] = "%", ["\\&"] = "&", ["\\_"] = "_",
	["\\{"] = "{", ["\\}"] = "}" }

local inline_canonical

local function inline(node)
	local kind = node.type
	-- An HTML comment in text: Kladde leaves it out of the output, as a browser does.
	if kind == "text" then return (escape(node.content):gsub("KLADDECOMMENTX*%d+END", "{html}")) end
	if kind == "literal" then return escape(node.content) end
	if kind == "latex_cmd" then return escape(TEX_SYMBOLS[node.content] or node.content) end
	if kind == "verbatim" then return "<code>" .. escape(node.content) .. "</code>" end
	if kind == "italic" then return "<em>" .. inline_canonical(node.content) .. "</em>" end
	if kind == "bold" then return "<strong>" .. inline_canonical(node.content) .. "</strong>" end
	if kind == "strikethrough" then return "<del>" .. inline_canonical(node.content) .. "</del>" end
	if kind == "link" then
		local label = node.content and inline_canonical(node.content) or escape(node.destination)
		return "<a " .. href(node.destination) .. ">" .. label .. "</a>"
	end
	if kind == "inline_image" then return "<img " .. href(node.path) .. ">" end
	if kind == "line_break" then return "<br>" end
	if kind == "inline_math" or kind == "citation" then return escape(node.content) end
	if kind == "display_math" then return escape("$$" .. node.content .. "$$") end
	if kind == "paren_citation" then return escape("[@" .. table.concat(node.content, "; @") .. "]") end
	if kind == "other" then return inline_canonical(node.content) end
	return "{" .. kind .. "}"
end

inline_canonical = function(list)
	local out = {}
	for _, node in ipairs(list or {}) do out[#out + 1] = inline(node) end
	return table.concat(out)
end

local blocks_canonical

local function paragraphs(text)
	local out = {}
	for paragraph in (text .. "\n\n"):gmatch("(.-)\n[ \t]*\n") do
		if paragraph:find("%S") then out[#out + 1] = "<p>" .. paragraph .. "</p>" end
	end
	return table.concat(out)
end

blocks_canonical = function(blocks, tight_item)
	local out = {}
	for _, node in ipairs(blocks) do
		local kind = node.type
		if kind == "list" then
			local tag = node.kind == "bullet" and "ul" or "ol"
			out[#out + 1] = "<" .. tag .. ">"
			for _, item in ipairs(node.content) do
				out[#out + 1] = "<li>" .. blocks_canonical(item.content, not node.loose) .. "</li>"
			end
			out[#out + 1] = "</" .. tag .. ">"
		elseif kind == "header" then
			out[#out + 1] = "<h" .. node.level .. ">" .. inline_canonical(node.content) .. "</h" .. node.level .. ">"
		elseif kind == "blank" then
			-- Blank lines between blocks have no HTML.
		elseif kind == "paragraph" and #node.content == 1 and node.content[1].type == "text"
			and node.content[1].content:match("^%s*KLADDECOMMENTX*%d+END%s*$") then
			-- An HTML comment alone: Kladde writes it as a TeX comment.
			out[#out + 1] = "{html}"
		elseif kind == "paragraph" then
			-- Only tight lists omit the paragraph tags of direct children.
			local text = paragraphs(inline_canonical(node.content))
			out[#out + 1] = tight_item and text:gsub("</?p>", " ") or text
		elseif kind == "horizontal_rule" then
			out[#out + 1] = "<hr>"
		elseif kind == "code" then
			out[#out + 1] = "<pre>" .. preformatted(node.content) .. "</pre>"
		elseif kind == "blockquote" then
			out[#out + 1] = "<blockquote>" .. blocks_canonical(node.content) .. "</blockquote>"
		elseif kind == "latex" then
			out[#out + 1] = "<p>" .. escape(node.content) .. "</p>"
		elseif kind == "image" then
			out[#out + 1] = "<p><img " .. href(node.path) .. "></p>"
		elseif kind == "display_math" then
			out[#out + 1] = "<p>" .. escape("$$" .. node.content .. "$$") .. "</p>"
		else
			out[#out + 1] = "{" .. kind .. "}"
		end
	end
	return table.concat(out)
end

-- Kladde's result for an example in canonical form, or nil and the error.
function conformance.kladde_canonical(markdown)
	local parse = require("kladde.parse")
	local ok, ast = pcall(parse, markdown, require("kladde.default_config"))
	if not ok then return nil, tostring(ast) end
	return normalize(blocks_canonical(ast))
end

--------------------
-- Running the spec
--------------------

function conformance.results()
	local examples = dofile(DIR .. "spec.lua")
	local results = {}
	for _, example in ipairs(examples) do
		local actual, err = conformance.kladde_canonical(example.markdown)
		results[#results + 1] = {
			example = example.example,
			section = example.section,
			pass = actual ~= nil and actual == conformance.html_canonical(example.html),
			error = err,
		}
	end
	return results, examples
end

function conformance.read_passing()
	local passing = {}
	local file = io.open(DIR .. "passing.txt")
	if not file then return passing end
	for line in file:lines() do
		local number = tonumber(line:match("^(%d+)"))
		if number then passing[number] = true end
	end
	file:close()
	return passing
end

-- Examples recorded as passing that fail now, and passing ones not recorded.
function conformance.compare(results, passing)
	local regressions, improvements = {}, {}
	for _, result in ipairs(results) do
		if passing[result.example] and not result.pass then regressions[#regressions + 1] = result.example end
		if result.pass and not passing[result.example] then improvements[#improvements + 1] = result.example end
	end
	return regressions, improvements
end

local function sections(results)
	local order, by_name = {}, {}
	for _, result in ipairs(results) do
		local section = by_name[result.section]
		if not section then
			section = { name = result.section, total = 0, passed = 0, first = result.example }
			by_name[result.section] = section
			order[#order + 1] = section
		end
		section.total = section.total + 1
		if result.pass then section.passed = section.passed + 1 end
	end
	return order
end

function conformance.report(results)
	local lines = {
		"# CommonMark conformance",
		"",
		"Generated by `lua tests/commonmark/conformance.lua --update` from the",
		"[CommonMark Spec 0.31.2](https://spec.commonmark.org/0.31.2/). An example passes",
		"when Kladde produces the same structure as the spec's HTML (paragraphs,",
		"headings, lists, emphasis, code, links, images, line breaks) with the same text.",
		"TeX escapes that print the same character, such as `\\#`, count as that character.",
		"",
		"Failing examples are either deliberate deviations, listed with their",
		"reason below, or open: differences to CommonMark that are not intended.",
		"",
		"| Section | Passing | Deliberate | Open | Status |",
		"| --- | ---: | ---: | ---: | --- |",
	}
	local passed, deliberate_total, open = 0, 0, {}
	for _, section in ipairs(sections(results)) do
		passed = passed + section.passed
		local whole = conformance.DEVIATIONS[section.name]
		local deliberate, section_open = 0, 0
		for _, result in ipairs(results) do
			if result.section == section.name and not result.pass then
				if deviation_of[result.example] then
					deliberate = deliberate + 1
				else
					section_open = section_open + 1
					open[#open + 1] = result.example
				end
			end
		end
		deliberate_total = deliberate_total + deliberate
		local status = whole and ("deliberate deviation: " .. whole)
			or (section.passed == section.total and "supported")
			or (section_open == 0 and "supported apart from deliberate deviations" or "partly supported")
		lines[#lines + 1] = string.format("| %s | %d / %d | %d | %d | %s |", section.name, section.passed,
			section.total, deliberate, section_open, status)
	end
	lines[#lines + 1] = string.format("| **All** | **%d / %d** | **%d** | **%d** | |", passed, #results,
		deliberate_total, #open)
	lines[#lines + 1] = ""
	lines[#lines + 1] = "## Deliberate deviations"
	lines[#lines + 1] = ""
	lines[#lines + 1] = "| Reason | Examples | Count |"
	lines[#lines + 1] = "| --- | --- | ---: |"
	for _, deviation in ipairs(conformance.EXAMPLE_DEVIATIONS) do
		local numbers = {}
		for _, number in ipairs(deviation.examples) do numbers[#numbers + 1] = tostring(number) end
		lines[#lines + 1] = string.format("| %s | %s | %d |", deviation.reason:sub(1, 1):upper() .. deviation.reason:sub(2),
			table.concat(numbers, ", "), #numbers)
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "## Open"
	lines[#lines + 1] = ""
	local numbers = {}
	for _, number in ipairs(open) do numbers[#numbers + 1] = tostring(number) end
	lines[#lines + 1] = #open > 0 and ("Examples " .. table.concat(numbers, ", ") .. ".") or "None."
	lines[#lines + 1] = "Inspect one with `lua tests/commonmark/conformance.lua --show N`."
	return table.concat(lines, "\n") .. "\n", passed
end

-- Examples listed as deliberate deviations that pass.
function conformance.stale_deviations(results)
	local stale = {}
	for _, result in ipairs(results) do
		if result.pass and deviation_of[result.example] then stale[#stale + 1] = result.example end
	end
	return stale
end

local function write(path, content)
	local file = assert(io.open(path, "w"))
	file:write(content)
	file:close()
end

function conformance.main(args)
	-- Loading the bundle may reset the global arg table.
	args = { table.unpack(args) }
	package.path = "./?.lua;" .. package.path
	dofile("tests/entity_names.lua")
	dofile("kladde.lua")
	if args[1] == "--show" then
		local number = tonumber(args[2])
		for _, example in ipairs(dofile(DIR .. "spec.lua")) do
			if example.example == number then
				print("section:  " .. example.section)
				print("markdown: " .. string.format("%q", example.markdown))
				print("expected: " .. conformance.html_canonical(example.html))
				local actual, err = conformance.kladde_canonical(example.markdown)
				print("actual:   " .. (actual or ("error: " .. err)))
				return 0
			end
		end
		io.stderr:write("no example " .. tostring(args[2]) .. "\n")
		return 1
	end
	local results = conformance.results()
	local report, passed = conformance.report(results)
	if args[1] == "--update" then
		local numbers = {}
		for _, result in ipairs(results) do
			if result.pass then numbers[#numbers + 1] = tostring(result.example) end
		end
		write(DIR .. "passing.txt", table.concat(numbers, "\n") .. "\n")
		write(DIR .. "report.md", report)
		print(string.format("CommonMark: %d of %d examples pass; wrote passing.txt and report.md", passed, #results))
		return 0
	end
	local regressions, improvements = conformance.compare(results, conformance.read_passing())
	print(string.format("CommonMark: %d of %d examples pass", passed, #results))
	if #improvements > 0 then
		print("newly passing (run with --update to record): " .. table.concat(improvements, ", "))
	end
	local stale = conformance.stale_deviations(results)
	if #stale > 0 then
		print("listed as deliberate deviations but passing: " .. table.concat(stale, ", "))
		return 1
	end
	if #regressions > 0 then
		print("no longer passing: " .. table.concat(regressions, ", "))
		return 1
	end
	return 0
end

-- Run as a script, not when required by the test suite.
if arg and arg[0] and arg[0]:match("conformance%.lua$") then
	os.exit(conformance.main(arg))
end

return conformance
