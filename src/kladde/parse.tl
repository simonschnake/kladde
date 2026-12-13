local positions = require("kladde.positions")
local parse_blocks = require("kladde.parse_blocks")
local parse_inlines = require("kladde.parse_inlines")
local diagnostics = require("kladde.diagnostics")
local divs = require("kladde.divs")
local nodes = require("kladde.nodes")
local type footnotes = require("kladde.footnotes")
local type links = require("kladde.links")
local md5 = require("md5")

local type Config = require("kladde.default_config")
local type Inline = nodes.Inline
local type RawBlock = nodes.RawBlock
local type Block = nodes.Block
local type Document = nodes.Document
local type Issue = diagnostics.Issue

local record ReferenceEntry
	definition: nodes.LinkDefinition
	label: string
	target: links.Reference
	used: boolean
end

local record InlineContext
	definitions: {string: nodes.FootnoteDefinition}
	source: positions.Source
	seen: {string: string}
	count: integer
	resolve: function(string): nodes.Footnote
	-- Link reference definitions by normalized label, in definition order.
	references: {string: ReferenceEntry}
	reference_order: {ReferenceEntry}
	resolve_reference: function(string): links.Reference
end

local enum LinkCategory "link" end
local enum LinkKind "unused" end
local record LinkWarning is Issue
	category: LinkCategory
	kind: LinkKind
end

local function normalize_input(str: string): string
	return "\n" .. str
end

local function same_warning(left: Issue, right: Issue): boolean
	return left.category == right.category
		and left.kind == right.kind
		and left.delimiter == right.delimiter
		and left.environment == right.environment
		and left.identifier == right.identifier
		and left.line == right.line
		and left.column == right.column
end

local function append_warning(warnings: {Issue}, candidate: Issue)
	for _, existing in ipairs(warnings) do
		if same_warning(existing, candidate) then
			return
		end
	end
	warnings[#warnings + 1] = candidate
end

-- A task list item starts its first paragraph with "[ ] " or "[x] " (as in
-- GitHub Markdown); the marker is removed and its state returned.
local function task_marker(content: {Block}): string
	local paragraph = content[1]
	if not paragraph or not (paragraph is nodes.Paragraph) then return nil end
	local first = paragraph.content[1]
	if not (first is nodes.Text) then return nil end
	local space, state, rest = first.content:match("^(%s*)%[([ xX])%][ \t]+(.*)$")
	if not state or (rest == "" and #paragraph.content == 1) then return nil end
	first.content = space .. rest
	return state == " " and "open" or "done"
end

local add_inline_nodes: function(ast: {RawBlock}, warnings: {Issue}, context: InlineContext, disabled?: boolean): {Block}

-- Parse the inline content of raw blocks, building the parsed block nodes.
add_inline_nodes = function(ast: {RawBlock}, warnings: {Issue}, context: InlineContext, disabled?: boolean): {Block}
	local function parse_content(content: string, line: integer, allow_display?: boolean, disable_footnotes?: boolean, start_column?: integer): {Inline}, positions.Locate
		local locate = positions.locator(content, line, context.source, start_column)
		local parsed, content_warnings = parse_inlines(content, {
			locate = locate,
			allow_display = allow_display,
			resolve_footnote = context.resolve,
			resolve_reference = context.resolve_reference,
			disable_footnotes = disabled or disable_footnotes,
		})
		for _, warning in ipairs(content_warnings) do
			append_warning(warnings, warning)
		end
		return parsed, locate
	end

	local result: {Block} = {}
	for _, element in ipairs(ast) do
		local block: Block
		if element is nodes.Code and disabled then
			-- verbatim environments cannot occur inside a \footnote argument.
			block = nodes.paragraph({ nodes.text("\n"), nodes.verbatim(element.content) })
		elseif element is nodes.RawBlockquote then
			local parsed: nodes.Blockquote = { type = "blockquote", content = add_inline_nodes(element.blocks, warnings, context, disabled) }
			block = parsed
		elseif element is nodes.RawTable then
			local raw = element
			local alignments: {string} = {}
			for index, alignment in ipairs(raw.alignments) do
				alignments[index] = alignment
			end
			local expected = #alignments
			local function check_width(cells: {string})
				if #cells ~= expected then
					warnings[#warnings + 1] = {
						category = "table", kind = "column-count", line = positions.line(cells), column = 1,
						message = ("expected %d table cells, found %d"):format(expected, #cells),
					}
				end
				for index = #alignments + 1, #cells do
					alignments[index] = "default"
				end
			end
			local function parse_row(row: {string}): {{Inline}}
				check_width(row)
				local line = positions.line(row)
				local cells: {{Inline}} = {}
				local column = 1
				for index, cell in ipairs(row) do
					-- Continue after this cell, even across a multiline comment.
					local locate: positions.Locate
					cells[index], locate = parse_content(cell, line, false, nil, column)
					if locate and #cell > 0 then
						line, column = locate(#cell)
						column = column + 1
					end
				end
				return cells
			end
			local headers = parse_row(raw.headers)
			local rows: {{{Inline}}} = {}
			for index, row in ipairs(raw.rows) do rows[index] = parse_row(row) end
			local parsed: nodes.Table = { type = "table", headers = headers, alignments = alignments, rows = rows }
			block = parsed
		elseif element is nodes.RawHeader then
			local parsed: nodes.Header = { type = "header", level = element.level, indented = element.indented, attr = element.attr,
				content = parse_content(element.content, positions.line(element), nil, true) }
			block = parsed
		elseif element is nodes.RawList then
			local items: {nodes.ListItem} = {}
			for index, item in ipairs(element.content) do
				items[index] = { type = "list_item", content = add_inline_nodes(item.blocks, warnings, context, disabled) }
				items[index].task = task_marker(items[index].content)
				positions.resolve_block(items[index], item, context.source)
			end
			local parsed: nodes.List = { type = "list", kind = element.kind, start = element.start, loose = element.loose, content = items }
			block = parsed
		elseif element is nodes.RawParagraph then
			block = nodes.paragraph((parse_content(element.content, positions.line(element))))
		elseif element is nodes.SlideNote then
			-- \note collects its argument like \footnote: no verbatim, no footnotes.
			element.content = add_inline_nodes(element.blocks, warnings, context, true)
			element.blocks = nil
			block = element
		elseif element is nodes.RawDiv then
			local div: nodes.Div = { type = "div", kind = element.kind, name = element.name, overlay = element.overlay,
				arguments = element.arguments, title = element.title, count = element.count, width = element.width,
				height = element.height, caption = element.caption, closing = element.closing,
				content = add_inline_nodes(element.blocks, warnings, context, disabled) }
			if element.title then div.heading = parse_content(element.title, positions.line(element), false, true) end
			positions.resolve_block(div.closing, div.closing, context.source)
			block = div
		elseif element is nodes.Blank | nodes.HorizontalRule | nodes.Latex | nodes.Code | nodes.DisplayMath
			| nodes.Image | nodes.SlideBreak | nodes.SlidePause | nodes.SlideFooter then
			-- Leaf blocks without inline content are the same in both stages.
			block = element
		else
			-- Definitions were collected and div fences selected before this.
			error("unexpected " .. element.type .. " block")
		end
		positions.resolve_block(block, element, context.source)
		if element is nodes.Code and block is nodes.Paragraph then
			positions.set(block.content[2], positions.ranges[block])
		end
		result[#result + 1] = block
	end
	return result
end

-- Collect before resolving, allowing definitions after their references and
-- sharing the document scope with blockquotes. First duplicate wins.
local function collect_definitions(ast: {RawBlock}, context: InlineContext, warnings: {Issue}, disabled?: boolean): {RawBlock}
	local result: {RawBlock} = {}
	for _, element in ipairs(ast) do
		if element is nodes.LinkDefinition then
			-- Link references anywhere in the document can use these definitions.
			if not context.references[element.label] then
				local entry: ReferenceEntry = { label = element.label, definition = element,
					target = { destination = element.destination, title = element.title } }
				context.references[element.label] = entry
				context.reference_order[#context.reference_order + 1] = entry
			end
		elseif element is nodes.FootnoteDefinition and not disabled then
			if context.definitions[element.identifier] then
				local duplicate: footnotes.Warning = { category = "footnote", kind = "duplicate", identifier = element.identifier }
				positions.ranges[duplicate] = positions.block_range(element, context.source)
				warnings[#warnings + 1] = duplicate
			else
				context.definitions[element.identifier] = element
			end
		else
			if element is nodes.FootnoteDefinition then
				local paragraph = nodes.raw_paragraph("[^" .. element.identifier .. "]: " .. element.content)
				positions.blocks[paragraph] = positions.blocks[element]
				element = paragraph
			elseif element is nodes.RawBlockquote then
				-- parse_blocks read a container's blocks along with it.
				element.blocks = collect_definitions(element.blocks or parse_blocks.parse(normalize_input(element.content), false, true),
					context, warnings, disabled)
			elseif element is nodes.RawList then
				for _, item in ipairs(element.content) do
					item.blocks = collect_definitions(item.blocks or parse_blocks.parse(normalize_input(item.content), false, true),
						context, warnings, disabled)
				end
			elseif element is nodes.RawDiv then
				-- Definitions in a div count for the whole document, as at the top.
				element.blocks = collect_definitions(element.blocks, context, warnings, disabled)
			end
			result[#result + 1] = element
		end
	end
	return result
end

local function parse(str: string, config?: Config, source_id?: string): Document
	local lecture_profile = config and (config.profile == "slides" or config.profile == "handout")
	-- A metadata block is for the CLI; its lines become blank, so line numbers
	-- in warnings and errors still match the file.
	local prepared = parse_blocks.prepare(str, lecture_profile)
	if prepared.metadata_error then
		error((source_id or "Markdown") .. ":" .. prepared.metadata_line .. ": front matter: " .. prepared.metadata_error, 0)
	end
	local protected, comment_tokens = prepared.protected, prepared.comments
	local warnings: {Issue} = {}
	for _, warning in ipairs(diagnostics.collect(prepared.masked:sub(2))) do
		warnings[#warnings + 1] = warning
	end
	for line, fence in pairs(prepared.fences) do
		if not fence.closed then
			warnings[#warnings + 1] = {
				category = "code-fence", kind = "unclosed", line = line - 1, column = 1,
				message = "unclosed code fence",
			}
		end
	end
	local block_ast = divs.select(parse_blocks.parse(protected, lecture_profile, false, prepared.lines), protected,
		config, source_id, warnings)
	local fingerprint: string
	if config and config.document_id then
		fingerprint = md5.sumhexa(config.document_id)
	else
		fingerprint = md5.sumhexa(source_id and (source_id .. "\0" .. str) or str)
	end
	local context: InlineContext = {
		definitions = {}, seen = {}, count = 0, references = {}, reference_order = {},
		source = prepared.original,
	}
	block_ast = collect_definitions(block_ast, context, warnings)
	context.resolve_reference = function(label: string): links.Reference
		local entry = context.references[label]
		if not entry then return nil end
		entry.used = true
		return entry.target
	end
	context.resolve = function(identifier: string): nodes.Footnote
		local definition = context.definitions[identifier]
		if definition == nil then return nil end
		if context.seen[identifier] then return nodes.footnote(nil, context.seen[identifier], true) end
		context.count = context.count + 1
		local label = "kladde:footnote:" .. fingerprint .. ":" .. context.count
		context.seen[identifier] = label
		local definition_source = normalize_input(definition.content)
		local line_map: {integer} = {}
		local line = positions.line(definition) + (definition.content_line_offset or 0) - 1
		for _ in (definition_source .. "\n"):gmatch("[^\n]*\n") do
			line_map[#line_map + 1] = line
			line = line + 1
		end
		-- Its divs are selected like those of any nested content (a list item,
		-- a quote); a fence left raw would reach the inline stage.
		local raw = divs.select(parse_blocks.parse(definition_source, false, true, line_map), definition_source,
			config, source_id, warnings, true)
		local blocks = collect_definitions(raw, context, warnings, true)
		return nodes.footnote_blocks(add_inline_nodes(blocks, warnings, context, true), label)
	end
	local document: Document = { comments = comment_tokens, warnings = warnings }
	local ok, result = pcall(add_inline_nodes, block_ast, warnings, context)
	if not ok then
		if type(result) ~= "table" then error(result, 0) end
		local failure = result as links.ImageError
		local location = failure.line and (":" .. failure.line) or ""
		error((source_id or "Markdown") .. location .. ": " .. failure.message, 0)
	end
	for index, block in ipairs(result as {Block}) do document[index] = block end
	-- An unused definition may be a paragraph line that was meant as text.
	for _, entry in ipairs(context.reference_order) do
		if not entry.used then
			local unused: LinkWarning = { category = "link", kind = "unused",
				message = "unused link definition [" .. entry.label .. "]; omitted" }
			positions.ranges[unused] = positions.block_range(entry.definition, context.source)
			warnings[#warnings + 1] = unused
		end
	end
	return document
end

return parse
