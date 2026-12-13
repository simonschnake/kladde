# Editors and coding agents

## Neovim

`editors/nvim` is a small Neovim plugin. A Markdown buffer counts as a Kladde
document by [the same rule as `--only-kladde`](cli.md#check-a-source-without-building-it):
a [`.kladde` file](cli.md#the-kladde-file) in its directory or above, a key
in the front matter that only Kladde reads, or a `:::` div.
The buffer keeps the `markdown` filetype and is marked with `vim.b.kladde`.
In such buffers the plugin:

- draws the nesting of `:::` divs as lines in front of the text, one colour
  per level: `╭` at an opening fence, `│` inside, `╰` at the closing fence,
  which also names the class it closes; a fence without a partner is marked.
  `depth = "sign"` shows the depth in the sign column instead. Wrapped lines
  show the lines only on their first screen line,
- makes `%` on a fence line jump to the matching fence,
- adds the text objects `id` (the lines inside a div) and `ad` (the div with
  its fences); a count such as `2ad` picks an outer div,
- folds divs inside the folds of headings (`foldmethod=expr`),
- completes div classes after `:::` or `{.`: those Kladde reads itself and
  the environments the buffer already uses. A small language server inside
  Neovim (`kladde` in `:checkhealth vim.lsp`) answers, so every LSP
  completion plugin offers them,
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
  dir = "path/to/kladde/editors/nvim",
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

## Coding agents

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
claude plugin marketplace add https://github.com/simonschnake/kladde.git
claude plugin install kladde@kladde
```

A project can enable it for everyone who works on it in
`.claude/settings.json`:

```json
{
  "extraKnownMarketplaces": {
    "kladde": { "source": { "source": "git", "url": "https://github.com/simonschnake/kladde.git" } }
  },
  "enabledPlugins": { "kladde@kladde": true }
}
```

