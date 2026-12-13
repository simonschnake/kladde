# Kladde in a LaTeX project

Kladde requires LuaLaTeX. Other engines such as pdfLaTeX are not supported.
See the [README](../README.md#installation) for how to install the package.

## Include Markdown files

Put these two files in the same directory:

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

A [front matter block](cli.md#settings-in-the-markdown-file) at the top of a
file is skipped, so the same file can also be built on its own with the
`kladde` command.

## Package options

Configure Kladde when loading the package:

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
| `profile` | unset | Use `handout` or `slides` for [lecture layouts](lectures.md). Omit for ordinary text. |
| `slide-level` | `2` | Heading level that starts a slide in the handout and slides profiles (1–6) |
| `audience` | `student` | Select `student` or `instructor` [content](lectures.md#content-for-one-edition) |
| `h1` | `section` | Handle [top-level headings on slides](lectures.md#top-level-headings-on-slides) with `section`, `frame`, `hide` or `outline` |
| `code` | `verbatim` | Use `listings` to emit `lstlisting` environments |
| `subtitles` | `false` | Enable frame subtitles with `subtitles=true` in the slides profile |
| `layout-warnings` | off | Report [overfull boxes](#errors-at-their-markdown-lines) at their Markdown lines |
| `verbose` | `false` | Log files when they are converted; use `verbose` or `verbose=true` to enable |

Command names are written without a leading backslash. Load any package that
provides your chosen citation commands separately. Enclose the comma-separated
`header` list in braces; it replaces the entire mapping. Deeper headings use
the last command in the list. Omitted or empty string options use their defaults.

`kladde.sty` loads `tabulary`, `booktabs`, `ulem`, `tikz` and `adjustbox`.
Markdown links need `\usepackage{hyperref}` in your preamble, and citations
need a package that defines the citation commands, such as biblatex. The look
of tables, figures, columns and notes is set by hooks that the document can
redefine; [LATEX-MAPPING.md](../LATEX-MAPPING.md#the-look) lists them.

## Errors at their Markdown lines

Every conversion writes a source map next to the generated fragment
(`kladde/NAME_HASH.map`). `kladde --explain-log LOG` reads the log of any
build and prints its errors at the Markdown lines they come from; errors
outside Kladde fragments keep their TeX file and line. The build needs
`-file-line-error` (latexmk passes it on). Run it where LaTeX ran, or let it
find the fragments beside the log:

```sh
latexmk -lualatex -file-line-error main.tex
kladde --explain-log main.log
```

```text
chapter.md:6:1: error: [latex] Undefined control sequence.
```

The package option `layout-warnings` adds overfull boxes:
`\usepackage[layout-warnings]{kladde}`. It takes over LuaTeX's
`hpack_quality` and `vpack_quality` callbacks, so the log shows TeX's message
for an overfull box without the listing of the box's content. The exit status
is 1 when the log has an error; `--json` writes
[JSON Lines](cli.md#json-output) as with a build.

To check the Markdown without running LaTeX, use
[`kladde --check`](cli.md#check-a-source-without-building-it). A project
whose Markdown becomes Beamer slides puts `format: slides` in a
[`.kladde` file](cli.md#the-kladde-file), so the files are checked as slides.

## Conversion without LaTeX

From a checkout, `texlua scripts/convert.lua INPUT OUTPUT_DIR` converts one
file and prints the path of the generated TeX fragment. It accepts the
package options as `key=value`, with `_` for `-`, such as
`profile=slides slide_level=2` or `header=chapter,section`, and also
`save_dir`. An explicit `document_id` keeps generated footnote label
prefixes stable across source edits. The fragment needs `kladde.sty` (or the
hooks it defines) in the preamble of the document that inputs it.

## Lua API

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

Before version 1.0, the API may change between minor versions; the
[CHANGELOG](../CHANGELOG.md) lists such changes.
