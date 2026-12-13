# Contributing to Kladde

This file describes how Kladde is built and tested. Using Kladde is
described in the [README](README.md) and the [manual](manual/).

## Project layout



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

The [Lua API](manual/latex.md#lua-api) describes the tree that the parser
produces and the writer reads.

## How a Markdown file becomes TeX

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

## Building

Edit the `.tl` files, never `kladde.lua`. Then regenerate the bundle and
verify that it matches its sources:

```sh
make teal-gen
make teal-check
```

`make teal-gen` compiles each module into `build/teal/` and combines them with
`scripts/bundle.lua`.

Both targets use Teal 0.24.1 from your PATH or a compiler command supplied
with `TL=...`. If `tl` is missing, the first build downloads the pinned Teal
and argparse sources via LuaRocks into `.luarocks/` and runs the compiler
with `texlua`; later builds reuse that copy. Compiler settings
(include path, Lua 5.3 code for LuaTeX without compatibility shims) live in
`tlconfig.lua`, which editors and the Teal language server also read.

`make` (or `make dist`) type-checks the Teal sources, verifies that the
committed Lua matches them, runs the regression suite and builds the TeX
Live archive `dist/kladde.tar.xz`. `make overleaf-zip` builds the Overleaf
bundle `dist/kladde-overleaf.zip`, and `make tlmgr-install-dry-run` checks
the archive without installing it.

Both archives ship the documentation in one folder, built by
`make doc-tree`: the Markdown files and every file they link to, at their
paths in the repository (`DOC_FILES` in the Makefile). `tests/doc_links.lua`
checks that each relative link and anchor resolves, in the repository as part
of `make test` and in that folder before it is packed. A new link to a file
outside the list therefore fails the build until the file is added.

## Tests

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
TeX image that Kladde documents are built with. The weekly scheduled
extended fuzz run uses 16,000 inputs and compiles 400 more with LuaLaTeX,
with a seed based on the UTC date; failing inputs are kept as job artifacts.
Reproduce a reported seed with `make fuzz FUZZ_SEED=<seed> FUZZ_JOBS=1`.

The test runner uses `luaunit` if it is installed. If `luaunit` is missing, it
falls back to a small built-in assertion runner so that parser and writer
fixtures can still be checked.

## Comparing with an earlier version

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

## Dependencies

At runtime, Kladde uses the Lua modules that LuaTeX provides: `lpeg`, `lfs`
and `md5`. Named HTML character references come from the `luaxml` package
of TeX Live; without it, they stay text. The LaTeX tests and the CLI tests
need latexmk, Biber and Poppler (`pdfinfo`, `pdftotext`, `pdftoppm`).
`luaunit` is optional for the unit tests.
