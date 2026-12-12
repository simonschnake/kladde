-- Edge cases and error paths that make coverage (tests/coverage.lua) showed
-- no other test reaching.

local core = require("kladde.core")
local parse = require("kladde.parse")
local fileutils = require("kladde.fileutils")
local default_config = require("kladde.default_config")
local lfs = require("lfs")
local helpers = require("tests.helpers")

-- A directory that does not exist yet, so creating it runs every step.
local fresh_count = 0
local function fresh_path(name)
	fresh_count = fresh_count + 1
	local path
	repeat
		path = ("%s/%s-%d-%d-%d"):format(helpers.TMP_DIR, name, os.time(), math.random(1, 1e9), fresh_count)
	until not lfs.attributes(path)
	return path
end

-- Run body while io.stderr collects what it writes.
local function capture_stderr(body)
	local original = io.stderr
	local written = {}
	io.stderr = { write = function(self, ...)
		for _, part in ipairs({ ... }) do written[#written + 1] = tostring(part) end
		return self
	end }
	local ok, err = pcall(body)
	io.stderr = original
	if not ok then error(err, 0) end
	return table.concat(written)
end

local function convert_text(markdown, config)
	local input = fresh_path("edge") .. ".md"
	helpers.write_file(input, markdown)
	local output, err = core.convert(input, config)
	assert(output, err)
	return helpers.read_file(output), input
end

return function(luaunit)
	function test_config_rejects_invalid_values()
		local cases = {
			{ { profile = "poster" }, "profile must be handout or slides" },
			{ { slide_level = 2 }, "slide-level requires a handout or slides profile" },
			{ { profile = "slides", h1 = "chapter" }, "h1 must be section, frame, hide or outline" },
			{ { audience = "teacher" }, "audience must be student or instructor" },
		}
		for _, case in ipairs(cases) do
			local config, err = core.resolve_config(case[1])
			luaunit.assertEquals(config, nil)
			luaunit.assertEquals(err, case[2])
			local output, path_err = core.get_output_path("notes.md", case[1])
			luaunit.assertEquals(output, nil)
			luaunit.assertEquals(path_err, case[2])
		end
	end

	-- The cache key serialises the whole configuration, whatever it holds.
	function test_cache_key_covers_mixed_configuration_values()
		local input = fresh_path("mixed-config") .. ".md"
		local save_dir = fresh_path("mixed-config-output")
		helpers.write_file(input, "# Mixed\n")
		local function header(extra)
			local output = assert(core.convert(input, { save_dir = save_dir, extra = extra }))
			return helpers.read_file(output):match("^[^\n]*")
		end
		local first = header({ 1, "two", key = true, [false] = 3 })
		luaunit.assertEquals(header({ 1, "two", key = true, [false] = 3 }), first)
		luaunit.assertEquals(header({ 1, "two", key = true, [false] = 4 }) ~= first, true)
		luaunit.assertEquals(header({ callback = print }) ~= first, true)
	end

	function test_convert_reports_warnings_with_their_location()
		local text
		local stderr = capture_stderr(function()
			text = convert_text(table.concat({
				"Math $x",
				"",
				"Note[^n] and again[^n].",
				"",
				"[^n]: First.",
				"[^n]: Second.",
				"",
				"\\begin{itemize}",
				"\\item x",
				"\\end{enumerate}",
				"",
				"[unused]: https://example.org",
			}, "\n") .. "\n")
		end)
		luaunit.assertEquals(text ~= nil, true)
		luaunit.assertEquals(stderr:find("%[math%-delimiter%] [^\n]+%.md:1:6: unclosed delimiter %$; kept literal") ~= nil, true)
		luaunit.assertEquals(stderr:find("unused link definition [unused]; omitted", 1, true) ~= nil, true)
		luaunit.assertEquals(stderr:find("duplicate footnote n; first definition used", 1, true) ~= nil, true)
		luaunit.assertEquals(stderr:find("(expected \\end{itemize}, found \\end{enumerate}); kept literal", 1, true) ~= nil, true)
		luaunit.assertEquals(stderr:find("%.md:%d+:%d+: ") ~= nil, true)
	end

	function test_convert_reports_unusable_output_locations()
		local blocker = fresh_path("file-not-directory")
		helpers.write_file(blocker, "")
		local input = fresh_path("unusable") .. ".md"
		helpers.write_file(input, "# Unusable\n")

		local output, err = core.convert(input, { save_dir = blocker .. "/inside" })
		luaunit.assertEquals(output, nil)
		luaunit.assertEquals(err:find("path exists and is not a directory", 1, true) ~= nil, true)

		-- A directory where the output file belongs cannot be written.
		local save_dir = fresh_path("unwritable-output")
		local target = assert(core.get_output_path(input, { save_dir = save_dir }))
		assert(fileutils.create_directory(target))
		output, err = core.convert(input, { save_dir = save_dir })
		luaunit.assertEquals(output, nil)
		luaunit.assertStrContains(err, "Unable to write file: " .. target .. ": ")
	end

	function test_convert_verbose_prints_the_output_path()
		local input = fresh_path("verbose") .. ".md"
		helpers.write_file(input, "# Verbose\n")
		local printed = {}
		local original = print
		print = function(...) printed[#printed + 1] = table.concat({ ... }, "\t") end
		local ok, output = pcall(core.convert, input, { save_dir = fresh_path("verbose-output"), verbose = true })
		print = original
		luaunit.assertEquals(ok, true)
		luaunit.assertEquals(printed[1], "\nFile processed and saved to " .. output)
	end

	function test_create_directory_handles_absolute_nested_and_empty_paths()
		local nested = lfs.currentdir() .. "/" .. fresh_path("absolute") .. "/one/two"
		luaunit.assertEquals(fileutils.create_directory(nested), true)
		luaunit.assertEquals(lfs.attributes(nested, "mode"), "directory")
		luaunit.assertEquals(fileutils.create_directory(nested), true)
		local ok, err = fileutils.create_directory("")
		luaunit.assertEquals(ok, nil)
		luaunit.assertEquals(err, "Unable to create directory: empty path")
		luaunit.assertEquals(fileutils.getFirstLine(fresh_path("missing")), nil)
	end

	-- Source that already contains a placeholder prefix gets a longer one.
	function test_placeholder_prefix_avoids_markers_in_the_source()
		-- Text shaped exactly like the first placeholder of the math (M), link (L)
		-- and footnote (F) passes must survive unchanged.
		for _, kind in ipairs({ "M", "L", "F" }) do
			local fake = string.char(30) .. kind .. "1" .. string.char(31)
			local text = helpers.transform("A " .. fake .. " B $x$, [link](https://example.org) and note[^n].\n\n[^n]: Note.\n")
			luaunit.assertEquals(text:find("A " .. fake .. " B", 1, true) ~= nil, true)
			luaunit.assertEquals(helpers.transform("Only " .. fake .. " here.\n"):find("Only " .. fake .. " here.", 1, true) ~= nil, true)
			luaunit.assertEquals(text:find("$x$", 1, true) ~= nil, true)
			luaunit.assertEquals(text:find("{https://example.org}}{link}", 1, true) ~= nil, true)
			luaunit.assertEquals(text:find("\\footnote{", 1, true) ~= nil, true)
		end
	end

	function test_escaped_delimiters_are_skipped_when_scanning_display_math()
		local ast = parse("Price \\$$x$ and $$y$$ here.\n", default_config)
		luaunit.assertEquals(#ast.warnings, 0)
		luaunit.assertEquals(helpers.transform("Price \\$$x$ and $$y$$ here.\n"):find("\\[y\\]", 1, true) ~= nil, true)
	end

	function test_display_math_inside_a_paragraph()
		local text = helpers.transform("Text $$x^2$$ and \\[y\\] mid.\n")
		luaunit.assertEquals(text:find("\\[x^2\\]", 1, true) ~= nil, true)
		luaunit.assertEquals(text:find("\\[y\\]", 1, true) ~= nil, true)
	end

	function test_bracket_display_math_in_a_table_cell_is_kept_with_a_warning()
		local ast = parse("| A | B |\n| --- | --- |\n| \\[x\\] | y |\n", default_config)
		helpers.assert_node(luaunit, ast[1], "table")
		luaunit.assertEquals(#ast.warnings, 1)
		luaunit.assertEquals(ast.warnings[1].kind, "display-in-table")
		luaunit.assertEquals(ast.warnings[1].delimiter, "\\[")
	end

	function test_inline_math_skips_a_double_dollar_closing()
		luaunit.assertEquals(helpers.transform("Cost $a$$b$ here\n"):find("Cost $a$$b$ here", 1, true) ~= nil, true)
	end

	function test_figure_size_must_be_a_length_or_percentage()
		local ok, err = pcall(parse, "::: {.figure width=0.5\\linewidth}\n![x](a.png)\n:::\n", default_config, "f.md")
		luaunit.assertEquals(ok, false)
		luaunit.assertEquals(tostring(err), "f.md:1: figure width=0.5\\linewidth is not a size; "
			.. "use a percentage (width=60%, height=60%) or a length in em, ex, cm, mm, pt or in")
		luaunit.assertEquals(helpers.transform("::: {.figure width=50%}\n![x](a.png)\n:::\n"):find(
			"\\begin{adjustbox}{width=0.5\\linewidth,max width=\\linewidth}", 1, true) ~= nil, true)
		luaunit.assertEquals(helpers.transform("::: {.figure width=3cm}\n![x](a.png)\n:::\n"):find(
			"\\begin{adjustbox}{width=3cm,max width=\\linewidth}", 1, true) ~= nil, true)
	end

	function test_image_sizes()
		local function image(markdown, keys)
			local text = helpers.transform(markdown)
			luaunit.assertEquals(text:find("\\adjustbox{" .. keys .. "max width=\\linewidth}{\\includegraphics{a.png}}", 1, true) ~= nil,
				true, text)
		end
		image("![x](a.png){width=60%}\n", "width=0.6\\linewidth,")
		image("![x](a.png){height=62.5%}\n", "height=0.625\\textheight,")
		image("![x](a.png){width=100%}\n", "width=1\\linewidth,")
		image("![x](a.png){height=4cm width=8cm}\n", "width=8cm,height=4cm,keepaspectratio,")
		image("Text ![x](a.png){width=.5in} mehr\n", "width=.5in,")
		image("Text ![x](a.png){height=30%} mehr\n", "height=0.3\\textheight,")
		-- Braces that hold no attributes stay text, after a standalone image too.
		luaunit.assertEquals(helpers.transform("![x](a.png){x}\n"):find("{\\includegraphics{a.png}}{x}", 1, true) ~= nil, true)
		luaunit.assertEquals(helpers.transform("![x](a.png){}\n"):find("{\\includegraphics{a.png}}{}", 1, true) ~= nil, true)
	end

	-- Attributes an image cannot take stop the build with the Markdown file
	-- and line, instead of reaching TeX as text.
	function test_image_attribute_errors_name_file_and_line()
		local function fails(markdown, message)
			local ok, err = pcall(parse, markdown, default_config, "folie.md")
			luaunit.assertEquals(ok, false)
			luaunit.assertEquals(tostring(err), message)
		end
		fails("# T\n\nText\n\n![x](a.png){height=0.62\\textheight}\n",
			"folie.md:5: image attribute height=0.62\\textheight is not a size; "
			.. "use a percentage (width=60%, height=60%) or a length in em, ex, cm, mm, pt or in")
		fails("a\n\nText ![x](a.png){scale=0.5} b\n",
			"folie.md:3: image attribute scale= is not supported; only width= and height= are")
		fails("![x](a.png){.wide}\n", "folie.md:1: image attributes {.wide}: only width= and height= are supported")
		fails("![x](a.png){width=5em on=2-}\n",
			"folie.md:1: image attributes {width=5em on=2-}: only width= and height= are supported")
		fails("a[^1]\n\n[^1]: Siehe ![x](a.png){width=10} hier\n",
			"folie.md:3: image attribute width=10 is not a size; "
			.. "use a percentage (width=60%, height=60%) or a length in em, ex, cm, mm, pt or in")
		-- Without a source name, the message still says what is wrong.
		local ok, err = pcall(parse, "![x](a.png){width=1x}\n")
		luaunit.assertEquals(ok, false)
		luaunit.assertEquals(tostring(err):match("^Markdown:1: image attribute width=1x") ~= nil, true)
		-- Other errors pass through unchanged.
		ok, err = pcall(parse, "a\n\n:::\n", default_config, "f.md")
		luaunit.assertEquals(tostring(err), "f.md:3: unexpected div closing fence")
	end

	function test_standalone_image_with_and_without_width()
		luaunit.assertEquals(helpers.transform("![alt](img.png){width=2em}\n"):find(
			"\\adjustbox{width=2em,max width=\\linewidth}{\\includegraphics{img.png}}", 1, true) ~= nil, true)
		luaunit.assertEquals(helpers.transform("![alt](img.png)\n"):find(
			"\\adjustbox{max width=\\linewidth}{\\includegraphics{img.png}}", 1, true) ~= nil, true)
	end

	function test_list_item_fence_stops_at_dedent()
		local text = helpers.transform("- item\n\n  ```\n  <!-- literal -->\n  # code\n- sibling\n\n# outside")
		luaunit.assertStrContains(text, "\\begin{verbatim}\n<!-- literal -->\n# code\n\\end{verbatim}\n\\item sibling")
		luaunit.assertStrContains(text, "\\section{outside}")
	end

	-- A fence indented less than the item's content column ends the item, as
	-- in CommonMark; inside it, the code would have run to the item's end and
	-- left the rest as raw TeX.
	function test_list_item_ends_at_a_fence_short_of_its_content()
		luaunit.assertEquals(helpers.transform("1. item\n ```\n{ code\n```\n"),
			"\\begin{enumerate}\n\\item item\n\\end{enumerate}\n\\begin{verbatim}\n{ code\n\\end{verbatim}\n")
	end

	-- An optional argument followed by a whole link: every pass reads [`] as
	-- the argument (the link starts with "[", not "("), so no code span
	-- swallows the link's placeholder.
	function test_command_argument_before_a_link_leaves_no_placeholder()
		local text = helpers.transform("\\f{}[`][]()`\n")
		luaunit.assertEquals(text:find("[\30\31]"), nil)
		luaunit.assertStrContains(text, "\\f{}[`]\\href{}{}")
		-- Kept "(destination)" text still ends the argument, as "(" would.
		luaunit.assertStrContains(helpers.transform("[\\ref{a}[x](u)](v)\n"), "\\href{\\detokenize{v}}{\\ref{a}[x](u)}")
	end

	-- Every traversal goes through nodes.children: a link only in an
	-- environment's title still requires hyperref (it was overlooked).
	function test_link_in_environment_title_requires_hyperref()
		luaunit.assertStrContains(helpers.transform("::: theorem See [source](https://e.org)\nText\n:::\n"),
			"\\PackageError{kladde}{Markdown links require hyperref}")
	end

	-- An image by shortcut reference to something that is no local file stays
	-- text; its empty "suffix" made links.protect loop on one index.
	function test_image_shortcut_reference_to_a_url_stays_text()
		luaunit.assertEquals(helpers.transform("[img]:c:\n![img]\n"), "![img]\n")
	end

	-- A div fence in a footnote definition is selected like any nested div:
	-- an unclosed one is the writer's error, not an internal one.
	function test_div_fence_in_a_footnote_definition()
		local ok, message = pcall(require("kladde.parse"), "Text[^a]\n\n[^a]: ::: note\n", nil, "notes.md")
		luaunit.assertEquals(ok, false)
		luaunit.assertEquals(message, "notes.md:3: unclosed div fence (note)")
		luaunit.assertStrContains(helpers.transform("Text[^a]\n\n[^a]: See ::: here.\n"), "}See ::: here.}")
	end

	function test_nested_footnote_definitions_stay_literal()
		local text = helpers.transform("See[^a].\n\n[^a]: Outer text.\n\n    [^b]: Nested definition.\n")
		luaunit.assertEquals(text:find("Outer text.\n[\\textasciicircum{}b]: Nested definition.}", 1, true) ~= nil, true)
	end

	function test_document_id_keeps_footnote_labels_across_edits()
		local config = assert(core.resolve_config({ document_id = "lecture-5" }))
		local first = helpers.transform("Text[^n]\n\n[^n]: Note\n", config)
		local edited = helpers.transform("Edited text[^n]\n\n[^n]: Note\n", config)
		luaunit.assertEquals(first:match("footnote:(%x+):"), edited:match("footnote:(%x+):"))
		luaunit.assertEquals(helpers.transform("Edited text[^n]\n\n[^n]: Note\n"):match("footnote:(%x+):") ~= first:match("footnote:(%x+):"), true)
	end

	-- Slide markers count only on a line of their own after a blank line.
	function test_slide_pause_needs_a_paragraph_break_before_it()
		local slides = { profile = "slides", save_dir = fresh_path("pause-output") }
		local joined = convert_text("## S\n\nA   \n. . .\nB\n", slides)
		luaunit.assertEquals(joined:find("\\pause", 1, true), nil)
		local separate = convert_text("## S\n\nA\n   \n. . .\n\nB\n", slides)
		luaunit.assertEquals(separate:find("\\pause", 1, true) ~= nil, true)
	end

	-- The CLI's slides keep raw learning blocks out of the automatic frames.
	function test_standalone_learning_blocks_stay_outside_frames()
		local markdown = "## Intro\n\nText\n\n\\begin{Lernblock}{Titel}\nInhalt\n\\end{Lernblock}\n\nMore\n"
		local text = convert_text(markdown, { profile = "slides", standalone_learning_blocks = true,
			save_dir = fresh_path("lernblock-output") })
		local block = text:find("\\begin{Lernblock}", 1, true)
		luaunit.assertEquals(block ~= nil, true)
		local before = text:sub(1, block)
		local _, opened = before:gsub("\\begin{frame}", "")
		local _, closed = before:gsub("\\end{frame}", "")
		luaunit.assertEquals(opened, closed)
		luaunit.assertEquals(text:find("More", block, true) ~= nil, true)
	end
end
