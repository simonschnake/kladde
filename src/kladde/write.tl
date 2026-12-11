--[[
elements:
- header
- horizontal_rule
- latex environment
- list
- code
- paragraph, blank
- other (an inline group)
- citation
- verbatim
- inline_math
- display_math
- latex_cmd
- italic
- bold
- text
--]]

local attributes = require("kladde.attributes")
local comments = require("kladde.comments")
local links = require("kladde.links")
local nodes = require("kladde.nodes")
local type Config = require("kladde.default_config")

local type Block = nodes.Block
local type Inline = nodes.Inline
local type Document = nodes.Document
local type CommentToken = comments.Token

-- Output is collected in a buffer and joined once; growing one string by
-- concatenation would copy it on every write.
local record Buffer
	parts: {string}
end

local function emit(out: Buffer, ...: string)
	for index = 1, select("#", ...) do
		out.parts[#out.parts + 1] = select(index, ...)
	end
end

-- Source line markers: while the top-level document is written, every block
-- with a source line starts with "\1<line>\2". write takes them out again and
-- returns where they were (see source_map), so the map survives everything
-- that changes the text afterwards, such as restoring comments. Notes and
-- footnotes, whose text is trimmed, get none.
local marking = false

-- After the number, "p" marks a paragraph, whose TeX keeps its source lines,
-- and "f" the end of a slide frame.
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
-- lines: { tex line, source line, kind } in order, where kind is 1 for a
-- paragraph and 2 for the end of a slide frame (see MARKER). A block
-- starts on the line of its first visible character.
local function source_map(text: string): string, {{integer}}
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
		map[#map + 1] = { line + skipped, math.tointeger(tonumber(number)), KINDS[kind] }
		position = finish + 1
	end
	parts[#parts + 1] = text:sub(position)
	return table.concat(parts), map
end

-- Write without markers (notes and footnotes).
local function unmarked<T>(fn: function(): T): T
	local saved = marking
	marking = false
	local result = fn()
	marking = saved
	return result
end

-- Estimate displayed text from inline nodes, excluding Markdown formatting.
-- TeX commands/math are deliberately conservative: their source length is only
-- an approximation of their typeset width. Footnotes in a cell count as well.
-- A comment shows nothing, so its placeholder counts for nothing.
local function text_length(text: string): integer
	local _, count = comments.strip(text):gsub("[^\128-\191]", "")
	return count
end

local inline_length: function(Inline): integer
local block_length: function(Block): integer

local function cell_length(list: {Inline}): integer
	local length = 0
	for _, node in ipairs(list) do length = length + inline_length(node) end
	return length
end

local function blocks_length(list: {Block}): integer
	local length = 0
	for _, node in ipairs(list) do length = length + block_length(node) end
	return length
end

inline_length = function(node: Inline): integer
	if node is nodes.Text then return text_length(node.content)
	elseif node is nodes.Verbatim then return text_length(node.content)
	elseif node is nodes.LatexCmd then return text_length(node.content)
	elseif node is nodes.Citation then return text_length(node.content)
	elseif node is nodes.InlineMath then return text_length(node.content)
	elseif node is nodes.DisplayMath then return text_length(node.content)
	elseif node is nodes.Literal then return text_length(node.content)
	elseif node is nodes.Bold then return cell_length(node.content)
	elseif node is nodes.Italic then return cell_length(node.content)
	elseif node is nodes.Strikethrough then return cell_length(node.content)
	elseif node is nodes.Link then return cell_length(node.content)
	elseif node is nodes.Other then return cell_length(node.content)
	elseif node is nodes.Span then return cell_length(node.content)
	elseif node is nodes.ParenCitation then
		local length = 0
		for _, key in ipairs(node.content) do length = length + text_length(key) end
		return length
	elseif node is nodes.Footnote then
		if node.blocks then return blocks_length(node.blocks) end
		return node.content and cell_length(node.content) or 0
	end
	-- Line breaks and images have no text.
	return 0
end

block_length = function(node: Block): integer
	if node is nodes.Paragraph then return cell_length(node.content)
	elseif node is nodes.Header then return cell_length(node.content)
	elseif node is nodes.Blank then return text_length(node.content)
	elseif node is nodes.Latex then return text_length(node.content)
	elseif node is nodes.DisplayMath then return text_length(node.content)
	elseif node is nodes.Blockquote then return blocks_length(node.content)
	elseif node is nodes.List then
		local length = 0
		for _, item in ipairs(node.content) do length = length + blocks_length(item.content) end
		return length
	end
	-- Tables, images and rules count as nothing. The footnotes this measures
	-- hold no slide nodes, and their code is inline (see parse).
	return 0
end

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
		columns[index] = (compact[index] and text_columns > 0) and align or align:upper()
	end
	return "@{}" .. table.concat(columns) .. "@{}"
end

local write_blocks: function(ast: {Block}, config: Config, nested: boolean, comment_tokens?: {CommentToken}): string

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
	for _, node in ipairs(blocks) do
		if node is nodes.Code
			or (node is nodes.Latex and node.content:find("\\begin{verbatim", 1, true))
			or (node is nodes.Blockquote and has_verbatim(node.content))
			or (node is nodes.ListItem and has_verbatim(node.content)) then
			return true
		end
		if node is nodes.List then
			for _, item in ipairs(node.content) do
				if has_verbatim(item.content) then return true end
			end
		end
	end
	return false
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
	if ast.id then emit(out, "\\label{", ast.id, "}") end
end

-- Alignment is t unless the heading chose one; fragile when code needs it.
local ALIGNMENTS: {string: boolean} = { t = true, c = true, b = true }

-- A note's blocks, without the blank lines around them.
local function write_note(blocks: {Block}, config: Config): string
	local text = unmarked(function(): string return write_blocks(blocks, config, true) end)
	return (text:match("^%s*(.-)%s*$"))
end

local function write_slide_frame(ast: nodes.SlideFrame, out: Buffer, config: Config)
	local options: {string} = {}
	local aligned, fragile = false, false
	for _, option in ipairs(ast.options or {}) do
		if ALIGNMENTS[option] then aligned = true end
		if option == "fragile" then fragile = true end
	end
	if not aligned then options[1] = "t" end
	for _, option in ipairs(ast.options or {}) do options[#options + 1] = option end
	if not fragile and has_verbatim(ast.content) then options[#options + 1] = "fragile" end
	if ast.id then options[#options + 1] = "label=" .. ast.id end
	emit(out, "\n\\begin{frame}", attributes.overlay(ast.overlay), "[", table.concat(options, ","), "]\n")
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
	emit(out, write_blocks(ast.content, config, true))
	-- beamer reads a frame's body as an argument: an error in it shows at
	-- \end{frame}, which the map gives the slide's line.
	local line = marking and nodes.source_lines[ast]
	if line then emit(out, "\1" .. tostring(line) .. "f\2") end
	emit(out, "\n\\end{frame}\n")
end

local function write_slide_subheading(ast: nodes.SlideSubheading, out: Buffer, config: Config)
	emit(out, "\n\\par\\medskip\\noindent\\textbf{")
	walk_nodes(ast.content, out, config)
	emit(out, "}")
	if ast.id then emit(out, "\\phantomsection\\label{", ast.id, "}") end
	emit(out, "\\par\n")
end

local function write_environment_begin(ast: nodes.EnvironmentBegin, out: Buffer, config: Config)
	emit(out, "\n\\begin{", ast.name, "}", attributes.overlay(ast.overlay), ast.arguments)
	if ast.heading then
		emit(out, "{")
		walk_nodes(ast.heading, out, config)
		emit(out, "}")
	end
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
		emit(out, "\n\\par\\noindent{\\small ", write_annotation(ast.footer), "}\\par\n")
	end
	for _, note in ipairs(ast.notes) do
		emit(out, "\n\\par\\noindent\\textbf{Vortragsnotiz:} ", write_note(note, config), "\\par\n")
	end
end

local function write_image(ast: nodes.Image, out: Buffer)
	emit(out, "\n\\adjustbox{", ast.size, "max width=\\linewidth}{\\includegraphics{", ast.path, "}}")
end

local function write_inline_image(ast: nodes.InlineImage, out: Buffer)
	emit(out, "\\adjustbox{", ast.size, "max width=\\linewidth}{\\includegraphics{", ast.path, "}}")
end

local function write_list(ast: nodes.List, out: Buffer, config: Config)
	local environment = ast.kind == "bullet" and "itemize" or "enumerate"
	emit(out, "\n\\begin{", environment, "}")
	if ast.kind ~= "bullet" then
		local counter = "\\csname @enumctr\\endcsname"
		if ast.kind == "alpha" then
			-- Capture the counter name for references from nested lists.
			emit(out, "\n\\expandafter\\edef\\csname the", counter, "\\endcsname{",
				"\\expandafter\\noexpand\\csname int_to_alph:n\\endcsname",
				"{\\noexpand\\value{", counter, "}}}",
				"\n\\expandafter\\def\\csname @itemlabel\\endcsname{",
				"\\csname the", counter, "\\endcsname)}")
		end
		if ast.start and ast.start ~= 1 then
			emit(out, "\n\\setcounter{", counter, "}{", tostring(ast.start - 1), "}")
		end
	end
	for _, item in ipairs(ast.content) do
		-- The next \item or \end starts on a new line anyway.
		emit(out, "\n\\item ", (write_blocks(item.content, config, true):gsub("%s+$", "")))
	end
	emit(out, "\n\\end{", environment, "}")
end

local function write_blockquote(ast: nodes.Blockquote, out: Buffer, config: Config)
	emit(out, "\n\\begin{quote}\n", write_blocks(ast.content, config, true), "\n\\end{quote}")
end

-- While a table is written: the footnotes of its cells. tabulary sets the
-- cells twice, the first time in a box where footnote text is lost, so a
-- cell holds only \footnotemark and the texts follow the table.
local table_notes: {nodes.Footnote} = nil
local write_footnote_text: function(ast: nodes.Footnote, out: Buffer, config: Config)

local function write_table(ast: nodes.Table, out: Buffer, config: Config)
	table_notes = {}
	-- At most the line width, centred when narrower.
	emit(out, "\n\\par\\addvspace{\\medskipamount}\n\\begingroup\\centering\n\\begin{tabulary}{\\linewidth}{", table_columns(ast), "}\n\\toprule\n")
	for index = 1, #ast.alignments do
		if index > 1 then emit(out, " & ") end
		if ast.headers[index] then walk_nodes(ast.headers[index], out, config) end
	end
	emit(out, " \\\\\n\\midrule")

	for _, row in ipairs(ast.rows) do
		emit(out, "\n")
		for index = 1, #ast.alignments do
			if index > 1 then emit(out, " & ") end
			if row[index] then walk_nodes(row[index], out, config) end
		end
		emit(out, " \\\\")
	end

	emit(out, "\n\\bottomrule\n\\end{tabulary}\n\\par\\endgroup")
	local notes = table_notes
	table_notes = nil
	-- Each \footnotemark stepped the counter; step through the same numbers.
	if #notes > 0 then emit(out, "\n\\addtocounter{footnote}{-", tostring(#notes), "}") end
	for _, note in ipairs(notes) do
		emit(out, "\n\\stepcounter{footnote}\\footnotetext{")
		write_footnote_text(note, out, config)
		emit(out, "}")
	end
	emit(out, "\n\\addvspace{\\medskipamount}")
end

local function write_paren_citation(ast: nodes.ParenCitation, out: Buffer, config: Config)
	emit(out, "\\", config.paren_citation)
	if ast.locator then emit(out, "[", ast.locator, "]") end
	emit(out, "{", table.concat(ast.content, ", "), "}")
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
		emit(out, unmarked(function(): string return write_blocks(ast.blocks, config, true) end))
	end
end

local function write_footnote(ast: nodes.Footnote, out: Buffer, config: Config)
	if ast.repeated then
		emit(out, "\\footref{", ast.label, "}")
	elseif table_notes then
		table_notes[#table_notes + 1] = ast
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
	elseif node is nodes.InlineImage then write_inline_image(node, out)
	elseif node is nodes.Span then write_span(node, out, config)
	end
end

-- slide_break, slide_note and slide_footer are consumed by lecture.structure,
-- and list items are written by their list.
write_block = function(node: Block, out: Buffer, config: Config)
	-- Blank lines are trimmed in places (list items) and need no line.
	if marking and not (node is nodes.Blank) then
		local line = nodes.source_lines[node]
		if line then emit(out, "\1" .. tostring(line) .. (node is nodes.Paragraph and "p" or "") .. "\2") end
	end
	if node is nodes.Paragraph then walk_nodes(node.content, out, config)
	elseif node is nodes.Blank then emit(out, node.content)
	elseif node is nodes.Header then write_header(node, out, config)
	elseif node is nodes.List then write_list(node, out, config)
	elseif node is nodes.Blockquote then write_blockquote(node, out, config)
	elseif node is nodes.Table then write_table(node, out, config)
	elseif node is nodes.Latex then emit(out, "\n", node.content)
	elseif node is nodes.Code then write_code(node, out, config)
	elseif node is nodes.EnvironmentBegin then write_environment_begin(node, out, config)
	elseif node is nodes.DisplayMath then write_display_math(node, out)
	elseif node is nodes.Image then write_image(node, out)
	elseif node is nodes.HorizontalRule then
		emit(out, "\n\\par\\addvspace{\\medskipamount}\n\\noindent\\rule{\\linewidth}{0.4pt}\n\\par\\addvspace{\\medskipamount}")
	elseif node is nodes.SlideFrame then write_slide_frame(node, out, config)
	elseif node is nodes.SlidePause then emit(out, "\n\\par\\pause\n")
	elseif node is nodes.SlideParagraph then emit(out, "\n\\par\n")
	elseif node is nodes.SlideSubheading then write_slide_subheading(node, out, config)
	elseif node is nodes.LectureAnnotations then write_lecture_annotations(node, out, config)
	else
		error("Unknown type: " .. node.type)
	end
end

local inline_links: function(Inline): boolean
local block_links: function(Block): boolean

local function any_inline_links(list: {Inline}): boolean
	for _, node in ipairs(list) do
		if inline_links(node) then return true end
	end
	return false
end

local function any_block_links(list: {Block}): boolean
	for _, node in ipairs(list) do
		if block_links(node) then return true end
	end
	return false
end

inline_links = function(node: Inline): boolean
	if node is nodes.Link then return true
	elseif node is nodes.Bold then return any_inline_links(node.content)
	elseif node is nodes.Italic then return any_inline_links(node.content)
	elseif node is nodes.Strikethrough then return any_inline_links(node.content)
	elseif node is nodes.Other then return any_inline_links(node.content)
	elseif node is nodes.Footnote then
		if node.blocks then return any_block_links(node.blocks) end
		return node.content ~= nil and any_inline_links(node.content)
	end
	return false
end

block_links = function(node: Block): boolean
	if node is nodes.Paragraph then return any_inline_links(node.content)
	elseif node is nodes.Header then return any_inline_links(node.content)
	elseif node is nodes.SlideSubheading then return any_inline_links(node.content)
	elseif node is nodes.Blockquote then return any_block_links(node.content)
	elseif node is nodes.ListItem then return any_block_links(node.content)
	elseif node is nodes.List then
		for _, item in ipairs(node.content) do
			if any_block_links(item.content) then return true end
		end
	elseif node is nodes.SlideFrame then
		if any_block_links(node.content) or (node.title ~= nil and any_inline_links(node.title)) then return true end
		for _, note in ipairs(node.notes or {}) do
			if any_block_links(note) then return true end
		end
	elseif node is nodes.LectureAnnotations then
		for _, note in ipairs(node.notes) do
			if any_block_links(note) then return true end
		end
	elseif node is nodes.Table then
		for _, cell in ipairs(node.headers) do if any_inline_links(cell) then return true end end
		for _, row in ipairs(node.rows) do
			for _, cell in ipairs(row) do if any_inline_links(cell) then return true end end
		end
	end
	return false
end

write_blocks = function(ast: {Block}, config: Config, nested: boolean, comment_tokens?: {CommentToken}): string
	local out: Buffer = { parts = {} }
	for _, node in ipairs(ast) do
		write_block(node, out, config)
	end

	-- Every block starts with a newline; drop the one before the first block.
	local result = comments.restore(drop_first_newline(table.concat(out.parts)), comment_tokens)
	if not nested and any_block_links(ast) then
		result = "\\ifcsname hyper@normalise\\endcsname\\else\\PackageError{kladde}{Markdown links require hyperref}{Load \\string\\usepackage{hyperref} in the document preamble.}\\fi\n" .. result
	end
	return result
end

-- The TeX for a document and, for the top level, its source map (see
-- source_map): which TeX line starts the block from which source line.
local function write(ast: Document, config: Config, nested?: boolean): string, {{integer}}
	marking = not nested
	local ok, result = pcall(write_blocks, ast, config, nested, ast.comments)
	marking = false
	if not ok then error(result, 0) end
	return source_map(result)
end

return write
