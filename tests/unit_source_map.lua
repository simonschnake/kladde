-- Source maps: which TeX line starts the block from which Markdown line.

local core = require("kladde.core")
local parse = require("kladde.parse")
local write = require("kladde.write")
local lecture = require("kladde.lecture")
local lfs = require("lfs")
local helpers = require("tests.helpers")

local function map_of(markdown, overrides)
	local config = assert(core.resolve_config(overrides or {}))
	local ast = parse(markdown, config, "notes.md")
	if config.profile then ast = lecture.structure(ast, config) end
	return write(ast, config)
end

local function lines(text)
	local result = {}
	for line in (text .. "\n"):gmatch("(.-)\n") do result[#result + 1] = line end
	return result
end

return function(luaunit)
	function test_source_map_names_the_line_of_every_block()
		local markdown = "---\ntitle: x\n---\n# Head\n\nPara one\nstill one\n\n\nPara two\n\n- item a\n\n  inner\n- item b\n\n"
			.. "> quote\n\nSetext\n======\n\n$$\nx\n$$\n\n```\ncode\n```\n"
		local tex, map = map_of(markdown)
		local tex_lines = lines(tex)
		-- { TeX line, its text, Markdown line, kind (1 = paragraph) }
		local found = {}
		for _, entry in ipairs(map) do found[#found + 1] = { entry[1], tex_lines[entry[1]], entry[2], entry[3] } end
		luaunit.assertEquals(found, {
			{ 4, "\\section{Head}", 4, 0 }, { 6, "Para one", 6, 1 }, { 10, "Para two", 10, 1 },
			{ 12, "\\begin{itemize}", 12, 0 }, { 13, "\\item item a", 12, 1 }, { 15, "inner", 14, 1 },
			{ 16, "\\item item b", 15, 1 }, { 19, "\\begin{quote}", 17, 0 }, { 20, "quote", 17, 1 },
			{ 22, "\\section{Setext}", 19, 0 }, { 24, "\\[", 22, 0 }, { 28, "\\begin{verbatim}", 26, 0 },
		})
		-- No marker is left in the text.
		luaunit.assertEquals(tex:find("[\1\2]"), nil)
	end

	function test_source_map_leaves_the_output_as_it_was()
		-- A comment right before a block: its marker must not cost a line.
		local markdown = "Text $$x$$\n\n  $$\n  y\n  $$\n\n- a\n\n\n- b\n\n<!-- one\ntwo -->\nAfter[^n]\n\n"
			.. "<!--\nthree\n-->\n1. $$z$$ item\n\n[^n]: Note\n  text\n"
		local config = assert(core.resolve_config({}))
		local plain = write(parse(markdown, config, "notes.md"), config, true)
		luaunit.assertEquals(map_of(markdown), plain)
	end

	-- beamer reports an error in a frame at its end: that line maps to the slide.
	function test_source_map_marks_frames_and_their_ends()
		local markdown = "## One\n\nText.\n\n::: notes\nSay this\n:::\n\n## Two\n\nMore.\n"
		local tex, map = map_of(markdown, { profile = "slides" })
		local tex_lines = lines(tex)
		local ends = {}
		for _, entry in ipairs(map) do
			if entry[3] == 2 then ends[#ends + 1] = { tex_lines[entry[1]], entry[2] } end
		end
		luaunit.assertEquals(ends, { { "\\end{frame}", 1 }, { "\\end{frame}", 9 } })
		luaunit.assertEquals(map[1], { 1, 1, 0 })
		luaunit.assertEquals(tex:find("[\1\2]"), nil)
	end

	function test_convert_writes_the_map_beside_the_fragment()
		local input = helpers.TMP_DIR .. "/source_map_input.md"
		local save_dir = helpers.TMP_DIR .. "/source-map-output"
		helpers.write_file(input, "# Head\n\nText\n")
		local output = assert(core.convert(input, { save_dir = save_dir }))
		local map_path = core.map_path(output)
		local file = assert(io.open(map_path, "rb"))
		local text = file:read("a")
		file:close()
		-- The cache line moves the TeX down by one.
		luaunit.assertEquals(text, "% kladde source map 1\nsource " .. input .. "\n2 1\n4 3 p\n")
		-- Without its map, a cached fragment is converted again.
		os.remove(map_path)
		assert(core.convert(input, { save_dir = save_dir }))
		luaunit.assertEquals(lfs.attributes(map_path, "mode"), "file")
	end
end
