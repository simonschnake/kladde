# The kladde command

The `kladde` command builds a PDF from one Markdown file: a text, a lecture
handout or slides, each in a student and an instructor edition. It is a
`texlua` script and runs on macOS and Linux. See the
[README](../README.md#installation) for how to install it. Run
`kladde --help` for a summary of the options.

The built-in layout needs `latexmk`, LuaLaTeX, Beamer and the fonts STIX Two
and Latin Modern; bibliographies need Biber, biblatex and csquotes, and
`--png` needs Poppler.

## Build a PDF

```sh
kladde notes.md                                                      # notes.pdf
kladde lecture.md --format handout --writing-margin                    # lecture-handout.pdf
kladde lecture.md --format handout --instructor                        # lecture-handout-instructor.pdf
kladde lecture.md --format slides                                      # lecture-slides.pdf
kladde lecture.md --format slides --instructor                         # lecture-slides-instructor.pdf
kladde lecture.md --format slides --speaker-notes                      # lecture-slides-speaker-notes.pdf
```

Pass `-o path/to/file.pdf` to choose a destination. Relative TeX graphics
paths are resolved from the Markdown file's directory.

| Option | Formats | Meaning |
| --- | --- | --- |
| `--format text\|handout\|slides` | | Output format (default `text`) |
| `--instructor`, `--audience student\|instructor` | all | [Edition](lectures.md#content-for-one-edition); the instructor edition adds `-instructor` to the file name |
| `--title`, `--author`, `--date` | all | Metadata as plain text; author and date default to empty |
| `--language NAME` | all | Babel language (default `english`), such as `ngerman` |
| `--font-size 10\|11\|12` | all | Body size in points |
| `--template NAME\|FILE` | all | `stix` (built-in), a [standard template](#standard-templates) or a [LaTeX file](#use-a-complete-latex-template) |
| `--title-image FILE` | all | Title image for a custom template |
| `--no-footer` | all | Hide the footer and page numbers |
| `--paper a4\|letter` | text, handout | Paper size (default `a4`) |
| `--toc`, `--numbered` | text, handout | Table of contents, numbered headings |
| `--writing-margin` | text, handout | A 72 mm right margin for notes |
| `--slide-level 1-6` | handout, slides | Heading level that starts a slide (default 2) |
| `--h1 section\|frame\|hide\|outline` | slides | [Top-level headings](lectures.md#top-level-headings-on-slides) |
| `--speaker-notes` | slides | Presenter notes on a second screen |

With the built-in template, text and handouts use STIX Two for text and math
and Latin Modern Sans for headings; slides are 16:9 in the same fonts.

### Bibliography

Kladde converts Markdown citations into LaTeX citation commands. To resolve
them, pass a `.bib` file; the CLI then loads biblatex, runs Biber, and prints
the bibliography at the end (on a final frame for slides):

```sh
kladde notes.md --bibliography refs.bib --citation-style authoryear
```

`--bibliography` can be repeated. To use your standard library in every build,
set `KLADDE_BIBLIOGRAPHY` once, for example in your shell profile; several
files are separated by `:`. `--bibliography` adds to these files, and
`--no-bibliography` ignores the variable for one build. The bibliography is
only printed when the document cites something, and only cited entries are
listed. `--citation-style` takes any biblatex style and defaults to `numeric`.
A change to a `.bib` file triggers a rebuild, also in `--watch` mode.

### Rebuilds and the build cache

Every output PDF has its own build directory under
`$XDG_CACHE_HOME/kladde/builds/` (default `~/.cache/kladde/builds/`).
latexmk records every file a build reads, including the Markdown, images,
templates, `.bib` files and Kladde itself, and rebuilds only when one of
them changes. An unchanged document is therefore not compiled again. Two
commands building the same PDF at once are refused; different PDFs build in
parallel.

Use `--watch` to build immediately and rebuild whenever one of those inputs
changes. Stop watching with Ctrl-C.

A failed build keeps the previous PDF and prints the end of the LaTeX log and
the build directory. `--verbose` streams the LaTeX output, and `--log-file`
copies the log to a file of your choice.

Build directories whose source file is gone or that have not been used for 30
days are removed automatically. `kladde --clean notes.md` (with the same
`-o`, `--format` and `--instructor` as the build) removes the directory of one
PDF, and `kladde --clean-all` removes all of them except those in use.

## Settings in the Markdown file

Instead of repeating options on every call, put them in a block at the very
top of the Markdown file, as in Pandoc:

```markdown
---
title: "Lecture 5: Heat conduction"
author: Jane Doe
date: Winter term 2026/27
format: slides
bibliography: [sources/lecture.bib]
citation-style: authoryear
---

# Conduction
```

`kladde lecture5.md` then builds `lecture5-slides.pdf` with that title and
bibliography. Options on the command line take precedence, so
`kladde lecture5.md --format handout` builds the handout from the same file,
and `--instructor` or `--speaker-notes` select a variant as before. The block
accepts `title`, `author`, `date`, `format`, `audience`, `paper`, `language`,
`font-size`, `template`, `title-image`, `toc`, `numbered`, `writing-margin`,
`no-footer`, `slide-level`, `h1`, `bibliography`, `no-bibliography` and
`citation-style`, with the same values as the options. Paths are relative to
the Markdown file. `bibliography` adds its files to `$KLADDE_BIBLIOGRAPHY`
and to any `--bibliography`. Without `language` (or `--language`) a document
is English; `language: ngerman` writes it in German.

The block reads a small part of YAML: `key: value`, quoted strings,
`true`/`false`, lists as `[a, b]` or as `- item` lines, and `#` comments.
The CLI reports a malformed block with its line and names keys it does not
use, so a typo such as `titel:` does not go unnoticed. In `--watch` mode, a
changed title or layout setting is picked up with the next build; a change
that renames the PDF or switches the template needs a new `--watch`.
`\mdinput` skips the block, so the same file also works as a chapter of a
LaTeX project.

## Standard templates

A template you use for many documents, with its own search paths, can be
given a name. A standard template is a folder with a `template.yaml` in
`~/.config/kladde/templates` (or a folder listed in
`$KLADDE_TEMPLATES`, separated by `:`):

```yaml
# ~/.config/kladde/templates/lecture/template.yaml
description: Lectures in the house style
slides: ~/latex/house/slides.tex
handout: ~/latex/house/handout.tex
text: stix
texinputs:
  - ~/latex/house
  - ~/latex/shared//
fonts: [~/latex/house/fonts]
author: Jane Doe
title-image: ~/latex/house/cover.png
```

`template: lecture` in the front matter, or `--template lecture`, then
builds each format with its file (`stix` is the built-in layout), adds
`texinputs` to the TeX search path (a trailing `//` searches subfolders) and
`fonts` to the font search path, and fills in any other key the document
leaves open, with the same keys and values as the front matter. The command
line comes first, then the document's front matter, then the template.
Relative paths in `template.yaml` are relative to its folder.
Paths may use environment variables as `$NAME` or `${NAME}`. A search folder
under an unset variable is left out, so a template can point to a checkout
where one exists and rely on an installed TeX tree elsewhere:
`texinputs: [${HOUSE_STYLE}/tex/latex//]`.
`--template` also accepts the folder itself, and `kladde --templates` lists
the standard templates with their descriptions.

A template can build on another with `extends: NAME` (or a folder, relative
to its own): its own entries come first, and the other template fills in the
rest, its search folders included. A variant for one lecture then needs only
what differs:

```yaml
extends: lecture
slides: wide-slides.tex
```

## Several variants at once

`--format` and `--audience` (`student` or `instructor`) take several values,
comma-separated or repeated, and so do `format` and `audience` in the
front matter. One call then builds a PDF for every combination, in parallel,
each with the usual name:

```markdown
---
title: "Lecture 5: Heat conduction"
format: [handout, slides]
audience: [student, instructor]
toc: true
---
```

```sh
kladde lecture5.md   # lecture5-handout.pdf, lecture5-handout-instructor.pdf,
                       # lecture5-slides.pdf, lecture5-slides-instructor.pdf
kladde lecture5.md --format slides --instructor   # just lecture5-slides-instructor.pdf
```

`--instructor` is short for `--audience instructor`. Settings that do not
apply to a format are left out there instead of failing: `toc`, `numbered`,
`writing-margin` and `paper` for slides with the built-in template, and
`h1`, `speaker-notes` and `slide-level` where there are no slides. A single
PDF keeps the strict checks. `-o` and `--log-file` name one file, so they
need a single variant. If one variant fails, the others are still built and
the command exits with status 1. `--watch` watches every variant, and Ctrl-C
stops them all; `--clean` removes the build files of every variant.

## Use a complete LaTeX template

The commented examples show how a template can read CLI options and turn
them into LaTeX settings. Both use the same [sample Markdown](../examples/cli/heat-capacity.md).

| Output | Template | CLI format |
| --- | --- | --- |
| Text | [Article template](../examples/cli/text.tex) | `text` (default) |
| Lecture handout | [Article template](../examples/cli/text.tex) | `handout` |
| Lecture slides | [Beamer template](../examples/cli/slides.tex) | `slides` |

Run these commands from the repository root:

```sh
kladde examples/cli/heat-capacity.md --template examples/cli/text.tex --title "Heat"
kladde examples/cli/heat-capacity.md --template examples/cli/text.tex --format handout --title "Heat" --writing-margin
kladde examples/cli/heat-capacity.md --template examples/cli/slides.tex --format slides --title "Heat"
```

A template is used like this:

```sh
kladde lecture.md --format slides --template path/to/lecture.tex \
  --title "Lecture 5" --title-image images/cover.png --instructor --speaker-notes
```

The UTF-8 `.tex` template supplies the document class, preamble, fonts, theme,
and body. Paths passed to `--template` and `--title-image` are relative to
the working directory. Title images can be PNG, JPEG, or PDF.
Load the generated `kladde-template.tex` before using the interface. Insert
the converted Markdown with `\KladdeContent` inside the document body.

```latex
\documentclass[aspectratio=169]{beamer}
\input{kladde-template.tex}
\usepackage{kladde}
\providecommand{\SlideFooter}[1]{}
\ifKladdeSpeakerNotes
  \setbeameroption{show notes on second screen=right}
\fi
\title{\KladdeTitle}
\author{\KladdeAuthor}
\date{\KladdeDate}
\ifKladdeHasTitleImage
  \titlegraphic{\includegraphics[height=1.5cm]{\KladdeTitleImage}}
\fi
\begin{document}
\ifKladdeHasTitle
  \begin{frame}\titlepage\end{frame}
\fi
\KladdeContent
\end{document}
```

- `\KladdeTitle`, `\KladdeAuthor`, and `\KladdeDate` contain escaped text.
  `\ifKladdeHasTitle` indicates whether `--title` was supplied.
- `\KladdeSlideLevel`, `\KladdeLanguage`,
  `\KladdePaper`, and `\KladdeFontSize` expose the CLI settings.
  Font size is empty by default. Load the template data before
  `\documentclass` if the class options depend on these settings.
- `\ifKladdeSpeakerNotes`, `\ifKladdeNoFooter`,
  `\ifKladdeWritingMargin`, `\ifKladdeNumbered`, and `\ifKladdeTOC`
  let the template apply those presentation choices.
- `\ifKladdeHasTitleImage` indicates whether `--title-image` supplied an
  image. Pass `\KladdeTitleImage` to the template's image command.
- `\ifKladdeHasBibliography` is true when at least one `.bib` file is
  configured. `\KladdeBibliographySetup` then loads csquotes and biblatex
  with `--citation-style` and adds the `.bib` files; call it in the preamble
  after babel.
  `\KladdeContent` defines `\KladdeHasCitations` when the document
  cites something, so wrap `\printbibliography` in
  `\ifdefined\KladdeHasCitations … \fi` after the content.

The template applies layout flags itself. If the Markdown uses environments
of its own in raw TeX, define them in the template.

The Markdown and template directories are both searched for relative input
files, with the Markdown directory first. Set `TEXINPUTS` for additional
class, theme, or asset directories. Changes to the template, the files it
includes, and the title image trigger a rebuild, also in watch mode.

## Errors and diagnostics

### LaTeX errors at their Markdown line

When LaTeX fails, the CLI prints the end of the log and then each error at
the Markdown line it comes from:

```text
notes.md:6:1: error: [latex] Undefined control sequence.
```

Next to each generated fragment, Kladde writes a source map that records
the Markdown range of every block. Within paragraphs, the line advances with
the TeX line. For a Beamer error reported at the end of a frame, the range
covers the slide. Errors in the template or preamble keep their LaTeX
location. For a LaTeX project of your own, `kladde --explain-log` does the
same with any log ([Kladde in a LaTeX project](latex.md#errors-at-their-markdown-lines)).

### Overfull boxes

A line that sticks out into the margin, or a slide whose content does not
fit, is reported as a warning at its Markdown line, after a successful build
as well:

```text
notes.md:42:1: warning: [layout] Overfull \hbox (12.3pt too wide)
slides.md:17:1: warning: [layout] Overfull \vbox (45.0pt too high): the slide is too full
```

The CLI's content loader takes over LuaTeX's `hpack_quality` and
`vpack_quality` callbacks for this and still writes TeX's usual messages to
the log. If a custom template has already claimed those callbacks, TeX
reports overfull boxes as before.

## Inspect a document

### Render pages as images

`--png PAGES` renders pages of the built PDF as PNG files in the build
directory and prints their paths after the PDF's: `all`, a page (`3`), a
range (`2-4`) or `line:42` for the pages that show Markdown line 42. A line
on a slide with pauses shows on all of the frame's pages. The page of a line
comes from SyncTeX (the build runs with `-synctex=1`) and the source map.
pdftoppm and pdfinfo (Poppler) must be installed.

```sh
kladde lecture.md --format slides --png line:120
```

### Outline

`kladde --outline notes.md` prints the headings, `:::` divs (with the line
of their closing fence) and slide breaks of a source with their lines. It
reads the source as written, so the content of every format and audience
appears:

```text
    1  # Measurement
    3    ## Calibration
   12      ::: instructor (to 18)
```

### JSON output

`--json` writes JSON Lines (one object per line) to standard output instead
of the text format. It works with a build, `--check` and `--outline`:

```text
{"type":"diagnostic","file":"notes.md","line":6,"column":1,"severity":"error","category":"latex","message":"Undefined control sequence.","variant":"text:student","end_line":6,"end_column":12}
{"type":"result","ok":false,"log":"/…/document.log","variant":"text:student"}
{"type":"image","page":2,"path":"/…/png/page-2.png","variant":"slides:student"}
```

Builds of several variants write one `result` line per variant. `--check`
ends with `{"type":"result","ok":…,"errors":…,"warnings":…}`. `--outline`
writes `heading`, `div` and `slide_break` entries. Diagnostics and outline
entries use one-based lines and UTF-8 byte columns. When known,
`end_line` and `end_column` include the last byte of the range. An open
div has no end position. The text format shows the start of the range.

### Check a source without building it

`kladde --check notes.md` parses the file as every format its front matter
names (text without one), for students and, if the file has audience
blocks, for instructors. It prints each warning and error with its
position and builds nothing:

```text
notes.md:9:6: warning: [math-delimiter] unclosed delimiter $$; kept literal
notes.md:20:1: error: [div-fence] unclosed div fence (note)
```

The exit status is 1 when there is an error. `kladde --check -` reads
standard input; `--stdin-name NAME` sets the file name printed in each line.
Editors use this to check a buffer that has not been saved.

`--only-kladde` skips Markdown that is no Kladde document, for hooks and CI
jobs that see every `.md` file. A file counts as a Kladde document when a
[`.kladde` file](#the-kladde-file) is in its directory or above, its front
matter has a key only Kladde reads (`format`, `audience`, ...), or it
contains a `:::` div. The Neovim plugin uses the same rule.

### The .kladde file

A `.kladde` file marks a folder and its subfolders as Kladde documents for
`--check`, `--only-kladde` and the [Neovim plugin](editors.md#neovim). It may
hold settings in the form of the front matter, without the `---` lines.
`--check` uses them for every key that a file's own front matter leaves
open: `format` and `audience` choose the variants it checks, and settings
such as `slide-level` or `h1` change how the file is read. A wrong value is
reported at its line in the `.kladde` file, and the check goes on without
it. A LaTeX project whose Markdown becomes Beamer slides through `\mdinput`
puts `format: slides` there, so the files are checked as slides:

```yaml
format: slides
slide-level: 2
```

A build with `kladde` does not read it; put build settings in the front
matter or a [standard template](#standard-templates).
