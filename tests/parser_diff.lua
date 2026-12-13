-- Differential test for parser changes: record what one bundle makes of a
-- corpus, then compare two such records.
--
--   texlua tests/parser_diff.lua record BUNDLE OUTPUT [EXTRA_DIR...]
--   texlua tests/parser_diff.lua compare BASE NEW [tex | loose]
--
-- record loads BUNDLE (any kladde.lua, e.g. one from git) and writes, for
-- every input, the raw block list in the classic, lecture and nested modes
-- and the TeX output in the six golden profiles. The corpus: the golden
-- inputs (examples/ and tests/), the CommonMark spec examples, the fuzz
-- corpus in tests/tmp/parser-diff-corpus (tests/fuzz.lua --corpus) and the
-- Markdown files in each EXTRA_DIR, such as a thesis kept outside the
-- repository (hidden folders such as .git or .venv and node_modules left out).
-- compare lists the inputs whose records differ, with the first difference;
-- with tex, it compares only the TeX output and warnings, for a change that
-- reshapes the raw blocks on purpose; loose also ignores blank lines, which
-- TeX treats alike, to find the changes in content.
-- make parser-diff runs both against the bundle at PARSER_BASE.

package.path = "./?.lua;" .. package.path
local lfs = require("lfs")

local mode = arg[1]

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local content = file:read("a")
	file:close()
	return content
end

-- A record is a sequence of entries "\0name\n" followed by their text.
local function parse_record(text)
	local entries, order = {}, {}
	for name, body in (text or ""):gmatch("%z([^\n]*)\n([^%z]*)") do
		entries[name] = body
		order[#order + 1] = name
	end
	return entries, order
end

if mode == "compare" then
	local base, base_order = parse_record(assert(read(arg[2]), "no record " .. tostring(arg[2])))
	local new = parse_record(assert(read(arg[3]), "no record " .. tostring(arg[3])))
	if arg[4] == "tex" or arg[4] == "loose" then
		for _, entries in ipairs({ base, new }) do
			for name, body in pairs(entries) do
				body = body:match("\1(.*)$") or body
				if arg[4] == "loose" then
					local count
					repeat body, count = body:gsub("\n[ \t]*\n", "\n") until count == 0
				end
				entries[name] = body
			end
		end
	end
	-- The first differences in detail, the names of the rest, so that the
	-- extra documents at the end are never hidden behind fuzz inputs.
	local differing, more = 0, {}
	for _, name in ipairs(base_order) do
		local before, after = base[name], new[name]
		if before ~= after then
			differing = differing + 1
			if differing > 20 then more[#more + 1] = name end
			if differing <= 20 then
				local position = 1
				after = after or "(missing)"
				while position <= #before and before:sub(position, position) == after:sub(position, position) do
					position = position + 1
				end
				local line_start = before:sub(1, position):match(".*\n()") or 1
				print(("DIFF %s\n  base: %s\n  new:  %s"):format(name,
					("%q"):format(before:sub(line_start, line_start + 160)),
					("%q"):format(after:sub(line_start, line_start + 160))))
			end
		end
	end
	local fuzz_more = 0
	for _, name in ipairs(more) do
		if name:find("parser-diff-corpus/", 1, true) then fuzz_more = fuzz_more + 1 else print("DIFF " .. name) end
	end
	if fuzz_more > 0 then print(("DIFF %d more inputs of the fuzz corpus"):format(fuzz_more)) end
	print(("%d of %d inputs differ"):format(differing, #base_order))
	os.exit(differing == 0 and 0 or 1)
end

assert(mode == "record" and arg[2] and arg[3], "usage: parser_diff.lua record BUNDLE OUTPUT [EXTRA_DIR] | compare BASE NEW")
dofile(arg[2])
local parse_blocks = require("kladde.parse_blocks")
local parse = require("kladde.parse")
local write = require("kladde.write")
local lecture = require("kladde.lecture")
local core = require("kladde.core")
local comments = require("kladde.comments")
local ok_front, front_matter = pcall(require, "kladde.front_matter")

local VARIANTS = {
	{ name = "default", config = {} },
	{ name = "instructor", config = { audience = "instructor" } },
	{ name = "handout", config = { profile = "handout" } },
	{ name = "slides", config = { profile = "slides" } },
	{ name = "slides-instructor-h1-frame", config = { profile = "slides", audience = "instructor", h1 = "frame" } },
	{ name = "slides-h1-hide-level-1", config = { profile = "slides", h1 = "hide", slide_level = 1 } },
}

-- Fields the old parser lacks: container blocks (parsed along with the
-- container) and positions. The TeX output still covers what they change.
local IGNORED_KEYS = { blocks = true, line = true, column = true }

-- Deterministic text for any value, tables with sorted keys.
local function serialize(value, out, ignored)
	local kind = type(value)
	if kind == "string" then
		out[#out + 1] = ("%q"):format(value)
	elseif kind ~= "table" then
		out[#out + 1] = tostring(value)
	else
		local keys = {}
		for key in pairs(value) do
			if not (ignored and ignored[key]) then keys[#keys + 1] = key end
		end
		table.sort(keys, function(a, b)
			if type(a) == type(b) then return a < b end
			return type(a) < type(b)
		end)
		out[#out + 1] = "{"
		for _, key in ipairs(keys) do
			out[#out + 1] = tostring(key) .. "="
			serialize(value[key], out, ignored)
			out[#out + 1] = ","
		end
		out[#out + 1] = "}"
	end
	return out
end

-- The raw blocks exactly as parse hands them over: after the front matter
-- and with comments protected.
local function raw_blocks(source)
	local body = source:gsub("\r\n", "\n")
	if ok_front then
		local _, split_body = front_matter.split(body)
		body = split_body or body
	end
	local parts = {}
	for _, case in ipairs({ { "classic", false, false }, { "lecture", true, false }, { "nested", false, true } }) do
		local protected, read
		if type(parse_blocks) == "table" then
			read = parse_blocks.parse
			protected = comments.protect("\n" .. body, function(text)
				return parse_blocks.fence_lines(text, case[2], case[3])
			end)
		else
			read = parse_blocks
			protected = comments.protect("\n" .. body, function(text, fences)
				parse_blocks(text, case[2], case[3], nil, fences)
			end)
		end
		local ok, blocks = pcall(read, protected, case[2], case[3])
		parts[#parts + 1] = case[1] .. ": " .. table.concat(serialize(ok and blocks or ("error: " .. tostring(blocks)), {}, IGNORED_KEYS))
	end
	return table.concat(parts, "\n")
end

local function render(source, name)
	local parts = {}
	for _, variant in ipairs(VARIANTS) do
		local config = assert(core.resolve_config(variant.config))
		local ok, result = pcall(function()
			local ast = parse(source, config, name)
			-- Warnings with their positions, as in the golden snapshots.
			local warnings = table.concat(serialize(ast.warnings or {}, {}))
			if config.profile then ast = lecture.structure(ast, config) end
			return warnings .. "\n" .. write(ast, config)
		end)
		parts[#parts + 1] = variant.name .. ": " .. (ok and result or ("error: " .. tostring(result)))
	end
	return table.concat(parts, "\n")
end

local inputs = {}
local function add(name, source) inputs[#inputs + 1] = { name = name, source = source } end

local function collect(directory, skip, pattern, hidden)
	local entries = {}
	for entry in lfs.dir(directory) do
		if entry ~= "." and entry ~= ".." and not (hidden and (entry:sub(1, 1) == "." or entry == "node_modules")) then
			entries[#entries + 1] = entry
		end
	end
	table.sort(entries)
	for _, entry in ipairs(entries) do
		local path = directory .. "/" .. entry
		local kind = lfs.attributes(path, "mode")
		if kind == "directory" and not skip[path] then
			collect(path, skip, pattern, hidden)
		elseif kind == "file" and (entry:match(pattern) or entry:match("%.test$")) then
			local text = read(path)
			if entry:match("%.test$") then text = text:match("^(.-)\n%.%.%.+\n") or text end
			add(path, text)
		end
	end
end

local skip = { ["tests/golden"] = true, ["tests/tmp"] = true, ["tests/commonmark"] = true }
collect("examples", skip, "%.md$")
collect("tests", skip, "%.md$")
for _, example in ipairs(require("tests.commonmark.spec")) do
	add("commonmark/" .. example.example, example.markdown)
end
if lfs.attributes("tests/tmp/parser-diff-corpus", "mode") == "directory" then
	collect("tests/tmp/parser-diff-corpus", {}, "%.md$")
end
for index = 4, #arg do
	assert(lfs.attributes(arg[index], "mode") == "directory", "not a directory: " .. arg[index])
	collect(arg[index], {}, "%.md$", true)
end

local out = assert(io.open(arg[3], "wb"))
for _, input in ipairs(inputs) do
	out:write("\0", input.name, "\n", raw_blocks(input.source), "\1", render(input.source, input.name), "\n")
end
out:close()
print(("Recorded %d inputs with %s in %s"):format(#inputs, arg[2], arg[3]))
