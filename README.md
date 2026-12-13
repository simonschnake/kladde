# Kladde

Kladde lets you write scientific material in Markdown and use LaTeX wherever you need it. The same Lua converter supports two ways of working.

1. **Markdown chapters inside a LaTeX project.** The main document controls the class, bibliography, layout, and chapter order. Each chapter can live in a Markdown file, with TeX equations, citations, commands, and environments alongside the prose.
2. **A PDF from a standalone Markdown file.** The command-line tool supplies a consistent layout or uses a template of your choice. From one lecture source, you can build a handout and presentation slides. Both can have an instructor edition with teaching notes or solutions.

## What Kladde does

- **Markdown close to CommonMark and Pandoc**: emphasis, lists, task lists,
  links, images, tables, footnotes, Pandoc citations and attributes. Every
  deviation from the CommonMark spec is listed with its reason.
- **TeX anywhere**: inline and display math, commands, raw environments and
  `tex` code blocks pass through unchanged.
- **One rule for LaTeX constructs**: a div is an environment, a span a
  command, and the classes on a slide heading are frame options.
- **Lectures from one source**: handout and Beamer slides, each in a student
  and an instructor edition, with pauses, columns, figures, footers and
  speaker notes.
- **Errors at their Markdown line**: LaTeX errors and overfull boxes are
  reported at the line of the Markdown file, also for your own LaTeX project.
- **Tools around the text**: a check without building, an outline, JSON
  output, page images, a Neovim plugin and a skill and hooks for coding
  agents.

Kladde needs LuaLaTeX; pdfLaTeX and XeLaTeX are not supported. It runs on
macOS and Linux.

## Installation

Kladde is installed from a checkout of this repository. `make` checks the
sources, runs the tests and builds a TeX Live archive, which `tlmgr`
installs into your TeX tree:

```sh
make
tlmgr install --file dist/kladde.tar.xz
```

The build uses the Teal compiler; if `tl` is not on your `PATH`, it fetches
the pinned version with LuaRocks ([details](CONTRIBUTING.md#building)).

The archive installs `kladde.sty` and the templates under
`tex/latex/kladde/`, and the Lua code and the `kladde` command under
`scripts/kladde/`. Link `texmf-dist/scripts/kladde/kladde-cli.lua` into your
`PATH` as `kladde`, or run it with `texlua`.

To use the command straight from the checkout instead, link it into
`~/.local/bin`:

```sh
make install-cli          # PREFIX=/usr/local or BINDIR=... to link elsewhere
```

The link points at `kladde-cli.lua` in the checkout, which finds
`kladde.sty`, `kladde.lua` and `templates/` beside it, so `git pull` also
updates the command. `make uninstall-cli` with the same setting removes the
link.

### Overleaf

Overleaf does not allow `tlmgr` installations. `make overleaf-zip` builds
`dist/kladde-overleaf.zip` with `kladde.sty`, `kladde.lua`, the license and
the documentation in `kladde-doc/`. Upload `kladde.sty` and `kladde.lua` to
the top level of the project and set the compiler to LuaLaTeX in the
Overleaf menu.

## Quick start

In a LaTeX project, load the package and include a Markdown file:

```tex
\documentclass{article}
\usepackage{kladde}

\begin{document}
\mdinput{chapter.md}
\end{document}
```

```sh
latexmk -lualatex main.tex
```

To try the command, use the bundled
[heat capacity example](examples/cli/heat-capacity.md). Run these commands from
the repository root. The first two need only `texlua`; the PDF builds need
LuaLaTeX, latexmk, Beamer and the fonts STIX Two and Latin Modern.

```sh
texlua kladde-cli.lua --check examples/cli/heat-capacity.md
texlua kladde-cli.lua --outline examples/cli/heat-capacity.md
texlua kladde-cli.lua examples/cli/heat-capacity.md
texlua kladde-cli.lua examples/cli/heat-capacity.md --format handout,slides --audience student,instructor
```

The first build writes `examples/cli/heat-capacity.pdf`. The second writes four
PDFs beside it. Compare `heat-capacity-handout.pdf` with
`heat-capacity-handout-instructor.pdf` to see how the `::: instructor` block
adds the worked solution. The same block controls the solution on slides.

## Manual

- [Markdown syntax](manual/markdown.md): what Kladde reads and the LaTeX it
  writes
- [Kladde in a LaTeX project](manual/latex.md): `\mdinput`, package options,
  errors at their Markdown lines, the Lua API
- [The kladde command](manual/cli.md): options, settings in the Markdown
  file, templates, several variants at once, diagnostics
- [Lectures as handouts and slides](manual/lectures.md): slides, editions,
  columns, figures, footers and speaker notes
- [From Markdown attributes to LaTeX](LATEX-MAPPING.md): divs, spans, frame
  options, and the hooks that set the look
- [Editors and coding agents](manual/editors.md): the Neovim plugin and the
  agent skill and hooks
- [CHANGELOG](CHANGELOG.md) and [CONTRIBUTING](CONTRIBUTING.md): changes per
  version, and how Kladde is built and tested

Before version 1.0, options and template macros may change between minor
versions; the CHANGELOG lists every such change.

**Compile trusted files only.** Markdown can contain executable TeX, and
custom templates are complete LaTeX documents. For untrusted inputs, use
an isolated environment with restricted file access.

## License

Kladde is released under the [MIT License](LICENSE).

## Project history

I wrote the first version for my PhD thesis. It was a large LaTeX project, and I wanted to write each chapter as a Markdown file while keeping all the possibilities of TeX. Embedding Markdown in the existing document let me keep the preamble and the typesetting decisions I had already made. The first parser handled just the syntax my thesis needed. The LaTeX package `markdown` was an inspiration, though its design choices did not fit the way I wanted to write.

I kept using Kladde after the thesis. Its Markdown support grew as I needed new constructs in real documents. The way I develop it has changed as well. I wrote the original thesis version myself. Since then, AI has written an increasing share of the code.

The CLI came later, when most of my everyday writing had become individual documents. I wanted to start with one Markdown file and get a consistently formatted PDF without setting up a LaTeX project each time. Lectures are the current focus of that workflow. I want to explain a derivation in the script, present it in stages on slides, and keep a solution in the instructor edition, while editing the shared equations and prose only once.

Until December 2026 the project was called Mark2TeX. A *Kladde* is the notebook for rough drafts that later become a fair copy, which is what this tool does with a Markdown file.
