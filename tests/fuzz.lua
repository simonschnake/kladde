-- Property-based fuzz test: generate random Markdown from the supported
-- constructs, damage it, render it in every profile and check invariants.
--
--   lua tests/fuzz.lua [SAMPLES] [SEED]
--
-- Failing inputs are shrunk to a minimal example and written to tests/tmp/.
--
--   lua tests/fuzz.lua --corpus DIR [SAMPLES] [SEED]
--
-- writes the generated documents to DIR instead (for tests/parser_diff.lua).
--
--   lua tests/fuzz.lua --tex-corpus DIR [SAMPLES] [SEED]
--
-- writes clean, undamaged documents whose raw TeX is valid LaTeX, for
-- tests/compile_fuzz.lua: whatever then stops LaTeX is Kladde's doing.

package.path = "./?.lua;" .. package.path
local CORPUS, VALID_TEX
if arg and (arg[1] == "--corpus" or arg[1] == "--tex-corpus") then
	CORPUS, VALID_TEX = arg[2], arg[1] == "--tex-corpus"
	arg = { table.unpack(arg, 3) }
end
-- Test the shipped bundle: loading it registers every kladde.* module.
dofile("kladde.lua")

local lfs = require("lfs")
local parse = require("kladde.parse")
local write = require("kladde.write")
local lecture = require("kladde.lecture")
local core = require("kladde.core")

local SAMPLES = tonumber(arg and arg[1]) or 300
local SEED = tonumber(arg and arg[2]) or 20261128
local TMP_DIR = "tests/tmp"

local VARIANTS = {
	{ name = "default", config = {} },
	{ name = "instructor", config = { audience = "instructor" } },
	{ name = "handout", config = { profile = "handout" } },
	{ name = "slides", config = { profile = "slides" } },
	{ name = "slides-instructor-h1-frame", config = { profile = "slides", audience = "instructor", h1 = "frame" } },
	{ name = "slides-h1-hide-level-1", config = { profile = "slides", h1 = "hide", slide_level = 1 } },
}

-- Errors that kladde raises on purpose for malformed div fences.
local INTENDED_ERRORS = {
	"unexpected div closing fence",
	"columns needs at least two visible column blocks",
	"column requires columns",
	"is not a size; use a percentage",
	"image attribute",
	"expected one caption in figure",
	"unclosed div fence",
	"cannot be inside ::: ",
}

--------------------
-- Deterministic random numbers (xorshift32), identical on every Lua version
--------------------

local state = SEED

local function random(low, high)
	state = state ~ ((state << 13) & 0xffffffff)
	state = state ~ (state >> 17)
	state = state ~ ((state << 5) & 0xffffffff)
	return low + state % (high - low + 1)
end

local function chance(percent) return random(1, 100) <= percent end
local function pick(list) return list[random(1, #list)] end

--------------------
-- Generator: every brace it emits outside code is balanced
--------------------

local WORDS = {
	"alpha", "Beta", "gamma", "x", "42", "3.14", "&", "A&B", "~", "-", "--", ",", ".", ":", ";", "!", "?",
	"'", "\"", "(", ")", "(x)", "[", "]", "<", ">", "/", "*", "_", "`", "$", "@", "!", "snake_case",
	"Ümlaut", "é", "→", "a.b", "e-mail",
}
-- Words without characters that start or end a construct. Clean documents use
-- only these, so every brace in them belongs to one generated construct.
local CLEAN_WORDS = {}
for _, word in ipairs(WORDS) do
	if not word:find("[%$`%*_%[%]<>@~\\!]") then CLEAN_WORDS[#CLEAN_WORDS + 1] = word end
end
local noisy = true

local MATH = { "x", "x^2", "a_b", "\\alpha", "\\frac{1}{2}", "{a}", "a+b", "\\sum_{i=1}^n i", "f(x)", "\\{x\\}" }
local DESTINATIONS = {
	"https://example.org", "https://example.org/a_b%20c?x=1&y=2#frag", "#sec:intro", "file name.pdf",
	"<a b.pdf>", "mailto:a@b.de", "https://e.org/(paren)", "x\\)y",
}
local CODE = { "x", "{", "}", "%", "#", "\\cmd", "a_b", "$x$", "[l](u)", "^[n]", "<!-- -->", "**", "&", "~" }
-- With VALID_TEX, raw TeX must be valid LaTeX: a code span holding just a
-- TeX command is raw TeX, so no unknown command goes in.
if VALID_TEX then table.remove(CODE, 6) end
local CLASSES = { ".notes", ".footer", ".slides", ".script", ".instructor", ".student", ".columns",
	".column", ".figure", ".caption", "{.figure width=12em}", "{.figure width=3cm}" }

local inline

-- Every run of words carries a marker word that occurs nowhere else in the
-- document ("zq" letters "qz"), so the output can be checked for text that
-- went missing or was written twice (see check). It takes no random number,
-- so a seed still makes the same documents.
local marker_count = 0
local function marker()
	marker_count = marker_count + 1
	local letters, number = {}, marker_count
	repeat
		letters[#letters + 1] = string.char(string.byte("a") + number % 16)
		number = number // 16
	until number == 0
	return "zq" .. table.concat(letters) .. "qz"
end

local function words(count)
	local parts = {}
	for _ = 1, count do parts[#parts + 1] = pick(noisy and WORDS or CLEAN_WORDS) end
	parts[#parts + 1] = marker()
	return table.concat(parts, " ")
end

-- Words for the argument of a raw TeX command: no character TeX treats
-- specially there (Kladde escapes them only in Markdown text).
local function tex_words(count)
	local parts = {}
	for _ = 1, count do
		local word
		repeat word = pick(CLEAN_WORDS) until not word:find("[&#%%^]")
		parts[#parts + 1] = word
	end
	parts[#parts + 1] = marker()
	return table.concat(parts, " ")
end

local function math_content()
	local parts = {}
	for _ = 1, random(1, 3) do parts[#parts + 1] = pick(MATH) end
	return table.concat(parts, " ")
end

local function code_content()
	local parts = {}
	for _ = 1, random(1, 3) do parts[#parts + 1] = pick(CODE) end
	return table.concat(parts, " ")
end

local INLINE_ATOMS = {
	function() return words(random(1, 4)) end,
	function() return "`" .. code_content() .. "`" end,
	function() return "``" .. pick({ "a ` b", " `x` ", "``", "$x$" }) .. "``" end,
	-- Lone backtick runs shift code span pairing; only noisy documents get them.
	function() return noisy and pick({ "`", "``", "```" }) .. words(1) or words(1) end,
	function() return "$" .. math_content() .. "$" end,
	function() return "\\(" .. math_content() .. "\\)" end,
	function() return "$$" .. math_content() .. "$$" end,
	function() return "\\[" .. math_content() .. "\\]" end,
	function(depth) return "**" .. inline(depth + 1) .. "**" end,
	function(depth) return "*" .. inline(depth + 1) .. "*" end,
	function(depth) return "_" .. inline(depth + 1) .. "_" end,
	function(depth) return "~~" .. inline(depth + 1) .. "~~" end,
	function(depth) return "[" .. inline(depth + 1) .. "](" .. pick(DESTINATIONS) .. (chance(20) and ' "title"' or "") .. ")" end,
	function() return "<https://example.org/" .. pick({ "a", "b_c", "x%20y" }) .. ">" end,
	function() return "<someone@example.org>" end,
	function() return "![alt](image.png)" .. (chance(30) and pick({ "{width=2em}", "{width=40%}", "{height=1cm}" }) or "") end,
	-- Reference links resolve only when a definition block names the label.
	function(depth) return "[" .. inline(depth + 1) .. "]" .. pick({ "[ref]", "[]", "[missing]", "" }) end,
	function() return pick({ "[ref]", "[Ref]", "![alt][img]" }) end,
	-- A trailing backslash breaks the line.
	function() return words(1) .. "\\\n" .. words(1) end,
	function() return "[^" .. pick({ "a", "b", "missing" }) .. "]" end,
	function(depth) return "^[" .. inline(depth + 1) .. "]" end,
	function() return "@" .. pick({ "key", "Turing1950" }) end,
	function() return "[@a; @b" .. (chance(50) and ", p. 3" or "") .. "]" end,
	-- Pandoc citations: keys before punctuation, prefixes, locators, -@.
	function() return pick({ "(see @key)", "@key.", "@key's", "@doi:10.1/x.y,", "name@example.org" }) end,
	function()
		local items = {}
		for index = 1, random(1, 3) do
			items[index] = (chance(30) and pick({ "see ", "cf. ", "vgl. " }) or "") .. (chance(20) and "-" or "") .. "@"
				.. pick({ "a", "b", "doi:10.1/x" }) .. (chance(40) and pick({ ", p. 3", " p. 3--5", ", 50 % & #1" }) or "")
		end
		return "[" .. table.concat(items, pick({ "; ", ";", ", " })) .. "]"
	end,
	-- Character references, known, unknown and out of range.
	function() return pick({ "&ouml;", "&#246;", "&#xF6;", "&amp;", "&nbsp;", "&bogus;", "&#0;", "&#10;", "&#x110000;", "&#42;" }) end,
	-- Two trailing spaces break the line.
	function() return words(1) .. "  \n" .. words(1) end,
	function() return "<!-- " .. words(2) .. " -->" end,
	-- TeX command arguments are raw TeX by design, so only TeX-safe text goes in.
	function() return "\\textbf{" .. tex_words(2) .. (chance(50) and " $" .. math_content() .. "$" or "") .. "}" end,
	function() return "\\ref{" .. pick({ "a", "fig:x" }) .. "}" end,
	-- \[ and \] are display math delimiters, not escapes.
	-- \\ is TeX's own line break, which needs a line before it.
	function() return pick(VALID_TEX and { "\\*", "\\_", "\\$", "\\+", "\\`{e}" }
		or { "\\*", "\\_", "\\$", "\\`", "\\\\", "\\+", "\\|", "\\<", "\\>", "\\?", "\\`{e}" }) end,
}

inline = function(depth)
	depth = depth or 0
	local parts = {}
	for _ = 1, random(1, depth > 2 and 1 or 4) do
		local atom = depth > 3 and INLINE_ATOMS[1] or pick(INLINE_ATOMS)
		parts[#parts + 1] = atom(depth)
	end
	-- Adjacent code spans would merge their backtick runs into one, which
	-- changes their meaning; such neighbours get a space.
	local text = parts[1]
	for index = 2, #parts do
		local separator = pick({ " ", "", " ", "\n" })
		if separator == "" and text:sub(-1) == "`" and parts[index]:sub(1, 1) == "`" then separator = " " end
		text = text .. separator .. parts[index]
	end
	return text
end

local block

local BLOCKS = {
	function() return inline() end,
	function() return ("#"):rep(random(1, 7)) .. " " .. inline() end,
	function() return (" "):rep(random(0, 2) * 2) .. pick({ "- ", "* ", "1. ", "3) ", "a) " }) .. inline() end,
	-- Task list items, and items that only look like them.
	function() return pick({ "- ", "1. " }) .. pick({ "[ ] ", "[x] ", "[X] ", "[y] ", "[ ]", "[x]" }) .. (chance(80) and inline() or "") end,
	function() return "#\t" .. inline() end,
	function() return pick({ "<!-->", "<!--->" }) .. " " .. words(1) end,
	function() return "> " .. inline() .. "\n> " .. inline() end,
	function(depth) return "> " .. block(depth + 1):gsub("\n", "\n> ") end,
	function()
		local columns = random(1, 3)
		local function row(make) local cells = {} for i = 1, columns do cells[i] = make(i) end return "| " .. table.concat(cells, " | ") .. " |" end
		return row(function() return inline(3) end) .. "\n" .. row(function() return pick({ "---", ":---", "---:", ":---:" }) end)
			.. "\n" .. row(function() return inline(3) end)
	end,
	function() return "```" .. pick({ "", "lua" }) .. "\n" .. code_content() .. "\n```" end,
	function() return "~~~" .. pick({ "", "python" }) .. "\n" .. code_content() .. "\n~~~" end,
	function() return "````\n```\n" .. code_content() .. "\n````" end,
	-- Fences and quotes may be indented by up to three spaces.
	function() return (" "):rep(random(1, 4)) .. "```\n" .. (" "):rep(random(0, 4)) .. code_content() .. "\n" .. (" "):rep(random(0, 3)) .. "```" end,
	function() return (" "):rep(random(1, 4)) .. "> " .. inline() end,
	-- A tex fence is raw TeX, so its content has balanced braces.
	function() return "```tex\n" .. (VALID_TEX and "$" .. math_content() .. "$" or math_content()) .. "\n```" end,
	function()
		if VALID_TEX then
			local environment = pick({ "equation*", "align*" })
			return "\\begin{" .. environment .. "}\n" .. math_content() .. "\n\\end{" .. environment .. "}"
		end
		return "\\begin{" .. pick({ "center", "align", "quote" }) .. "}\n" .. math_content() .. "\n\\end{center}"
	end,
	function() return "$$\n" .. math_content() .. "\n$$" end,
	function() return "[^" .. pick({ "a", "b" }) .. "]: " .. inline() .. (chance(30) and "\n    " .. inline() or "") end,
	function() return pick({ "---", "***", "___", "- - -", " * * *" }) end,
	function() return ("#"):rep(random(1, 3)) .. " " .. inline() .. " " .. ("#"):rep(random(1, 3)) end,
	function() return inline() .. "\n" .. ("="):rep(random(1, 5)) end,
	function() return pick({ "[ref]", "[img]", "[REF]" }) .. ": " .. pick(DESTINATIONS) .. (chance(30) and ' "title"' or "") end,
	function() return ". . ." end,
	function() return "![alt](figure.pdf)" .. (chance(50) and pick({ "{width=10em}", "{height=60%}", "{width=80% height=50%}" }) or "") end,
	function(depth) return (":"):rep(random(3, 5)) .. " " .. pick(CLASSES) .. "\n" .. block(depth + 1) .. "\n" .. (":"):rep(random(3, 5)) end,
	function() return "<!--\n" .. words(3) .. "\n-->" end,
}

block = function(depth)
	depth = depth or 0
	return (depth > 2 and BLOCKS[1] or pick(BLOCKS))(depth)
end

local function document()
	noisy = chance(50)
	marker_count = 0
	local blocks = {}
	for _ = 1, random(1, 8) do blocks[#blocks + 1] = block() end
	local source = table.concat(blocks, pick({ "\n\n", "\n", "\n\n\n" }))
	-- Damage the document the way real drafts are damaged.
	local damaged = false
	if chance(20) then source, damaged = source:sub(1, random(0, #source)), true end
	if chance(15) and #source > 2 then
		local first = random(1, #source)
		source, damaged = source:sub(1, first - 1) .. source:sub(first + random(1, 6)), true
	end
	if chance(10) then
		local position = random(1, #source + 1)
		source = source:sub(1, position - 1) .. pick({ "`", "$", "*", "[", "]", "\n", "::: .notes\n" }) .. source:sub(position)
		damaged = true
	end
	-- Brace balance is only meaningful for clean, undamaged documents.
	return source, damaged or noisy
end

--------------------
-- Properties
--------------------

-- Braces in TeX output outside comments, escapes and verbatim environments.
local function brace_balance(tex)
	local depth, index = 0, 1
	while index <= #tex do
		local character = tex:sub(index, index)
		if character == "\\" then
			if tex:sub(index, index + 15) == "\\begin{verbatim}" then
				local finish = tex:find("\\end{verbatim}", index, true)
				index = finish and finish + #"\\end{verbatim}" or #tex + 1
			else
				index = index + 2
			end
		elseif character == "%" then
			index = (tex:find("\n", index, true) or #tex) + 1
		else
			if character == "{" then depth = depth + 1 end
			if character == "}" then
				depth = depth - 1
				if depth < 0 then return "unmatched } at byte " .. index end
			end
			index = index + 1
		end
	end
	if depth ~= 0 then return depth .. " unclosed {" end
end

-- Raw TeX passes through unchanged, so output braces can only balance when the
-- input braces outside code do.
-- Remove code spans and fences by the CommonMark rule (a run of n backticks
-- closed by the next run of exactly n in the paragraph), written
-- independently of src/kladde/spans.tl so the two can be compared.
-- A code fence on the line that starts at line: up to three spaces, then
-- three or more backticks or tildes, closed by a later run of the same
-- character at least as long. Returns the closing run's last index, or nil.
local function fence_close(source, line)
	local indent = #source:match("^ ? ? ?", line)
	local run = source:match("^[`~]+", line + indent)
	if not run or #run < 3 then return nil end
	local character = run:sub(1, 1)
	local info_end = source:find("\n", line + indent + #run, true)
	if not info_end then return nil end
	-- A backtick fence's info string holds no backtick.
	if character == "`" and source:sub(line + indent + #run, info_end - 1):find("`", 1, true) then return nil end
	-- As in CommonMark, the closing run of the same character, at least as
	-- long, stands on a line of its own. A fence never closed runs to the end
	-- of its container, which the oracle does not model: it is no fence here,
	-- so its braces count and such inputs are not judged.
	local closing = "^ ? ? ?(" .. (character == "`" and "`" or "~") .. "+)[ \t]*$"
	local start = info_end + 1
	while start <= #source do
		local stop = source:find("\n", start, true) or #source + 1
		local candidate = source:sub(start, stop - 1):match(closing)
		if candidate and #candidate >= #run then
			-- A closing run indented less than the opening one may stand
			-- outside the opening's list item, where it closes nothing: the
			-- oracle cannot tell, and false makes the input unjudged.
			if #source:match("^ *", start) < indent then return false end
			return stop - 1
		end
		start = stop + 1
	end
	return nil
end

-- Code spans and math are only recognized within one line. Clean documents
-- keep every construct on one line, and where lines end a block (a list item,
-- a quote, a heading) depends on block structure the oracle does not model;
-- such inputs then simply fail input_balanced and are not judged.
local function paragraph_end(source, index)
	return source:find("\n", index, true) or #source + 1
end

local function escaped(source, index)
	local slashes = 0
	while index - slashes - 1 >= 1 and source:sub(index - slashes - 1, index - slashes - 1) == "\\" do
		slashes = slashes + 1
	end
	return slashes % 2 == 1
end

-- Math opened before a backtick is raw TeX: its closing delimiter in the same
-- paragraph, or nil. A single $ is not closed by half of a $$.
local function math_end(source, index)
	local opening = source:sub(index, index + 1)
	local closer
	if opening == "$$" then closer = "$$"
	elseif opening == "\\(" then closer = "\\)"
	elseif source:sub(index, index) == "$" then opening, closer = "$", "$"
	else return nil end
	if escaped(source, index) then return nil end
	local paragraph = paragraph_end(source, index)
	local search = index + #opening
	while true do
		local first = source:find(closer, search, true)
		if not first or first >= paragraph then return nil end
		if not escaped(source, first) and (closer ~= "$" or source:sub(first, first + 1) ~= "$$") then
			return first + #closer - 1
		end
		search = first + (closer == "$" and source:sub(first, first + 1) == "$$" and 2 or 1)
	end
end

local function strip_code(source)
	local output, index = {}, 1
	while index <= #source do
		local run = source:match("^[`~]+", index)
		local at_line_start = index == 1 or source:sub(index - 1, index - 1) == "\n"
		local fence = at_line_start and fence_close(source, index)
		if fence == false then return nil end
		local math_last = not fence and math_end(source, index)
		if fence then
			index = fence + 1
		elseif math_last then
			output[#output + 1] = source:sub(index, math_last)
			index = math_last + 1
		elseif run and run:sub(1, 1) == "`" and source:sub(index - 1, index - 1) ~= "\\" then
			run = source:match("^`+", index)
			local paragraph = paragraph_end(source, index)
			local closing, search = nil, index + #run
			while true do
				local first, last = source:find("`+", search)
				if not first or first >= paragraph then break end
				if last - first + 1 == #run then closing = last break end
				search = last + 1
			end
			if closing then index = closing + 1 else output[#output + 1] = run; index = index + #run end
		else
			output[#output + 1] = source:sub(index, index)
			index = index + 1
		end
	end
	return table.concat(output)
end

-- Every line balanced on its own, outside code: a group across lines may be
-- split by block structure (or a hidden heading) in ways the oracle does not
-- model.
local function input_balanced(source)
	local text = strip_code(source)
	if not text then return false end
	local depth, index = 0, 1
	while index <= #text do
		local character = text:sub(index, index)
		if character == "\\" then
			index = index + 1
		elseif character == "{" then
			depth = depth + 1
		elseif character == "}" then
			depth = depth - 1
			if depth < 0 then return false end
		elseif character == "\n" and depth ~= 0 then
			return false
		end
		index = index + 1
	end
	return depth == 0
end

local function intended(message)
	for _, expected in ipairs(INTENDED_ERRORS) do
		if message:find(expected, 1, true) and message:match("^[^:]*:%d+: ") then return true end
	end
	return false
end

local function line_count(source)
	local _, newlines = source:gsub("\n", "")
	return newlines + 1
end

-- Warnings that name a place in the source must point at it: a math
-- delimiter at its delimiter, a missing footnote at its reference. These and
-- the table and code fence warnings always carry a line.
local function warning_misplaced(source, warning)
	local expected
	if warning.category == "math-delimiter" then
		expected = warning.delimiter
	elseif warning.category == "footnote" and warning.kind == "undefined" then
		expected = "[^" .. warning.identifier .. "]"
	elseif warning.category ~= "table" and warning.category ~= "code-fence" then
		return nil
	end
	local name = warning.category .. "/" .. tostring(warning.kind)
	if not warning.line then return "warning " .. name .. " without a line" end
	if not expected then return nil end
	local line_start = 1
	for _ = 2, warning.line do line_start = (source:find("\n", line_start, true) or #source) + 1 end
	local found = source:sub(line_start + (warning.column or 1) - 1):sub(1, #expected)
	if found ~= expected then
		return ("warning %s misplaced: %s:%s shows %q, not %q"):format(name, warning.line,
			tostring(warning.column), found, expected)
	end
end

-- The source map: TeX lines in order, each within the TeX, each naming a
-- line of the source.
local function map_problem(source, tex, map)
	local tex_lines, source_lines = line_count(tex), line_count(source)
	local previous = 0
	for _, entry in ipairs(map or {}) do
		local tex_line, source_line = entry[1], entry[2]
		if tex_line < previous then return ("source map out of order at TeX line %d"):format(tex_line) end
		if tex_line < 1 or tex_line > tex_lines then return ("source map names TeX line %d of %d"):format(tex_line, tex_lines) end
		if source_line < 1 or source_line > source_lines then
			return ("source map names source line %d of %d"):format(source_line, source_lines)
		end
		previous = tex_line
	end
end

-- No text is written twice: a marker word (see marker) occurs in the TeX at
-- most as often as in the source. Where nothing may hide text (complete
-- documents for the default variant without divs, which select content, or
-- definitions, which only show where referenced), none goes missing either.
local function markers_problem(source, tex, complete)
	complete = complete and not source:find(":::", 1, true) and not source:find("]:", 1, true)
	local counted = {}
	for word in source:gmatch("zq[a-p]+qz") do
		if not counted[word] then
			counted[word] = true
			local _, in_source = source:gsub(word, "")
			local _, in_tex = tex:gsub(word, "")
			if in_tex > in_source then
				return ("text written twice: %s occurs %d times in the TeX, %d in the source"):format(word, in_tex, in_source)
			end
			-- The info string of a code fence (```lua) is not written.
			local line = source:match("[^\n]*" .. word)
			-- Quote and list markers may come before it.
			local fence_start = line:gsub("^[ \t>]*", ""):gsub("^[-*+] +", ""):gsub("^%w+[.)] +", "")
			local info = fence_start:match("^```") or fence_start:match("^~~~")
			if complete and in_tex == 0 and not info then return ("text missing: %s is not in the TeX"):format(word) end
		end
	end
end

-- Output LaTeX reads wrongly or not at all, though Lua is happy with it.
-- An \item followed by [ takes it as its label; only task boxes may be one.
-- \\ with no line before it ends no line. TeX reads control characters as
-- invalid input. A citation key holds no character outside Pandoc's rule.
local function tex_problem(source, tex)
	local label = tex:match("\\item%s*(%[[^\n]*)")
	if label and not label:match("^%[\\KladdeTask%a+%]") then return "item label from text: \\item " .. label end
	if not source:find("\\\\", 1, true) and (tex:find("^%s*\\\\") or tex:find("\n[ \t]*\n[ \t]*\\\\")
		or tex:find("\\item[^\n%S]*\\\\")) then
		return "line break without a line before it"
	end
	local control = tex:find("[%z\1-\8\11\12\14-\31\127]")
	if control then return ("control character %d in the TeX at byte %d"):format(tex:byte(control), control) end
	local position = 1
	while true do
		local command_start, command_end = tex:find("\\%a*cite%a*%*?", position)
		if not command_end then break end
		position = command_end + 1
		-- Optional notes in brackets, then the keys in braces; a multicite
		-- command (\parencites) repeats both.
		local several = tex:sub(command_start, command_end):match("cites%*?$") ~= nil
		while true do
			local group = tex:match("^%b[]", position) or tex:match("^%b{}", position)
			if not group then break end
			if group:sub(1, 1) == "{" and not group:match("^{[%w_:%.%-+?<>/, \128-\255]*}$") then
				return "citation key outside Pandoc's rule: " .. group
			end
			position = position + #group
			if group:sub(1, 1) == "{" and not several then break end
		end
	end
end

-- Returns nil when every property holds, otherwise a description. Brace
-- balance is only checked for undamaged documents: there every raw brace pair
-- sits inside one generated construct.
local function check(source, variant, damaged)
	local config = assert(core.resolve_config(variant.config))
	local ok, ast = pcall(parse, source, config, "fuzz.md")
	if not ok then
		if intended(tostring(ast)) then return nil end
		return "parse error: " .. tostring(ast)
	end
	for _, warning in ipairs(ast.warnings) do
		if warning.line and (warning.line < 1 or warning.line > line_count(source) or (warning.column or 1) < 1) then
			return ("warning %s/%s outside the source at %s:%s"):format(warning.category, tostring(warning.kind),
				tostring(warning.line), tostring(warning.column))
		end
		local misplaced = warning_misplaced(source, warning)
		if misplaced then return misplaced end
	end
	if config.profile then
		local structured_ok, structured = pcall(lecture.structure, ast, config)
		if not structured_ok then return "lecture error: " .. tostring(structured) end
		ast = structured
	end
	local written_ok, tex, map = pcall(write, ast, config)
	if not written_ok then return "write error: " .. tostring(tex) end
	local bad_map = map_problem(source, tex, map)
	if bad_map then return bad_map end
	local text_problem = markers_problem(source, tex, variant.name == "default" and not damaged)
	if text_problem then return text_problem end
	local again_ok, again = pcall(write, ast, config)
	if not again_ok or again ~= tex then return "writing the same AST twice differs" end
	if tex:find("KLADDECOMMENT", 1, true) or tex:find("[\30\31]") then
		return "placeholder token left in output"
	end
	local braces = not damaged and input_balanced(source) and brace_balance(tex)
	if braces then return "unbalanced braces in output: " .. braces end
	local unreadable = tex_problem(source, tex)
	if unreadable then return unreadable end
end

-- A generated document takes well under a million Lua instructions per
-- variant; one that runs past BUDGET is caught in a loop.
local BUDGET = 50000000
local HANG = "did not finish within the instruction budget"

-- Under tests/coverage.lua a line hook counts lines; it stays, without a budget.
local budget = debug.gethook() == nil

local function failure(source, damaged)
	for _, variant in ipairs(VARIANTS) do
		if budget then debug.sethook(function() debug.sethook(); error(HANG, 0) end, "", BUDGET) end
		local ok, problem = pcall(check, source, variant, damaged)
		if budget then debug.sethook() end
		if not ok then problem = tostring(problem) end
		if problem then return problem, variant end
	end
end

-- Greedy shrinking: drop ever smaller chunks while the same kind of failure remains.
local function shrink(source, problem, damaged)
	local kind = problem:match("^[^:]+")
	local function still_fails(candidate)
		local other = failure(candidate, damaged)
		return other and other:match("^[^:]+") == kind
	end
	local size = #source // 2
	while size >= 1 do
		local index, changed = 1, false
		while index <= #source do
			local candidate = source:sub(1, index - 1) .. source:sub(index + size)
			if candidate ~= source and still_fails(candidate) then
				source, changed = candidate, true
			else
				index = index + size
			end
		end
		if not changed then size = size // 2 end
	end
	return source
end

--------------------
-- Run
--------------------

if CORPUS then
	lfs.mkdir(CORPUS)
	for sample = 1, SAMPLES do
		local source, judged_out = document()
		-- Valid TeX: only clean, undamaged documents with balanced braces.
		while VALID_TEX and (judged_out or not input_balanced(source)) do source, judged_out = document() end
		local file = assert(io.open(("%s/%05d.md"):format(CORPUS, sample), "wb"))
		file:write(source)
		file:close()
	end
	print(("Fuzz corpus: %d documents in %s (seed %d)"):format(SAMPLES, CORPUS, SEED))
	os.exit(0)
end

lfs.mkdir(TMP_DIR)
local failures, seen = 0, {}
for sample = 1, SAMPLES do
	local source, damaged = document()
	local problem, variant = failure(source, damaged)
	if problem then
		local key = problem:gsub("%d+", "N")
		if not seen[key] then
			seen[key] = true
			failures = failures + 1
			local minimal = shrink(source, problem, damaged)
			local minimal_problem, minimal_variant = failure(minimal, damaged)
			-- The seed in the name keeps parallel runs (make fuzz) apart.
			local path = ("%s/fuzz-%d-failure-%d.md"):format(TMP_DIR, SEED, failures)
			for target, content in pairs({ [path] = minimal, [path:gsub("%.md$", ".original.md")] = source }) do
				local file = assert(io.open(target, "w"))
				file:write(content)
				file:close()
			end
			io.stderr:write(("sample %d (%s): %s\n  minimal input (%s, %s): %q\n"):format(sample, variant.name, problem,
				path, minimal_variant and minimal_variant.name or "?", minimal))
			if minimal_problem ~= problem then io.stderr:write("  minimal problem: " .. tostring(minimal_problem) .. "\n") end
		end
	end
end

if failures > 0 then
	io.stderr:write(("Fuzz: %d distinct failures in %d samples (seed %d)\n"):format(failures, SAMPLES, SEED))
	os.exit(1)
end
print(("Fuzz: %d samples x %d variants hold every property (seed %d)"):format(SAMPLES, #VARIANTS, SEED))
