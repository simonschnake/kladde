-- kladde.lint: the diagnostics behind kladde --check.

local lint = require("kladde.lint")

local function lines(markdown)
	local result = {}
	for _, diagnostic in ipairs(lint.check(markdown, "notes.md")) do
		result[#result + 1] = lint.format(diagnostic, "notes.md")
	end
	return result
end

return function(luaunit)
	function test_diagnostics_use_inclusive_source_ranges()
		local found = lint.check("> ä [^bad] and $x\n\n> [label]: url\n", "notes.md")
		local ranges = {}
		for _, issue in ipairs(found) do
			ranges[#ranges + 1] = { issue.line, issue.column, issue.end_line, issue.end_column }
		end
		luaunit.assertEquals(ranges, { { 1, 6, 1, 11 }, { 1, 17, 1, 17 }, { 3, 3, 3, 14 } })
	end

	-- An opening run without a partner is a typo seen only in the PDF; a run
	-- that can only close (a blank to fill in) is often meant literally.
	function test_lint_reports_unmatched_emphasis_openers()
		luaunit.assertEquals(lines("Text\n\n**Budget:**10 and **ok** and „__ / N“\n"), {
			"notes.md:3:1: warning: [emphasis] unmatched delimiter ** kept literal; check the spaces around it",
			"notes.md:3:10: warning: [emphasis] unmatched delimiter ** kept literal; check the spaces around it",
		})
		local found = lint.check("Note[^1]\n\n[^1]: a **b\n", "notes.md")
		luaunit.assertEquals({ found[1].line, found[1].column, found[1].end_line, found[1].end_column }, { 3, 9, 3, 10 })
		luaunit.assertEquals(lines("~~x and x ** y and `**`\n"), {})
	end

	function test_lint_reports_nothing_for_a_clean_source()
		luaunit.assertEquals(lines("# Title\n\nText with $x$.\n\n::: instructor\nHint\n:::\n"), {})
	end

	function test_lint_reports_open_code_fences_at_their_opening_lines()
		local source = "<!--\n~~~\n-->\n\n> > ~~~\n> > <!-- literal -->\n\n# Outside\n\n```\n# Inside\n"
		luaunit.assertEquals(lines(source), {
			"notes.md:5:1: warning: [code-fence] unclosed code fence",
			"notes.md:10:1: warning: [code-fence] unclosed code fence",
		})
	end

	-- A div error no longer hides what comes after it.
	function test_lint_reports_div_errors_and_later_warnings()
		luaunit.assertEquals(lines(":::\nText\n\n::: column\nA\n:::\n\nMath $$x\n"), {
			"notes.md:1:1: error: [div-fence] unexpected div closing fence",
			"notes.md:4:1: error: [div-fence] column requires columns",
			"notes.md:8:6: warning: [math-delimiter] unclosed delimiter $$; kept literal",
		})
	end

	function test_lint_reports_every_unclosed_div()
		luaunit.assertEquals(lines("::: note\n:::: tip\nText\n"), {
			"notes.md:1:1: error: [div-fence] unclosed div fence (note)",
			"notes.md:2:1: error: [div-fence] unclosed div fence (tip)",
		})
	end

	-- A div that only one audience sees is checked as well.
	function test_lint_checks_both_audiences()
		luaunit.assertEquals(lines("::: instructor\n:::: column\nA\n::::\n:::\n"), {
			"notes.md:2:1: error: [div-fence] column requires columns",
		})
	end

	-- Notes belong to slides: checked when the front matter asks for them.
	function test_lint_checks_the_formats_of_the_front_matter()
		local body = "## Slide\n\n- Item\n\n  ::: notes\n  Say this\n  :::\n"
		luaunit.assertEquals(lines(body), {})
		luaunit.assertEquals(lines("---\nformat: [text, slides]\n---\n" .. body), {
			"notes.md:8:1: error: [div-fence] notes divs belong at the top level, not in a list or quote",
		})
	end

	-- Settings of a project's .kladde file apply where the front matter has none.
	function test_lint_takes_defaults_for_missing_settings()
		local body = "## Slide\n\n- Item\n\n  ::: notes\n  Say this\n  :::\n"
		local slide_error = "notes.md:5:1: error: [div-fence] notes divs belong at the top level, not in a list or quote"
		local function with(defaults)
			local result = {}
			for _, diagnostic in ipairs(lint.check(body, "notes.md", defaults)) do
				result[#result + 1] = lint.format(diagnostic, "notes.md")
			end
			return result
		end
		luaunit.assertEquals(with({ format = "slides" }), { slide_error })
		luaunit.assertEquals(with({ format = { "text" } }), {})
		-- The file's own front matter wins.
		local own = {}
		for _, diagnostic in ipairs(lint.check("---\nformat: text\n---\n" .. body, "notes.md", { format = "slides" })) do
			own[#own + 1] = diagnostic
		end
		luaunit.assertEquals(own, {})
	end

	function test_lint_reports_front_matter_errors()
		luaunit.assertEquals(lines("---\nformat: [slides\n---\n"), {
			"notes.md:2:1: error: [front-matter] unclosed list for format",
		})
		luaunit.assertEquals(lines("---\nformat: slides\nslide-level: 9\n---\n"), {
			"notes.md:3:1: error: [front-matter] key slide-level expects one of 1, 2, 3, 4, 5, 6",
		})
		luaunit.assertEquals(lines("---\ntitle: T\nformat: typo\ntoc: maybe\n---\n"), {
			"notes.md:3:1: error: [front-matter] key format expects one of text, handout, slides",
			"notes.md:4:1: error: [front-matter] key toc expects true or false",
		})
	end

	function test_lint_reports_values_of_the_wrong_kind()
		luaunit.assertEquals(lines("---\nlanguage: de de\nformat: true\nbibliography: yes\ntitle: [a, b]\n---\n"), {
			"notes.md:2:1: error: [front-matter] key language expects one Babel language name",
			"notes.md:3:1: error: [front-matter] key format expects a value or a list of values",
			"notes.md:4:1: error: [front-matter] key bibliography expects a file or a list of files",
			"notes.md:5:1: error: [front-matter] key title expects a single value",
		})
	end

	-- Defaults of a .kladde file are not checked key by key; a combination
	-- the parser rejects is still reported, and the check goes on.
	function test_lint_reports_defaults_the_parser_rejects()
		local result = {}
		for _, diagnostic in ipairs(lint.check("## S\n", "notes.md", { format = "slides", h1 = "bogus" })) do
			result[#result + 1] = lint.format(diagnostic, "notes.md")
		end
		luaunit.assertEquals(result, { "notes.md:1:1: error: [front-matter] h1 must be section, frame, hide or outline" })
	end

	-- At the same place, errors come before warnings.
	function test_lint_orders_an_error_before_a_warning_at_the_same_place()
		luaunit.assertEquals(lines("::: a\n::: column\nx\n:::\n:::\n"), {
			"notes.md:2:1: error: [div-fence] column requires columns",
			"notes.md:2:1: warning: [div-fence] inner div fence should be longer than its enclosing fence",
		})
	end

	-- A footnote inside a footnote definition is kept literal where it is.
	function test_lint_places_footnotes_inside_definitions()
		luaunit.assertEquals(lines("Text[^a]\n\n[^a]: see [^b]\n\n[^b]: x\n"), {
			"notes.md:3:11: warning: [footnote] nested-or-restricted footnote b; kept literal",
		})
		luaunit.assertEquals(lines("Text[^a]\n\n[^a]: see ^[x]\n"), {
			"notes.md:3:11: warning: [footnote] nested-or-restricted footnote inline; kept literal",
		})
	end

	-- An unclosed comment after the warning keeps its column, also behind a
	-- quote, heading or list marker (it used to fall back to column 1).
	function test_lint_places_warnings_before_an_unclosed_comment()
		luaunit.assertEquals(lines(">[^b]<!--\n"), { "notes.md:1:2: warning: [footnote] undefined footnote b; kept literal" })
		luaunit.assertEquals(lines("# \\(<!--\n"), { "notes.md:1:3: warning: [math-delimiter] unclosed delimiter \\(; kept literal" })
	end

	-- A comment over several lines in one table cell: the next cell is on its
	-- last line.
	function test_lint_places_a_cell_after_a_multiline_comment()
		luaunit.assertEquals(lines("| A | B |\n|---|---|\n<!--\n-->|[^g]\n"), {
			"notes.md:4:5: warning: [footnote] undefined footnote g; kept literal",
		})
	end

	-- An environment warning ends with its \\begin{...} or \\end{...}.
	function test_lint_gives_environment_warnings_their_end()
		local function ranges(source)
			local result = {}
			for _, d in ipairs(lint.check(source, "notes.md")) do
				result[#result + 1] = ("%d:%d-%d:%d"):format(d.line, d.column, d.end_line, d.end_column)
			end
			return result
		end
		luaunit.assertEquals(ranges("Text \\end{proof} here\n"), { "1:6-1:16" })
		luaunit.assertEquals(ranges("Open \\begin{itemize}\n"), { "1:6-1:20" })
	end

	function test_lint_places_footnote_and_link_warnings()
		luaunit.assertEquals(lines("Text[^a] and [^b].\n\n[^a]: one\n[^a]: two\n\n[label]: https://example.org\n"), {
			"notes.md:1:14: warning: [footnote] undefined footnote b; kept literal",
			"notes.md:4:1: warning: [footnote] duplicate footnote a; first definition used",
			"notes.md:6:1: warning: [link] unused link definition [label]; omitted",
		})
	end

	function test_lint_reports_a_second_caption_and_a_bad_figure_size()
		luaunit.assertEquals(lines("::: figure\n:::: caption\nA\n::::\n:::: caption\nB\n::::\n:::\n"), {
			"notes.md:5:1: error: [div-fence] expected one caption in figure",
		})
		luaunit.assertEquals(lines("::: {.figure width=200}\n:::: caption\nA\n::::\n:::\n")[1],
			"notes.md:1:1: error: [div-fence] figure width=200 is not a size; use a percentage "
				.. "(width=60%, height=60%) or a length in em, ex, cm, mm, pt or in")
	end

	function test_lint_places_invalid_image_at_the_recognized_image()
		local source = "`![x](a.png){scale=0.5}`\n\n> - Text ![x](a.png){scale=0.5}\n"
		luaunit.assertEquals(#lines(source), 1)
		luaunit.assertStrContains(lines(source)[1], "notes.md:3:1: error:")
	end

	function test_lint_places_image_after_a_multiline_comment_and_inline_note()
		local source = "> <!-- hidden\n> still hidden --> ^[note] ![x](a.png){scale=0.5}\n"
		luaunit.assertEquals(#lines(source), 1)
		luaunit.assertStrContains(lines(source)[1], "notes.md:2:1: error:")
	end

	function test_lint_places_image_in_a_footnote_continuation()
		local source = "Text[^x]\n\n[^x]:\n    ![x](a.png){scale=0.5}\n"
		luaunit.assertEquals(#lines(source), 1)
		luaunit.assertStrContains(lines(source)[1], "notes.md:4:1: error:")
	end

	function test_lint_places_each_reference_to_a_missing_footnote()
		local source = "`[^x]` and [^x] and [^x].\n> [^x]\n"
		luaunit.assertEquals(lines(source), {
			"notes.md:1:12: warning: [footnote] undefined footnote x; kept literal",
			"notes.md:1:21: warning: [footnote] undefined footnote x; kept literal",
			"notes.md:2:3: warning: [footnote] undefined footnote x; kept literal",
		})
	end

	function test_lint_keeps_distinct_missing_footnotes_in_table_cells()
		luaunit.assertEquals(lines("| A | B |\n| --- | --- |\n| [^x] | [^x] |\n"), {
			"notes.md:3:3: warning: [footnote] undefined footnote x; kept literal",
			"notes.md:3:10: warning: [footnote] undefined footnote x; kept literal",
		})
	end

	function test_lint_places_each_unclosed_inline_math_delimiter()
		luaunit.assertEquals(lines("One $x\n\nText\n\nTwo [link](https://example.org) $y\n"), {
			"notes.md:1:5: warning: [math-delimiter] unclosed delimiter $; kept literal",
			"notes.md:5:33: warning: [math-delimiter] unclosed delimiter $; kept literal",
		})
	end

	function test_lint_places_nested_footnote_warning_after_a_div_error()
		luaunit.assertEquals(lines("::: tip\nText ^[outer ^[inner]].\n"), {
			"notes.md:1:1: error: [div-fence] unclosed div fence (tip)",
			"notes.md:2:14: warning: [footnote] nested-or-restricted footnote inline; kept literal",
		})
	end
end
