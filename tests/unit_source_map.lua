-- Source maps: which TeX line starts the block from which Markdown line.

local core = require("kladde.core")
local fileutils = require("kladde.fileutils")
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
		luaunit.assertEquals(map[1], { 1, 1, 0, 1, 7, 3 })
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
		local key = fileutils.first_line(output):match("^%% cache:([0-9a-f]+)$")
		luaunit.assertNotNil(key)
		luaunit.assertEquals(text, "% kladde source map 3 " .. key .. "\nsource " .. input .. "\n2 1 1 1 6\n4 3 p 1 3 4\n")
		-- Without its map, a cached fragment is converted again.
		os.remove(map_path)
		assert(core.convert(input, { save_dir = save_dir }))
		luaunit.assertEquals(lfs.attributes(map_path, "mode"), "file")
		-- An existing map without a fingerprint also needs regeneration.
		helpers.write_file(map_path, "% kladde source map 1\nsource " .. input .. "\n")
		assert(core.convert(input, { save_dir = save_dir }))
		luaunit.assertEquals(helpers.read_file(map_path), text)
	end

	function test_read_map_reads_the_map_of_its_own_fragment()
		local input = helpers.TMP_DIR .. "/read-map.md"
		helpers.write_file(input, "# Head\n\nOne\ntwo\n")
		local output = assert(core.convert(input, { save_dir = helpers.TMP_DIR .. "/read-map-output" }))
		local map = core.read_map(output)
		luaunit.assertEquals(map.source, input)
		luaunit.assertEquals(map.entries, {
			{ tex = 2, line = 1, kind = "", column = 1, end_line = 1, end_column = 6 },
			{ tex = 4, line = 3, kind = "p", column = 1, end_line = 4, end_column = 3 },
		})
		-- A map written for another conversion does not fit this fragment.
		local map_path = core.map_path(output)
		local text = helpers.read_file(map_path)
		helpers.write_file(map_path, (text:gsub("^(%% kladde source map 3 )%x+", "%1abc")))
		luaunit.assertEquals(core.read_map(output), nil)
		helpers.write_file(map_path, "% something else\n")
		luaunit.assertEquals(core.read_map(output), nil)
		-- Version 1 maps had no key; versions 1 and 2 have no ranges.
		helpers.write_file(map_path, "% kladde source map 1\nsource old.md\n2 4\n5 7 p\n9 4 f\n")
		luaunit.assertEquals(core.read_map(output), { source = "old.md", entries = {
			{ tex = 2, line = 4, kind = "", column = 1 },
			{ tex = 5, line = 7, kind = "p", column = 1 },
			{ tex = 9, line = 4, kind = "f", column = 1 },
		} })
		os.remove(map_path)
		luaunit.assertEquals(core.read_map(output), nil)
	end

	function test_convert_repairs_the_pair_after_a_failed_map_write()
		local input = helpers.TMP_DIR .. "/cache-repair.md"
		local config = { save_dir = helpers.TMP_DIR .. "/cache-repair-output" }
		helpers.write_file(input, "# Old\n")
		local output = assert(core.convert(input, config))
		local map_path = core.map_path(output)
		local old_tex = helpers.read_file(output)
		local old_map = helpers.read_file(map_path)
		luaunit.assertStrContains(old_map, "\n2 1 1 1 5\n")
		helpers.write_file(input, "---\ntitle: T\n---\n# New\n")
		local save = fileutils.save_file
		fileutils.save_file = function(path, content)
			if path == map_path then return nil, "simulated map write failure" end
			return save(path, content)
		end
		local ok, failed, err = pcall(core.convert, input, config)
		fileutils.save_file = save
		luaunit.assertEquals(ok, true)
		luaunit.assertEquals(failed, nil)
		luaunit.assertEquals(err, "simulated map write failure")
		luaunit.assertEquals(helpers.read_file(output), old_tex)
		luaunit.assertEquals(helpers.read_file(map_path), old_map)

		luaunit.assertEquals(assert(core.convert(input, config)), output)
		luaunit.assertStrContains(helpers.read_file(output), "\\section{New}")
		local key = fileutils.first_line(output):match("^%% cache:([0-9a-f]+)$")
		luaunit.assertEquals(fileutils.first_line(map_path), "% kladde source map 3 " .. key)
		luaunit.assertStrContains(helpers.read_file(map_path), "\n5 4 1 4 5\n")

		-- A fragment beside a mismatched map must also be repaired when
		-- the fragment already has the requested fingerprint.
		helpers.write_file(map_path, old_map)
		luaunit.assertEquals(assert(core.convert(input, config)), output)
		luaunit.assertStrContains(helpers.read_file(map_path), "\n5 4 1 4 5\n")

		fileutils.save_file = function() error("a valid pair should be a cache hit") end
		local cached, path = pcall(core.convert, input, config)
		fileutils.save_file = save
		luaunit.assertEquals(cached, true)
		luaunit.assertEquals(path, output)
	end

	-- A block that writes nothing (an empty tex block) leaves its marker right
	-- before the next one's; both name the next TeX line.
	function test_source_map_skips_a_marker_of_an_empty_block()
		local tex, map = map_of("```tex\n```\n)\n")
		luaunit.assertEquals(tex, "\n)\n")
		luaunit.assertEquals({ map[1][1], map[1][2], map[2][1], map[2][2] }, { 2, 1, 2, 3 })
	end

	-- Display math drops the indentation before it, also across the source
	-- line marker between the paragraph and the formula, and keeps the map.
	function test_display_math_drops_the_indentation_before_it()
		local tex, map = map_of("Text\n  $$x$$\nmore\n\nNext\n\t$$y$$\n")
		luaunit.assertEquals(tex, "Text\n\\[x\\]\nmore\n\nNext\n\\[y\\]\n")
		luaunit.assertEquals(map, { { 1, 1, 1, 1, 1, 4 }, { 2, 2, 0, 3, 2, 7 },
			{ 3, 3, 1, 1, 3, 4 }, { 5, 5, 1, 1, 6, 6 } })
	end
end
