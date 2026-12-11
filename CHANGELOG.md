# Changelog

Until 1.0, a minor version may drop or rename options and template macros.
Such changes are listed under "Removed" or "Renamed".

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

### Fixed

- A comment in a table cell no longer counts as text when Kladde decides
  which columns may wrap; a column holding only comments stays compact.

### Added

- `kladde --explain-log LOG`: the errors of any LaTeX log at their Markdown
  lines; with the package option `layout-warnings` also overfull boxes.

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
