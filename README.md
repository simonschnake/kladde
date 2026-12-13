# Kladde

Kladde lets me write scientific material in Markdown and use LaTeX wherever I need it. The same Lua converter supports two ways of working.

1. **Markdown chapters inside a LaTeX project.** The main document controls the class, bibliography, layout, and chapter order. Each chapter can live in a Markdown file, with TeX equations, citations, commands, and environments alongside the prose.
2. **A PDF from a standalone Markdown file.** The command-line tool supplies a consistent layout or uses a template of my choice. From one lecture source, I can build a handout and presentation slides. Both can have an instructor edition with teaching notes or solutions.

## Quick start

For an existing LaTeX project, [install the package](#install-the-latex-package),
load `\usepackage{kladde}` and include a chapter with `\mdinput{chapter.md}`.
Compile the main document with [LuaLaTeX](#latex-usage).

To try the CLI from a checkout, use the bundled [heat capacity example](examples/cli/beispiel.md).
The first two commands use only `texlua`. The PDF builds need the
[LaTeX tools and fonts](#compile-markdown-to-pdf). Run these commands from
the repository root on macOS or Linux.

```sh
texlua kladde-cli.lua --check examples/cli/beispiel.md
texlua kladde-cli.lua --outline examples/cli/beispiel.md
texlua kladde-cli.lua examples/cli/beispiel.md
texlua kladde-cli.lua examples/cli/beispiel.md --format handout,slides --audience student,instructor
```

The first build writes `examples/cli/beispiel.pdf`. The second writes four
PDFs beside it. Compare `beispiel-handout.pdf` with
`beispiel-handout-instructor.pdf` to see how the `::: instructor` block
adds the worked solution. The same block controls the solution on slides.

The examples below use `kladde` for the [installed command](#compile-markdown-to-pdf).
You can keep using `texlua kladde-cli.lua` from the checkout instead.

## Usage and reference

- [Include Markdown in a LaTeX project](#latex-usage)
- [Compile a standalone PDF or use a custom template](#compile-markdown-to-pdf)
- [Build several formats and editions at once](#several-variants-at-once)
- [Check Markdown](#check-a-source-without-building-it), [inspect the outline](#outline) or [locate LaTeX errors](#latex-errors-at-their-markdown-line)
- [Prepare lecture scripts and slides](#lectures-as-handouts-and-slides)
- [Look up supported Markdown syntax](#supported-markdown-subset)

Before version 1.0, options and template macros may change or disappear.
Lecture profiles and slide layouts are opt-in.

**Compile trusted files only.** Markdown can contain executable TeX, and
custom templates are complete LaTeX documents. For untrusted inputs, use
an isolated environment with restricted file access.

## LaTeX usage

With the package installed, put these two files in the same directory.

`main.tex`

```tex
\documentclass{article}
\usepackage{kladde}

\begin{document}

\mdinput{content.md}

\end{document}
```

`content.md`

```md
# Introduction

This chapter combines **Markdown prose** with TeX math such as $E = mc^2$.
```

Build `main.pdf` with:

```sh
latexmk -lualatex main.tex
```

`\mdinput{...}` converts the given Markdown file to LaTeX and inputs the
generated file via `\input`. Generated files are placed in the `kladde/`
directory by default.

For chapter-like files there is also:

```tex
\mdinclude{chapter.md}
```

This inputs the generated file via `\include`.

To compile only selected Markdown includes, use `\mdincludeonly` in the
preamble with the same Markdown paths passed to `\mdinclude`:

```tex
\mdincludeonly{introduction.md,conclusion.md}
```

Like LaTeX's `\includeonly`, excluded files retain their auxiliary data. They
are not converted or registered as inputs during that run. An empty
`\mdincludeonly{}` excludes all `\mdinclude` files. `\mdinput` is unaffected.

Both `\mdinput` and `\mdinclude` register their Markdown source files with
LuaTeX's recorder. Build tools such as `latexmk` can therefore detect Markdown
changes from the generated `.fls` file and rebuild the document automatically.

Important: Kladde requires LuaLaTeX. Other engines such as pdfLaTeX are not
supported.

## Install the LaTeX package

Run `make` or `make dist` to type-check the Teal sources, verify that the
committed Lua matches them, run the Lua regression suite, and build the TeX
Live archive. The build uses Teal 0.24.1 from your PATH or a compiler command
supplied with `TL=...`. If `tl` is missing, the first build downloads the
pinned Teal and argparse sources via LuaRocks into `.luarocks/` and runs the
compiler with `texlua`.
Subsequent builds reuse that local copy.

```sh
make
```

This produces `dist/kladde.tar.xz`. The archive contains a TDS structure and
an embedded `tlpobj`, so it can be installed directly with `tlmgr`:

```sh
tlmgr install --file dist/kladde.tar.xz
```

To check the archive without installing it, use:

```sh
make tlmgr-install-dry-run
```

The package installs `kladde.sty` and the CLI templates under
`tex/latex/kladde/`, and the Lua implementation and the `kladde` command
under `scripts/kladde/`.

### Overleaf

Overleaf usually does not allow project-local installation via `tlmgr`.
For Overleaf there is therefore a separate bundle:

```sh
make overleaf-zip
```

This produces `dist/kladde-overleaf.zip`. That archive is not a TeX Live
installation; instead it contains the files in a form that can be uploaded
directly into an Overleaf project:

```text
kladde.sty
kladde.lua
README.md
LICENSE
```

In Overleaf, `kladde.sty` and `kladde.lua` must live at the top level of the
project. In the Overleaf menu, the compiler must be set to LuaLaTeX. After that, the package
can be used like it is locally:

```tex
\usepackage{kladde}

\begin{document}
\mdinput{content.md}
\end{document}
```

## Configuration

Configure Kladde directly when loading the package:

```tex
\usepackage[
  citation=autocite,
  paren-citation=parencite,
  save-dir=generated-kladde,
  header={chapter,section,subsection,subsubsection,paragraph}
]{kladde}
```

| Option | Default | Meaning |
| --- | --- | --- |
| `citation` | `cite` | Command used for `@key` |
| `paren-citation` | `parencite` | Command used for `[@key]` and citation groups |
| `save-dir` | `kladde` | Directory for generated LaTeX files |
| `header` | `{section,subsection,subsubsection,paragraph,subparagraph}` | Heading commands, from level 1 upward |
| `profile` | unset | Use `handout` or `slides` for [lecture layouts](#lectures-as-handouts-and-slides). Omit for ordinary text. |
| `slide-level` | `2` | Heading level that starts a slide in the handout and slides profiles (1–6) |
| `audience` | `student` | Select `student` or `instructor` [content](#content-visibility-and-top-level-headings) |
| `h1` | `section` | Handle top-level headings on slides with `section`, `frame`, `hide` or `outline` |
| `code` | `verbatim` | Use `listings` to emit `lstlisting` environments |
| `subtitles` | `false` | Enable frame subtitles with `subtitles=true` in the slides profile |
| `layout-warnings` | off | Report [overfull boxes](#overfull-boxes) at their Markdown lines |
| `verbose` | `false` | Log files when they are converted; use `verbose` or `verbose=true` to enable |

Command names are written without a leading backslash. Load any package that
provides your chosen citation commands separately. Enclose the comma-separated
`header` list in braces; it replaces the entire mapping. Deeper headings use
the last command in the list. Omitted or empty string options use their defaults.

The package no longer reads `kladde_config.lua`. Move existing settings into
package options, using `save-dir` for `save_dir`, `paren-citation` for
`paren_citation`, and a braced comma-separated list for `header`.

## Compile Markdown to PDF

The `kladde` command is a `texlua` script, so it needs nothing beyond a TeX
installation with `latexmk`, LuaLaTeX, Beamer, STIX Two and Latin Modern (plus
Biber, biblatex and csquotes for `--bibliography`). It runs on macOS and Linux.
From the repository checkout, link it into `~/.local/bin`:

```sh
make install-cli          # PREFIX=/usr/local or BINDIR=... to link elsewhere
```

Make sure the chosen directory is on your `PATH`. Run `kladde --help` to
see the available options. To remove the link later, run `make uninstall-cli`
with the same `PREFIX` or `BINDIR` setting.

The link points at `kladde-cli.lua` in the checkout, which finds
`kladde.sty`, `kladde.lua` and `templates/` beside it, so `git pull` also
updates the command. The [TeX Live archive](#install-the-latex-package)
installs the same script under `scripts/kladde/`. There, the CLI finds the
package and its templates through kpathsea; link
`texmf-dist/scripts/kladde/kladde-cli.lua` into your `PATH` as `kladde`,
or run it with `texlua`.

```sh
kladde notes.md                                                      # notes.pdf
kladde lecture.md --format handout --writing-margin                    # lecture-handout.pdf
kladde lecture.md --format handout --instructor                        # lecture-handout-instructor.pdf
kladde lecture.md --format slides                                      # lecture-slides.pdf
kladde lecture.md --format slides --instructor                         # lecture-slides-instructor.pdf
kladde lecture.md --format slides --speaker-notes                      # lecture-slides-speaker-notes.pdf
```

Pass `-o path/to/file.pdf` to choose a destination. Relative TeX graphics
paths are resolved from the Markdown file's directory. Use `--title`,
`--author`, and `--date` for metadata. The author and date default to empty.
With the built-in template, text and handout builds support
`--paper a4|letter`, `--toc`, and `--numbered`. Handouts and slides accept
`--slide-level` (default 2). Slides also accept `--h1 section|frame|hide|outline`
and `--speaker-notes`. Use `--instructor` in any format to select the
instructor edition and add `-instructor` to the default filename.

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
Earlier versions of the CLI were written in Python and kept their cache in
`.kladde-cache/` in the working directory; such folders are no longer used
and can be deleted.

### Settings in the Markdown file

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

### Standard templates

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

### Several variants at once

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

### Use a complete LaTeX template

The commented examples show how a template can read CLI options and turn
them into LaTeX settings. Both use the same [sample Markdown](examples/cli/beispiel.md).

| Output | Template | CLI format |
| --- | --- | --- |
| Text | [Article template](examples/cli/text.tex) | `text` (default) |
| Lecture handout | [Article template](examples/cli/text.tex) | `handout` |
| Lecture slides | [Beamer template](examples/cli/vorlesung.tex) | `slides` |

Run these commands from the repository root:

```sh
kladde examples/cli/beispiel.md --template examples/cli/text.tex --title "Wärmelehre"
kladde examples/cli/beispiel.md --template examples/cli/text.tex --format handout --title "Wärmelehre" --writing-margin
kladde examples/cli/beispiel.md --template examples/cli/vorlesung.tex --format slides --title "Wärmelehre"
```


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

### Standalone conversion

The standalone `texlua scripts/convert.lua INPUT OUTPUT_DIR` entry point
prints the generated TeX fragment path. It accepts the package options
as `key=value`, with `_` for `-`, such as `profile=slides slide_level=2` or
`header=chapter,section`. An explicit `document_id` keeps generated
footnote label prefixes stable across source edits.

### LaTeX errors at their Markdown line

When LaTeX fails, the CLI prints the end of the log and then each error at
the Markdown line it comes from:

```text
notes.md:6:1: error: [latex] Undefined control sequence.
```

Next to each generated fragment, Kladde writes a source map
(`kladde/NAME_HASH.map`). Version 3 records each block's first TeX line
and its Markdown range. Within paragraphs Kladde advances the source
line with the TeX line, up to the paragraph's end. For a beamer error
reported at the end of a frame, the range covers the slide. A TeX line
alone can identify a block containing several inline expressions.
Errors in the template or preamble keep their LaTeX location.
The CLI also reads version 1 and 2 maps, which only provide lines.

### Errors of a LaTeX project at their Markdown lines

The source maps are written by every conversion, also by `\mdinput` in your
own LaTeX project. `kladde --explain-log LOG` reads the log of any build and
prints its errors at the Markdown lines they come from; errors outside
Kladde fragments keep their TeX file and line. The build needs
`-file-line-error` (latexmk passes it on). Run it where LaTeX ran, or let it
find the fragments beside the log:

```sh
latexmk -lualatex -file-line-error main.tex
kladde --explain-log main.log
```

The package option `layout-warnings` adds overfull boxes:
`\usepackage[layout-warnings]{kladde}`. It takes over LuaTeX's
`hpack_quality` and `vpack_quality` callbacks, so the log shows TeX's message
for an overfull box without the listing of the box's content. The exit status
is 1 when the log has an error; `--json` works as with a build.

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
`.kladde` file is in its directory or above, its front matter has a key only
Kladde reads (`format`, `audience`, ...), or it contains a `:::` div. The
`.kladde` file may hold settings in the front matter's form, used for files
without their own. A LaTeX project whose Markdown becomes beamer slides
through `\mdinput` puts `format: slides` there, so the files are checked as
slides.

### Neovim

`editors/nvim` is a small Neovim plugin. A Markdown buffer counts as a Kladde
document when a `.kladde` file is in its directory or above, when its
front matter has a key only Kladde reads, such as `format` or `audience`, or
when it contains a `:::` div.
The buffer keeps the `markdown` filetype and is marked with `vim.b.kladde`.
In such buffers the plugin:

- draws the nesting of `:::` divs as lines in front of the text, one colour
  per level: `╭` at an opening fence, `│` inside, `╰` at the closing fence,
  which also names the class it closes; a fence without a partner is marked.
  `depth = "sign"` shows the depth in the sign column instead. Wrapped lines
  show the lines only on their first screen line,
- makes `%` on a fence line jump to the matching fence,
- builds the PDF with `:KladdeBuild [options]` (the options of `kladde`) in
  the background and shows LaTeX errors at their Markdown lines until the
  text changes,
- defines the nvim-lint linters `kladde` (`kladde --check`) and
  `markdownlint-kladde`. The latter runs markdownlint with
  `editors/nvim/markdownlint-kladde.jsonc`, which turns off the rules that
  misread math, LaTeX, spans and labels,
- hides marksman's diagnostics, which read LaTeX arguments such as
  `\tocframe[false]` as reference links; its navigation stays,
- sets the LTeX language from the front matter `language` key (Babel names
  such as `ngerman` or `english`) and adds LaTeX command names to LTeX's
  dictionary. LTeX gets the text without fence lines and attribute blocks
  such as `{.figure width=12em}`, so the first line of a div starts a
  sentence and class names are not spell-checked; the positions of its
  diagnostics stay those of the buffer.

With lazy.nvim:

```lua
{
  dir = "~/projects/kladde/editors/nvim",
  name = "kladde.nvim",
  lazy = false,
  opts = { cmd = { "kladde" } },
  config = function(_, opts) require("kladde").setup(opts) end,
}
```

Then add `"kladde"` and `"markdownlint-kladde"` to nvim-lint's linters for
`markdown`:

```lua
lint.linters.kladde = require("kladde").linter()
lint.linters["markdownlint-kladde"] =
  require("kladde").markdownlint_linter(lint.linters["markdownlint-cli2"])
```

Both linters only run in Kladde buffers when you use LazyVim's `condition`.
Without LazyVim, check `vim.b.kladde` before calling `lint.try_lint`.

### Coding agents

`editors/agents` makes Kladde usable by coding agents, independent of the
agent:

- `skills/kladde/SKILL.md` is a skill in the Agent Skills format: the syntax
  that differs from Pandoc and the work loop with `--outline`, `--check`,
  `--json` builds and `--png`. Agents that read skills load it; for others,
  point to it from the project's `AGENTS.md`.
- `bin/kladde-check-edited` runs `kladde --check --only-kladde` on edited
  files: `FILE...` for any hook or CI job, `--staged` for a git pre-commit
  hook (it checks the staged content) and `--claude-hook` for Claude Code.
  Markdown that is no Kladde document is skipped. `KLADDE` names the command
  (default `kladde`).

```sh
# .git/hooks/pre-commit, or a hooks directory set with core.hooksPath
exec sh /path/to/kladde/editors/agents/bin/kladde-check-edited --staged
```

For Claude Code, the directory is also a plugin with the skill and a hook
that checks every Markdown file Claude writes or edits and shows it the
diagnostics. The repository is its marketplace:

```sh
claude plugin marketplace add https://gitlab2.nordakademie.de/dozenten/kladde.git
claude plugin install kladde@kladde
```

A project can enable it for everyone who works on it in
`.claude/settings.json`:

```json
{
  "extraKnownMarketplaces": {
    "kladde": { "source": { "source": "git", "url": "https://gitlab2.nordakademie.de/dozenten/kladde.git" } }
  },
  "enabledPlugins": { "kladde@kladde": true }
}
```

## Lectures as handouts and slides

Both LuaLaTeX documents read the same Markdown file with
`\mdinput{lecture.md}`. For an `article` handout, load
`\usepackage[profile=handout,slide-level=2]{kladde}`. For Beamer slides,
load `\usepackage[profile=slides,slide-level=2]{kladde}`. The standard
conversion is the default. Direct Lua calls use `profile` and `slide_level`.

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

The [black hole example](tests/lecture/lecture.md) includes an
[A4 template](tests/lecture/handout.tex) and a
[16:9 template](tests/lecture/folien.tex). The
[shared style](tests/lecture/satzstil.tex) sets a 155 mm text column and
12.75 bp body type, with STIX Two fonts and Latin Modern Sans for titles.
Run `make -j2 latex-lecture` to build and check the PDFs in `tests/lecture/`.
The test uses LuaLaTeX, Beamer, STIX Two, and Poppler's `pdfinfo` and `pdftotext`.

### Content visibility and top-level headings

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

Use `--instructor` in the CLI. Direct Lua calls and package
options use `audience=instructor`. The default is `audience=student`.

Use `--h1 section|frame|hide|outline` to control top-level headings on slides.
The default `section` follows the slide-level rule. `frame` uses the heading
as the title of a regular content slide. `hide` drops the heading, keeps
its content, and skips the slide break. `outline` writes only `\section{…}`,
so the template decides what a section slide looks like. Direct Lua calls and package options
use `h1`. The handout preserves the heading levels of visible content.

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

### Columns and figures

Wrap two or more `column` divs in a `columns` div to set them side by
side on slides. The script prints the columns in source order. A figure
div such as `::: {.figure width=12em}` accepts a raw `tikzpicture`,
`\input{diagram.tikz}`, or a standalone Markdown image. Add a nested
`caption` div at the end for an unnumbered script-only caption. The
[heat conduction example](examples/cli/waermeleitung.md) shows all fences.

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

### Frame options, environments and commands

One rule covers everything Markdown has no syntax for: a class names a LaTeX
construct. Classes and key-value pairs on a slide heading are frame options,
a div class is an environment, and a span class is a command. `on=` is a
Beamer overlay everywhere. [LATEX-MAPPING.md](LATEX-MAPPING.md)
describes the rule in full.

```markdown
## Why classes? {.nakbar on="handout:0"}
### Without classes, code gets messy

::: alertblock {Question}
Which **attributes** does `Book` have?
:::

An [object]{.alert} is an instance of a class.
```

```latex
\begin{frame}<handout:0>[t,nakbar]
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

### Footers and speaker notes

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
`kladde.sty` that a template can redefine ([The look](LATEX-MAPPING.md#the-look)).

The colon fences and attribute notation follow Pandoc's Markdown syntax.
Kladde defines the meaning of the visibility and annotation classes.
Earlier HTML comment directives are handled as ordinary comments.

## Markdown and LaTeX in one source

A typical snippet:

````md
# Motivation

The calibration follows @calibration and uses $\alpha < 0.1$ as threshold.

For the final selection we use:

- **nominal** reconstruction
- systematic variations with \cref{sec:systematics}
- the response model from [@response; @detector]

```tex
\begin{align}
  y &= f(x) \\
    &= x^2 + \alpha
\end{align}
```
````

This turns into LaTeX output such as:

```tex
\section{Motivation}

The calibration follows \cite{calibration} and uses $\alpha < 0.1$ as threshold.

For the final selection we use:

\begin{itemize}
\item \textbf{nominal} reconstruction
\item systematic variations with \cref{sec:systematics}
\item the response model from \parencite{response, detector}
\end{itemize}

\begin{align}
  y &= f(x) \\
    &= x^2 + \alpha
\end{align}
```

HTML comments remain in the generated `.tex` source as `%` comments and do
not appear in the PDF. Both single-line and multiline comments are supported:

```md
<!-- This is a comment -->
<!--
TODO:
Complete this section later.
-->
```

Comments can also occur within text. Each comment line receives a `%` prefix,
and following text resumes on a new source line so it stays visible. Markdown
and LaTeX inside comments are not parsed. An unclosed comment extends to the
end of the input. Comment syntax inside backtick code spans and fenced code
blocks stays literal.

## Supported Markdown subset

The current parser intentionally supports only a small, tested subset:

- headings with `#`, `##`, `###`, ..., with an optional closing sequence
  (`## Heading ##`), and setext level-1 headings underlined with `===`
- horizontal rules with three or more `-`, `*`, or `_` on their own line,
  optionally spaced (`- - -`)
- paragraph detection for normal text
- hard line breaks with a backslash or two spaces at the end of a line
- HTML comments (`<!-- ... -->`), preserved as LaTeX `%` comments
- italics with `*text*` or `_text_`
- bold with `**text**` or `__text__`; italics and bold can nest, as in
  `***both***`. Underscores inside a word (`snake_case_name`) stay literal
- strikethrough with `~~text~~`, under the same flanking rules as `**`
  (`5 ~~ 7 ~~ 9` stays literal); a single `~` stays TeX's tie
- inline code with backticks, e.g. `` `code` ``; LaTeX special characters stay literal
- inline links (`[label](target)`), reference links (`[label][ref]`,
  `[ref][]`, `[ref]` with `[ref]: target`), URL autolinks, and email autolinks
- inline images (`![alt](path)`, optionally `{width=2em}` or `{height=30%}`), also by reference
- backslash escapes for Markdown punctuation that TeX does not use:
  `\*`, `\+`, `\<`, `\>`, `\|`, `\?`, and `` \` ``
- fenced code blocks with three or more backticks or tildes, indented by up
  to three spaces (removed from the content lines, as in CommonMark)
- fenced `tex` blocks as raw LaTeX output
- blockquotes with `>`
- inline math with `$...$` or `\\(...\\)`
- display math with `$$...$$` or `\\[...\\]`
- pipe tables, including inline formatting and math inside cells
- LaTeX commands such as `\alpha`, `\cref{...}`, or `\textit{...}`
- unordered lists with `-`, `*`, or `+`. Changing the bullet starts a new list.
- ordered lists with one to nine digits followed by `.` or `)`, or a lowercase
  letter followed by `)`. The first marker sets the starting number or letter.
  Changing the delimiter or switching between letters and numbers starts a
  new list. Only a numeric start of 1 can interrupt a paragraph without a
  blank line. Alphabetic lists retain their Kladde behavior.
- nested blocks in list items start at the item's content column or further
  to the right. For example, a child of `1. Parent` needs at least three
  spaces before its marker. A child of `- Parent` needs two. This also applies
  to additional paragraphs, fenced code, quotes, tables, and display math.
  Paragraphs can have lazy continuation lines (see below).
- blank lines between items or between direct blocks of an item make the list
  loose (`loose = true` in the AST). Blank lines inside fenced code or nested
  lists do not affect the outer list. LaTeX controls the spacing between items.
- single citations such as `@key`
- Pandoc-style citation groups such as `[@key1; @key2]`, with a prefix,
  a locator and `-` to leave out the author on each citation:
  `[see @key, p. 433; -@other]`. As in Pandoc, a key ends before trailing
  punctuation, so `(see @key)` cites `key`
- task list items `- [ ] open` and `- [x] done`
- referenced footnotes (`[^name]` with `[^name]: ...`) and inline footnotes (`^[...]`)
- raw LaTeX environments with `\begin{...}` and `\end{...}`
- raw LaTeX environments with optional `$$ ... $$` or `\\[ ... \\]` wrappers

The output is LaTeX-like:

- headings are mapped by default to `\section`, `\subsection`,
  `\subsubsection`, `\paragraph`, and `\subparagraph`
- `@key` becomes `\cite{key}` by default
- `[@key1; @key2]` becomes `\parencite{key1, key2}` by default
- `[@key, p. 433]` becomes `\parencite[p. 433]{key}` by default, `[see @key]`
  `\parencite[see][]{key}` and `[-@key]` `\parencite*{key}`
- a group in which some citation has a prefix or locator becomes biblatex's
  multicite command: `[@a, p. 3; @b]` is `\parencites[p. 3]{a}{b}` (a `-`
  there is dropped, since multicite commands have no starred form)
- task list items get an empty or a crossed box as their label
  (`\KladdeTaskOpen`, `\KladdeTaskDone`)
- lists become `itemize` or `enumerate`
- blockquotes become LaTeX `quote` environments
- pipe tables become `tabulary` environments: natural width when they fit, wrapping cells up to the line width when they do not; delimiter colons preserve alignment
- normal code blocks are emitted as `verbatim`
- `tex` code blocks are emitted unchanged as LaTeX
- `$$...$$` is normalized to `\\[...\\]`; `\\[...\\]` is kept in that form
- ampersands, percent signs, hash signs, and literal underscores in text
  are escaped for LaTeX, so `50%`, `C#`, and `snake_case` print as written
- HTML character references print the character they name: `&copy;`,
  `&#169;` and `&#xA9;` are ©, `&nbsp;` is a no-break space (`~`), and
  `&#42;` is an asterisk that starts no emphasis; in code, math and raw TeX
  they stay as written. The names come from the table of the `luaxml`
  package in TeX Live; without it, numeric references still work and named
  ones stay text

### Links

Load `\usepackage{hyperref}` in your document preamble when using Markdown
links. Kladde reports a package error if it is missing.

```md
[Website](https://example.org/page?x=1&y=2#part)
[PDF](<materials/Selected readings.pdf>)
[Section](#grundlagen)
<https://example.org/a_b>
<a_b@example.org>
```

Inline labels support formatting, code, and inline math. Destinations stay
opaque to Markdown parsing. Parentheses may be balanced or escaped; angle
brackets allow spaces in a destination. Optional quoted or parenthesized titles
are parsed but do not appear in the output. URI spaces become `%20`; local file
paths retain their spaces. A target beginning with `#` refers to an existing
LaTeX label through `\hyperref`.

Give a heading an explicit link target with a trailing Pandoc-style ID:

```md
See [Grundsätze der Anwendung](#grundsaetze-der-anwendung).

## Grundsätze der Anwendung {#grundsaetze-der-anwendung}

## Instructor example {#example .slides .instructor}
```

The visibility classes `.slides`, `.script`, `.instructor`, and `.student`
use the same conditions as fenced divs. All listed conditions must match.
They select the heading and its content through the next heading of equal
or higher rank (exclusive), within the same div, list item, or blockquote.
IDs and classes also work on supported setext headings. Use an explicit
ID beginning with an ASCII letter or digit and continuing with letters,
digits, underscores, periods, colons or hyphens. Choose a unique ID and
ensure the target is visible in each edition that includes the link.

Reference links use a definition on its own line, anywhere in the file
(including blockquotes and footnotes):

```md
See the [project page][site] or simply [site].

[site]: https://example.org "Optional title"
```

Labels match case-insensitively with whitespace collapsed; the first definition
of a label wins. A definition must follow a blank line or another definition, so
a paragraph line such as `[Note]: see below` is never swallowed, and it must fit
on one line. An unused definition produces a `link` warning, because it is
omitted from the output. Undefined references stay literal text.

Inline images are written with `\includegraphics`, scaled down to the line
width if needed. The description in `![...]` becomes the `alt` text of the
image in tagged PDF, as plain text; it is not printed. Their paths must be local files without TeX special characters
(`%`, `#`, `{`, `}`, `\`, `^`, `~`); remote images stay literal text. An image
may be the label of a link. Nested links are unsupported. Bare URLs require
angle brackets to become autolinks. Links inside code, math, and raw LaTeX
arguments are left alone.

### Footnotes

Use a named definition or write a short footnote directly in the text:

```md
Text with a footnote[^note] and an inline note^[An *inline* footnote.].
Another reference to the same note[^note].

[^note]: A footnote with **formatting**, `code`, $x^2$, and @citation.
    Continue a line with four spaces or a tab.

    Indented paragraphs and lists are supported too.
```

Definitions may appear before or after their references. Identifiers are
case-sensitive, contain no whitespace or brackets, and are scoped to one
Markdown input file, including its blockquotes. Unused definitions are omitted;
for duplicate definitions the first wins and a `footnote` warning is emitted.
The first reference emits a LaTeX `\footnote`; later references use `\footref`
with the same number. Compile twice to resolve repeated references. Numbering
uses the document's normal LaTeX footnote counter.

Notes support inline formatting, code, math, citations, links, and raw LaTeX.
Referenced definitions also support paragraphs and lists. Fenced code in a
definition is rendered as literal `\texttt` text, with ordinary TeX whitespace,
because a `verbatim` environment cannot be used inside a footnote argument.
Links still require `hyperref`. Footnote markers work in paragraphs, list items,
blockquotes, and pipe-table cells. Nested footnotes and footnotes in headings
or link labels are unsupported: their markers are displayed literally and
reported as warnings. Undefined references and unclosed markers also produce
warnings; their carets are escaped for safe LaTeX output. Code, math, and raw
LaTeX arguments are not scanned for footnote syntax. Direct `\footnote{...}`
commands remain unchanged and use LaTeX syntax inside their arguments.

### Mathematics

Mathematics is a Kladde extension; CommonMark itself does not define math
delimiters. The supported forms and their output are:

| Input | Context | Output |
| --- | --- | --- |
| `$x^2$` | inline text, headings, lists, blockquotes, and table cells | unchanged |
| `\\(x^2\\)` | inline text, headings, lists, blockquotes, and table cells | unchanged |
| `$$x^2$$` | display block, including lists and blockquotes | `\\[x^2\\]` |
| `\\[x^2\\]` | display block, including lists and blockquotes | unchanged |
| `\\begin{align}...\\end{align}` | raw LaTeX block | unchanged |

Markdown syntax inside math is not interpreted. LaTeX sub-environments that do
not open math mode themselves, such as `aligned`, `cases`, and matrix
environments, remain inside the normalized `\\[...\\]` display block. A
self-contained display environment such as `align`, `gather`, or `equation` is
emitted as that environment alone, avoiding an invalid nested display mode.
Display delimiters in pipe-table cells are kept literal and reported as
warnings; inline math is supported there.

Unclosed, empty, or mismatched math delimiters are preserved literally and
produce a `math-delimiter` warning during file conversion. Unclosed or
mismatched LaTeX environments produce a `latex-environment` warning. An
`**` or `__` that could open emphasis but finds no partner, as in
`**Label:**text`, stays literal with an `emphasis` warning. These
warnings include line and column when the position can be determined. A
delimiter preceded by an odd number of backslashes is treated as escaped. Code
spans, fenced code blocks, and `tex` blocks are never parsed as math.

### Blockquotes

A blockquote is written by starting every quoted line with `>` (after at most
three spaces):

```md
> **Observations** → data → patterns → model → application to new cases
>
> A second line with *inline formatting*.
```

Kladde removes the markers, parses the content as Markdown blocks, and
wraps the complete block in a LaTeX `quote` environment. This supports paragraphs,
tables, lists, fenced code, and nested blockquotes (`> > ...`), including the
usual inline formatting and math. Tables take at most the width inside the quote.
Blank lines inside a blockquote must be written as `>` lines.

As in CommonMark, a line without the `>` marker (or without a list item's
indentation) still belongs to the quote or item when it continues the
paragraph the quote or item ends in, a *lazy continuation line*. This also
reaches into nested lists and quotes. A line that starts a block of its own
ends the quote or item instead: a list marker, heading, rule, fence, raw
LaTeX environment, display math, `:::` fence or HTML comment. To end a list
or quote before a paragraph, leave a blank line:

```md
- The first item
continues here, as part of the first item.

This paragraph follows the list.
```

```md
> **Board:** Organize the results in two columns.
>
> | Data | Model |
> | --- | --- |
> | Input $x$ | Parameter $w,b$ |
> | Target $y$ | Prediction $\hat y=wx+b$ |
```

## Robustness rules

Kladde only transforms complete, unambiguous Markdown constructs. An
underscore in ordinary text (for example `snake_case`) is printed literally
(written as `\_`); italics require a matching closing underscore or asterisk. Likewise, an
unclosed fenced code block or an unclosed `\begin{...}` environment is emitted
as ordinary text instead of being partially converted. Paragraphs immediately
before or after a list remain separate paragraphs.

## Deliberately unsupported

Kladde follows CommonMark except where LaTeX or slides need something else.
[The CommonMark conformance report](tests/commonmark/report.md) lists every
example of the spec that Kladde handles differently, each with its reason;
none is left without one, and `make test` fails if a passing example
regresses or a listed deviation starts to pass. Do not expect the following
to work like they do in CommonMark, Pandoc, or GitHub Markdown:

- HTML blocks and inline HTML other than comments
- indented code blocks (four spaces or a tab of indentation are ordinary
  text, since LaTeX bodies and continuation lines are often indented)
- setext headings underlined with `---`; such a line stays a horizontal rule
  (or a slide break in lecture profiles)
- backslash escapes that mean something in TeX: `\#`, `\_`, `\$`, `\%`, `\&`,
  `\{`, `\}` keep their (identical) TeX meaning, while `\-`, `\.`, `\~`,
  `\^`, `\[`, `\(`, and `` \`{e} `` stay TeX commands (hyphenation, accents,
  math)
- an `@` after punctuation, which starts a citation (`@` after a letter or
  digit, as in an e-mail address, stays text)

If you need such constructs, the preferred approach at the moment is usually
direct LaTeX, for example as a `tex` code block or a raw LaTeX environment.

## Examples of LaTeX-friendly Markdown files

Inline LaTeX is preserved:

```md
The corrected energy is $E_\mathrm{corr}$ and the result is shown in
\cref{fig:energy-response}.
```

Citations can be written concisely:

```md
The detector model follows @detector-note and the calibration strategy follows
[@calibration-paper; @run2-performance].
```

For a parenthetical citation with a page or section locator, place the locator
after a comma. It is passed as the optional argument of `\parencite`:

```md
The original proposal is discussed in [@Turing1950, p. 433].
```

Pipe tables accept the usual alignment markers in their delimiter row and can
contain the supported inline Markdown and LaTeX syntax:

```md
| Quantity | Value | Comment |
| :------- | :---: | ------: |
| Energy   | $E$   | **fit** |
| Events   | 42    | @sample |
```

This produces a `tabulary` that is at most `\linewidth` wide, with left-,
center-, and right-aligned cells respectively. Font size stays unchanged.
`kladde.sty` automatically loads `array`, `tabulary`, and `booktabs`;
standalone converter output requires these packages and the hooks of
`kladde.sty` in your document preamble.

A table takes the width it needs. A small table, such as a frequency table,
keeps its natural width and is centered. A table that would not fit wraps its
cells to the line width. TeX measures the content, so this also holds on
slides, in columns, and in minipages, where `\linewidth` is narrower.

Kladde decides only which columns may wrap. A column is compact if its maximum
cell length, header included, is at most 18 characters and its average at most
10. Markdown formatting does not count toward length; Unicode characters count
once. Math and raw TeX use source length as a conservative approximation. Next
to a column of running text, compact columns are `l`, `c`, or `r` and never
wrap; the others are `L`, `C`, or `R`, which `tabulary` sets at their natural
width while the table fits and narrows in proportion when it does not. If every
column is compact, all of them are flexible, so a wide table can still wrap.
There are no per-table settings.

Footnotes in cells work: a cell holds the mark, and the footnote texts follow
the table, because `tabulary` typesets its cells twice. Tables use `\toprule`,
`\midrule`, and `\bottomrule`, without outer column padding. The environment
`KladdeTable` around them centers the table and sets it off from nearby text;
a template can redefine it (see [The look](LATEX-MAPPING.md#the-look)).

Unbreakable words, URLs, or long formulas can still overflow, and very many
columns can become too narrow. `tabulary` does not split tables across pages.
For these cases, for `\multirow`, `\multicolumn`, colored cells, captions, or
custom widths, use a raw LaTeX table.

More complex LaTeX blocks can be written directly in Markdown:

````md
```tex
\begin{table}[h]
\centering
\caption{Nominal binning}
\label{tab:binning}
\begin{tabular}{l|c}
\toprule
Layer & bins \\
\midrule
1 & 32 \\
\bottomrule
\end{tabular}
\end{table}
```
````

Raw environments without a code fence are also recognized:

```md
\begin{align}
  p(x) &= p(z)\left.\dv{f^{-1}}{x}\right|_{x=x_0}
\end{align}
```

## Development

Project layout:

- `src/kladde/` contains the Teal sources (`*.tl`), the only source of the
  implementation.
- `src/*.d.tl` declare the types of the external Lua modules LPeg, LFS and MD5;
  `src/kladde/issue.d.tl` holds the warning interface shared by all parsers.
- `kladde.lua` is generated from the Teal sources: one bundle that registers
  every `kladde.*` module and returns `kladde.core`. It is committed so the
  package, Overleaf and the CLI need no Teal, and git diffs hide its content.
- `kladde.sty` integrates Kladde into LuaLaTeX by loading that bundle.
- `tests/` contains fixture tests, unit tests, golden snapshots, and LaTeX tests.
- `scripts/` contains the bundler and development helpers.

To inspect or edit the parsed tree before writing LaTeX, use the bundle
directly. Pass the same resolved configuration to both stages.

```lua
local kladde = dofile("kladde.lua")
local config = assert(kladde.resolve_config({ profile = "slides" }))
local document = kladde.parse("## Title\n\nSome **text**.", config)
kladde.walk(document, function(node)
    if node.type == "text" then node.content = node.content:upper() end
end)
local tex, source_map = kladde.write(document, config)
```

`walk(document, enter, leave)` visits blocks and inlines depth first.
Returning `false` from `enter` skips the children. The optional `leave`
callback runs once per entered node, including skipped subtrees. Edit node
fields in place and keep the list structure stable during traversal.
The writer groups slides or handout annotations after the walk.

Read `node.position` or `kladde.position(node)` for the node's original
Markdown range. Both `start` and `finish` have a one-based `line` and a
one-based UTF-8 byte `column`. The last byte is included. In `**Hi**`,
the bold node spans columns 1–6 and its text spans 3–4. A footnote
reference points to the reference itself and its resolved blocks point
to the definition. Blank separators and generated nodes can have no
position. Positions follow node identity, survive edits to the node's
content, and are omitted by `pairs` when serializing the tree.

How a Markdown file becomes TeX:

1. `front_matter` blanks a metadata block, and `comments` replaces HTML
   comments with placeholders, keeping a map from lines to source lines.
2. `parse_blocks` reads the text line by line. At each line start it tries
   the block rules in a fixed order; lines where none matches are paragraph
   text, which is split into setext headings, paragraphs and blank lines.
   Blockquotes and list items collect their lines (without the marker or
   indentation, with lazy continuation lines) and read them with the same
   parser, so their blocks know their source lines too.
3. `divs` selects the visible content of `:::` blocks, in containers as well.
4. `parse` collects link and footnote definitions and parses the inline
   content of every block into a typed AST (`nodes`): raw blocks first,
   then blocks holding inlines.
5. `lecture` arranges slides and handouts, and `write` turns the AST into TeX.

`make parser-diff` compares the raw blocks, warnings and TeX of the parser at
a git revision (`PARSER_BASE`, default `main`) with the current one over every
golden input, the CommonMark examples, a fuzz corpus and the Markdown files in
`PARSER_DIFF_EXTRA`. `PARSER_DIFF_MODE=tex` compares only warnings and TeX,
`loose` also ignores blank lines.

Your own documents stay outside the repository: name them in `local.mk`
(ignored by git; the Makefile lists the settings). `make realdocs-diff`
runs the parser comparison over the folders in `REALDOCS`, and
`make pdf-diff` builds `PDF_PROJECT` with the Kladde at `PARSER_BASE` and
with the checkout and compares every page as an image. Before a release,
compare with the last one: `make realdocs-diff pdf-diff PARSER_BASE=v0.6.0`.

Edit the `.tl` files, never `kladde.lua`. Then regenerate the bundle and
verify that it matches its sources:

```sh
make teal-gen
make teal-check
```

`make teal-gen` compiles each module into `build/teal/` and combines them with
`scripts/bundle.lua`.

Both targets use the pinned Teal compiler described in
[Install the LaTeX package](#install-the-latex-package). Compiler settings
(include path, Lua 5.3 code for LuaTeX without compatibility shims) live in
`tlconfig.lua`, which editors and the Teal language server also read.

Run regression tests:

```sh
make test
```

Besides the unit tests and fixtures, `make test` renders every Markdown file
under `examples/` and `tests/` in six profile variants and compares the TeX
with the snapshots in `tests/golden/`. After an intended output change, review
the difference and accept it with:

```sh
make golden-update
```

Run individual fixtures:

```sh
lua tests/run.lua tests/header.test tests/lists.test
```

Test LuaLaTeX and the CLI, once from the checkout and once installed from the
TeX Live archive (these need latexmk, Biber and Poppler):

```sh
make latex-smoke
make -j2 latex-lecture
make cli-texlua
make cli-dist-check
```

`make latex-smoke` also builds a document with biblatex and Biber that
exercises Pandoc citations, task lists and image descriptions.

`make compile-fuzz` generates clean documents whose raw TeX is valid and
compiles the TeX Kladde writes for them with LuaLaTeX, as an article and as
beamer slides (`COMPILE_FUZZ_SAMPLES`, default 200). The other tests check
strings; this one finds output that LaTeX cannot read.

`make coverage` measures which lines of `src/kladde/*.tl` the unit, golden
and a short fuzz run execute, without any extra dependency. It prints the
lines never run per module, writes annotated listings to
`tests/tmp/coverage/`, and fails below `COVERAGE_MIN` (99.5 percent).
`make coverage-cli` does the same for the CLI in `src/cli/` while running its
end-to-end suite: a `texlua` shim first in `PATH` routes every run of the
script, including the watch hooks, through the line hook. It fails below
`COVERAGE_CLI_MIN` (98 percent).

GitLab CI runs the Lua tests, Teal bundle check, coverage check,
LuaLaTeX tests, and both CLI suites on pushes and merge requests, inside the
NAK TeX image that Kladde documents are built with. The weekly scheduled
extended fuzz run uses 16,000 inputs and compiles 400 more with LuaLaTeX,
with a seed based on the UTC date; failing inputs are kept as job artifacts.
Reproduce a reported seed with `make fuzz FUZZ_SEED=<seed> FUZZ_JOBS=1`.

The test runner uses `luaunit` if it is installed. If `luaunit` is missing, it
falls back to a small built-in assertion runner so that parser and writer
fixtures can still be checked.

## Dependencies

At runtime, the project currently uses Lua modules for LPeg, filesystem access,
and MD5:

- `lpeg`
- `lfs`
- `md5`

A working LuaLaTeX installation is required for the LaTeX integration.
`luaunit` is optional for tests.

## Project history

I wrote the first version for my PhD thesis. It was a large LaTeX project, and I wanted to write each chapter as a Markdown file while keeping all the possibilities of TeX. Embedding Markdown in the existing document let me keep the preamble and the typesetting decisions I had already made. The first parser handled just the syntax my thesis needed. The LaTeX package `markdown` was an inspiration, though its design choices did not fit the way I wanted to write.

I kept using Kladde after the thesis. Its Markdown support grew as I needed new constructs in real documents. The way I develop it has changed as well. I wrote the original thesis version myself. Since then, AI has written an increasing share of the code.

The CLI came later, when most of my everyday writing had become individual documents. I wanted to start with one Markdown file and get a consistently formatted PDF without setting up a LaTeX project each time. Lectures are the current focus of that workflow. I want to explain a derivation in the script, present it in stages on slides, and keep a solution in the instructor edition, while editing the shared equations and prose only once.

Until December 2026 the project was called Mark2TeX. A *Kladde* is the notebook for rough drafts that later become a fair copy, which is what this tool does with a Markdown file.
