local core = require("kladde.core")
local default_config = require("kladde.default_config")
local settings = require("kladde.settings")
local helpers = require("tests.helpers")

return function(luaunit)
	function test_config_overrides_do_not_mutate_defaults()
		local original_save_dir = default_config.save_dir
		local original_header_1 = default_config.header[1]

		local config = core.resolve_config({
			save_dir = "custom-output",
			header = { "chapter", "section" },
			citation = "autocite",
		})

		luaunit.assertEquals(config.save_dir, "custom-output")
		luaunit.assertEquals(config.header[1], "chapter")
		luaunit.assertEquals(config.header[2], "section")
		luaunit.assertEquals(config.citation, "autocite")
		luaunit.assertEquals(config.paren_citation, default_config.paren_citation)

		luaunit.assertEquals(default_config.save_dir, original_save_dir)
		luaunit.assertEquals(default_config.header[1], original_header_1)
		luaunit.assertEquals(default_config.citation, "cite")
	end

	function test_config_tables_are_not_shared()
		local config = core.resolve_config()

		config.header[1] = "chapter"

		luaunit.assertEquals(default_config.header[1], "section")
	end
	-- Package options and scripts/convert.lua give the headings as a string.
	function test_config_reads_headings_as_a_comma_separated_string()
		local config = assert(core.resolve_config({ header = " chapter, section ,paragraph" }))
		luaunit.assertEquals(config.header, { "chapter", "section", "paragraph" })
		local missing, message = core.resolve_config({ header = "chapter,,section" })
		luaunit.assertEquals(missing, nil)
		luaunit.assertStrContains(message, "header must be a comma-separated list")
	end

	-- The checks take their values from kladde.settings.
	function test_config_names_the_allowed_values()
		local function problem(overrides)
			local _, message = core.resolve_config(overrides)
			return message
		end
		luaunit.assertEquals(problem({ profile = "x" }), "profile must be handout or slides")
		luaunit.assertEquals(problem({ profile = "slides", h1 = "x" }), "h1 must be section, frame, hide or outline")
		luaunit.assertEquals(problem({ code = "x" }), "code must be verbatim or listings")
		luaunit.assertEquals(problem({ profile = "slides", subtitles = "x" }), "subtitles must be true or false")
		luaunit.assertEquals(problem({ audience = "x" }), "audience must be student or instructor")
	end

	-- The Neovim plugin cannot load the bundle; it keeps its own copy of
	-- the keys that mark a Kladde document.
	function test_editor_keys_match_the_settings()
		local plugin = helpers.read_file("editors/nvim/lua/kladde/init.lua")
		local list = assert(plugin:match("front_matter_keys = (%b{})"))
		local keys = {}
		for key in list:gmatch('"([^"]+)"') do keys[#keys + 1] = key end
		local expected = settings.marking_keys()
		table.sort(keys)
		table.sort(expected)
		luaunit.assertEquals(keys, expected)
	end

	-- Its completion offers the classes Kladde reads itself.
	function test_editor_classes_match_the_reserved_divs()
		local plugin = helpers.read_file("editors/nvim/lua/kladde/init.lua")
		local list = assert(plugin:match("local RESERVED = (%b{})"))
		local classes, expected = {}, {}
		for class in list:gmatch("\n%s*([%w_-]+) = ") do classes[#classes + 1] = class end
		for class in pairs(require("kladde.attributes").reserved_divs) do expected[#expected + 1] = class end
		table.sort(classes)
		table.sort(expected)
		luaunit.assertEquals(classes, expected)
	end
end
