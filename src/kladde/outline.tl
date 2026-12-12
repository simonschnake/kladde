local positions = require("kladde.positions")
-- The structure of a Markdown source, for finding one's way in a long file
-- (kladde --outline): its headings, ::: divs and slide breaks, each with its
-- line, in order. It reads the blocks as written, before divs select
-- anything, so content for every format and audience shows.

local parse_blocks = require("kladde.parse_blocks")
local comments = require("kladde.comments")
local front_matter = require("kladde.front_matter")
local nodes = require("kladde.nodes")

local type RawBlock = nodes.RawBlock

local enum EntryType
	"heading"
	"div"
	"slide_break"
end

local record Entry
	type: EntryType
	line: integer
	column: integer
	-- A div's end is unknown until its closing fence.
	end_column: integer
	end_line: integer
	-- A heading's level; a div's depth (1 at the top).
	level: integer
	-- A heading's text, or a div's attributes as written.
	text: string
end

local record outline
	type Entry = Entry
end

local function div_label(attributes: string): string
	if attributes:sub(1, 1) ~= "{" then return attributes end
	local classes: {string} = {}
	for class in attributes:gmatch("%.([%w_-]+)") do classes[#classes + 1] = class end
	if #classes == 0 then return attributes end
	return table.concat(classes, " ")
end

function outline.read(source: string): {Entry}
	local _, body = front_matter.split((source:gsub("\r\n", "\n")))
	local text = "\n" .. body
	local protected, tokens = comments.protect(text, function(input: string): {integer: comments.Fence}
		return parse_blocks.fence_lines(input, true)
	end)
	local lines = comments.line_numbers(text, protected, tokens)
	local entries: {Entry} = {}
	local original = positions.source(body, tokens)
	local function add(block: RawBlock, entry: Entry)
		local range = positions.block_range(block, original)
		entry.line, entry.column = range.start.line, range.start.column
		if entry.type ~= "div" then
			entry.end_line, entry.end_column = range.finish.line, range.finish.column
		end
		entries[#entries + 1] = entry
	end

	-- Divs belong to the container they start in, as divs.select reads them:
	-- a closing fence closes only a div of its own container, and a div left
	-- open in a list item or quote ends with it. depth is the number of divs
	-- open around the container.
	local function walk(blocks: {RawBlock}, depth: integer)
		local open: {Entry} = {}
		for _, block in ipairs(blocks or {}) do
			if block is nodes.RawHeader then
				local title = comments.restore(block.content, tokens):gsub("%s+", " ")
				add(block, { type = "heading", level = block.level,
					text = title:match("^%s*(.-)%s*$") })
			elseif block is nodes.DivFence then
				if block.attributes ~= "" then
					local entry: Entry = { type = "div", level = depth + #open + 1,
						text = div_label(block.attributes) }
					add(block, entry)
					open[#open + 1] = entry
				elseif #open > 0 then
					local range = positions.block_range(block, original)
					open[#open].end_line, open[#open].end_column = range.finish.line, range.finish.column
					open[#open] = nil
				end
			elseif block is nodes.SlideBreak then
				add(block, { type = "slide_break" })
			elseif block is nodes.RawList then
				for _, item in ipairs(block.content) do walk(item.blocks, depth + #open) end
			elseif block is nodes.RawBlockquote then
				walk(block.blocks, depth + #open)
			end
		end
	end

	walk(parse_blocks.parse(protected, true, false, lines), 0)
	return entries
end

-- One line per entry: its line, then the entry indented by heading level
-- and div depth.
function outline.format(entries: {Entry}): string
	local result: {string} = {}
	local heading_level = 0
	for _, entry in ipairs(entries) do
		local indent: integer
		local text: string
		if entry.type == "heading" then
			heading_level = entry.level
			indent, text = entry.level - 1, string.rep("#", entry.level) .. " " .. entry.text
		elseif entry.type == "div" then
			local until_line = entry.end_line and (" (to " .. entry.end_line .. ")") or " (unclosed)"
			indent, text = heading_level + entry.level - 1, "::: " .. entry.text .. until_line
		else
			indent, text = heading_level, "---"
		end
		result[#result + 1] = string.format("%5d  %s%s", entry.line or 0, string.rep("  ", indent), text)
	end
	return table.concat(result, "\n") .. (#result > 0 and "\n" or "")
end

return outline
