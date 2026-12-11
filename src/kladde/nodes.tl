local type comments = require("kladde.comments")
local attributes = require("kladde.attributes")
local type Issue = require("kladde.issue")

-- The AST has two stages. parse_blocks (and divs) produce RawBlock nodes whose
-- text is still unparsed; parse turns them into Block nodes holding Inline
-- lists. Every node type is its own record, discriminated by its type field,
-- and the Inline and Block unions share none. Leaf blocks without inline
-- content (rules, code, raw LaTeX, blank lines ...) are the same in both.

local interface NodeBase
	type: string
end

--------------------
-- Inline nodes
--------------------

local record Text is NodeBase where self.type == "text"
	content: string
end

local record Bold is NodeBase where self.type == "bold"
	content: {Inline}
end

local record Italic is NodeBase where self.type == "italic"
	content: {Inline}
end

local record Strikethrough is NodeBase where self.type == "strikethrough"
	content: {Inline}
end

local record Verbatim is NodeBase where self.type == "verbatim"
	content: string
end

local record LatexCmd is NodeBase where self.type == "latex_cmd"
	content: string
end

local record Citation is NodeBase where self.type == "citation"
	content: string
end

local record ParenCitation is NodeBase where self.type == "paren_citation"
	-- Citation keys.
	content: {string}
	locator: string
end

local record InlineMath is NodeBase where self.type == "inline_math"
	content: string
end

-- Display math occurs as a block and, inside paragraphs, as an inline node.
local record DisplayMath is NodeBase where self.type == "display_math"
	content: string
end

local record Link is NodeBase where self.type == "link"
	destination: string
	content: {Inline}
	title: string
	kind: string
end

local record Footnote is NodeBase where self.type == "footnote"
	-- Inline footnotes (inline = true) hold content, resolved definitions hold
	-- blocks; repeated references hold neither.
	content: {Inline}
	blocks: {Block}
	label: string
	repeated: boolean
	inline: boolean
end

-- A single source character that the writer escapes for TeX.
local record Literal is NodeBase where self.type == "literal"
	content: string
end

-- A run of inlines kept together, e.g. a rejected footnote.
local record Other is NodeBase where self.type == "other"
	content: {Inline}
end

-- A hard line break: a backslash at the end of a line inside a paragraph.
local record LineBreak is NodeBase where self.type == "line_break"
end

-- [text]{.name}: every class is a command around the text, the first outermost.
local record Span is NodeBase where self.type == "span"
	classes: {string}
	overlay: string
	content: {Inline}
end

-- An image inside text; standalone image lines are Image blocks.
local record InlineImage is NodeBase where self.type == "inline_image"
	path: string
	-- adjustbox keys from {width=... height=...}, each ending in a comma, or "".
	size: string
end

local type Inline = Text | Bold | Italic | Strikethrough | Verbatim | LatexCmd
	| Citation | ParenCitation | InlineMath | DisplayMath | Link | Footnote
	| Literal | Other | LineBreak | InlineImage | Span

--------------------
-- Blocks shared by both stages
--------------------

local record HorizontalRule is NodeBase where self.type == "horizontal_rule"
end

local record Latex is NodeBase where self.type == "latex"
	content: string
end

local record Code is NodeBase where self.type == "code"
	code_type: string
	content: string
end

local record Image is NodeBase where self.type == "image"
	path: string
	-- As for InlineImage.
	size: string
end

local record SlideBreak is NodeBase where self.type == "slide_break"
end

local record SlidePause is NodeBase where self.type == "slide_pause"
end

-- A ::: notes div: its raw blocks (divs.select), parsed into content (parse).
local record SlideNote is NodeBase where self.type == "slide_note"
	blocks: {RawBlock}
	content: {Block}
end

local record SlideFooter is NodeBase where self.type == "slide_footer"
	title: string
end

-- Blank lines between blocks, kept for the spacing of the output.
local record Blank is NodeBase where self.type == "blank"
	content: string
end

--------------------
-- Raw blocks (before inline parsing)
--------------------

local record RawHeader is NodeBase where self.type == "header"
	id: string
	classes: {string}
	-- Frame options from the attributes: classes that select nothing, then key=value.
	options: {string}
	overlay: string
	level: integer
	content: string
	indented: boolean
end

-- A list item's source with the item's indentation removed. Like a
-- blockquote, parse fills in its blocks while collecting definitions.
local record RawListItem is NodeBase where self.type == "list_item"
	content: string
	blocks: {RawBlock}
end

-- A list of consecutive items of one kind: "bullet", "decimal" or "alpha".
-- Nested lists are blocks inside an item.
local record RawList is NodeBase where self.type == "list"
	kind: string
	start: integer
	content: {RawListItem}
end

-- A paragraph's source: its lines, the blank lines before them and the
-- newline after the last one.
local record RawParagraph is NodeBase where self.type == "paragraph"
	content: string
end

local record RawBlockquote is NodeBase where self.type == "blockquote"
	content: string
	-- Set by parse while collecting footnote definitions.
	blocks: {RawBlock}
end

local record RawTable is NodeBase where self.type == "table"
	headers: {string}
	alignments: {string}
	rows: {{string}}
end

-- [label]: destination "title"; parse collects these document-wide.
local record LinkDefinition is NodeBase where self.type == "link_definition"
	label: string
	destination: string
	title: string
end

local record FootnoteDefinition is NodeBase where self.type == "footnote_definition"
	identifier: string
	content: string
	content_line_offset: integer
end

local record DivFence is NodeBase where self.type == "div_fence"
	position: integer
	ending: integer
	length: integer
	attributes: string
	-- What follows the attributes on the fence line: LaTeX arguments.
	arguments: string
	-- The source line and column of the colons, set by parse_blocks.
	line: integer
	column: integer
end

-- The opening of a div that is a LaTeX environment. arguments are raw LaTeX
-- ([..]{..} as written); title is the short form, a line of Markdown that
-- becomes one mandatory argument (heading, once inlines are parsed).
local record EnvironmentBegin is NodeBase where self.type == "environment_begin"
	name: string
	overlay: string
	arguments: string
	title: string
	heading: {Inline}
end

local type RawBlock = RawHeader | RawList | RawParagraph | Blank | RawBlockquote
	| RawTable | FootnoteDefinition | LinkDefinition | DivFence | HorizontalRule | Latex | Code
	| DisplayMath | Image | SlideBreak | SlidePause | SlideNote | SlideFooter | EnvironmentBegin

--------------------
-- Parsed blocks
--------------------

local record Paragraph is NodeBase where self.type == "paragraph"
	content: {Inline}
end

local record Header is NodeBase where self.type == "header"
	id: string
	options: {string}
	overlay: string
	level: integer
	content: {Inline}
	indented: boolean
end

local record ListItem is NodeBase where self.type == "list_item"
	content: {Block}
end

local record List is NodeBase where self.type == "list"
	kind: string
	start: integer
	content: {ListItem}
end

local record Blockquote is NodeBase where self.type == "blockquote"
	content: {Block}
end

local record Table is NodeBase where self.type == "table"
	headers: {{Inline}}
	alignments: {string}
	rows: {{{Inline}}}
end

-- Lecture structure (lecture.structure).
local record SlideFrame is NodeBase where self.type == "slide_frame"
	id: string
	options: {string}
	overlay: string
	content: {Block}
	title: {Inline}
	subtitle: {Inline}
	subtitle_id: string
	footer: string
	notes: {{Block}}
end

local record LectureAnnotations is NodeBase where self.type == "lecture_annotations"
	footer: string
	notes: {{Block}}
end

local record SlideParagraph is NodeBase where self.type == "slide_paragraph"
end

local record SlideSubheading is NodeBase where self.type == "slide_subheading"
	id: string
	content: {Inline}
end

local type Block = Header | List | ListItem | Paragraph | Blank | Blockquote | Table
	| HorizontalRule | Latex | Code | DisplayMath | Image | SlideBreak
	| SlidePause | SlideNote | SlideFooter | SlideFrame | LectureAnnotations
	| SlideParagraph | SlideSubheading | EnvironmentBegin

-- Any parsed node, for traversals that treat inlines and blocks alike.
local type Any = Inline | Block

-- The AST root carries document-wide comments and parser warnings.
local record AstDocument
	{Block}
	comments: {comments.Token}
	warnings: {Issue}
end

-- The one untyped view of a node, for nodes.content.
local record ContentView
	content: string | {Any | string}
end

-- Types are exported as aliases: nested records would emit runtime tables.
local record nodes
	-- The source line a block starts on, beside the AST so node tables (and
	-- tests comparing them) stay as they are. Weak keys: it never keeps a
	-- node alive.
	source_lines: {any: integer}
	type Inline = Inline
	type RawBlock = RawBlock
	type Block = Block
	type Any = Any
	type Document = AstDocument

	type Text = Text
	type Bold = Bold
	type Italic = Italic
	type Strikethrough = Strikethrough
	type Verbatim = Verbatim
	type LatexCmd = LatexCmd
	type Citation = Citation
	type ParenCitation = ParenCitation
	type InlineMath = InlineMath
	type DisplayMath = DisplayMath
	type Link = Link
	type Footnote = Footnote
	type Literal = Literal
	type Other = Other
	type LineBreak = LineBreak
	type InlineImage = InlineImage
	type Span = Span

	type HorizontalRule = HorizontalRule
	type Latex = Latex
	type Code = Code
	type Image = Image
	type SlideBreak = SlideBreak
	type SlidePause = SlidePause
	type SlideNote = SlideNote
	type SlideFooter = SlideFooter
	type Blank = Blank

	type RawHeader = RawHeader
	type RawList = RawList
	type RawListItem = RawListItem
	type RawParagraph = RawParagraph
	type RawBlockquote = RawBlockquote
	type RawTable = RawTable
	type FootnoteDefinition = FootnoteDefinition
	type LinkDefinition = LinkDefinition
	type DivFence = DivFence
	type EnvironmentBegin = EnvironmentBegin

	type Paragraph = Paragraph
	type Header = Header
	type List = List
	type ListItem = ListItem
	type Blockquote = Blockquote
	type Table = Table
	type SlideFrame = SlideFrame
	type LectureAnnotations = LectureAnnotations
	type SlideParagraph = SlideParagraph
	type SlideSubheading = SlideSubheading
end

-- The content of any node (nil for nodes without one). A resolved footnote
-- definition yields its blocks. Only the math pass uses it, to split the
-- text of whatever inline holds a placeholder; the writer and the other
-- traversals branch on the node types instead.
function nodes.content(node: Any): string | {Any | string}
	if node is Footnote and node.blocks then
		return node.blocks
	end
	return (node as ContentView).content
end

--------------------
-- Traversal
--------------------

local NO_CHILDREN: {{Any}} = {}

-- The lists of child nodes of a parsed node, in source order (none for a
-- leaf). This is the one place that knows which nodes have children; every
-- traversal goes through it, so a new container is seen everywhere at once.
function nodes.children(node: Any): {{Any}}
	if node is Bold or node is Italic or node is Strikethrough or node is Link or node is Other
		or node is Span or node is Paragraph or node is Header or node is SlideSubheading then
		return { node.content as {Any} }
	elseif node is Blockquote or node is ListItem or node is SlideNote then
		return { node.content as {Any} }
	elseif node is List then
		return { node.content as {Any} }
	elseif node is Footnote then
		local lists: {{Any}} = {}
		if node.content then lists[#lists + 1] = node.content as {Any} end
		if node.blocks then lists[#lists + 1] = node.blocks as {Any} end
		return lists
	elseif node is EnvironmentBegin then
		return node.heading and { node.heading as {Any} } or NO_CHILDREN
	elseif node is Table then
		local lists: {{Any}} = {}
		for _, cell in ipairs(node.headers) do lists[#lists + 1] = cell as {Any} end
		for _, row in ipairs(node.rows) do
			for _, cell in ipairs(row) do lists[#lists + 1] = cell as {Any} end
		end
		return lists
	elseif node is SlideFrame then
		local lists: {{Any}} = {}
		if node.title then lists[#lists + 1] = node.title as {Any} end
		if node.subtitle then lists[#lists + 1] = node.subtitle as {Any} end
		lists[#lists + 1] = node.content as {Any}
		for _, note in ipairs(node.notes or {}) do lists[#lists + 1] = note as {Any} end
		return lists
	elseif node is LectureAnnotations then
		local lists: {{Any}} = {}
		for _, note in ipairs(node.notes) do lists[#lists + 1] = note as {Any} end
		return lists
	end
	return NO_CHILDREN
end

-- Visit every node of list and below it, in source order. When visit
-- returns false, the node's children are left out.
function nodes.walk(list: {Any}, visit: function(Any): boolean)
	for _, node in ipairs(list) do
		if visit(node) ~= false then
			for _, children in ipairs(nodes.children(node)) do nodes.walk(children, visit) end
		end
	end
end

-- Whether some node of list or below it satisfies test.
function nodes.any(list: {Any}, test: function(Any): boolean): boolean
	for _, node in ipairs(list) do
		if test(node) then return true end
		for _, children in ipairs(nodes.children(node)) do
			if nodes.any(children, test) then return true end
		end
	end
	return false
end

-- The inlines inside an inline written in place (emphasis, links, spans and
-- the like), or nil. Footnotes are left out: the passes that use this put
-- them into the tree last.
function nodes.inline_content(node: Inline): {Inline}
	if node is Bold or node is Italic or node is Strikethrough or node is Link or node is Other or node is Span then
		return node.content
	end
	return nil
end

-- Replace the elements of list, in place, by those of items.
function nodes.refill<T>(list: {T}, items: {T})
	for index = #list, 1, -1 do list[index] = nil end
	for index, item in ipairs(items) do list[index] = item end
end

--------------------
-- Constructors
--------------------

function nodes.footnote(content?: {Inline}, label?: string, repeated?: boolean): Footnote
	return { type = "footnote", content = content, label = label, repeated = repeated }
end

-- A footnote whose definition was parsed as blocks.
function nodes.footnote_blocks(blocks: {Block}, label: string): Footnote
	return { type = "footnote", blocks = blocks, label = label }
end

function nodes.footnote_definition(identifier: string, content: string): FootnoteDefinition
	return { type = "footnote_definition", identifier = identifier, content = content }
end

function nodes.link(destination: string, content: {Inline}, title?: string, kind?: string): Link
	return { type = "link", destination = destination, content = content, title = title, kind = kind or "inline" }
end

function nodes.header(level: integer, content: string): RawHeader
	local header: RawHeader = { type = "header", level = level, content = content }
	local title, text = content:match("^(.-)%s+{([^{}]+)}%s*$")
	if not title or not title:find("%S") then return header end
	local parsed = attributes.parse(text)
	if not parsed then return header end
	-- Visibility classes select the heading; all other classes and key=value
	-- pairs are frame options for a heading at slide level.
	local classes: {string} = {}
	local options: {string} = {}
	for _, class in ipairs(parsed.classes) do
		if attributes.visibility[class] then
			classes[#classes + 1] = class
		else
			options[#options + 1] = class
		end
	end
	for _, pair in ipairs(parsed.pairs) do options[#options + 1] = pair[1] .. "=" .. pair[2] end
	header.content, header.id, header.classes = title, parsed.id, classes
	header.options, header.overlay = options, parsed.overlay
	return header
end

function nodes.span(classes: {string}, overlay: string, content: {Inline}): Span
	return { type = "span", classes = classes, overlay = overlay, content = content }
end

function nodes.horizontal_rule(): HorizontalRule
	return { type = "horizontal_rule" }
end

function nodes.latex(content: string): Latex
	return { type = "latex", content = content }
end

function nodes.raw_list(kind: string, start: integer): RawList
	return { type = "list", kind = kind, start = start, content = {} }
end

function nodes.raw_list_item(content: string): RawListItem
	return { type = "list_item", content = content }
end

function nodes.code(code_type: string, content: string): Code
	return { type = "code", code_type = code_type, content = content }
end

function nodes.blockquote(content: string): RawBlockquote
	return { type = "blockquote", content = content }
end

function nodes.table(headers: {string}, alignments: {string}, rows: {{string}}): RawTable
	return { type = "table", headers = headers, alignments = alignments, rows = rows }
end

nodes.source_lines = setmetatable({} as {any: integer}, { __mode = "k" } as metatable<{any: integer}>)

function nodes.raw_paragraph(content: string): RawParagraph
	return { type = "paragraph", content = content }
end

function nodes.paragraph(content: {Inline}): Paragraph
	return { type = "paragraph", content = content }
end

function nodes.blank(content: string): Blank
	return { type = "blank", content = content }
end

function nodes.other(content: {Inline}): Other
	return { type = "other", content = content }
end

function nodes.paren_citation(content: {string}, locator?: string): ParenCitation
	return { type = "paren_citation", content = content, locator = locator }
end

function nodes.citation(content: string): Citation
	return { type = "citation", content = content }
end

function nodes.verbatim(content: string): Verbatim
	return { type = "verbatim", content = content }
end

function nodes.inline_math(content: string): InlineMath
	return { type = "inline_math", content = content }
end

function nodes.display_math(content: string): DisplayMath
	return { type = "display_math", content = content }
end

function nodes.latex_cmd(content: string): LatexCmd
	return { type = "latex_cmd", content = content }
end

function nodes.italic(content: {Inline}): Italic
	return { type = "italic", content = content }
end

function nodes.bold(content: {Inline}): Bold
	return { type = "bold", content = content }
end

function nodes.strikethrough(content: {Inline}): Strikethrough
	return { type = "strikethrough", content = content }
end

function nodes.text(content: string): Text
	return { type = "text", content = content }
end

function nodes.line_break(): LineBreak
	return { type = "line_break" }
end

function nodes.inline_image(path: string, size?: string): InlineImage
	return { type = "inline_image", path = path, size = size or "" }
end

function nodes.literal(content: string): Literal
	return { type = "literal", content = content }
end

return nodes
