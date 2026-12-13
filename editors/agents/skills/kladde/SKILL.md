---
name: kladde
description: Write and fix Kladde documents - Markdown with LaTeX that Kladde turns into lecture scripts, handouts and beamer slides (front matter with format/audience, ::: divs such as slides, script, instructor, notes, columns, or \mdinput in a LaTeX project). Use when editing such a .md file, when its build fails, or when a slide is too full; it covers the syntax that differs from Pandoc and the check, outline, build and preview commands.
---

# Kladde documents

Kladde converts Markdown with embedded LaTeX to LaTeX (LuaLaTeX). A file is a
Kladde document when a `.kladde` file is in its directory or above, its front
matter has a key such as `format` or `audience`, or it contains `:::` divs.
It is used two ways: standalone (`kladde notes.md` builds a PDF) or inside a
LaTeX project with `\mdinput{notes.md}`, which the project's own build runs.

## Work loop

1. **Find your way:** `kladde --outline FILE` lists headings, divs (with the
   line that closes them) and slide breaks with their lines. Read only the
   part you need from a long file.
2. **After every edit:** `kladde --check FILE`. It parses the file for every
   format its front matter (or the project's `.kladde` file, e.g.
   `format: slides`) names and both audiences, and prints
   `FILE:LINE:COL: error|warning: [category] message`. Fix every error;
   take warnings seriously (an unclosed `$$` or `\begin` is kept as literal
   text). Exit status 1 means an error.
3. **Build (standalone files):** `kladde FILE --json`. Every LaTeX error and
   every overfull box comes as a JSON line with the Markdown line:
   `category` `latex` (the build failed) or `layout` (a line too wide, a slide
   too full). On slides beamer reports at the end of a frame, so the line is
   the slide's heading and the message says so: look through that slide.
   In a LaTeX project (`\mdinput`), build with the project's own command and
   run `kladde --explain-log LOG` on its log: it gives the same Markdown
   lines (errors always; overfull boxes when the project loads Kladde with
   the `layout-warnings` option).
4. **Look at the result:** `kladde FILE --format slides --png line:N` renders
   the page(s) showing Markdown line N (every overlay of a slide) and prints
   the PNG paths; `--png 3`, `--png 2-4` and `--png all` take pages. Look at
   the images after changing a slide's content or layout.

`--json` also works with `--check` and `--outline`. Use the `kladde` on the
PATH; a project may name another one (for example a checkout's
`texlua kladde-cli.lua`).

## Syntax that differs from Pandoc and plain Markdown

- **Front matter** (standalone builds): `title`, `author`, `date`,
  `format: [text|handout|slides, ...]`, `audience: [student, instructor]`,
  `language` (a Babel name, default `english`, e.g. `ngerman`), `slide-level`, `h1`,
  `toc`, `numbered`, `bibliography`, `template` and a few more. Unknown keys
  are reported. Several formats or audiences build one PDF each.
- **Slides:** headings at the slide level (default `##`) start a slide; higher
  headings make section slides; `---` on its own line between blank lines
  starts an untitled continuation slide; a paragraph of `. . .` is a pause.
- **Visibility divs:** `::: slides`, `::: script` (text and handout),
  `::: instructor`, `::: student`; combined as `::: {.slides .instructor}`.
  Headings take the same classes: `## Solution {.instructor}` selects the
  heading and its section. Divs work inside list items and quotes, indented
  with the item or behind `>`.
- **Fence lengths: inner fences are longer.** Open with `:::`, nest with
  `::::` inside, then `:::::`; close each with the same number of colons, on
  a line of colons only. A nested fence no longer than its parent is a
  warning; a missing or extra closing fence stops the conversion.
- **A class is a LaTeX name:** a div class is an environment
  (`::: alertblock {Question}` is `\begin{alertblock}{Question}`), a span
  class is a command (`[object]{.alert}` is `\alert{object}`), classes and
  key=value pairs on a slide heading are frame options
  (`## Title {.plain}`), and `on="2-"` is a beamer overlay. A name LaTeX
  does not know must be defined in the template or a package, not in Kladde.
- **Annotations:** `::: notes` (speaker notes; Markdown and LaTeX, no code
  blocks) and `::: footer` (one line of text) belong to a slide and must stay
  at the top level, not in a list or quote.
- **Layout divs:** `::: columns` with two or more `:::: column` inside;
  `::: {.figure width=60%}` around a TikZ picture or an image, with an
  optional `:::: caption` at its end.
- **Images:** `![Alt](file.pdf){width=12em}` or `{height=60%}`; a size is a
  length in em, ex, cm, mm, pt or in, or a percentage of the line width or
  text height. Any other attribute (`scale=`, `\textheight`) stops the build.
- **LaTeX passes through:** commands (`\cref{...}`), environments
  (`\begin{align}...\end{align}`), math with `$...$`, `\(...\)`, `$$...$$`,
  `\[...\]`. Fenced ```` ```tex ```` blocks are raw LaTeX. `&`, `%`, `#` and
  `_` in text are escaped, so write them plainly in prose.
- **Citations and footnotes:** `@key`, `[see @a, p. 3; @b]`, `[^name]` with
  `[^name]: text`, and `^[inline]`.
- **Comments:** `<!-- ... -->` become `%` comments and are not parsed.

The manual (`manual/markdown.md`, `manual/lectures.md`) and
`LATEX-MAPPING.md` in the Kladde repository have the full rules. A project may document its own templates and classes (for
example in `AGENTS.md` or `doc/`); follow them.
