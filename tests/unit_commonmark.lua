-- CommonMark constructs adopted where they do not conflict with LaTeX.
local parse = require("kladde.parse")
local parse_inlines = require("kladde.parse_inlines")
local parse_blocks = require("kladde.parse_blocks")
local links = require("kladde.links")
local lecture = require("kladde.lecture")
local write = require("kladde.write")
local kladde = require("kladde")
local helpers = require("tests.helpers")

local guard = "\\ifcsname hyper@normalise\\endcsname\\else\\PackageError{kladde}{Markdown links require hyperref}{Load \\string\\usepackage{hyperref} in the document preamble.}\\fi\n"

-- The first node of a type anywhere in a parsed tree.
local function find(nodes, node_type)
	for _, node in ipairs(nodes) do
		if node.type == node_type then return node end
		if type(node.content) == "table" then
			local found = find(node.content, node_type)
			if found then return found end
		end
	end
	return nil
end

local function types(blocks)
	local result = {}
	for index, block in ipairs(blocks) do result[index] = block.type end
	return table.concat(result, " ")
end

return function(unit)
	function test_commonmark_reference_definition_parsing()
		local label, target = links.definition('[Foo  Bar]: <a b.pdf> "Title"')
		unit.assertEquals(label, "foo bar")
		unit.assertEquals(target.destination, "a b.pdf")
		unit.assertEquals(target.title, "Title")
		label, target = links.definition("   [x]:/url 'single'")
		unit.assertEquals(label, "x")
		unit.assertEquals(target.destination, "/url")
		unit.assertEquals(target.title, "single")
		label, target = links.definition("[x]: /url (paren title)")
		unit.assertEquals(target.title, "paren title")
		label, target = links.definition("[empty]: <>")
		unit.assertEquals(target.destination, "")
		-- Not definitions: footnotes, four spaces of indentation, prose after
		-- the destination, a missing destination, nested brackets.
		for _, line in ipairs({ "[^note]: text", "    [x]: /url", "[Note]: see below", "[x]:", "[x]: ",
			"[a [b]]: /url", "[x] : /url", "[ ]: /url", '[x]: /url "unclosed' }) do
			unit.assertEquals(links.definition(line), nil)
		end
	end

	function test_commonmark_reference_label_normalization()
		unit.assertEquals(links.normalize_label("  Foo\n\tBAR  "), "foo bar")
		-- Unicode case folding: Latin-1, Latin Extended-A (in both pairings),
		-- Greek with final sigma, Cyrillic, and ß/ẞ as "ss".
		unit.assertEquals(links.normalize_label("ÄÖÜ ẞ Straße"), "äöü ss strasse")
		unit.assertEquals(links.normalize_label("ŁĽŽŸ ĀČ"), "łľžÿ āč")
		unit.assertEquals(links.normalize_label("ΑΓΩ ς Ѐ Я"), "αγω σ ѐ я")
		unit.assertEquals(links.normalize_label("Ab\255"), "ab\255")
		unit.assertEquals(helpers.transform("[FOO   bar]\n\n[Foo Bar]: /u"), guard .. "\\href{\\detokenize{/u}}{FOO   bar}\n")
	end

	function test_commonmark_reference_link_forms_and_titles()
		local ast = parse_inlines("[text][ref] [ref][] [ref]", { resolve_reference = function(label)
			if label == "ref" then return { destination = "/u", title = "T" } end
		end })
		local count = 0
		for _, node in ipairs(ast) do
			if node.type == "link" then
				count = count + 1
				unit.assertEquals(node.destination, "/u")
				unit.assertEquals(node.title, "T")
			end
		end
		unit.assertEquals(count, 3)
		-- Without definitions nothing is a reference.
		unit.assertEquals(helpers.find_node(parse_inlines("[text][ref] [ref]"), "link"), nil)
	end

	function test_commonmark_reference_definitions_do_not_interrupt_paragraphs()
		local ast = parse("Paragraph\n[x]: /url\n\n[x]")
		unit.assertEquals(find(ast, "link"), nil)
		unit.assertNotNil(find(parse("Paragraph\n\n[x]: /url\n\n[x]"), "link"))
		-- Consecutive definitions are fine.
		ast = parse("[a]\n[b]\n\n[a]: /a\n[b]: /b")
		unit.assertEquals(#ast.warnings, 0)
		unit.assertEquals(helpers.transform("[a] [b]\n\n[a]: /a\n[b]: /b"),
			guard .. "\\href{\\detokenize{/a}}{a} \\href{\\detokenize{/b}}{b}\n")
	end

	function test_commonmark_reference_scope_and_warnings()
		-- Definitions are document-wide: quotes and footnotes see them too.
		local tex = helpers.transform("> [q]\n\nText[^n].\n\n[^n]: See [q].\n\n[q]: /q")
		local _, links_found = tex:gsub("\\href{\\detokenize{/q}}{q}", "")
		unit.assertEquals(links_found, 2)
		-- The first definition wins, quietly; unused ones are reported.
		local ast = parse("[x]\n\n[x]: /first\n[x]: /second\n[unused]: /u")
		unit.assertEquals(find(ast, "link").destination, "/first")
		unit.assertEquals(#ast.warnings, 1)
		unit.assertEquals(ast.warnings[1].category, "link")
		unit.assertEquals(ast.warnings[1].kind, "unused")
		unit.assertEquals(ast.warnings[1].message, "unused link definition [unused]; omitted")
	end

	function test_commonmark_inline_images_rules()
		local image = parse_inlines("a ![alt](img/x.png){width=2em} b")[2]
		unit.assertEquals(image.type, "inline_image")
		unit.assertEquals(image.path, "img/x.png")
		-- The size as written; the writer makes adjustbox keys of it.
		unit.assertEquals({ image.width, image.height }, { "2em" })
		-- Remote or TeX-unsafe paths stay literal.
		for _, source in ipairs({ "![x](https://e.org/a.png)", "![x](a%b.png)", "![x](a#b.png)", "![x]()" }) do
			unit.assertEquals(helpers.find_node(parse_inlines(source), "inline_image"), nil)
		end
		-- An escaped ! makes it a link.
		unit.assertEquals(helpers.transform("\\![x](a.png)"), guard .. "\\!\\href{\\detokenize{a.png}}{x}")
		-- A standalone image line stays an image block.
		unit.assertEquals(parse("![x](a.png)")[1].type, "image")
	end

	function test_commonmark_emphasis_flanking_rules()
		unit.assertEquals(helpers.transform("foo_bar_baz _a_ __b__"), "foo\\_bar\\_baz \\emph{a} \\textbf{b}")
		unit.assertEquals(helpers.transform("x * a * and *b*"), "x * a * and \\emph{b}")
		unit.assertEquals(helpers.transform("x **a ** and **b**"), "x **a ** and \\textbf{b}")
		unit.assertEquals(helpers.transform("foo*bar*"), "foo\\emph{bar}")
		-- Emphasis can enclose protected math and code.
		unit.assertEquals(helpers.transform("_$x$_ and *`c`*"), "\\emph{$x$} and \\emph{\\texttt{c}}")
	end

	function test_emphasis_runs_and_protected_content()
		unit.assertEquals(helpers.transform("****x****"), "\\textbf{\\textbf{x}}")
		unit.assertEquals(helpers.transform("*a *b**"), "\\emph{a \\emph{b}}")
		unit.assertEquals(helpers.transform("foo__bar__"), "foo\\_\\_bar\\_\\_")
		unit.assertEquals(helpers.transform("x*«y»* *€*z"), "x*«y»* *€*z")
		unit.assertEquals(helpers.transform("**$a_b*c$ \\cmd{*z*}**"), "\\textbf{$a_b*c$ \\cmd{*z*}}")
		local strike = parse_inlines("~~**x**~~")[1]
		unit.assertEquals(strike.type, "strikethrough")
		unit.assertEquals(strike.content[1].type, "bold")
		unit.assertEquals(parse_inlines("**~~x~~**")[1].content[1].type, "strikethrough")
	end

	function test_commonmark_backslash_escapes_rules()
		local ast = parse_inlines("\\* \\+ \\< \\> \\| \\? \\`")
		local literals = {}
		for _, node in ipairs(ast) do if node.type == "literal" then literals[#literals + 1] = node.content end end
		unit.assertEquals(table.concat(literals), "*+<>|?`")
		-- TeX meanings win where TeX has one.
		for _, source in ipairs({ "\\#", "\\_", "\\-", "\\\\", "\\`{e}", "\\,", "\\'e" }) do
			unit.assertEquals(helpers.transform(source), source)
		end
	end

	function test_commonmark_hard_line_breaks_rules()
		local ast = parse_inlines("a\\\nb")
		unit.assertEquals(ast[2].type, "line_break")
		unit.assertEquals(helpers.transform("a\\\nb"), "a\\\\\nb")
		-- Not at the end of a paragraph, and \\ stays TeX.
		unit.assertEquals(helpers.transform("a\\\n\nb"), "a\\\n\nb")
		unit.assertEquals(helpers.transform("a\\\\\nb"), "a\\\\\nb")
		unit.assertEquals(helpers.transform("- item\\\n  next"), "\\begin{itemize}\n\\item item\\\\\nnext\n\\end{itemize}")
	end

	function test_commonmark_trailing_backslash_is_literal()
		-- Found by the fuzzer: \section{\} left a brace unclosed.
		unit.assertEquals(helpers.transform("# \\"), "\\section{\\textbackslash{}}")
		unit.assertEquals(helpers.transform("## a \\ ##"), "\\subsection{a \\textbackslash{}}")
		-- In [a \](u) the bracket is escaped, so that is no link at all.
		unit.assertEquals(helpers.find_node(parse_inlines("[a \\](u)"), "link"), nil)
		-- Inside a paragraph it is followed by a newline: TeX's control space.
		unit.assertEquals(helpers.transform("a \\\n\nb"), "a \\\n\nb")
	end

	function test_commonmark_thematic_breaks_and_atx_closing()
		for _, rule in ipairs({ "---", "***", "___", "- - -", "* * *", "_ _ _", "  ***  ", "-----" }) do
			unit.assertEquals(types(parse_blocks.parse("\n" .. rule)), "horizontal_rule")
		end
		for _, text in ipairs({ "--", "**", "***bold***", "- -", "-- -x" }) do
			unit.assertNotNil(types(parse_blocks.parse("\n" .. text)) ~= "horizontal_rule" or nil)
		end
		unit.assertEquals(parse_blocks.parse("\n## a ##")[1].content, "a")
		unit.assertEquals(parse_blocks.parse("\n## a#")[1].content, "a#")
		unit.assertEquals(parse_blocks.parse("\n## a \\#")[1].content, "a \\#")
		unit.assertEquals(parse_blocks.parse("\n# #")[1].content, "")
	end

	function test_commonmark_setext_headings_rules()
		local blocks = parse_blocks.parse("\nintro\n\nTitle\n  ===\nbody")
		unit.assertEquals(types(blocks), "paragraph header paragraph")
		unit.assertEquals(blocks[2].level, 1)
		unit.assertEquals(blocks[2].content, "Title")
		-- Four spaces of indentation, a blank line, or other characters: no heading.
		for _, source in ipairs({ "\nTitle\n    ===", "\nTitle\n=== x", "\n===" }) do
			unit.assertEquals(types(parse_blocks.parse(source)), "paragraph")
		end
		-- After a blank line, === is a paragraph of its own.
		unit.assertEquals(types(parse_blocks.parse("\nTitle\n\n===")), "paragraph paragraph")
		-- --- under text stays a rule, as before.
		unit.assertEquals(types(parse_blocks.parse("\nTitle\n---")), "paragraph horizontal_rule")
		-- Text after display math on the same line, underlined: a heading, and
		-- the text after it appears once (it was written twice).
		unit.assertEquals(helpers.transform("Text\n\n$$x$$ Rest\n=\n\nMore\n"),
			"Text\n\n\\[x\\]\n\\section{Rest}\n\nMore\n")
	end

	function test_commonmark_indented_fences_and_quotes()
		-- Up to three spaces; the opening indentation is removed from content lines.
		unit.assertEquals(helpers.transform("  ```\n  a\n    b\n c\n  ```"), "\\begin{verbatim}\na\n  b\nc\n\\end{verbatim}")
		unit.assertEquals(helpers.transform("```\nx\n   ```"), "\\begin{verbatim}\nx\n\\end{verbatim}")
		-- An empty fence is a code block too; a run on the opening line is no fence.
		unit.assertEquals(helpers.transform("```\n```"), "\\begin{verbatim}\n\\end{verbatim}")
		unit.assertEquals(parse("``` a ```")[1].type, "paragraph")
		-- An indented fence belongs to the list item; an unindented one ends the list.
		unit.assertEquals(helpers.transform("- a\n  ```\n  x\n  ```\n- b"),
			"\\begin{itemize}\n\\item a\n\\begin{verbatim}\nx\n\\end{verbatim}\n\\item b\n\\end{itemize}")
		unit.assertEquals(helpers.transform("- a\n```\nx\n```\n- b"),
			"\\begin{itemize}\n\\item a\n\\end{itemize}\n\\begin{verbatim}\nx\n\\end{verbatim}\n\\begin{itemize}\n\\item b\n\\end{itemize}")
		-- A fence at the end of the item opens an empty code block.
		unit.assertEquals(helpers.transform("- a\n  ```b"),
			"\\begin{itemize}\n\\item a\n\\begin{verbatim}\n\\end{verbatim}\n\\end{itemize}")
		-- Four spaces are no fence (no indented code blocks either).
		unit.assertEquals(parse("    ```\n    x\n    ```")[1].type, "paragraph")
		-- Comments inside an indented fence stay literal, as in every fence.
		unit.assertEquals(helpers.transform("   ~~~\n   <!-- c -->\n   ~~~"), "\\begin{verbatim}\n<!-- c -->\n\\end{verbatim}")
		unit.assertEquals(helpers.transform("   > quoted"), "\\begin{quote}\nquoted\n\\end{quote}")
		unit.assertEquals(parse("    > not quoted")[1].type, "paragraph")
	end

	function test_commonmark_code_span_whitespace()
		unit.assertEquals(helpers.transform("`a\nb`"), "\\texttt{a b}")
		unit.assertEquals(helpers.transform("``\nfoo\n``"), "\\texttt{foo}")
		unit.assertEquals(helpers.transform("` a `"), "\\texttt{a}")
		-- Only one space each side, and only when both are there.
		unit.assertEquals(helpers.transform("`  a  `"), "\\texttt{ a }")
		unit.assertEquals(helpers.transform("` a`"), "\\texttt{ a}")
		unit.assertEquals(helpers.transform("`  `"), "\\texttt{  }")
	end

	function test_list_columns_and_markers()
		local function lists(source)
			local result = {}
			kladde.walk(kladde.parse(source), function(node)
				if node.type == "list" then result[#result + 1] = node end
			end)
			return result
		end
		local separate = lists("1. a\n  - b")
		unit.assertEquals(#separate, 2)
		unit.assertEquals(separate[2].position.start.column, 3)
		local nested = lists("1. a\n   - b")
		unit.assertEquals(nested[1].content[1].content[2], nested[2])
		unit.assertEquals(nested[2].position.start.column, 4)
		unit.assertEquals(#lists("1.\ta\n    - b")[1].content[1].content, 2)
		unit.assertEquals(#lists("x\n14. text"), 0)
		unit.assertEquals(lists("x\n\n14. text")[1].start, 14)
		unit.assertEquals(#lists("x\n1) text"), 1)
		unit.assertEquals(#lists("1. a\n2) b\nc) c\n- d\n+ e\n* f"), 6)
		unit.assertEquals(#lists("- a\n::: instructor\nhidden\n:::\n+ b"), 2)
		unit.assertEquals(#lists("1234567890. text"), 0)
	end

	function test_list_spacing_belongs_to_the_immediate_container()
		local outer = kladde.parse("- a\n  - b\n\n    c\n- d")[1]
		unit.assertEquals(outer.loose, false)
		unit.assertEquals(outer.content[1].content[2].loose, true)
		unit.assertEquals(kladde.parse("- a\n\n- b")[1].loose, true)
		unit.assertEquals(kladde.parse("- a\n  ```\n  x\n\n  y\n  ```")[1].loose, false)
		unit.assertEquals(kladde.parse("- a\n\n  > b")[1].loose, true)
	end

	function test_commonmark_loose_lists_rules()
		unit.assertEquals(helpers.transform("- a\n\n- b\n\n\n- c"), "\\begin{itemize}\n\\item a\n\\item b\n\\item c\n\\end{itemize}")
		unit.assertEquals(helpers.transform("1. a\n\n2. b"), "\\begin{enumerate}\n\\item a\n\\item b\n\\end{enumerate}")
		-- A comment between lists still separates them.
		unit.assertEquals(select(2, helpers.transform("- a\n\n<!-- x -->\n\n- b"):gsub("\\begin{itemize}", "")), 2)
	end

	function test_commonmark_lecture_breaks_and_setext()
		-- Any thematic break separates slides; setext headings title them.
		local config = assert(kladde.resolve_config({ profile = "slides" }))
		local function slides(source) return write(lecture.structure(parse(source, config), config), config) end
		local expected = slides("# Slide one\n\nA\n\n---\n\nB")
		unit.assertNotNil(expected:find("\\frametitle{Slide one}", 1, true))
		for _, rule in ipairs({ "***", "___", "- - -" }) do
			unit.assertEquals(slides("Slide one\n=========\n\nA\n\n" .. rule .. "\n\nB"), expected)
		end
	end

	function test_commonmark_character_references()
		local function tex(source) return helpers.transform(source):gsub("\n+$", "") end
		unit.assertEquals(tex("&ouml; &#246; &#xF6; &#XF6;"), "ö ö ö ö")
		-- TeX's special characters stay escaped, and a no-break space is a tie.
		unit.assertEquals(tex("AT&amp;T &#35;1 &#37; &bsol; a&nbsp;b"), "AT\\&T \\#1 \\% \\textbackslash{} a~b")
		-- A reference is never markup.
		unit.assertEquals(tex("&#42;a&#42; *b*"), "*a* \\emph{b}")
		-- Unknown names, too many digits and lone ampersands stay text.
		unit.assertEquals(tex("&bogus; &#12345678; &#x1234567; & a"), "\\&bogus; \\&\\#12345678; \\&\\#x1234567; \\& a")
		-- Control characters TeX cannot read: white space, else U+FFFD.
		unit.assertEquals(tex("a&#10;&#10;b&#9;c &#0; &#1; &#xD800;"), "a  b c \u{FFFD} \u{FFFD} \u{FFFD}")
		-- Code, math, raw TeX and escaped ampersands keep the reference.
		unit.assertEquals(tex("`&amp;` $a&amp;b$ \\&amp; \\textbf{&amp;}"),
			"\\texttt{\\&amp;} $a&amp;b$ \\&amp; \\textbf{&amp;}")
		-- Destinations, titles and bracket text that is no link.
		local _, target = links.definition('[x]: /f&ouml;o "t&quot;"')
		unit.assertEquals(target.destination, "/föo")
		unit.assertEquals(target.title, 't"')
		local link = find(parse('[a](/b\\&amp;c)'), "link")
		unit.assertEquals(link.destination, "/b&amp;c")
		unit.assertEquals(tex("[a](url &quot;tit&quot;)"), '[a](url "tit")')
	end

	function test_commonmark_character_references_without_luaxml()
		-- Without LuaXML's table, names stay text; numbers need no table.
		local saved_path, saved_kpse = package.path, rawget(_G, "kpse")
		local saved_module = package.loaded["kladde.character_references"]
		package.path, package.loaded["kladde.character_references"] = "./?.lua", nil
		rawset(_G, "kpse", nil)
		local fresh = require("kladde.character_references")
		local named, numeric = fresh.decode("ouml"), fresh.decode("#246")
		package.path, package.loaded["kladde.character_references"] = saved_path, saved_module
		rawset(_G, "kpse", saved_kpse)
		unit.assertEquals(named, nil)
		unit.assertEquals(numeric, "ö")
	end

	function test_commonmark_trailing_space_line_breaks()
		unit.assertEquals(helpers.transform("a  \nb   \nc"), "a\\\\\nb\\\\\nc")
		-- One space, the end of a paragraph, a heading and code break nothing.
		unit.assertEquals(helpers.transform("a \nb"), "a \nb")
		unit.assertEquals(helpers.transform("a  \n\nb"), "a  \n\nb")
		unit.assertEquals(helpers.transform("# a  "), "\\section{a}")
		unit.assertEquals(helpers.transform("`a  \nb`"), "\\texttt{a   b}")
		-- A backslash with no text before it on its line ends no line either:
		-- \\ there stops LaTeX. It stays a TeX control space.
		unit.assertEquals(helpers.transform("\\\nt"), "\\\nt")
		unit.assertEquals(helpers.transform("- \\\nc"), "\\begin{itemize}\n\\item \\\nc\n\\end{itemize}")
		-- Spaces alone on a line, as after a closing ::: fence, end no line.
		unit.assertEquals(find(parse_inlines("   \nb"), "line_break"), nil)
	end

	function test_task_lists()
		unit.assertEquals(helpers.transform("- [ ] offen\n- [x] erledigt\n- [X] *fett*"),
			"\\begin{itemize}\n\\item[\\KladdeTaskOpen] offen\n\\item[\\KladdeTaskDone] erledigt\n"
			.. "\\item[\\KladdeTaskDone] \\emph{fett}\n\\end{itemize}")
		unit.assertEquals(helpers.transform("1. [ ] eins"), "\\begin{enumerate}\n\\item[\\KladdeTaskOpen] eins\n\\end{enumerate}")
		-- Not a task: no text after the box, another letter, no space. A
		-- leading bracket is then text, not the optional label of \item.
		unit.assertEquals(helpers.transform("- [ ]\n- [y] nein\n- [x]nein\n- normal"),
			"\\begin{itemize}\n\\item\\relax [ ]\n\\item\\relax [y] nein\n\\item\\relax [x]nein\n\\item normal\n\\end{itemize}")
	end

	function test_commonmark_heading_after_tab_and_empty_comments()
		unit.assertEquals(helpers.transform("#\tFoo"), "\\section{Foo}")
		local config = assert(kladde.resolve_config({ profile = "handout" }))
		unit.assertNotNil(write(lecture.structure(parse("#\tFoo", config), config), config):find("\\section{Foo}", 1, true))
		-- <!--> and <!---> end where they start.
		unit.assertEquals(helpers.transform("a <!--> b -->"), "a  %\nb -->")
		unit.assertEquals(helpers.transform("a <!---> b -->"), "a  %\nb -->")
		-- Warnings after such a comment point at the right column.
		local ast = parse("<!-->$", assert(kladde.resolve_config({})))
		unit.assertEquals(ast.warnings[1].column, 6)
	end
end
