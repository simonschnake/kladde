local positions = require("kladde.positions")
local nodes = require("kladde.nodes")
local attributes = require("kladde.attributes")
local type diagnostics = require("kladde.diagnostics")
local type Config = require("kladde.default_config")

local type RawBlock = nodes.RawBlock
local type Issue = diagnostics.Issue

local enum WarningCategory "div-fence" end
local enum WarningKind "error" end
local record Warning is Issue
	category: WarningCategory
	kind: WarningKind
end

-- Types are exported as aliases: nested records would emit runtime tables.
local record divs
	type Warning = Warning
end

local enum AnnotationKind
	"slide_note"
	"slide_footer"
end

local record FenceAnnotation
	kind: AnnotationKind
	chunks: {string}
	owner: Fence
end

-- A DivFence from parse_blocks plus the state collected while selecting.
local record Fence
	type: string
	position: integer
	ending: integer
	length: integer
	attributes: string
	arguments: string
	environment: string
	line: integer
	column: integer
	visible: boolean
	annotation: FenceAnnotation
	layout: string
	-- A rendered div: its container and the output its blocks went to before.
	div: nodes.RawDiv
	div_outer: {RawBlock}
	columns: {nodes.RawDiv}
	caption: boolean
	outer_hidden_level: integer
	-- A visible ::: notes on a slide: its blocks go into note, not the output.
	note: nodes.SlideNote
	outer_output: {RawBlock}
	in_note: boolean
end

local annotations: {string: AnnotationKind} = { notes = "slide_note", footer = "slide_footer" }

local function append_block(output: {RawBlock}, node: RawBlock)
	local previous = output[#output]
	-- Items of one list split by div fences (or the blank lines around them)
	-- remain one list.
	if node is nodes.RawList then
		local before = previous
		if before and before is nodes.Blank then before = output[#output - 1] end
		if before and before is nodes.RawList and before.kind == node.kind and before.delimiter == node.delimiter then
			before.loose = before.loose or node.loose or before ~= previous
			local first, last = positions.blocks[before], positions.blocks[node]
			if first and last then
				local _, breaks = first.text:gsub("\n", "")
				first.text = first.text .. string.rep("\n", last.line - first.line - breaks) .. last.text
			end
			for _, item in ipairs(node.content) do before.content[#before.content + 1] = item end
			if before ~= previous then output[#output] = nil end
			return
		end
	end
	if previous and previous is nodes.RawParagraph and node is nodes.RawParagraph then
		local gap = previous.content:match("%s*$") .. node.content:match("^%s*")
		local _, newlines = gap:gsub("\n", "")
		if newlines < 2 then node.content = string.rep("\n", 2 - newlines) .. node.content end
	end
	output[#output + 1] = node
end

local function classes(text: string): {string}
	if text:sub(1, 1) ~= "{" then return { text } end
	local result: {string} = {}
	-- Ignore quoted attribute values, which may themselves contain dots.
	text = text:gsub('"[^"]*"', '""'):gsub("'[^']*'", "''")
	for class in text:sub(2, -2):gmatch("%S+") do
		if class:match("^%.[%w_-]+$") then result[#result + 1] = class:sub(2) end
	end
	return result
end

-- The overlay specification of a fence's attributes, or nil.
local function overlay(text: string): string
	if text:sub(1, 1) ~= "{" then return nil end
	local parsed = attributes.parse(text:sub(2, -2))
	return parsed and parsed.overlay
end

-- The first class that is no reserved div: the LaTeX environment.
local function environment(text: string): string
	for _, class in ipairs(classes(text)) do
		if not attributes.reserved_divs[class] then return class end
	end
	return nil
end

-- Whether attributes select content for a format or audience.
local function visibility_class(attr: attributes.Attributes): boolean
	for _, class in ipairs(attr.classes) do
		if attributes.visibility[class] then return true end
	end
	return false
end

local function has_fence(blocks: {RawBlock}): boolean
	for _, block in ipairs(blocks) do
		if block is nodes.DivFence or (block is nodes.RawHeader and block.attr and visibility_class(block.attr)) then return true end
	end
	return false
end

local function is_empty(blocks: {RawBlock}): boolean
	for _, block in ipairs(blocks) do
		if not (block is nodes.Blank) then return false end
	end
	return true
end

-- Code blocks, also in lists and quotes; \note cannot hold verbatim text.
local function has_code(blocks: {RawBlock}): boolean
	for _, block in ipairs(blocks) do
		if block is nodes.Code then return true end
		if block is nodes.RawBlockquote and block.blocks and has_code(block.blocks) then return true end
		if block is nodes.RawList then
			for _, item in ipairs(block.content) do
				if item.blocks and has_code(item.blocks) then return true end
			end
		end
	end
	return false
end

-- protected is the subject ast was read from: footers take their text from
-- it, between the fences' positions. Notes keep their blocks, selected like
-- any div's, in a SlideNote. Fences carry their source
-- line and column (parse_blocks). Blockquotes and list items have their own
-- blocks, selected the same way (nested); a list item of nothing but hidden
-- divs goes, so an instructor-only item leaves no empty bullet behind.
function divs.select(
	ast: {RawBlock},
	protected: string,
	config: Config,
	source_id: string,
	warnings: {Issue},
	nested?: boolean
): {RawBlock}
	local slides = config and config.profile == "slides"
	local lecture = slides or (config and config.profile == "handout")
	local instructor = config and config.audience == "instructor"
	local enabled: {string: boolean} = { slides = slides == true, script = not slides,
		instructor = instructor == true, student = not instructor }
	local output: {RawBlock} = {}
	local stack: {Fence} = {}
	local current: Fence
	local function add<T is RawBlock>(block: T): T
		positions.blocks[block] = positions.blocks[current]
		output[#output + 1] = block
		return block
	end
	-- A rendered div opens: the blocks up to its closing fence go into it.
	local function open(fence: Fence, div: nodes.RawDiv): nodes.RawDiv
		div.type, div.blocks, div.closing = "div", {}, {}
		add(div)
		-- Off slides a column group writes nothing of its own to map.
		if div.kind == "columns" and not slides then positions.blocks[div] = nil end
		fence.div, fence.div_outer, output = div, output, div.blocks
		return div
	end
	-- The innermost rendered div the next block goes into, if any.
	local function enclosing_div(): nodes.RawDiv
		for index = #stack, 1, -1 do
			if stack[index].div then return stack[index].div end
		end
		return nil
	end
	local previous_fence_end: integer
	local hidden_level: integer

	local function warn(message: string, at_line: integer, at_column: integer)
		local warning: Warning = { category = "div-fence", message = message,
			line = at_line, column = at_column }
		warnings[#warnings + 1] = warning
	end

	-- With config.collect_errors (kladde --check) an error is recorded like a
	-- warning and selection goes on, so the problems after it show too.
	local function fail(message: string, at_line: integer)
		if config and config.collect_errors then
			local issue: Warning = { category = "div-fence", kind = "error", message = message,
				line = at_line, column = 1 }
			warnings[#warnings + 1] = issue
			return
		end
		error((source_id or "Markdown") .. ":" .. at_line .. ": " .. message, 0)
	end

	-- Select the blocks of a container; false when nothing of it is left.
	local function select_children(block: RawBlock): boolean
		if block is nodes.RawBlockquote and block.blocks then
			block.blocks = divs.select(block.blocks, "\n" .. block.content, config, source_id, warnings, true)
		elseif block is nodes.RawList then
			local items: {nodes.RawListItem} = {}
			for _, item in ipairs(block.content) do
				local keep = true
				if item.blocks then
					local fenced = has_fence(item.blocks)
					item.blocks = divs.select(item.blocks, "\n" .. item.content, config, source_id, warnings, true)
					keep = not (fenced and is_empty(item.blocks))
				end
				if keep then items[#items + 1] = item end
			end
			block.content = items
			return #items > 0
		end
		return true
	end

	for _, block in ipairs(ast) do
		local parent = stack[#stack]
		if block.type ~= "div_fence" then
			if block is nodes.RawHeader and (not hidden_level or block.level <= hidden_level) then
				hidden_level = nil
				for _, class in ipairs(block.attr and block.attr.classes or {}) do
					if enabled[class] == false then hidden_level = block.level end
				end
			end
			if not hidden_level and (not parent or (parent.visible and not parent.annotation)) and select_children(block) then
				-- A slide starts at the top, never inside an environment, columns
				-- or a figure, which LaTeX could not close on the slide before.
				local div = lecture and enclosing_div()
				if div and ((block is nodes.RawHeader and not block.indented and block.level <= config.slide_level)
					or block is nodes.SlideBreak) then
					fail((block is nodes.SlideBreak and "a slide break" or "a slide heading")
						.. " cannot be inside ::: " .. (div.name or div.kind) .. "; close the div first", positions.line(block) or 1)
				end
				append_block(output, block)
			end
		else
			local node = block as Fence
			current = node
			if parent and parent.visible and parent.annotation then
				local chunks = parent.annotation.chunks
				chunks[#chunks + 1] = protected:sub(previous_fence_end, node.position - 1)
			end
			previous_fence_end = node.ending
			if node.attributes == "" then
				if not parent then
					fail("unexpected div closing fence", node.line)
					goto continue
				end
				if parent.length ~= node.length then
					warn("expected " .. parent.length .. " closing colons, found " .. node.length, node.line, node.column)
				end
				stack[#stack] = nil
				hidden_level = parent.outer_hidden_level
				local div = parent.div
				if div then
					if div.kind == "columns" then
						if #parent.columns < 2 then fail("columns needs at least two visible column blocks", parent.line) end
						-- Columns without a width of their own share the line.
						if slides then
							for _, column in ipairs(parent.columns) do column.count = #parent.columns end
						end
					end
					-- The closing fence in the source map, where LaTeX closes the div.
					if div.kind ~= "caption" and (div.kind ~= "columns" or slides) then
						positions.blocks[div.closing] = positions.blocks[node]
					end
					output = parent.div_outer
				end
				if parent.note then
					positions.block(parent.note, parent.line, protected:sub(parent.position, node.ending - 1))
					output = parent.outer_output
					-- An empty note leaves nothing behind.
					if is_empty(parent.note.blocks) then output[#output] = nil end
					if has_code(parent.note.blocks) then
						warn("code in notes is not supported; written as \\texttt", parent.line, parent.column)
					end
				end
				if lecture and parent.visible and parent.annotation and parent.annotation.owner == parent then
					local title = table.concat(parent.annotation.chunks):match("^%s*(.-)%s*$")
					if title ~= "" then
						local footer: nodes.SlideFooter = { type = "slide_footer", title = title }
						positions.block(footer, parent.line, protected:sub(parent.position, node.ending - 1))
						output[#output + 1] = footer
					end
				end
			else
				if parent and node.length <= parent.length then
					warn("inner div fence should be longer than its enclosing fence", node.line, node.column)
				end
				node.annotation = parent and parent.annotation
				node.in_note = parent and (parent.in_note or parent.note ~= nil)
				node.outer_hidden_level = hidden_level
				node.visible = not hidden_level and (not parent or parent.visible)
				hidden_level = nil
				for _, class in ipairs(classes(node.attributes)) do
					if enabled[class] == false then node.visible = false end
					-- Notes and footers belong to a slide, which lists and quotes are inside.
					if nested and lecture and annotations[class] then
						fail(class .. " divs belong at the top level, not in a list or quote", node.line)
					end
					if annotations[class] and node.in_note then
						fail(class .. " divs cannot be inside notes", node.line)
					end
					if annotations[class] and not node.annotation then
						node.annotation = { kind = annotations[class], chunks = {}, owner = node }
					end
				end
				-- A note on a slide is selected like any div's content and
				-- collected into the note; elsewhere it is dropped (annotation).
				if node.annotation and node.annotation.owner == node and node.annotation.kind == "slide_note"
					and lecture and node.visible then
					node.annotation = nil
					node.note = { type = "slide_note", blocks = {} }
					add(node.note)
					node.outer_output, output = output, node.note.blocks
				end
				if node.visible and not node.annotation then
					for _, class in ipairs(classes(node.attributes)) do
						if class == "columns" then
							node.layout, node.columns = class, {}
							open(node, { kind = "columns", arguments = node.arguments } as nodes.RawDiv)
						elseif class == "column" then
							if not parent or not parent.columns then
								fail("column requires columns", node.line)
							else
								node.layout = class
								table.insert(parent.columns, open(node, { kind = "column", arguments = node.arguments } as nodes.RawDiv))
							end
						elseif class == "figure" then
							node.layout = class
							local parsed = attributes.parse(node.attributes:sub(2, -2))
							local size, problem = attributes.size(parsed and parsed.pairs or {})
							if problem then fail("figure " .. problem, node.line) end
							open(node, { kind = "figure", width = size and size.width, height = size and size.height } as nodes.RawDiv)
						elseif class == "caption" then
							if not parent or parent.layout ~= "figure" or parent.caption then
								fail("expected one caption in figure", node.line)
							else
								parent.caption, parent.div.caption = true, true
								open(node, { kind = "caption" } as nodes.RawDiv)
								-- On slides a figure shows no caption.
								node.visible = not slides
							end
						end
					end
					local name: string = nil
					if not node.layout then name = environment(node.attributes) end
					if name then
						node.layout, node.environment = "environment", name
						local arguments, title = node.arguments, nil as string
						-- [..] and {..} are LaTeX as written; anything else is a title
						-- in Markdown, one mandatory argument.
						if arguments ~= "" and not arguments:match("^[%[{]") then
							arguments, title = "", arguments
						end
						open(node, { kind = "environment", name = name, overlay = slides and overlay(node.attributes) or nil,
							arguments = arguments, title = title } as nodes.RawDiv)
					elseif node.arguments ~= "" and node.layout ~= "columns" and node.layout ~= "column" then
						warn("arguments after a div that is no LaTeX environment are ignored", node.line, node.column)
					end
				end
				stack[#stack + 1] = node
			end
		end
		::continue::
	end
	for index = #stack, 1, -1 do
		fail("unclosed div fence (" .. stack[index].attributes .. ")", stack[index].line)
		if not (config and config.collect_errors) then break end
	end
	return output
end

return divs
