local parse = require("kladde.parse")
local parse_blocks = require("kladde.parse_blocks")
local parse_inlines = require("kladde.parse_inlines")
local default_config = require("kladde.default_config")
local helpers = require("tests.helpers")

-- The blocks of a parsed document without blank lines, and their types.
local function visible(ast)
	local result = {}
	for _, block in ipairs(ast) do
		if block.type ~= "blank" then result[#result + 1] = block end
	end
	return result
end

local function block_types(ast)
	local result = {}
	for index, block in ipairs(visible(ast)) do result[index] = block.type end
	return table.concat(result, " ")
end

return function(luaunit)
	function test_inline_containers_and_deferred_footnotes()
		local nodes = require("kladde.nodes")
		local content = { { type = "text", content = "x" } }
		for _, kind in ipairs({ "bold", "italic", "strikethrough", "link", "other", "span" }) do
			local node = { type = kind, content = content }
			luaunit.assertEquals(nodes.inline_content(node), content)
			luaunit.assertEquals(nodes.children(node), { content })
		end
		local note = nodes.footnote(content)
		luaunit.assertEquals(nodes.inline_content(note), nil)
		luaunit.assertEquals(nodes.children(note), { content })
	end

	local function check_range(node, line, column, end_line, end_column)
		luaunit.assertEquals(node.position, {
			start = { line = line, column = column },
			finish = { line = end_line, column = end_column },
		})
		luaunit.assertEquals(require("kladde.core").position(node), node.position)
	end

	function test_positions_of_split_emphasis_runs()
		local core = require("kladde.core")
		local ast = core.parse("***x****")
		local children = ast[1].content
		local outer = children[#children - 1]
		check_range(outer, 1, 1, 1, 7)
		check_range(outer.content[1], 1, 2, 1, 6)
		check_range(outer.content[1].content[1], 1, 4, 1, 4)
		check_range(children[#children], 1, 8, 1, 8)
	end

	function test_positions_survive_nested_inline_passes()
		local core = require("kladde.core")
		local source = "ä [**x**](a) [**x**](a) $y$ ^[z] `a`"
		local ast = core.parse(source)
		local found = {}
		core.walk(ast, function(node)
			local list = found[node.type] or {}
			list[#list + 1] = node
			found[node.type] = list
		end)
		check_range(ast[1], 1, 1, 1, #source)
		check_range(found.text[1], 1, 1, 1, 3)
		check_range(found.link[1], 1, 4, 1, 13)
		check_range(found.link[2], 1, 15, 1, 24)
		check_range(found.bold[2], 1, 16, 1, 20)
		check_range(found.bold[2].content[1], 1, 18, 1, 18)
		check_range(found.inline_math[1], 1, 26, 1, 28)
		check_range(found.footnote[1], 1, 30, 1, 33)
		check_range(found.footnote[1].content[1], 1, 32, 1, 32)
		check_range(found.verbatim[1], 1, 35, 1, 37)
	end

	function test_ranges_in_containers_and_after_comments()
		local core = require("kladde.core")
		local doc = core.parse("---\r\ntitle: T\r\n---\r\n> - **X**\r\n> - A *B*\r\n\r\nT <!--a\nb--> $x$")
		local quote, paragraph = table.unpack(visible(doc))
		check_range(quote, 4, 1, 5, 9)
		check_range(quote.content[1].content[2], 5, 3, 5, 9)
		check_range(helpers.find_node(quote.content[1].content[2].content[1].content, "italic"), 5, 7, 5, 9)
		check_range(paragraph, 7, 1, 8, 8)
		check_range(helpers.find_node(paragraph.content, "inline_math"), 8, 6, 8, 8)
	end

	function test_positions_in_table_and_footnote_definition()
		local doc = parse("| x | x |\n|---|---|\n| $x$ | $x$ |\n\nSee[^n]\n\n[^n]: n")
		local grid = doc[1]
		check_range(grid, 1, 1, 3, 13)
		check_range(grid.rows[1][2][1], 3, 9, 3, 11)
		local note = helpers.find_node(visible(doc)[2].content, "footnote")
		check_range(note, 5, 4, 5, 7)
		check_range(note.blocks[1].content[1], 7, 7, 7, 7)
	end

	function test_positions_at_shared_delimiters_and_in_reference_labels()
		local doc = parse("$$\na+b\n$$$")
		check_range(doc[1], 1, 1, 3, 2)
		check_range(doc[2], 3, 3, 3, 3)
		luaunit.assertEquals(doc.warnings[1].column, 3)
		local paragraph = parse("[Beta\n^[a]][ref]\n\n[ref]: url")[1]
		local link = helpers.find_node(paragraph.content, "link")
		check_range(link.content[1], 1, 2, 1, 6)
		check_range(link.content[2], 2, 1, 2, 4)
	end

	function test_document_walk_before_writing()
		local core = require("kladde.core")
		local document = core.parse("start **bold** and *italic*")
		local events = {}
		core.walk(document, function(node)
			events[#events + 1] = node.type
			if node.type == "bold" then return false end
			if node.type == "text" then node.content = node.content:upper() end
		end, function(node)
			events[#events + 1] = "/" .. node.type
		end)
		luaunit.assertEquals(table.concat(events, " "),
			"paragraph text /text bold /bold text /text italic text /text /italic /paragraph")
		local tex, map = core.write(document)
		luaunit.assertStrContains(tex, "bold")
		luaunit.assertStrContains(tex, "ITALIC")
		luaunit.assertEquals(map[1][2], 1)
	end

	-- Rendered divs are typed markers in the tree, without LaTeX: the
	-- selection decides what is there, the writer how it looks.
	-- Rendered divs are containers in the tree, without LaTeX: the selection
	-- decides what is there, the writer how it looks.
	function test_divs_are_containers_with_values_not_latex()
		local core = require("kladde.core")
		local source = "::: columns\n:::: column\nA\n::::\n:::: {.column}\nB\n::::\n:::: column {0.3\\textwidth}\nC\n::::\n:::\n"
		local slides = visible(parse(source, assert(core.resolve_config({ profile = "slides" }))))
		luaunit.assertEquals(block_types(slides), "div")
		luaunit.assertEquals(slides[1].kind, "columns")
		local columns = visible(slides[1].content)
		luaunit.assertEquals(block_types(slides[1].content), "div div div")
		-- Columns without a width share the line: three visible columns.
		luaunit.assertEquals({ columns[1].kind, columns[1].count, columns[1].arguments }, { "column", 3, "" })
		luaunit.assertEquals(columns[3].arguments, "{0.3\\textwidth}")
		luaunit.assertEquals(block_types(columns[2].content), "paragraph")
		-- In a script the group is there too; the writer prints the columns in turn.
		local text = visible(parse(source, default_config))
		luaunit.assertEquals({ text[1].kind, #visible(text[1].content), text[1].content[1].count }, { "columns", 3, nil })
		local figure = visible(parse("::: {.figure width=60%}\n![x](a.png)\n:::: caption\nCap\n::::\n:::\n", default_config))[1]
		luaunit.assertEquals({ figure.kind, figure.width, figure.caption }, { "figure", "60%", true })
		luaunit.assertEquals(block_types(figure.content), "image div")
		luaunit.assertEquals(block_types(visible(figure.content)[2].content), "paragraph")
		local theorem = visible(parse("::: theorem Pythagoras\nT\n:::\n", default_config))[1]
		luaunit.assertEquals({ theorem.kind, theorem.name, theorem.heading[1].content }, { "environment", "theorem", "Pythagoras" })
		-- A div that only selects content makes no container.
		luaunit.assertEquals(block_types(parse("::: student\nS\n:::\n", default_config)), "paragraph")
	end

	-- Inside a div, notes still go to the slide, and a pause before its end
	-- comes before LaTeX ends it, as when the div's ends were markers.
	function test_lecture_structure_looks_inside_divs()
		local core = require("kladde.core")
		local slides = assert(core.resolve_config({ profile = "slides" }))
		local function tex(source)
			return require("kladde.write")(require("kladde.lecture").structure(parse(source, slides), slides), slides)
		end
		luaunit.assertStrContains(tex("## S\n\n::: theorem\nT\n\n:::: notes\nSay this\n::::\n:::\n"),
			"\\frametitle{S}\n\\note{Say this}\n\n\\begin{theorem}\nT\n\n\\end{theorem}")
		luaunit.assertStrContains(tex("## S\n\n::: theorem\nA\n\n. . .\n:::\n\nAfter\n"),
			"A\n\n\\par\\pause\n\n\\end{theorem}\n\nAfter")
	end

	-- A slide cannot start inside a rendered div (decided for 0.5): in slides
	-- and handouts a slide heading or break there is an error, in a script a
	-- heading is fine, and inside a div that only selects content too.
	function test_slide_heading_inside_a_div_is_an_error()
		local core = require("kladde.core")
		local slides = assert(core.resolve_config({ profile = "slides" }))
		local ok, message = pcall(parse, "::: theorem\nT\n\n## Next\n:::\n", slides, "notes.md")
		luaunit.assertEquals(ok, false)
		luaunit.assertStrContains(message, "notes.md:4: a slide heading cannot be inside ::: theorem; close the div first")
		ok, message = pcall(parse, "::: {.figure}\n![x](a.png)\n\n---\n\n:::\n", slides, "notes.md")
		luaunit.assertStrContains(message, "a slide break cannot be inside ::: figure")
		luaunit.assertEquals(pcall(parse, "::: theorem\n## Fine in a script\n:::\n", default_config), true)
		luaunit.assertEquals(pcall(parse, "::: instructor\n## Fine\n:::\n", slides), true)
		-- A heading below the slide level is a subheading inside the div.
		local tex = require("kladde.write")(require("kladde.lecture").structure(parse("## S\n\n::: theorem\n### Sub\nT\n:::\n", slides), slides), slides)
		luaunit.assertStrContains(tex, "\\begin{theorem}\n\\KladdeSubtitle{Sub}")
	end

	function test_ast_diagnostics_ignore_html_comments()
		local ast = parse("<!-- $$\n\\begin{hidden}\n-->\n\\end{visible}", default_config)
		luaunit.assertEquals(#ast.warnings, 1)
		luaunit.assertEquals(ast.warnings[1].environment, "visible")
		luaunit.assertEquals(ast.warnings[1].line, 4)
	end

	function test_html_comments_terminate_before_following_tex()
		luaunit.assertEquals(helpers.transform("# Title<!-- note -->"), "\\section{Title% note \n}")
		luaunit.assertEquals(helpers.transform("Before<!-- unfinished\nTODO"), "Before% unfinished\n%TODO\n")
		luaunit.assertEquals(helpers.transform("<!-- KLADDECOMMENT1END -->"), "% KLADDECOMMENT1END \n")
	end

	function test_ast_nested_quote_table_propagates_warnings()
		local ast = parse("> > | A | B |\n> > | --- | --- |\n> > | $x$ | $$y$$ |", default_config)
		local quote = ast[1]
		helpers.assert_node(luaunit, quote, "blockquote")
		helpers.assert_node(luaunit, quote.content[1], "blockquote")
		local tab = quote.content[1].content[1]
		helpers.assert_node(luaunit, tab, "table")
		helpers.assert_node(luaunit, tab.rows[1][1][1], "inline_math")
		luaunit.assertEquals(#ast.warnings, 1)
		luaunit.assertEquals(ast.warnings[1].kind, "display-in-table")
	end

	function test_block_parser_leaves_inline_content_unparsed()
		local ast = parse_blocks.parse("\n# Heading with **bold** and @cite\n")
		local header = ast[1]

		helpers.assert_node(luaunit, header, "header")
		luaunit.assertEquals(header.content, "Heading with **bold** and @cite")
	end

	function test_block_parser_supports_horizontal_rules()
		local ast = parse_blocks.parse("\nBefore\n\n  ---  \n\nAfter")

		helpers.assert_node(luaunit, ast[1], "paragraph")
		helpers.assert_node(luaunit, ast[2], "horizontal_rule")
		helpers.assert_node(luaunit, ast[3], "paragraph")
	end

	function test_horizontal_rule_is_not_inline_text()
		luaunit.assertEquals(
			helpers.transform("Before\n\n---\n\nAfter"),
			"Before\n\n\\KladdeRule\n\nAfter"
		)
	end

	function test_hyphens_inside_text_remain_text()
		luaunit.assertEquals(helpers.transform("Before --- after"), "Before --- after")
	end

	function test_inline_parser_parses_inline_nodes()
		local ast = parse_inlines("Heading with **bold** and @cite")

		helpers.assert_node(luaunit, ast[1], "text")
		helpers.assert_node(luaunit, helpers.find_node(ast, "bold"), "bold")
		helpers.assert_node(luaunit, ast[3], "text")
		helpers.assert_node(luaunit, ast[4], "citation")
		luaunit.assertEquals(ast[4].content, "cite")
	end

	function test_inline_parser_keeps_broken_inline_cases_as_text()
		local cases = {
			"Text with @ only",
			"Text with $5 and no math",
			"Text with `open code",
			"Text with **open bold",
		}

		for _, input in ipairs(cases) do
			local ast = parse_inlines(input)
			helpers.assert_node(luaunit, ast[1], "text")
			luaunit.assertEquals(table.concat((function()
				local parts = {}
				for _, node in ipairs(ast) do
					parts[#parts + 1] = node.content
				end
				return parts
			end)()), input)
		end
	end

	function test_inline_parser_protects_dollar_and_parenthesis_math()
		local ast = parse_inlines("$a_b$ and \\(x + @citation\\)")

		helpers.assert_node(luaunit, ast[1], "inline_math")
		luaunit.assertEquals(ast[1].content, "$a_b$")
		helpers.assert_node(luaunit, ast[3], "inline_math")
		luaunit.assertEquals(ast[3].content, "\\(x + @citation\\)")
	end

	function test_inline_parser_keeps_math_protected_inside_formatting()
		local ast = parse_inlines("**$a_b$**")

		helpers.assert_node(luaunit, ast[1], "bold")
		helpers.assert_node(luaunit, ast[1].content[1], "inline_math")
		luaunit.assertEquals(ast[1].content[1].content, "$a_b$")
	end

	function test_inline_parser_respects_escaped_math_delimiters()
		local ast, warnings = parse_inlines([[\$not math\$ and \\\(x\\\)]])

		luaunit.assertEquals(#warnings, 0)
		helpers.assert_node(luaunit, ast[#ast], "inline_math")
		luaunit.assertEquals(ast[#ast].content, [[\(x\\\)]])
	end

	function test_inline_parser_reports_invalid_math_delimiters_without_losing_other_formatting()
		local ast, warnings = parse_inlines("$open and **bold**")

		luaunit.assertEquals(#warnings, 1)
		luaunit.assertEquals(warnings[1].category, "math-delimiter")
		luaunit.assertEquals(warnings[1].kind, "unclosed")
		helpers.assert_node(luaunit, helpers.find_node(ast, "bold"), "bold")
	end

	function test_inline_parser_supports_nested_latex_command_args()
		local ast = parse_inlines("Text with \\cmd{a{b}c}")

		helpers.assert_node(luaunit, ast[1], "text")
		helpers.assert_node(luaunit, ast[2], "latex_cmd")
		luaunit.assertEquals(ast[2].content, "\\cmd{a{b}c}")
	end

	function test_inline_parser_keeps_dangerous_underscore_text_intact()
		local ast = parse_inlines("snake_case stays readable")

		helpers.assert_node(luaunit, ast[1], "text")
		luaunit.assertEquals(#ast, 1)
		luaunit.assertEquals(ast[1].content, "snake_case stays readable")
	end

	function test_block_parser_keeps_unclosed_code_fence_literal()
		local ast = parse_blocks.parse("\n```lua\nprint(1)\n# example")

		helpers.assert_node(luaunit, ast[1], "code")
		luaunit.assertEquals(#ast, 1)
		luaunit.assertEquals(ast[1].content, "print(1)\n# example\n")
	end

	function test_code_fence_closes_only_on_a_matching_line()
		local ast = parse("~~~~\nlook ~~~~ here\n~~~\n~~~~ trailing\n    ~~~~\n  ~~~~~  \n# outside")
		helpers.assert_node(luaunit, ast[1], "code")
		luaunit.assertEquals(ast[1].content, "look ~~~~ here\n~~~\n~~~~ trailing\n    ~~~~\n")
		helpers.assert_node(luaunit, ast[2], "header")
	end

	function test_code_fence_inside_quote_keeps_comments_and_stops_at_container_end()
		local source = "> > ~~~\n> > <!-- keep me\n> > # example\n> > $$\n\n# outside\n<!-- hide me -->"
		local ast = parse(source)
		local code = ast[1].content[1].content[1]
		helpers.assert_node(luaunit, code, "code")
		luaunit.assertEquals(code.content, "<!-- keep me\n# example\n$$\n")
		luaunit.assertEquals(#ast.warnings, 1)
		luaunit.assertEquals(ast.warnings[1].category, "code-fence")
		luaunit.assertEquals(ast.warnings[1].kind, "unclosed")
		luaunit.assertEquals(ast.warnings[1].line, 1)
		local text = helpers.transform(source)
		luaunit.assertStrContains(text, "<!-- keep me\n# example\n$$")
		luaunit.assertStrContains(text, "\\section{outside}")
		luaunit.assertStrContains(text, "% hide me")
	end

	function test_comment_containing_a_fence_cannot_hide_a_later_fenced_comment()
		local text = helpers.transform("<!--\n~~~\n-->\n\n> ```\n> <!-- literal -->\n> ```")
		luaunit.assertStrContains(text, "\\begin{verbatim}\n<!-- literal -->\n\\end{verbatim}")
	end

	function test_block_parser_keeps_unclosed_latex_environment_as_text()
		local ast = parse_blocks.parse([[
\begin{align}
a = b
]])

		helpers.assert_node(luaunit, ast[1], "paragraph")
		luaunit.assertEquals(#ast, 1)
		luaunit.assertEquals(ast[1].content, "\\begin{align}\na = b\n")
	end

	function test_block_parser_keeps_text_and_list_boundaries_separate()
		local ast = parse_blocks.parse([[
Paragraph before
- Item one
  continued

Paragraph after
]])

		helpers.assert_node(luaunit, ast[1], "paragraph")
		helpers.assert_node(luaunit, ast[2], "list")
		helpers.assert_node(luaunit, ast[3], "paragraph")
		luaunit.assertEquals(helpers.strip_newlines_at_start_and_end(ast[1].content), "Paragraph before")
		luaunit.assertEquals(ast[2].kind, "bullet")
		luaunit.assertEquals(#ast[2].content, 1)
		-- The item's source, without its indentation; parse reads its blocks.
		luaunit.assertEquals(ast[2].content[1].content, "Item one\ncontinued")
		luaunit.assertEquals(helpers.strip_newlines_at_start_and_end(ast[3].content), "Paragraph after")
	end

	function test_ast_header_and_inline_nodes()
		local ast = parse("# Heading with **bold** and @cite\n", default_config)
		local header = ast[1]

		helpers.assert_node(luaunit, header, "header")
		luaunit.assertEquals(header.level, 1)
		helpers.assert_node(luaunit, header.content[1], "text")
		helpers.assert_node(luaunit, header.content[2], "bold")
		helpers.assert_node(luaunit, header.content[3], "text")
		helpers.assert_node(luaunit, header.content[4], "citation")
		luaunit.assertEquals(header.content[4].content, "cite")
	end

	function test_ast_list_items_hold_blocks()
		local ast = parse("- Parent\n  - Child with `code`\n\n  Second paragraph\n", default_config)

		helpers.assert_node(luaunit, ast[1], "list")
		luaunit.assertEquals(#ast[1].content, 1)
		local parent = ast[1].content[1]
		helpers.assert_node(luaunit, parent, "list_item")
		helpers.assert_node(luaunit, parent.content[1], "paragraph")
		luaunit.assertEquals(parent.content[1].content[1].content, "\nParent")

		local child_list = parent.content[2]
		helpers.assert_node(luaunit, child_list, "list")
		local child = child_list.content[1]
		helpers.assert_node(luaunit, child.content[1].content[2], "verbatim")
		luaunit.assertEquals(child.content[1].content[2].content, "code")
		-- The blank line ends the nested list, not the item.
		helpers.assert_node(luaunit, parent.content[3], "paragraph")
		luaunit.assertEquals(helpers.strip_newlines_at_start_and_end(parent.content[3].content[1].content), "Second paragraph")
	end

	function test_ast_code_and_latex_nodes()
		local ast = parse("```lua\nprint(1)\n```\n\n```tex\n\\begin{center}\nText\n\\end{center}\n```\n", default_config)

		helpers.assert_node(luaunit, ast[1], "code")
		luaunit.assertEquals(ast[1].code_type, "lua")
		luaunit.assertEquals(ast[1].content, "print(1)\n")

		helpers.assert_node(luaunit, ast[3], "latex")
		luaunit.assertEquals(ast[3].content, "\\begin{center}\nText\n\\end{center}\n")
	end

	function test_ast_display_math_is_a_block_node()
		local ast = parse("$$\nx^2\n$$\n", default_config)

		helpers.assert_node(luaunit, ast[1], "display_math")
		luaunit.assertEquals(ast[1].content, "\nx^2\n")
	end

	function test_ast_keeps_latex_subenvironment_inside_display_math()
		local ast = parse("$$\\begin{aligned}x &= \\begin{cases}1 & x > 0\\\\0 & x \\leq 0\\end{cases}\\end{aligned}$$", default_config)

		helpers.assert_node(luaunit, ast[1], "display_math")
		luaunit.assertEquals(ast[1].content, "\\begin{aligned}x &= \\begin{cases}1 & x > 0\\\\0 & x \\leq 0\\end{cases}\\end{aligned}")
	end

	function test_ast_reports_unclosed_display_environment_with_source_position()
		local ast = parse("First line\n$$\n\\begin{aligned}\nx &= y\n$$\n", default_config)

		luaunit.assertEquals(#ast.warnings, 1)
		luaunit.assertEquals(ast.warnings[1].category, "latex-environment")
		luaunit.assertEquals(ast.warnings[1].kind, "unclosed")
		luaunit.assertEquals(ast.warnings[1].environment, "aligned")
		luaunit.assertEquals(ast.warnings[1].line, 3)
		luaunit.assertEquals(ast.warnings[1].column, 1)
	end

	function test_ast_reports_unclosed_display_delimiter_with_source_position()
		local ast = parse("First line\n$$\nx &= y\n", default_config)

		luaunit.assertEquals(#ast.warnings, 1)
		luaunit.assertEquals(ast.warnings[1].category, "math-delimiter")
		luaunit.assertEquals(ast.warnings[1].kind, "unclosed")
		luaunit.assertEquals(ast.warnings[1].delimiter, "$$")
		luaunit.assertEquals(ast.warnings[1].line, 2)
		luaunit.assertEquals(ast.warnings[1].column, 1)
	end

	function test_ast_diagnostics_ignore_code_spans_and_fences()
		local ast = parse("`\\begin{aligned}`\n```tex\n$$\n\\begin{cases}\n```\n", default_config)

		luaunit.assertEquals(#ast.warnings, 0)
	end

	function test_ast_keeps_display_math_in_tables_literal_with_warning()
		local ast = parse("| left | right |\n|---|---|\n| $x$ | $$y$$ |\n", default_config)

		luaunit.assertEquals(#ast.warnings, 1)
		luaunit.assertEquals(ast.warnings[1].kind, "display-in-table")
		helpers.assert_node(luaunit, ast[1].rows[1][1][1], "inline_math")
		helpers.assert_node(luaunit, ast[1].rows[1][2][1], "text")
		luaunit.assertEquals(ast[1].rows[1][2][1].content, "$$y$$")
	end

	function test_ast_parenthetical_citation_node()
		local ast = parse("[@alpha; @beta]\n", default_config)
		local citation = helpers.find_node(ast[1].content, "paren_citation")

		helpers.assert_node(luaunit, citation, "paren_citation")
		luaunit.assertEquals(citation.content[1], "alpha")
		luaunit.assertEquals(citation.content[2], "beta")
	end

	function test_ast_parenthetical_citation_node_with_locator()
		local ast = parse("[@Turing1950, p. 433]\n", default_config)
		local citation = helpers.find_node(ast[1].content, "paren_citation")

		helpers.assert_node(luaunit, citation, "paren_citation")
		luaunit.assertEquals(citation.content[1], "Turing1950")
		luaunit.assertEquals(citation.items[1].locator, "p. 433")
	end

	function test_citations_follow_pandoc()
		local function tex(source) return helpers.transform(source) end
		-- Keys end before trailing punctuation.
		luaunit.assertEquals(tex("(@home), @doe. @doe's [@doi:10.1/x.y]"),
			"(\\cite{home}), \\cite{doe}. \\cite{doe}'s \\parencite{doi:10.1/x.y}")
		-- Plain groups cite the keys at once, as before.
		luaunit.assertEquals(tex("[@a; @b] [@a, @b] [@a @b] [@a;]"),
			"\\parencite{a, b} \\parencite{a, b} \\parencite{a, b} \\parencite{a}")
		-- Prefix, locator and suppressed author per citation.
		luaunit.assertEquals(tex("[siehe @c, S. 5]"), "\\parencite[siehe][S. 5]{c}")
		luaunit.assertEquals(tex("[siehe @c]"), "\\parencite[siehe][]{c}")
		luaunit.assertEquals(tex("[@c p. 5]"), "\\parencite[p. 5]{c}")
		luaunit.assertEquals(tex("[-@d]"), "\\parencite*{d}")
		luaunit.assertEquals(tex("[@a, S. 3; vgl. @b, S. 4]"), "\\parencites[S. 3]{a}[vgl.][S. 4]{b}")
		luaunit.assertEquals(tex("[@a; @b, S. 4]"), "\\parencites{a}[S. 4]{b}")
		luaunit.assertEquals(tex("[@a, -@b]"), "\\parencites{a}{b}")
		luaunit.assertEquals(tex("[@a, 50 % & mehr]"), "\\parencite[50 \\% \\& mehr]{a}")
		-- No citation group: no key, an e-mail address, text between keys
		-- without a semicolon, an unclosed bracket.
		luaunit.assertEquals(tex("[siehe oben] [Kontakt: a.b@c.de] (@) [a; @b]"),
			"[siehe oben] [Kontakt: a.b@c.de] (@) [a; \\cite{b}]")
		luaunit.assertEquals(tex("[@a, x @b] [@open"), "[\\cite{a}, x \\cite{b}] [\\cite{open}")
		luaunit.assertEquals(tex("[x-@a]"), "[x-\\cite{a}]")
		-- A comment right after a key is no part of it.
		luaunit.assertEquals(tex("@key<!-- c -->"), "\\cite{key}% c \n")
	end

	function test_ast_falls_back_to_text_for_unclosed_inline_markers()
		local ast = parse("*open only\nThis has `unterminated\nThis has $unterminated\nText with [@ missing\n", default_config)
		local expected = "*open only\nThis has `unterminated\nThis has $unterminated\nText with [@ missing"
		local actual = helpers.strip_newlines_at_start_and_end(ast[1].content[1].content)

		helpers.assert_node(luaunit, ast[1], "paragraph")
		luaunit.assertEquals(#ast[1].content, 1)
		helpers.assert_node(luaunit, ast[1].content[1], "text")
		luaunit.assertEquals(actual, expected)

		local transformed = helpers.strip_newlines_at_start_and_end(
			helpers.transform("*open only\nThis has `unterminated\nThis has $unterminated\nText with [@ missing\n")
		)
		luaunit.assertEquals(transformed, expected)
	end

	function test_ast_preserves_mixed_block_order()
		local ast = parse(
			[[# Heading with *inline*

Paragraph before

```lua
print(1)
```

\begin{align}
a = b
\end{align}

- Item one
  - Child one
- Item two

Trailing text
]],
			default_config
		)

		luaunit.assertEquals(#ast, 8)
		luaunit.assertEquals(ast[1].type, "header")
		luaunit.assertEquals(ast[2].type, "paragraph")
		luaunit.assertEquals(ast[3].type, "code")
		luaunit.assertEquals(ast[4].type, "blank")
		luaunit.assertEquals(ast[5].type, "latex")
		luaunit.assertEquals(ast[6].type, "blank")
		luaunit.assertEquals(ast[7].type, "list")
		luaunit.assertEquals(ast[8].type, "paragraph")

		luaunit.assertEquals(ast[1].content[1].content, "Heading with ")
		helpers.assert_node(luaunit, ast[1].content[2], "italic")
		luaunit.assertEquals(ast[3].code_type, "lua")
		luaunit.assertEquals(ast[3].content, "print(1)\n")
		local items = ast[7].content
		luaunit.assertEquals(#items, 2)
		luaunit.assertEquals(items[1].content[2].type, "list")
		luaunit.assertEquals(#items[2].content, 1)
		luaunit.assertEquals(helpers.strip_newlines_at_start_and_end(ast[8].content[1].content), "Trailing text")
	end
end
