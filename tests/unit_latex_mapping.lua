-- The general mapping from Markdown attributes to LaTeX (LATEX-MAPPING.md):
-- heading attributes are frame options, a div class is an environment, a span
-- class is a command, on= is an overlay everywhere.
local mark2tex = require("mark2tex")
local parse = require("mark2tex.parse")
local write = require("mark2tex.write")
local lecture = require("mark2tex.lecture")

local function render(markdown, options)
	local config = assert(mark2tex.resolve_config(options or {}))
	local ast = parse(markdown, config)
	return write(config.profile and lecture.structure(ast, config) or ast, config)
end

local function slides(markdown, options)
	options = options or {}
	options.profile = "slides"
	return render(markdown, options)
end

local function has(text, expected)
	if not text:find(expected, 1, true) then
		error("expected to find:\n" .. expected .. "\nin:\n" .. text, 2)
	end
end

local function lacks(text, unexpected)
	if text:find(unexpected, 1, true) then
		error("did not expect:\n" .. unexpected .. "\nin:\n" .. text, 2)
	end
end

return function(assertions)
	function test_heading_classes_and_pairs_are_frame_options()
		local output = slides("## Title {#t .nakbar moodimage=student_studying}\n\nText\n")
		has(output, "\\begin{frame}[t,nakbar,moodimage=student_studying,label=t]")
	end

	function test_quoted_values_keep_spaces_and_commas()
		local output = slides('## Title {fullimage="a b.png"}\n\nText\n')
		has(output, "\\begin{frame}[t,fullimage=a b.png]")
	end

	function test_alignment_replaces_the_default_t()
		has(slides("## Title {.c}\n\nText\n"), "\\begin{frame}[c]")
	end

	function test_overlay_on_a_frame()
		has(slides('## Solution {on="handout:0"}\n\nText\n'), "\\begin{frame}<handout:0>[t]")
	end

	function test_fragile_is_added_once()
		local output = slides("## Code {.fragile}\n\n```\nx\n```\n")
		has(output, "\\begin{frame}[t,fragile]")
		lacks(output, "fragile,fragile")
		has(slides("## Code\n\n```\nx\n```\n"), "\\begin{frame}[t,fragile]")
	end

	function test_visibility_classes_are_no_frame_options()
		local output = slides("## Title {.slides .nakbar}\n\nText\n")
		has(output, "\\begin{frame}[t,nakbar]")
	end

	function test_heading_attributes_outside_slides_change_nothing()
		local output = render("## Title {.nakbar}\n\nText\n")
		has(output, "\\subsection{Title}")
		lacks(output, "nakbar")
	end

	function test_a_heading_one_level_down_before_content_is_the_subtitle()
		local output = slides("## Title\n### Core message {#core}\n\nText\n\n### Later\n", { subtitles = true })
		has(output, "\\framesubtitle{Core message}\n\\phantomsection\\label{core}")
		has(output, "\\textbf{Later}")
	end

	function test_a_heading_after_content_stays_a_subheading()
		local output = slides("## Title\n\nText\n\n### Not a subtitle\n", { subtitles = true })
		lacks(output, "\\framesubtitle")
	end

	function test_subtitles_are_opt_in()
		local output = slides("## Title\n### Subsection\n\nText\n")
		lacks(output, "\\framesubtitle")
		has(output, "\\textbf{Subsection}")
		local config, problem = mark2tex.resolve_config({ subtitles = "true" })
		assertions.assertEquals(config, nil)
		assertions.assertEquals(problem, "subtitles requires the slides profile")
		assertions.assertEquals(select(2, mark2tex.resolve_config({ profile = "slides", subtitles = "yes" })),
			"subtitles must be true or false")
	end

	function test_div_class_is_an_environment()
		local output = slides("## S\n\n::: alertblock {Frage}\nText\n:::\n")
		has(output, "\\begin{alertblock}{Frage}\nText\n\\end{alertblock}")
	end

	function test_div_arguments_are_latex_as_written()
		local output = slides("## S\n\n::: {.mybox} [opt]{a_b}{c}\nText\n:::\n")
		has(output, "\\begin{mybox}[opt]{a_b}{c}")
	end

	function test_div_short_form_title_is_markdown()
		local output = slides("## S\n\n::: block Die **Klasse** a_b\nText\n:::\n")
		has(output, "\\begin{block}{Die \\textbf{Klasse} a\\_b}")
	end

	function test_div_overlay()
		local output = slides('## S\n\n::: {.block on="2-|handout:0"} {Lösung}\nText\n:::\n')
		has(output, "\\begin{block}<2-|handout:0>{Lösung}")
	end

	function test_div_environment_with_visibility()
		local markdown = "## S\n\n::: {.exampleblock .instructor} Hinweis\nGeheim\n:::\n"
		lacks(slides(markdown), "Geheim")
		has(slides(markdown, { audience = "instructor" }), "\\begin{exampleblock}{Hinweis}\nGeheim\n\\end{exampleblock}")
	end

	function test_environments_also_in_the_script()
		local output = render("::: definition Klasse\nText\n:::\n", { profile = "handout" })
		has(output, "\\begin{definition}{Klasse}\nText\n\\end{definition}")
	end

	function test_overlays_only_on_slides()
		local output = render('::: {.block on="2-"} {T}\nText\n:::\n\n[x]{.alert on=2-}\n', { profile = "handout" })
		has(output, "\\begin{block}{T}")
		has(output, "\\alert{x}")
	end

	function test_nested_environments_close_in_order()
		local output = slides("## S\n\n::: block A\n:::: alertblock B\nText\n::::\n:::\n")
		has(output, "\\begin{block}{A}\n\\begin{alertblock}{B}\nText\n\\end{alertblock}\n\\end{block}")
	end

	function test_code_inside_an_environment_makes_the_frame_fragile()
		local output = slides("## S\n\n::: codeblock {Java}\n```java\nx\n```\n:::\n", { code = "listings" })
		has(output, "\\begin{frame}[t,fragile]")
		has(output, "\\begin{codeblock}{Java}\n\\begin{lstlisting}[language=java]\nx\n\\end{lstlisting}\n\\end{codeblock}")
	end

	function test_columns_take_arguments_and_widths()
		local output = slides("## S\n\n::: columns [T]\n:::: column {.3\\linewidth}\nA\n::::\n:::: column {.6\\linewidth}\nB\n::::\n:::\n")
		has(output, "\\begin{columns}[T]")
		has(output, "\\begin{column}{.3\\linewidth}\nA\n\\end{column}")
		has(output, "\\begin{column}{.6\\linewidth}\nB")
	end

	function test_span_is_a_command()
		has(render("Ein [Objekt]{.begriff} ist da.\n"), "Ein \\begriff{Objekt} ist da.")
	end

	function test_span_with_several_classes_and_overlay()
		has(slides("## S\n\n[**x**]{.alert .emph on=2-}\n"), "\\alert<2->{\\emph<2->{\\textbf{x}}}")
	end

	function test_brackets_without_classes_stay_text()
		local output = render("Intervall [a]{b} und [c]{#id}\n")
		lacks(output, "\\b{")
		has(output, "[a]")
	end

	function test_links_and_images_are_unchanged()
		local output = render("[x](https://example.org) und ![b](bild.png){width=2em}\n")
		has(output, "\\href{")
		has(output, "width=2em")
	end

	function test_frame_commands_stand_between_slides()
		local output = slides("# A\n\n\\tocframe[false][false]\n\n## B\n\nText\n\n\\finalframe\n", { h1 = "outline" })
		has(output, "\\section{A}\n\n\\tocframe[false][false]\n\n\\begin{frame}[t]")
		has(output, "\\end{frame}\n\n\\finalframe")
		local _, frames = output:gsub("\\begin{frame}", "")
		assertions.assertEquals(frames, 1)
	end

	function test_a_frame_command_inside_text_stays_in_the_slide()
		local output = slides("## B\n\nSee \\tocframe here.\n")
		has(output, "See \\tocframe here.")
	end

	function test_raw_frames_stand_between_slides()
		local output = slides("## A\n\nText\n\n\\begin{frame}{Raw}\nx\n\\end{frame}\n")
		assert(output:find("\\end{frame}%s*\\begin{frame}{Raw}"), output)
		local _, frames = output:gsub("\\begin{frame}", "")
		assertions.assertEquals(frames, 2)
	end

	function test_outline_headings_make_no_slide()
		local output = slides("# Part {#p}\n\n## Slide\n\nText\n", { h1 = "outline" })
		has(output, "\\section{Part}\\label{p}")
		local _, frames = output:gsub("\\begin{frame}", "")
		assertions.assertEquals(frames, 1)
	end

	function test_code_listings_option()
		has(render("```python\nx = 1\n```\n", { code = "listings" }), "\\begin{lstlisting}[language=python]\nx = 1\n\\end{lstlisting}")
		has(render("```\nx\n```\n", { code = "listings" }), "\\begin{lstlisting}\nx\n\\end{lstlisting}")
		has(render("```python\nx\n```\n"), "\\begin{verbatim}")
	end

	function test_arguments_on_a_visibility_div_warn()
		local config = assert(mark2tex.resolve_config({ profile = "slides" }))
		local ast = parse("## S\n\n::: slides {x}\nText\n:::\n", config)
		assertions.assertEquals(ast.warnings[1].message, "arguments after a div that is no LaTeX environment are ignored")
		has(write(lecture.structure(ast, config), config), "Text")
	end

	-- As in GFM, one hyphen per delimiter cell is enough.
	function test_table_delimiter_with_one_hyphen()
		local output = render("| a | b |\n| :- | -: |\n| 1 | 2 |\n")
		has(output, "\\begin{tabularx}")
		has(output, "\\raggedleft")
	end

	-- With babel ngerman a straight " is an active shorthand.
	function test_double_quote_in_code_is_literal()
		has(render('Ein `on="2-"` hier.\n'), "\\texttt{on=\\textquotedbl{}2-\\textquotedbl{}}")
	end

	function test_config_rejects_unknown_code()
		local config, problem = mark2tex.resolve_config({ code = "minted" })
		assertions.assertEquals(config, nil)
		assertions.assertEquals(problem, "code must be verbatim or listings")
	end
end
