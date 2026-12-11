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
	function test_lint_reports_nothing_for_a_clean_source()
		luaunit.assertEquals(lines("# Title\n\nText with $x$.\n\n::: instructor\nHint\n:::\n"), {})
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
			"notes.md:1:1: error: [front-matter] slide-level must be an integer from 1 to 6",
		})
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

	-- A warning that names nothing to find stays on the first line, in order.
	function test_lint_puts_unplaced_warnings_on_the_first_line()
		luaunit.assertEquals(lines("::: tip\nText ^[outer ^[inner]].\n"), {
			"notes.md:1:1: error: [div-fence] unclosed div fence (tip)",
			"notes.md:1:1: warning: [footnote] nested-or-restricted footnote inline; kept literal",
		})
	end
end
