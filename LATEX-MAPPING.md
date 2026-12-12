# From Markdown attributes to LaTeX

Kladde has one rule for everything Markdown has no syntax for: **a class
names a LaTeX construct.** Classes and key-value pairs use Pandoc's attribute
syntax, `{#id .class key=value key="a value"}`, and they can stand on three
things:

| Markdown | LaTeX | Rule |
| --- | --- | --- |
| `## Title {.a k=v}` | `\begin{frame}[t,a,k=v]` | On a heading at slide level, classes and key-value pairs are frame options |
| `::: name ARGS` … `:::` | `\begin{name}ARGS` … `\end{name}` | A div is an environment; the fence line reads like the `\begin` line |
| `[text]{.name}` | `\name{text}` | A span is a command around its text |

One key means the same everywhere:

| Key | LaTeX |
| --- | --- |
| `on=SPEC` | the Beamer overlay specification `<SPEC>` after `\begin{frame}`, `\begin{name}` or `\name` |

Kladde does not know which environments or commands exist. It writes the
name, and LaTeX decides. **A name that LaTeX does not know is defined in
LaTeX** (in the template or a package), not in Kladde:

```latex
\newenvironment{question}{\begin{alertblock}{Question}}{\end{alertblock}}
\newcommand{\term}[1]{\textbf{\textcolor{blue}{#1}}}
```

```markdown
::: question
Which **attributes** does `Book` have?
:::

An [object]{.term} is an instance of a class.
```

Define environments with begin and end code, as above. An environment that
collects its body as an argument (`\NewDocumentEnvironment` with `+b`,
`environ`) cannot hold code, because verbatim text cannot be read as an
argument.

## Headings

```markdown
# Section {#id}                       \section{Section}\label{id}   (h1=outline)
## Slide title {.nakbar moodimage=x}  \begin{frame}[t,nakbar,moodimage=x]
### Core message                      \framesubtitle{Core message}  (subtitles=true)
```

- Classes become options in their order, then the key-value pairs: `.nakbar`
  is `nakbar`, `moodimage=x` is `moodimage=x`. Quote a value that holds
  spaces or commas: `fullimage="a b.png"`.
- The alignment is `t` unless the heading names `t`, `c` or `b`.
- `fragile` is added when the slide holds code; it may also be given.
- `#id` becomes `label=id`.
- `on="handout:0"` takes the frame out of a Beamer handout:
  `\begin{frame}<handout:0>`.
- The visibility classes `.slides`, `.script`, `.instructor` and `.student`
  select the heading and stay out of the options.
- With `subtitles=true`, the first heading one level below the slide level,
  before any content of the slide, is its subtitle (`\framesubtitle`). Later
  ones, and all of them without the option, are subheadings inside the slide.
- In handouts and text, frame options and overlays are dropped; the heading
  is a heading.

Level-1 headings on slides follow `h1`: `section` (default) makes a title
slide, `frame` a content slide, `hide` drops the heading, and `outline`
writes only `\section{…}`, so the template or the document decides what a
section looks like.

## Divs

The fence line is the `\begin` line without `\begin`:

```markdown
::: alertblock {Question}             \begin{alertblock}{Question}
::: {.mybox} [opt]{a}{b}              \begin{mybox}[opt]{a}{b}
::: {.block on="2-"} {Solution}       \begin{block}<2->{Solution}
::: alertblock Question with **bold** \begin{alertblock}{Question with \textbf{bold}}
```

- Arguments in `[…]` and `{…}` are LaTeX, written as they are.
- Anything else after the name is the short form: one mandatory argument,
  written in Markdown.
- The content of a div is Markdown.
- Nested divs need longer fences: `:::` outside, `::::` inside.
- Reserved classes are not environments, because Kladde handles them
  itself: `slides`, `script`, `instructor`, `student` (visibility), `notes`,
  `footer` (slide annotations), `columns`, `column`, `figure` and `caption`
  (layout). A div may combine one environment with visibility classes:
  `::: {.exampleblock .instructor} Note`.
- `columns` and `column` take arguments like an environment:
  `::: columns [T]` and `:::: column {.3\linewidth}`. Without them, columns
  are `KladdeColumns` (`[T,onlytextwidth]`) and share the width equally
  (`\KladdeColumnWidth`, see [The look](#the-look)).
- Environments are written in every profile; overlays only on slides.

## Spans

```markdown
[important]{.alert}             \alert{important}
[x]{.alert on=2-}               \alert<2->{x}
[**x**]{.alert .emph}           \alert{\emph{\textbf{x}}}
```

The text is Markdown. Brackets followed by braces without a class, such as
`[a]{b}`, stay text. Links and images keep their syntax.

## Images

```markdown
![x](a.pdf){width=60%}          \adjustbox{width=0.6\linewidth,max width=\linewidth}{\includegraphics{a.pdf}}
![x](a.pdf){height=60%}         \adjustbox{height=0.6\textheight,max width=\linewidth}{...}
![x](a.pdf){width=8cm height=4cm}  ...{width=8cm,height=4cm,keepaspectratio,max width=\linewidth}...
```

- Only `width=` and `height=` are attributes of an image. A value is a
  length in em, ex, cm, mm, pt or in, or a percentage of `\linewidth`
  (width) or `\textheight` (height). A `.figure` div takes the same.
- Any other attribute, class or value is an error naming the Markdown file
  and line; it never reaches LaTeX. Braces without attributes stay text.

## Raw LaTeX

Everything without Markdown content is written as LaTeX, as before:
`\tocframe`, `\naklecturedate{exam}`, `\qrcode{…}`.

On slides, raw LaTeX that builds slides itself stands between the slides, not
inside one:

- a paragraph of nothing but commands whose names end in `frame`
  (`\tocframe[false][false]`, `\finalframe`, `\partframe`)
- a raw `\begin{frame}` … `\end{frame}`

## Inline code

A code span holding exactly one TeX command, `` `\alert{x}` ``, stays raw TeX
and is executed. To show the command as code, use two backticks:
``` ``\alert{x}`` ```. A straight double quote in code is written as
`\textquotedbl{}`, because babel shorthands (ngerman) make `"` active.

## Code

With `code=listings` (package option, or `code` for the converter), fenced
code becomes `\begin{lstlisting}[language=java]`, the language taken from the
fence. The default stays `verbatim`.

## The look

Kladde decides the structure; LaTeX decides the look. Where Kladde writes a
construct that needs a look of its own, it writes a hook that `kladde.sty`
defines. Redefine a hook in the template, after `\usepackage{kladde}`:

```latex
\renewcommand{\KladdeNoteLabel}{Vortragsnotiz:}
\RenewDocumentEnvironment{KladdeTable}{}{\par\bigskip\centering}{\par\bigskip}
```

| Hook | Written for | Default |
| --- | --- | --- |
| `KladdeTable` | around a pipe table's `tabulary` and the texts of its cell footnotes | centered, `\medskipamount` before and after |
| `\KladdeRule` | `***`, `---` | a 0.4 pt rule over the line width, `\medskipamount` around it |
| `KladdeFigure` | around a `::: figure`'s `adjustbox` and its caption | centered |
| `KladdeColumns` | `::: columns` on slides without arguments | `columns` with `[T,onlytextwidth]` |
| `\KladdeColumnWidth{n}` | each of n columns without a width | equal shares of `\linewidth` minus the gaps |
| `\KladdeAlphaItems` | after `\begin{enumerate}` of a list `a)`, `b)` | labels `a)`, `b)`, ... |
| `\KladdeSubtitle{text}` | a heading below the slide level, in handouts and inside slides | bold paragraph after `\medskip` |
| `\KladdeHandoutFooter{text}` | a `::: footer` in handouts | `\small` paragraph |
| `KladdeHandoutNote` | around a `::: notes` in handouts | paragraph after the bold `\KladdeNoteLabel` |
| `\KladdeNoteLabel` | the label of a note in handouts | `Note:` |
| `\SlideFooter{text}` | a `::: footer` on slides | nothing; a theme shows it |

The CLI's standard templates set `\KladdeNoteLabel` to `Vortragsnotiz:` for
German.
