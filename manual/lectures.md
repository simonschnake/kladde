# Lectures as handouts and slides

One Markdown source gives a handout for reading and Beamer slides for the
lecture, each in a student and an instructor edition. With the
[`kladde` command](cli.md):

```sh
kladde lecture.md --format handout,slides --audience student,instructor
```

In a LaTeX project, both documents read the same file with
`\mdinput{lecture.md}`. For an `article` handout, load
`\usepackage[profile=handout,slide-level=2]{kladde}`; for Beamer slides,
load `\usepackage[profile=slides,slide-level=2]{kladde}`. Without
`profile`, Kladde writes ordinary text. Direct Lua calls use `profile` and
`slide_level`.

## How slides are made

- Unindented headings at the selected level start a titled slide. Higher-level
  headings create section title slides. Lower-level headings appear as
  subheadings within a slide. In handouts, `header` controls heading formatting.
- A line of at least three hyphens with a blank line on each side starts a
  continuation slide. In handouts, it adds paragraph spacing.
- A continuation slide started by a separator has no title. For a titled
  slide whose heading is omitted from the handout, put a heading at the
  slide level inside a `slides` block.
- A standalone `. . .` paragraph creates a Beamer overlay. In handouts, the
  blocks appear in sequence.
- Raw TeX that makes slides itself stands between the slides, not inside
  one: a raw `\begin{frame}` environment, or a paragraph of nothing but
  commands whose names end in `frame` (`\tocframe`, `\finalframe[...]`).
  An environment of your own that opens a frame belongs in a `\…frame`
  command or a raw frame of the template; Kladde knows no other names.

Headings, separators, and pauses follow the conventions of
[Pandoc's Beamer output](https://pandoc.org/MANUAL.html#structuring-the-slide-show).
A standard Markdown preview displays the pauses as three dots and the
separators as horizontal rules.

## Content for one edition

Use `::: script` for standard and handout output, `::: slides` for slides,
`::: instructor` for the instructor edition, and `::: student` for the
regular edition. Close each block with a line containing only colons.
Nested blocks require every enclosing condition to match. The attribute
form `::: {.slides .instructor}` combines both conditions in one block.

Use matching fence lengths and add one colon at each nesting level.
An unmatched length or a nested fence that is no longer than its parent
produces a warning. Missing and extra closing fences stop conversion with
a line number. Kladde filters these blocks before laying out slides or
resolving footnotes. Excluded content takes up no space.

The blocks also work inside list items and blockquotes, indented like the
rest of the item or behind the `>` marker. A list item that holds nothing
but an excluded block disappears, bullet and all, so single points can
appear in one edition only:

```markdown
- For everyone
- ::: instructor
  Only in the instructor edition
  :::
- An exercise

  ::: instructor
  The solution, below the exercise.
  :::
```

Footers and speaker notes belong to a slide and stay at the top level; in a
lecture profile, a `footer` or `notes` block inside a list or quote stops
conversion.

Select the instructor edition with `--instructor` in the CLI and
`audience=instructor` as a package option or in direct Lua calls. The
default is `audience=student`.

The `script` and `slides` blocks choose the text of each format. Here the
handout gets a subheading with a note for the instructor, and the slides get
a slide of their own:

```markdown
## Energy balance

The balance follows from the first law of thermodynamics.

::: script
### Derivation

:::: instructor
Review the sign convention here.
::::
:::

::: slides
## Derivation
:::

For a closed system, $\Delta U = Q + W$.
```

## Top-level headings on slides

Use `--h1 section|frame|hide|outline` to control level-1 headings on slides.
The default `section` follows the slide-level rule. `frame` uses the heading
as the title of a regular content slide. `hide` drops the heading, keeps
its content, and skips the slide break. `outline` writes only `\section{…}`,
so the template decides what a section slide looks like. Direct Lua calls and package options
use `h1`. The handout preserves the heading levels of visible content.

## Columns and figures

Wrap two or more `column` divs in a `columns` div to set them side by
side on slides. The script prints the columns in source order. A figure
div such as `::: {.figure width=12em}` accepts a raw `tikzpicture`,
`\input{diagram.tikz}`, or a standalone Markdown image. Add a nested
`caption` div at the end for an unnumbered script-only caption. The
[heat conduction example](../examples/cli/heat-conduction.md) shows all fences.

Use `![Description](diagram.pdf){width=12em}` for a standalone image
with an explicit width, or `{height=60%}` for a tall diagram on a slide.
A size is a length in `em`, `ex`, `cm`, `mm`, `pt`, or `in`, or a
percentage: `width=60%` is `0.6\linewidth`, `height=60%` is
`0.6\textheight`. Widths in em scale with the surrounding type. Given
both, the image keeps its aspect ratio and fits inside them. An omitted
size preserves the natural size. Every image is capped at the available
line width. A figure div takes the same `width=` and `height=`.

Anything else in an image's braces, such as `{scale=0.5}`,
`{height=0.62\textheight}`, or a class, stops the build with the name
of the Markdown file and the line of the image. Braces that hold no
attributes, such as `{x}`, stay text. The kladde package loads TikZ and
adjustbox; load any drawing-specific TikZ libraries in your template.

## Frame options, environments and commands

One rule covers everything Markdown has no syntax for: a class names a LaTeX
construct. Classes and key-value pairs on a slide heading are frame options,
a div class is an environment, and a span class is a command. `on=` is a
Beamer overlay everywhere. [LATEX-MAPPING.md](../LATEX-MAPPING.md)
describes the rule in full.

```markdown
## Why classes? {.plain on="handout:0"}
### Without classes, code gets messy

::: alertblock {Question}
Which **attributes** does `Book` have?
:::

An [object]{.alert} is an instance of a class.
```

```latex
\begin{frame}<handout:0>[t,plain]
\frametitle{Why classes?}
\framesubtitle{Without classes, code gets messy}
\begin{alertblock}{Question}
Which \textbf{attributes} does \texttt{Book} have?
\end{alertblock}
An \alert{object} is an instance of a class.
\end{frame}
```

A name LaTeX does not know is defined in LaTeX, in the template or a package.
Options `h1=outline` (only `\section` for level-1 headings),
`code=listings` (fenced code as `lstlisting`) and `subtitles=true` (a `###`
right below a slide heading is its `\framesubtitle`) suit templates that build
their own section slides and style code with listings.

## Footers and speaker notes

```markdown
::: footer
Handout section 5
:::

::: notes
Draw the pipe first.
:::
```

The first footer on a slide takes precedence; a footer is one line of plain
text. Notes are Markdown and LaTeX like any other div: paragraphs, lists,
math, links and raw commands such as `\href` work, and a nested
`::: instructor` hides part of a note. Several notes on one slide become one
`\note{…}`, in source order. Beamer collects a note as an argument, so code
blocks in notes are written as `\texttt` with a warning, and footnotes are
not resolved there. In handouts, both annotations appear at the end of the
current slide section, with the label `\KladdeNoteLabel` (`Note:`; the
standard templates use `Vortragsnotiz:` for German). A Beamer theme can use
`\SlideFooter{…}` to display footers; without a definition they are not
shown. The look of these and other constructs is set by hooks in
`kladde.sty` that a template can redefine ([The look](../LATEX-MAPPING.md#the-look)).

The colon fences and attribute notation follow Pandoc's Markdown syntax.
Kladde defines the meaning of the visibility and annotation classes.
Earlier HTML comment directives are handled as ordinary comments.

## A complete example

The [black hole example](../tests/lecture/lecture.md) includes an
[A4 template](../tests/lecture/handout.tex) and a
[16:9 template](../tests/lecture/slides.tex). The
[shared style](../tests/lecture/style.tex) sets a 155 mm text column and
12.75 bp body type, with STIX Two fonts and Latin Modern Sans for titles.
Run `make -j2 latex-lecture` to build and check the PDFs in `tests/lecture/`.
The test uses LuaLaTeX, Beamer, STIX Two, and Poppler's `pdfinfo` and `pdftotext`.
