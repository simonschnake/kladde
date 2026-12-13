local attributes = require("kladde.attributes")
local comments = require("kladde.comments")
local links = require("kladde.links")
local nodes = require("kladde.nodes")
local positions = require("kladde.positions")
local type Config = require("kladde.default_config")

local type Block = nodes.Block
local type Inline = nodes.Inline
local type Document = nodes.Document
local type CommentToken = comments.Token

-- Output is collected in a buffer and joined once; growing one string by
-- concatenation would copy it on every write.
-- The output being written, and what writing it collects:
-- - marks: the source ranges of the blocks marked so far, in emission order
--   (see mark); nil where nothing is marked (notes and footnotes).
-- - notes: while a table is written, the footnotes of its cells (see
--   write_table); nil elsewhere.
local record Buffer
	parts: {string}
	marks: {positions.Range}
	notes: {nodes.Footnote}
end

-- A buffer for nested blocks, written separately and then emitted into out.
local function inner(out: Buffer): Buffer
	return { parts = {}, marks = out.marks, notes = out.notes }
end

local function emit(out: Buffer, ...: string)
	for index = 1, select("#", ...) do
		out.parts[#out.parts + 1] = select(index, ...)
	end
end

-- Mark the start of each mapped block until whitespace and comments
-- have been restored. Index the source ranges in emission order.
local function mark(out: Buffer, node: Block, kind: string)
	local range = out.marks and positions.ranges[node]
	if range then
		out.marks[#out.marks + 1] = range
		emit(out, "\1" .. tostring(#out.marks) .. kind .. "\2")
	end
end

local MARKER = "\1(%d+)([pf]?)\2"
local KINDS: {string: integer} = { [""] = 0, p = 1, f = 2 }
local find_marker = string.find as function(string, string, integer): integer, integer, string, string

-- text without the markers at its end, and those markers.
local function split_trailing_markers(text: string): string, string
	local cut = #text + 1
	while true do
		local start = text:sub(1, cut - 1):find("\1%d+[pf]?\2$")
		if not start then break end
		cut = start
	end
	return text:sub(1, cut - 1), text:sub(cut)
end

-- Remove the spaces after the buffer's last newline, if only spaces and
-- markers follow it. Only the parts back to the last visible character are
-- joined: a marker is always one part (see write_block), so this tail holds
-- whole markers, and its end decides as the whole buffer would.
local function remove_trailing_indent(out: Buffer): boolean
	local parts = out.parts
	local first = #parts + 1
	local body, markers: string, string
	repeat
		first = first - 1
		body, markers = split_trailing_markers(table.concat(parts, "", math.max(first, 1)))
	until first <= 1 or body:find("[^ \t]")
	first = math.max(first, 1)
	local trimmed, removed = body:gsub("\n[ \t]+$", "\n")
	if removed == 0 then return false end
	for index = #parts, first + 1, -1 do parts[index] = nil end
	parts[first] = trimmed .. markers
	return true
end

-- Without the newline every block starts with, after any leading markers.
local function drop_first_newline(text: string): string
	local prefix = 0
	while true do
		local _, finish = text:find("^\1%d+[pf]?\2", prefix + 1)
		if not finish then break end
		prefix = finish
	end
	return text:sub(1, prefix) .. text:sub(prefix + 2)
end

-- The text without its markers, and the map from its lines to source
-- ranges: { tex line, source line, kind, column, end line, end column } in order, where kind is 1 for a
-- paragraph and 2 for the end of a slide frame (see MARKER). A block
-- starts on the line of its first visible character.
local function source_map(text: string, ranges: {positions.Range}): string, {{integer}}
	local parts: {string} = {}
	local map: {{integer}} = {}
	local line, position = 1, 1
	while true do
		local start, finish, number, kind = find_marker(text, MARKER, position)
		if not start then break end
		local before = text:sub(position, start - 1)
		parts[#parts + 1] = before
		local _, newlines = before:gsub("\n", "")
		line = line + newlines
		-- Skip the space and further markers before the block's text.
		local cursor, skipped = finish + 1, 0
		while true do
			local space = text:match("^%s*", cursor)
			local _, count = space:gsub("\n", "")
			skipped, cursor = skipped + count, cursor + #space
			local _, marker_end = text:find("^\1%d+[pf]?\2", cursor)
			if not marker_end then break end
			cursor = marker_end + 1
		end
		local range = ranges[math.tointeger(tonumber(number))]
		map[#map + 1] = { line + skipped, range.start.line, KINDS[kind],
			range.start.column, range.finish.line, range.finish.column }
		position = finish + 1
	end
	parts[#parts + 1] = text:sub(position)
	return table.concat(parts), map
end

-- Estimate displayed text from inline nodes, excluding Markdown formatting.
-- TeX commands/math are deliberately conservative: their source length is only
-- an approximation of their typeset width. Footnotes in a cell count as well.
-- A comment shows nothing, so its placeholder counts for nothing.
local function text_length(text: string): integer
	local _, count = comments.strip(text):gsub("[^\128-\191]", "")
	return count
end

-- The text length of inlines (a table cell) or blocks (a footnote in one).
-- Tables inside count as nothing, as do images, rules and code blocks, whose
-- code in a footnote is inline anyway (see parse).
local TEXT_NODES: {string: boolean} = { text = true, verbatim = true, latex_cmd = true, citation = true,
	inline_math = true, display_math = true, literal = true, blank = true, latex = true }

local function cell_length(list: {nodes.Any}): integer
	local length = 0
	nodes.walk(list, function(node: nodes.Any): boolean
		if TEXT_NODES[node.type] then
			length = length + text_length((node as nodes.Text).content)
		elseif node is nodes.ParenCitation then
			for _, key in ipairs(node.content) do length = length + text_length(key) end
		end
		return not (node is nodes.Table)
	end)
	return length
end

local COLUMN_LETTERS: {string: string} = { left = "l", default = "l", center = "c", right = "r" }

-- The column specification of a tabulary (see write_table). A column whose
-- cells are all short is l, c or r: it never wraps. The others are L, C or R:
-- tabulary sets them at their natural width while the table fits the line
-- and shares the line width among them, wrapping, when it would not. Without
-- such a column, every column is flexible, so a wide table still fits.
local function table_columns(ast: nodes.Table): string
	local count = #ast.alignments
	local compact: {boolean} = {}
	local text_columns = 0
	for index = 1, count do
		local maximum = cell_length(ast.headers[index] or {})
		local total = maximum
		for _, row in ipairs(ast.rows) do
			local length = cell_length(row[index] or {})
			maximum = math.max(maximum, length)
			total = total + length
		end
		compact[index] = maximum <= 18 and total / (#ast.rows + 1) <= 10
		if not compact[index] then text_columns = text_columns + 1 end
	end

	local columns: {string} = {}
	for index, align in ipairs(ast.alignments) do
		local letter = COLUMN_LETTERS[align] or "l"
		columns[index] = (compact[index] and text_columns > 0) and letter or letter:upper()
	end
	return "@{}" .. table.concat(columns) .. "@{}"
end

-- Writes into a fresh buffer: inner(out), or { parts = {} } for unmarked blocks.
local write_blocks: function(ast: {Block}, config: Config, out: Buffer, nested: boolean, comment_tokens?: {CommentToken}): string

-- In ordinary prose an ampersand is a LaTeX alignment character, a percent
-- sign would start a TeX comment that swallows the rest of the line, closing
-- braces included, and an underscore that is not emphasis (snake_case) is a
-- subscript outside math. A hash is reserved for macro parameters. Escape
-- these characters in text nodes; Markdown comments are written as <!-- -->.
local function write_text(text: string): string
	return (text:gsub("[&%%_#]", "\\%0"))
end

-- Inline code is literal text inside a TeX argument. Escape in one pass so
-- generated commands are not escaped again. Raw LaTeX has its own AST nodes.
local INLINE_CODE_ESCAPES: {string: string} = {
	["\\"] = "\\textbackslash{}",
	["^"] = "\\textasciicircum{}",
	["~"] = "\\textasciitilde{}",
	-- Only spans of several backticks contain one; TeX would print a quote.
	["`"] = "\\textasciigrave{}",
	-- babel shorthands (ngerman) make a straight double quote active.
	['"'] = "\\textquotedbl{}",
}

local function write_inline_code(text: string): string
	return (text:gsub("[\\%%{}#&_$^~`\"]", function(character: string): string
		return INLINE_CODE_ESCAPES[character] or "\\" .. character
	end))
end

-- Slide annotations are written on one line.
local function write_annotation(text: string): string
	return write_inline_code((text:gsub("%s+", " ")))
end

local function has_verbatim(blocks: {Block}): boolean
	return nodes.any(blocks, function(node: nodes.Any): boolean
		return node is nodes.Code or (node is nodes.Latex and node.content:find("\\begin{verbatim", 1, true) ~= nil)
	end)
end

--------------------
-- One writer per node type
--------------------

local write_inline: function(node: Inline, out: Buffer, config: Config)
local write_block: function(node: Block, out: Buffer, config: Config)

local function walk_nodes(list: {Inline}, out: Buffer, config: Config)
	for _, node in ipairs(list) do
		write_inline(node, out, config)
	end
end

-- Wrap inline content in a TeX command.
local function wrap(command: string, content: {Inline}, out: Buffer, config: Config)
	emit(out, command, "{")
	walk_nodes(content, out, config)
	emit(out, "}")
end

local function write_header(ast: nodes.Header, out: Buffer, config: Config)
	-- Deeper headers than configured use the deepest configured command.
	local level = math.min(ast.level, #config.header)
	emit(out, "\n\\", config.header[level], "{")
	walk_nodes(ast.content, out, config)
	emit(out, "}")
	if ast.attr and ast.attr.id then emit(out, "\\label{", ast.attr.id, "}") end
end

-- Alignment is t unless the heading chose one; fragile when code needs it.
local ALIGNMENTS: {string: boolean} = { t = true, c = true, b = true }

-- A note's blocks, without the blank lines around them.
local function write_note(blocks: {Block}, config: Config): string
	local text = write_blocks(blocks, config, { parts = {} }, true)
	return (text:match("^%s*(.-)%s*$"))
end

-- The frame options a heading's attributes give: every class that selects
-- nothing, then the key=value pairs (see LATEX-MAPPING.md).
local function frame_options(attr: attributes.Attributes): {string}
	local options: {string} = {}
	for _, class in ipairs(attr and attr.classes or {}) do
		if not attributes.visibility[class] then options[#options + 1] = class end
	end
	for _, pair in ipairs(attr and attr.pairs or {}) do options[#options + 1] = pair[1] .. "=" .. pair[2] end
	return options
end

local function write_slide_frame(ast: nodes.SlideFrame, out: Buffer, config: Config)
	local given = frame_options(ast.attr)
	local options: {string} = {}
	local aligned, fragile = false, false
	for _, option in ipairs(given) do
		if ALIGNMENTS[option] then aligned = true end
		if option == "fragile" then fragile = true end
	end
	if not aligned then options[1] = "t" end
	for _, option in ipairs(given) do options[#options + 1] = option end
	if not fragile and has_verbatim(ast.content) then options[#options + 1] = "fragile" end
	local id = ast.attr and ast.attr.id
	if id then options[#options + 1] = "label=" .. id end
	emit(out, "\n\\begin{frame}", attributes.overlay(ast.attr and ast.attr.overlay), "[", table.concat(options, ","), "]\n")
	if ast.title then
		emit(out, "\\frametitle{")
		walk_nodes(ast.title, out, config)
		emit(out, "}\n")
	end
	if ast.subtitle then
		emit(out, "\\framesubtitle{")
		walk_nodes(ast.subtitle, out, config)
		emit(out, "}\n")
		if ast.subtitle_id then emit(out, "\\phantomsection\\label{", ast.subtitle_id, "}\n") end
	end
	if ast.footer then
		emit(out, "\\SlideFooter{", write_annotation(ast.footer), "}\n")
	end
	if ast.notes and #ast.notes > 0 then
		local notes: {string} = {}
		for _, note in ipairs(ast.notes) do
			notes[#notes + 1] = write_note(note, config)
		end
		emit(out, "\\note{", table.concat(notes, "\\par\n"), "}\n")
	end
	emit(out, write_blocks(ast.content, config, inner(out), true))
	-- beamer reads a frame's body as an argument: an error in it shows at
	-- \end{frame}, which the map gives the slide's line.
	mark(out, ast, "f")
	emit(out, "\n\\end{frame}\n")
end

local function write_slide_subheading(ast: nodes.SlideSubheading, out: Buffer, config: Config)
	emit(out, "\n\\KladdeSubtitle{")
	walk_nodes(ast.content, out, config)
	emit(out, "}")
	if ast.id then emit(out, "\\phantomsection\\label{", ast.id, "}") end
	emit(out, "\\par\n")
end

-- [text]{.a .b on=2-} is \a<2->{\b<2->{text}}.
local function write_span(ast: nodes.Span, out: Buffer, config: Config)
	local overlay = config.profile == "slides" and attributes.overlay(ast.overlay) or ""
	for _, class in ipairs(ast.classes) do emit(out, "\\", class, overlay, "{") end
	walk_nodes(ast.content, out, config)
	emit(out, string.rep("}", #ast.classes))
end

local function write_code(ast: nodes.Code, out: Buffer, config: Config)
	if config.code == "listings" then
		local language = ast.code_type and ast.code_type:match("^[%w+#_-]+") or nil
		emit(out, "\n\\begin{lstlisting}", language and ("[language=" .. language .. "]") or "", "\n",
			ast.content, "\\end{lstlisting}")
	else
		emit(out, "\n\\begin{verbatim}\n", ast.content, "\\end{verbatim}")
	end
end

local function write_lecture_annotations(ast: nodes.LectureAnnotations, out: Buffer, config: Config)
	if ast.footer then
		emit(out, "\n\\KladdeHandoutFooter{", write_annotation(ast.footer), "}\n")
	end
	for _, note in ipairs(ast.notes) do
		emit(out, "\n\\begin{KladdeHandoutNote}", write_note(note, config), "\\end{KladdeHandoutNote}\n")
	end
end

-- A size as adjustbox keys, each ending in a comma: percentages are of
-- \linewidth for a width and \textheight for a height; with both, the
-- image keeps its aspect ratio and fits inside them.
local function size_keys(size: attributes.Size): string
	local function dimension(value: string, relative_to: string): string
		local percent = value:match("^(%d*%.?%d+)%%$")
		if not percent then return value end
		return (string.format("%.4f", tonumber(percent) / 100):gsub("0+$", ""):gsub("%.$", "")) .. relative_to
	end
	local keys = ""
	if size.width then keys = keys .. "width=" .. dimension(size.width, "\\linewidth") .. "," end
	if size.height then keys = keys .. "height=" .. dimension(size.height, "\\textheight") .. "," end
	if size.width and size.height then keys = keys .. "keepaspectratio," end
	return keys
end

-- The description of an image as the value of graphicx's alt key, which
-- tagged PDF uses: every TeX special character escaped, inside braces.
local ALT_ESCAPES: {string: string} = {
	["\\"] = "\\textbackslash{}", ["{"] = "\\{", ["}"] = "\\}", ["~"] = "\\textasciitilde{}",
	["^"] = "\\textasciicircum{}",
}

local function alt_key(alt: string): string
	if not alt then return "" end
	return "[alt={" .. alt:gsub("[\\{}$&#%%_~^]", function(character: string): string
		return ALT_ESCAPES[character] or "\\" .. character
	end) .. "}]"
end

-- An image block starts on a line of its own; an inline image does not.
local function write_image(ast: nodes.Image | nodes.InlineImage, out: Buffer)
	emit(out, ast is nodes.Image and "\n" or "", "\\adjustbox{", size_keys({ width = ast.width, height = ast.height }),
		"max width=\\linewidth}{\\includegraphics", alt_key(ast.alt), "{", ast.path, "}}")
end

-- A div (divs.select): what its kind means in LaTeX, around its content.
-- The source map marks its opening fence (write_block) and, where LaTeX
-- closes it, its closing fence.
local function write_div(div: nodes.Div, out: Buffer, config: Config)
	local slides = config.profile == "slides"
	local kind = div.kind
	if kind == "environment" then
		emit(out, "\n\\begin{", div.name, "}", attributes.overlay(div.overlay), div.arguments)
		if div.heading then
			emit(out, "{")
			walk_nodes(div.heading, out, config)
			emit(out, "}")
		end
	elseif kind == "columns" then
		-- In a script the columns follow each other.
		if slides then emit(out, "\n\\begin{KladdeColumns}", div.arguments) end
	elseif kind == "column" then
		if slides and div.arguments ~= "" then
			emit(out, "\n\\begin{column}", div.arguments)
		elseif slides and div.count then
			emit(out, "\n\\begin{column}{\\KladdeColumnWidth{", tostring(div.count), "}}")
		else
			emit(out, "\n\\par")
		end
	elseif kind == "figure" then
		emit(out, "\n\\begin{KladdeFigure}\n\\begin{adjustbox}{",
			size_keys({ width = div.width, height = div.height }), "max width=\\linewidth}")
	elseif kind == "caption" then
		emit(out, "\n\\end{adjustbox}\\par")
	end
	for _, child in ipairs(div.content) do write_block(child, out, config) end
	mark(out, div.closing as Block, "")
	if kind == "environment" then
		emit(out, "\n\\end{", div.name, "}")
	elseif kind == "columns" then
		if slides then emit(out, "\n\\end{KladdeColumns}") end
	elseif kind == "column" then
		emit(out, slides and "\n\\end{column}" or "\n\\par")
	elseif kind == "figure" then
		if not div.caption then emit(out, "\n\\end{adjustbox}") end
		emit(out, "\n\\end{KladdeFigure}")
	end
end

local function write_list(ast: nodes.List, out: Buffer, config: Config)
	local environment = ast.kind == "bullet" and "itemize" or "enumerate"
	emit(out, "\n\\begin{", environment, "}")
	if ast.kind ~= "bullet" then
		local counter = "\\csname @enumctr\\endcsname"
		if ast.kind == "alpha" then emit(out, "\n\\KladdeAlphaItems") end
		if ast.start and ast.start ~= 1 then
			emit(out, "\n\\setcounter{", counter, "}{", tostring(ast.start - 1), "}")
		end
	end
	for _, item in ipairs(ast.content) do
		-- The next \item or \end starts on a new line anyway.
		local text = write_blocks(item.content, config, inner(out), true):gsub("%s+$", "")
		-- A label for a task; otherwise \relax keeps a leading [ from being one.
		local label = item.task and (item.task == "open" and "[\\KladdeTaskOpen]" or "[\\KladdeTaskDone]")
			or (text:gsub("\1%d+[pf]?\2", ""):match("^%s*%[") and "\\relax" or "")
		emit(out, "\n\\item", label, " ", text)
	end
	emit(out, "\n\\end{", environment, "}")
end

local function write_blockquote(ast: nodes.Blockquote, out: Buffer, config: Config)
	emit(out, "\n\\begin{quote}\n", write_blocks(ast.content, config, inner(out), true), "\n\\end{quote}")
end

local write_footnote_text: function(ast: nodes.Footnote, out: Buffer, config: Config)

-- tabulary sets the cells twice, the first time in a box where footnote
-- text is lost, so a cell holds only \footnotemark and the texts follow the
-- table. The cells are written through a view of out that collects them.
local function write_table(ast: nodes.Table, out: Buffer, config: Config)
	local notes: {nodes.Footnote} = {}
	local cells: Buffer = { parts = out.parts, marks = out.marks, notes = notes }
	-- At most the line width; KladdeTable places it (kladde.sty).
	emit(out, "\n\\begin{KladdeTable}\n\\begin{tabulary}{\\linewidth}{", table_columns(ast), "}\n\\toprule\n")
	for index = 1, #ast.alignments do
		if index > 1 then emit(out, " & ") end
		if ast.headers[index] then walk_nodes(ast.headers[index], cells, config) end
	end
	emit(out, " \\\\\n\\midrule")

	for _, row in ipairs(ast.rows) do
		emit(out, "\n")
		for index = 1, #ast.alignments do
			if index > 1 then emit(out, " & ") end
			if row[index] then walk_nodes(row[index], cells, config) end
		end
		emit(out, " \\\\")
	end

	emit(out, "\n\\bottomrule\n\\end{tabulary}\n\\par")
	-- Each \footnotemark stepped the counter; step through the same numbers.
	if #notes > 0 then emit(out, "\n\\addtocounter{footnote}{-", tostring(#notes), "}") end
	for _, note in ipairs(notes) do
		emit(out, "\n\\stepcounter{footnote}\\footnotetext{")
		write_footnote_text(note, out, config)
		emit(out, "}")
	end
	emit(out, "\n\\end{KladdeTable}")
end

-- [@a; @b] cites both keys at once. A prefix, locator or - on a citation
-- needs its own notes: one citation takes them as optional arguments, with
-- * to leave out the author; several use biblatex's multicite command
-- (\parencites[see][p. 3]{a}[p. 5]{b}), which has no starred form.
local function write_paren_citation(ast: nodes.ParenCitation, out: Buffer, config: Config)
	local plain = true
	for _, item in ipairs(ast.items) do
		if item.prefix or item.locator or item.suppress_author then plain = false end
	end
	if plain then
		emit(out, "\\", config.paren_citation, "{", table.concat(ast.content, ", "), "}")
		return
	end
	local single = #ast.items == 1
	emit(out, "\\", config.paren_citation, single and (ast.items[1].suppress_author and "*" or "") or "s")
	for _, item in ipairs(ast.items) do
		local prefix, locator = item.prefix and write_text(item.prefix), item.locator and write_text(item.locator)
		if prefix then emit(out, "[", prefix, "][", locator or "", "]")
		elseif locator then emit(out, "[", locator, "]") end
		emit(out, "{", item.key, "}")
	end
end

local function write_link(ast: nodes.Link, out: Buffer, config: Config)
	local destination = ast.destination
	if destination:match("^[%a][%w+.-]*:") then
		destination = destination:gsub(" ", "%%20")
	end
	if ast.kind == "autolink" then
		emit(out, "\\url{", links.tex_destination(destination), "}")
		return
	end
	if destination:sub(1, 1) == "#" and #destination > 1 then
		emit(out, "\\hyperref[", links.tex_destination(destination:sub(2)), "]{")
	else
		emit(out, "\\href{", links.tex_destination(destination), "}{")
	end
	if ast.kind == "email" then
		emit(out, "\\nolinkurl{", links.tex_destination(ast.destination:sub(8)), "}")
	else
		walk_nodes(ast.content, out, config)
	end
	emit(out, "}")
end

write_footnote_text = function(ast: nodes.Footnote, out: Buffer, config: Config)
	if ast.label then emit(out, "\\label{", ast.label, "}") end
	if ast.inline then
		walk_nodes(ast.content, out, config)
	else
		emit(out, write_blocks(ast.blocks, config, { parts = {} }, true))
	end
end

local function write_footnote(ast: nodes.Footnote, out: Buffer, config: Config)
	if ast.repeated then
		emit(out, "\\footref{", ast.label, "}")
	elseif out.notes then
		out.notes[#out.notes + 1] = ast
		emit(out, "\\footnotemark{}")
	else
		emit(out, "\\footnote{")
		write_footnote_text(ast, out, config)
		emit(out, "}")
	end
end

local LITERAL_ESCAPES: {string: string} = {
	["\\"] = "\\textbackslash{}", ["^"] = "\\textasciicircum{}", ["~"] = "\\textasciitilde{}",
	-- TeX's ligatures would print a quote.
	["`"] = "\\textasciigrave{}",
	-- A no-break space from &nbsp; or &#160;.
	["\u{A0}"] = "~",
}

local function write_literal(ast: nodes.Literal, out: Buffer)
	emit(out, LITERAL_ESCAPES[ast.content] or (ast.content:gsub("[%%{}#&_$]", "\\%0")))
end

local function write_display_math(ast: nodes.DisplayMath, out: Buffer)
	-- Display math starts on its own line, without the indentation before it.
	if not remove_trailing_indent(out) then emit(out, "\n") end
	emit(out, "\\[", ast.content, "\\]")
end

write_inline = function(node: Inline, out: Buffer, config: Config)
	if node is nodes.Text then emit(out, write_text(node.content))
	elseif node is nodes.Bold then wrap("\\textbf", node.content, out, config)
	elseif node is nodes.Italic then wrap("\\emph", node.content, out, config)
	elseif node is nodes.Strikethrough then wrap("\\sout", node.content, out, config)
	elseif node is nodes.Verbatim then emit(out, "\\texttt{", write_inline_code(node.content), "}")
	elseif node is nodes.LatexCmd then emit(out, node.content)
	elseif node is nodes.InlineMath then emit(out, node.content)
	elseif node is nodes.Citation then emit(out, "\\", config.citation, "{", node.content, "}")
	elseif node is nodes.ParenCitation then write_paren_citation(node, out, config)
	elseif node is nodes.DisplayMath then write_display_math(node, out)
	elseif node is nodes.Link then write_link(node, out, config)
	elseif node is nodes.Footnote then write_footnote(node, out, config)
	elseif node is nodes.Literal then write_literal(node, out)
	elseif node is nodes.Other then walk_nodes(node.content, out, config)
	elseif node is nodes.LineBreak then emit(out, "\\\\\n")
	elseif node is nodes.InlineImage then write_image(node, out)
	elseif node is nodes.Span then write_span(node, out, config)
	end
end

-- slide_break, slide_note and slide_footer are consumed by lecture.structure,
-- and list items are written by their list.
write_block = function(node: Block, out: Buffer, config: Config)
	mark(out, node, node is nodes.Paragraph and "p" or "")
	if node is nodes.Paragraph then walk_nodes(node.content, out, config)
	elseif node is nodes.Blank then emit(out, node.content)
	elseif node is nodes.Header then write_header(node, out, config)
	elseif node is nodes.List then write_list(node, out, config)
	elseif node is nodes.Blockquote then write_blockquote(node, out, config)
	elseif node is nodes.Table then write_table(node, out, config)
	elseif node is nodes.Latex then emit(out, "\n", node.content)
	elseif node is nodes.Code then write_code(node, out, config)
	elseif node is nodes.Div then write_div(node, out, config)
	elseif node is nodes.DisplayMath then write_display_math(node, out)
	elseif node is nodes.Image then write_image(node, out)
	elseif node is nodes.HorizontalRule then
		emit(out, "\n\\KladdeRule")
	elseif node is nodes.SlideFrame then write_slide_frame(node, out, config)
	elseif node is nodes.SlidePause then emit(out, "\n\\par\\pause\n")
	elseif node is nodes.SlideParagraph then emit(out, "\n\\par\n")
	elseif node is nodes.SlideSubheading then write_slide_subheading(node, out, config)
	elseif node is nodes.LectureAnnotations then write_lecture_annotations(node, out, config)
	else
		error("Unknown type: " .. node.type)
	end
end

local function is_link(node: nodes.Any): boolean
	return node is nodes.Link
end

write_blocks = function(ast: {Block}, config: Config, out: Buffer, nested: boolean, comment_tokens?: {CommentToken}): string
	for _, node in ipairs(ast) do
		write_block(node, out, config)
	end

	-- Every block starts with a newline; drop the one before the first block.
	local result = comments.restore(drop_first_newline(table.concat(out.parts)), comment_tokens)
	if not nested and nodes.any(ast, is_link) then
		result = "\\ifcsname hyper@normalise\\endcsname\\else\\PackageError{kladde}{Markdown links require hyperref}{Load \\string\\usepackage{hyperref} in the document preamble.}\\fi\n" .. result
	end
	return result
end

-- The TeX for a document and, for the top level, its source map (see
-- source_map): which TeX line starts the block from which source line.
local function write(ast: Document, config: Config, nested?: boolean): string, {{integer}}
	local ranges: {positions.Range} = {}
	local result = write_blocks(ast, config, { parts = {}, marks = not nested and ranges or nil }, nested, ast.comments)
	return source_map(result, ranges)
end

return write
