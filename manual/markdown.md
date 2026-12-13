# Markdown syntax

Kladde reads Markdown as CommonMark and Pandoc define it, wherever LaTeX
and slides allow, and passes TeX through wherever you write it. This page
lists what Kladde reads and what it writes; the
[differences from CommonMark](#differences-from-commonmark) are at the end.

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

## Overview

Kladde reads:

- headings with `#`, `##`, `###`, ..., with an optional closing sequence
  (`## Heading ##`), and setext level-1 headings underlined with `===`
- horizontal rules with three or more `-`, `*`, or `_` on their own line,
  optionally spaced (`- - -`)
- hard line breaks with a backslash or two spaces at the end of a line
- [HTML comments](#comments) (`<!-- ... -->`), kept as LaTeX `%` comments
- italics with `*text*` or `_text_`
- bold with `**text**` or `__text__`; italics and bold can nest, as in
  `***both***`. Underscores inside a word (`snake_case_name`) stay literal
- strikethrough with `~~text~~`, under the same flanking rules as `**`
  (`5 ~~ 7 ~~ 9` stays literal); a single `~` stays TeX's tie
- inline code with backticks, e.g. `` `code` ``; LaTeX special characters stay literal
- [links](#links): inline links (`[label](target)`), reference links (`[label][ref]`,
  `[ref][]`, `[ref]` with `[ref]: target`), URL autolinks, and email autolinks
- inline images (`![alt](path)`, optionally `{width=2em}` or `{height=30%}`), also by reference
- backslash escapes for Markdown punctuation that TeX does not use:
  `\*`, `\+`, `\<`, `\>`, `\|`, `\?`, and `` \` ``
- fenced code blocks with three or more backticks or tildes, indented by up
  to three spaces (removed from the content lines, as in CommonMark)
- fenced `tex` blocks as raw LaTeX output
- [blockquotes](#blockquotes-and-lazy-lines) with `>`
- [math](#mathematics): inline math with `$...$` or `\(...\)`
- display math with `$$...$$` or `\[...\]`
- [pipe tables](#tables), including inline formatting and math inside cells
- LaTeX commands such as `\alpha`, `\cref{...}`, or `\textit{...}`
- unordered lists with `-`, `*`, or `+`. Changing the bullet starts a new list.
- ordered lists with one to nine digits followed by `.` or `)`, or a lowercase
  letter followed by `)`. The first marker sets the starting number or letter.
  Changing the delimiter or switching between letters and numbers starts a
  new list. Only a numeric start of 1 can interrupt a paragraph without a
  blank line. Lists with letters are a Kladde extension.
- nested blocks in list items start at the item's content column or further
  to the right. For example, a child of `1. Parent` needs at least three
  spaces before its marker. A child of `- Parent` needs two. This also applies
  to additional paragraphs, fenced code, quotes, tables, and display math.
  Paragraphs can have [lazy continuation lines](#blockquotes-and-lazy-lines).
- blank lines between items or between direct blocks of an item make the list
  loose (`loose = true` in the AST). Blank lines inside fenced code or nested
  lists do not affect the outer list. LaTeX controls the spacing between items.
- [citations](#citations) such as `@key` and Pandoc-style groups such as `[@key1; @key2]`, with a prefix,
  a locator and `-` to leave out the author on each citation:
  `[see @key, p. 433; -@other]`
- task list items `- [ ] open` and `- [x] done`
- [footnotes](#footnotes): referenced (`[^name]` with `[^name]: ...`) and inline footnotes (`^[...]`)
- [raw LaTeX environments](#raw-latex) with `\begin{...}` and `\end{...}`
- raw LaTeX environments with optional `$$ ... $$` or `\[ ... \]` wrappers
- a front matter block at the top of the file, read by the
  [`kladde` command](cli.md#settings-in-the-markdown-file) and skipped by
  `\mdinput`
- [fenced divs, spans and attributes](#divs-spans-and-attributes):
  `::: name` … `:::`, `[text]{.name}` and `{#id .class key=value}` on
  headings and images
- HTML character references such as `&copy;`, `&#169;` and `&nbsp;`

Kladde writes:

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
- `$$...$$` is normalized to `\[...\]`; `\[...\]` is kept in that form
- ampersands, percent signs, hash signs, and literal underscores in text
  are escaped for LaTeX, so `50%`, `C#`, and `snake_case` print as written
- HTML character references print the character they name: `&copy;`,
  `&#169;` and `&#xA9;` are ©, `&nbsp;` is a no-break space (`~`), and
  `&#42;` is an asterisk that starts no emphasis; in code, math and raw TeX
  they stay as written. The names come from the table of the `luaxml`
  package in TeX Live; without it, numeric references still work and named
  ones stay text

## Comments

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

## Citations

Write `@key` in running text and `[@key]` for a parenthetical citation:

```md
The detector model follows @detector-note and the calibration strategy follows
[@calibration-paper; @run2-performance].
```

For a parenthetical citation with a page or section locator, place the locator
after a comma. It is passed as the optional argument of `\parencite`:

```md
The original proposal is discussed in [@Turing1950, p. 433].
```

The command for `@key` and `[@key]` is set by the
[package options](latex.md#package-options) `citation` and `paren-citation`.
As in Pandoc, a key ends before trailing punctuation, so `(see @key)` cites
`key`, and an `@` right after a letter or digit, as in an e-mail address,
starts no citation. To print a bibliography, load biblatex in your preamble
or pass `--bibliography` to the [`kladde` command](cli.md#bibliography).

## Links

Load `\usepackage{hyperref}` in your document preamble when using Markdown
links. Kladde reports a package error if it is missing.

```md
[Website](https://example.org/page?x=1&y=2#part)
[PDF](<materials/Selected readings.pdf>)
[Section](#basic-principles)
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
See [Basic principles](#basic-principles).

## Basic principles {#basic-principles}

## Instructor example {#example .slides .instructor}
```

The visibility classes `.slides`, `.script`, `.instructor`, and `.student`
use the same conditions as [fenced divs](lectures.md#content-for-one-edition). All listed conditions must match.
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

Labels match case-insensitively, with Unicode case folding and whitespace
collapsed; the first definition of a label wins. A definition must follow a
blank line or another definition, so a paragraph line such as
`[Note]: see below` is never swallowed. Its label, destination and title may
spread over several lines. An unused definition produces a `link` warning,
because it is omitted from the output. Undefined references stay literal text.

Inline images are written with `\includegraphics`, scaled down to the line
width if needed. The description in `![...]` becomes the `alt` text of the
image in tagged PDF, as plain text; it is not printed. Their paths must be local files without TeX special characters
(`%`, `#`, `{`, `}`, `\`, `^`, `~`); remote images stay literal text. An image
may be the label of a link. Link text holds no link: in `[a [b](u)](v)` the
inner link wins and the outer brackets stay text. Bare URLs require
angle brackets to become autolinks. Links inside code, math, and raw LaTeX
arguments are left alone.

## Footnotes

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

## Mathematics

Mathematics is a Kladde extension; CommonMark itself does not define math
delimiters. The supported forms and their output are:

| Input | Context | Output |
| --- | --- | --- |
| `$x^2$` | inline text, headings, lists, blockquotes, and table cells | unchanged |
| `\(x^2\)` | inline text, headings, lists, blockquotes, and table cells | unchanged |
| `$$x^2$$` | display block, including lists and blockquotes | `\[x^2\]` |
| `\[x^2\]` | display block, including lists and blockquotes | unchanged |
| `\begin{align}...\end{align}` | raw LaTeX block | unchanged |

Markdown syntax inside math is not interpreted. LaTeX sub-environments that do
not open math mode themselves, such as `aligned`, `cases`, and matrix
environments, remain inside the normalized `\[...\]` display block. A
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

## Blockquotes and lazy lines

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

## Tables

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
`kladde.sty` loads `tabulary` and `booktabs`.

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
a template can redefine it (see [The look](../LATEX-MAPPING.md#the-look)).

Unbreakable words, URLs, or long formulas can still overflow, and very many
columns can become too narrow. `tabulary` does not split tables across pages.
For these cases, for `\multirow`, `\multicolumn`, colored cells, captions, or
custom widths, use a raw LaTeX table.

## Raw LaTeX

Inline LaTeX is preserved:

```md
The corrected energy is $E_\mathrm{corr}$ and the result is shown in
\cref{fig:energy-response}.
```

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

## Divs, spans and attributes

Fenced divs (`:::`), bracketed spans and attribute blocks follow Pandoc's
syntax. A class names a LaTeX construct: a div becomes an environment, a span
a command and the classes on a slide heading frame options:

```md
::: theorem [Pythagoras]
$a^2 + b^2 = c^2$
:::

An [object]{.alert} is an instance of a class.
```

A few classes have a meaning of their own: `script`, `slides`, `instructor`
and `student` [select content](lectures.md#content-for-one-edition),
`columns`, `column` and `figure` [lay out slides](lectures.md#columns-and-figures),
and `footer` and `notes` [annotate them](lectures.md#footers-and-speaker-notes).
[LATEX-MAPPING.md](../LATEX-MAPPING.md) describes the rule in full.

## Robustness rules

Kladde only transforms complete, unambiguous Markdown constructs. An
underscore in ordinary text (for example `snake_case`) is printed literally
(written as `\_`); italics require a matching closing underscore or asterisk. Likewise, an
unclosed `\begin{...}` environment or math delimiter is emitted as ordinary
text with a warning instead of being partially converted. A code fence that
is never closed runs to the end of its list item, quote or document as code,
as in CommonMark, and is reported as a `code-fence` warning. Paragraphs immediately
before or after a list remain separate paragraphs.

## Differences from CommonMark

Kladde follows CommonMark except where LaTeX or slides need something else.
[The CommonMark conformance report](../tests/commonmark/report.md) lists every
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
