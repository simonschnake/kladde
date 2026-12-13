# Changelog

Until 1.0, a minor version may drop or rename options and template macros.
Such changes are listed under "Removed" or "Renamed".

## Unreleased

### Added

- The Neovim plugin adds the div text objects `id` and `ad`, folds divs
  inside the folds of headings, and completes div classes after `:::`
  (options `textobjects`, `fold` and `complete`).

### Changed

- The README is a short introduction. The reference moved to `manual/`
  (Markdown syntax, LaTeX projects, the `kladde` command, lectures, editors)
  and the development notes to `CONTRIBUTING.md`. Outdated statements are
  corrected: an unclosed code fence is code, link reference definitions may
  span several lines, and `kladde.sty` no longer loads `array`.
- The examples are in English: `examples/cli/heat-capacity.md`,
  `heat-conduction.md` and the Beamer template `slides.tex` replace
  `beispiel.md`, `waermeleitung.md` and `vorlesung.tex`; the lecture example
  in `tests/lecture/` uses `slides.tex` and `style.tex`.
- The TeX Live archive and the Overleaf bundle ship the manual with the
  files it links to; the Overleaf bundle keeps it in `kladde-doc/`.
  `make test` checks every relative link and anchor of the documentation.

### Fixed

- The 0.6.0 entry below says that a `.kladde` file sets the language of a
  build. Builds do not read `.kladde`; only `kladde --check`, `--only-kladde`
  and the Neovim plugin do (see `manual/cli.md`).

## 0.6.0 (2026-12-13)

### Removed

- `kladde.sty` no longer loads `array` and `tabularx`; Kladde's own output
  does not use them. A document that uses `tabularx` loads it itself.
- `core.format_map` is no longer part of the module that `kladde.lua`
  returns. `core.read_map` reads a fragment's source map.

### Changed

- The Neovim plugin draws the nesting of `:::` divs as lines in front of
  the text, one colour per level, with `╭` and `╰` at the fences
  (`depth = "guides"`, the new default). The labels at fence lines no
  longer show depths and line numbers: a closing fence names the class it
  closes, and a fence without a partner is marked. `depth = "sign"` keeps
  the sign column.
- The Neovim plugin hides fence lines and attribute blocks from LTeX. Before,
  LTeX read `:::: column` and the next line as one sentence and flagged its
  capital letter, and spell-checked `.figure` or `em` in `{.figure
  width=12em}`; adding class names to LTeX's dictionary did not help,
  because it checked them with their dot.
- The warning about a table row with the wrong number of cells starts in
  lower case, like every other warning.
- The CLI writes English unless `--language`, the front matter, a `.kladde`
  file or a standard template's `template.yaml` names another language
  (before: `ngerman`). Set `language: ngerman` to keep German. The Neovim
  plugin's LTeX language without a `language` key is `en-US` accordingly.
- The options of the CLI, the front matter, `kladde.sty` and
  `scripts/convert.lua` come from one table in `src/kladde/settings.tl`.
  An empty entry in the `header` package option is reported as
  "Invalid kladde options" with the reason, like every other option.
  `scripts/convert.lua` also takes `save_dir`.

### Fixed

- Closer to CommonMark (511 of 652 spec examples, before 468). Every other
  example now differs for a stated reason; the conformance report lists
  each one with it:
  - HTML character references (`&ouml;`, `&#246;`, `&#xF6;`) print the
    character they name, in text, link destinations and titles, instead
    of `&ouml;` with an escaped ampersand. `&nbsp;` is a no-break space.
    Code, math and raw TeX keep them as written. The names come from the
    `luaxml` package of TeX Live; without it, named references stay text.
  - Two or more spaces at the end of a line break the line, like a
    backslash there; before, the line was joined with the next.
  - A tab after the `#` of a heading works like a space.
  - `<!-->` and `<!--->` are complete, empty comments.
  - An `@` right after a letter or digit starts no citation, so e-mail
    addresses such as `name@example.com` stay text.
  - An image alone on its line reads its destination like any link: a title
    (`![a](p.png "title")`) is dropped and `<p.png>` loses its brackets,
    instead of both ending up in `\includegraphics`.
  - ATX headings take one to six `#`; `#######` starts a paragraph, and a
    `#` alone is an empty heading.
  - Link text holds no link: in `[a [b](u)](v)` the inner link wins and the
    outer brackets stay text.
  - Link reference definitions may spread their label, destination and
    title over several lines, may follow a heading directly, and match
    labels with Unicode case folding (`[ΑΓΩ]` and `[αγω]`, `ẞ` and `SS`).
    A reference may hold escaped brackets (`[a][b\[c]`).
  - An autolink binds tighter than link brackets.
  - In a block quote, a lazy line of `=` signs is text, not a setext
    underline.
- Citations follow Pandoc more closely:
  - A key ends before trailing punctuation: `(see @key)` is
    `(see \cite{key})`, no longer `\cite{key)}`; `@key.` and `@key's`
    likewise.
  - Each citation of a group takes its own prefix, locator and `-` to
    leave out the author: `[see @a, p. 3; -@b]`. Such a group becomes
    `\parencites[see][p. 3]{a}{b}`; a single citation keeps
    `\parencite[see][p. 3]{a}` or `\parencite*{a}`. Before,
    `[@a, p. 3; @b]` swallowed `@b` into the locator, and `[see @a]`
    stayed text. A plain group still becomes `\parencite{a, b}`.
  - Prefixes and locators are escaped like text, so `%` or `#` in them no
    longer break the TeX.
- Task list items `- [ ] open` and `- [x] done` get a box as their label
  (`\KladdeTaskOpen`, `\KladdeTaskDone` in `kladde.sty`). Before, the
  brackets became the optional argument of `\item` and the bullet
  disappeared; an item that starts with `[` for another reason is now
  protected the same way.
- The description of an image, `![description](path)`, becomes the `alt`
  key of `\includegraphics` for tagged PDF instead of being dropped.
- A backslash at the end of a line with no text before it on that line,
  such as at the start of a paragraph, no longer becomes `\\`, which
  stopped LaTeX with "There's no line here to end".
- A comment right after a citation key (`@key<!-- note -->`) is no longer
  read as part of the key.
- `\mdinput`, `\mdinclude` and `\mdincludeonly` pass the path to Lua as a
  quoted string, so a path with `"` or `\` no longer breaks the Lua code.
  Macros in the path are expanded as before.
- The macros `\mdinput`, `\mdinclude` and `\mdincludeonly` add no spaces
  of their own.
- `kladde.sty` checks for LuaTeX with `iftex` instead of the obsolete
  `ifluatex`.
- A staging folder `kladde-tmp-*` that a crashed run left beside the
  fragments is removed by the next conversion in that folder once it is an
  hour old. The CLI publishes its PDF and log the same way, in a hidden
  `.kladde-tmp-*` folder beside them.

## 0.5.0 (2026-12-12)

### Removed

- The special handling of `\begin{Lernblock}` in slides, the
  `standalone_learning_blocks` setting and the `Lernblock` environment of
  the built-in templates. Kladde knows no environments of particular
  templates. A template that wants a frame-building environment defines it
  and the Markdown uses a raw `\begin{frame}` or a command whose name ends
  in `frame`, which stays between the slides as before.

### Changed

- The look of what Kladde writes is set in LaTeX, by hooks that
  `kladde.sty` defines and a template can redefine: `KladdeTable`,
  `\KladdeRule`, `KladdeFigure`, `KladdeColumns`, `\KladdeColumnWidth`,
  `\KladdeAlphaItems`, `\KladdeSubtitle`, `\KladdeHandoutFooter`,
  `KladdeHandoutNote` and `\KladdeNoteLabel`. The defaults look as before,
  except that the label of presenter notes in handouts is `Note:`; the
  standard templates keep `Vortragsnotiz:` for German. A template of your
  own sets it with `\renewcommand{\KladdeNoteLabel}{Vortragsnotiz:}`.
  `\SlideFooter` has an empty default. Fragments written by the converter
  alone need `kladde.sty` (or these definitions) in the preamble.
- Emphasis follows CommonMark: a delimiter stack pairs `*`, `_` and `**`
  with the flanking rules, now also next to non-ASCII letters and
  punctuation, and the rule of three. `**Wärme q_zu**` is bold now; a
  closing `**` between punctuation and a letter or digit (`**Budget:**10`)
  closes nothing, as in CommonMark; write `**Budget:** 10`. Such a run
  now gives an `emphasis` warning. `~~` follows the same flanking rules
  (`5 ~~ 7 ~~ 9` is no longer struck through), and three or more tildes stay
  literal.
- Lists follow the content column: blocks in an item, nested lists
  included, start at the item's content column or further (`- Parent`
  needs two spaces, `1. Parent` three). Changing the bullet, the delimiter
  of an ordered list or between letters and numbers starts a new list. Only
  an ordered list starting at 1 interrupts a paragraph, so `2. Hauptsatz`
  inside a paragraph stays text. Ordered markers have at most nine digits.
- `kladde --check --json` and `--explain-log --json` give `end_line` and
  `end_column` where the end of a range is known.
- In slides and handouts, a slide heading (at or above the slide level) or a
  slide break inside an environment, columns or a figure is an error: a
  slide cannot start where LaTeX would have to close the div on the slide
  before. Close the div first. In a script, headings inside an environment
  stay allowed, and divs that only select content (`::: instructor`) are
  not affected.

### Fixed

- `kladde --outline` names a div by the classes that select and render it.
  It used to read classes on its own and could list one that the div does
  not have (`{.a.b}`, or a dot inside a quoted value).
- A link only in an environment's title or a frame subtitle requires
  hyperref like any other link.
- An image by shortcut reference to something that is no local file
  (`![img]` with `[img]: c:`) made Kladde hang (also in 0.4.0).
- A footnote definition starting with a div fence (`[^a]: ::: note`) stopped
  with an internal error; its divs are now selected like those of a list
  item or quote (also in 0.3.0).
- Run through a chain of 32 symbolic links, which macOS still follows, the
  CLI gave up with "too many symbolic links" although it had reached the
  script; it now follows any chain the system has resolved.

### Internal

- Every traversal goes through `nodes.children`. Headings and frames carry
  their attributes (`attr`), images their size as written, tables
  `left`/`center`/`right`/`default`, and only the writer writes LaTeX.
  Rendered divs are containers (`Div` with `kind`
  and `content`), like Pandoc's Div; divs that only select content leave no
  node. Nodes have source ranges (`core.position`), and loose lists are
  marked `loose`.

## 0.4.0 (2026-12-11)

The names left over from Mark2TeX are gone. Templates and calls that used
them must be updated; there are no aliases.

### Renamed

- Template macros and switches of the CLI: `\MarkTwoTeX…` is now
  `\Kladde…` (for example `\KladdeTitle`, `\KladdeContent`,
  `\KladdeBibliographySetup`, `\KladdeHasCitations`), `\ifMarkTwoTeX…` is now
  `\ifKladde…`.
- The instructor edition's default file name ends in `-instructor` instead of
  `-dozent` (`lecture-slides-instructor.pdf`), and so does its generated
  fragment.

### Removed

- The CLI option `--dozent`; use `--instructor`.
- The package option `slide-audience=regular|dozent` and the Lua setting
  `slide_audience`; use `audience=student|instructor`, which works in every
  profile.
- The environment `MarkTwoTeXDozent`, the macro `\MarkTwoTeXHideDozent` and
  the unused template data `\MarkTwoTeXFormat`, `\MarkTwoTeXCitationStyle`
  and `\ifMarkTwoTeXDozent`; instructor-only content belongs in
  `::: instructor` divs.

### Changed

- Fenced code follows CommonMark: the closing fence stands on a line of its
  own in the same list item or quote, and a fence that is never closed runs
  to the end of its container as code. Before, an unclosed fence stayed
  text. Such a fence is now reported (see Added).
- Front matter is read more strictly: an unclosed quote, or text after a
  quoted value or a list, is an error at the key's line. Builds and
  `kladde --check` check the settings against one schema and name the line
  of the key at fault.
- A table row must hold a pipe outside code, math and TeX commands; a line
  without one ends the table. A row with more or fewer cells than the
  separator keeps all its cells and is reported (see Added).
- Source maps (`.map`) are version 2 and carry the fingerprint of their
  fragment. Fragment and map are written to a temporary file first and then
  renamed, so an interrupted conversion never leaves a mismatched pair;
  `--explain-log` uses a map only with its own fragment and still reads
  version 1 maps.

### Fixed

- A comment in a table cell no longer counts as text when Kladde decides
  which columns may wrap; a column holding only comments stays compact.
- `kladde --check` reports math, footnote and image problems at their own
  line and column instead of line 1, and reports every reference to a missing
  footnote, not only the first.
- Pipes inside `\(…\)`, `$…$` or a TeX command's arguments no longer split a
  table cell.
- `kladde --outline`: a div left open in a quote or list item ends with it;
  a div after it is no longer shown one level too deep, and a closing fence
  in a quote no longer closes a div outside it.
- Writing a document with many display formulas took time quadratic in
  their number (11 s for 4,000); it is now linear (0.04 s).
- Text after display math on the same line, underlined with `=`, became a
  heading and the rest of the document was written a second time; it now
  appears once (also in 0.3.0).
- A code fence indented less than a list item's content (`1. item` followed
  by ` ``` `) ends the item, as in CommonMark; its code no longer runs to the
  item's end and leaves the rest as raw TeX.
- A TeX command's optional argument right before a link
  (``\cmd[`][text](url)``) is read the same way by every pass; before, a
  control character could end up in the TeX (also in 0.3.0).
- `kladde --check` places warnings correctly before an unclosed `<!--` on
  the same line, and in a table cell after a comment over several lines.
- Text in a span (`[text]{.alert}`) counts when Kladde decides which table
  columns may wrap; it used to count as nothing (also in 0.3.0).
- `kladde --check` reports a wrong value in a project's `.kladde` file in
  that file, at its line, and checks the document without it; it used to
  appear at line 1 of the document. The Neovim plugin shows it at the top of
  the buffer, naming the `.kladde` line.

### Added

- `kladde --explain-log LOG`: the errors of any LaTeX log at their Markdown
  lines; with the package option `layout-warnings` also overfull boxes.
- Warnings `code-fence` (a code fence that is never closed, at its opening
  line) and `table` (a row with another number of cells than the separator).

## 0.3.0 (2026-12-11)

### Added

- `kladde --check`: the parser's warnings and errors without building, for
  editors, agents and CI; `--only-kladde` and settings in a `.kladde` file.
- LaTeX errors and overfull boxes of CLI builds at their Markdown lines,
  from source maps beside the generated fragments.
- `--json`, `--outline` and `--png` (pages, ranges or the pages of a
  Markdown line).
- The Neovim plugin in `editors/nvim` and the agent tooling in
  `editors/agents` (skill, check script, Claude Code plugin).
