local type Comments = require("kladde.comments")
-- Source ranges are keyed by identity. They stay
-- out of serialized trees and do not keep discarded parser nodes alive.
local record Point
	line: integer
	column: integer
end

local record Range
	start: Point
	finish: Point
end

local type Locate = function(integer): (integer, integer)

local record Offsets
	locate: Locate
	first: integer
	last: integer
end

local record BlockSource
	line: integer
	text: string
end

local record Source
	lines: {string}
	comments: {string: string}
	widths: {string: integer}
end

local comment_pattern = "KLADDECOMMENTX*%d+END"

local record positions
	type Source = Source
	blocks: {any: BlockSource}
	type Range = Range
	type Locate = Locate
	ranges: {any: Range}
	offsets: {any: Offsets}
end

positions.blocks = setmetatable({} as {any: BlockSource}, { __mode = "k" } as metatable<{any: BlockSource}>)
positions.ranges = setmetatable({} as {any: Range}, { __mode = "k" } as metatable<{any: Range}>)
positions.offsets = setmetatable({} as {any: Offsets}, { __mode = "k" } as metatable<{any: Offsets}>)

-- Lua callers can read node.position without adding fields to pairs(node).
local located = {
	__index = function(node: any, key: string): Range
		if key == "position" then return positions.ranges[node] end
		return nil
	end,
}

function positions.set(node: any, range: Range)
	if range then
		positions.ranges[node] = range
		setmetatable(node, located as metatable<any>)
	end
end

-- Last boundary at or before index. Used for both lines and placeholders.
local function preceding(boundaries: {integer}, index: integer): integer
	local low, high = 1, #boundaries
	while low <= high do
		local mid = (low + high) // 2
		if boundaries[mid] <= index then low = mid + 1 else high = mid - 1 end
	end
	return high
end

-- Offsets after the last byte of each token shift by the difference in
-- length. Include that byte so that a token's end maps to its source end.
function positions.remap(text: string, pattern: string, widths: {string: integer}, locate: positions.Locate): positions.Locate
	if not next(widths) then return locate end
	local ends, shifts: {integer}, {integer} = {}, {}
	local shift = 0
	for token, after in text:gmatch("(" .. pattern .. ")()") do
		if widths[token] then
			shift = shift + widths[token] - #token
			ends[#ends + 1], shifts[#shifts + 1] = (after as integer) - 1, shift
		end
	end
	if #ends == 0 then return locate end
	return function(index: integer): integer, integer
		return locate(index + (shifts[preceding(ends, index)] or 0))
	end
end

-- List and quote parsing can turn tabs into spaces. Anchor the visible
-- part on the original line even if that indentation no longer matches.
local function column_of(source: string, part: string, column?: integer): integer
	if not column and #part > 0 and source:sub(-#part) == part then return #source - #part + 1 end
	local start = source:find(part, column or 1, true)
	if start then return start end
	local indent = part:match("^[ \t]*")
	local visible = source:find(part:sub(#indent + 1), column or 1, true)
	return visible and visible - #indent or 1
end

-- Index each line once. Looking up every inline by scanning the whole
-- preceding paragraph would be quadratic. Containers strip their prefixes.
function positions.locator(content: string, line: integer, source: Source, column?: integer): positions.Locate
	if not line then return nil end
	local expanded = content:gsub(comment_pattern, source.comments)
	local starts, columns: {integer}, {integer} = {}, {}
	local leading = expanded:match("^%s*")
	local _, skips = leading:gsub("\n", "")
	local first = line - skips
	local cursor = 1
	for part in (expanded .. "\n"):gmatch("([^\n]*)\n") do
		local start = column_of(source.lines[first + #starts] or "", part, column)
		starts[#starts + 1], columns[#columns + 1] = cursor, start
		cursor = cursor + #part + 1
		column = nil
	end
	local function locate(index: integer): integer, integer
		local row = preceding(starts, index)
		return first + row - 1, math.max(1, columns[row] + index - starts[row])
	end
	return positions.remap(content, comment_pattern, source.widths, locate)
end

function positions.locate(node: any, first: integer, last: integer, locate: positions.Locate)
	local line, column = locate(first)
	local ending, final = locate(last)
	if line and ending and line > 0 then
		positions.set(node, { start = { line = line, column = column }, finish = { line = ending, column = final } })
	end
end

-- LPeg offsets are relative to the protected paragraph until expansion.
function positions.slice(parent: any, child: any, first: integer, last: integer)
	local span = positions.offsets[parent]
	if span and span.locate then
		positions.locate(child, span.first + first - 1, span.first + last - 1, span.locate)
	elseif span then
		positions.offsets[child] = { first = span.first + first - 1, last = span.first + last - 1 }
	end
end

-- Both the outline and inline parser resolve the same protected blocks.
function positions.source(body: string, tokens: {Comments.Token}): Source
	local lines: {string} = {}
	local originals: {string: string} = {}
	local widths: {string: integer} = {}
	for text in (body .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = text end
	for _, token in ipairs(tokens) do
		originals[token.token] = "<!--" .. token.content .. (token.closed and "-->" or "")
		widths[token.token] = #originals[token.token]
	end
	return { lines = lines, comments = originals, widths = widths }
end

function positions.line(node: any): integer
	local raw = positions.blocks[node]
	return raw and raw.line
end

-- Keep the matched source until the original lines (including stripped
-- quote/list prefixes and protected comments) are available.
function positions.block(node: any, line: integer, text: string)
	if line then positions.blocks[node] = { line = line, text = text } end
end

function positions.block_range(raw: any, source: Source): Range
	local block = positions.blocks[raw]
	if not block then return nil end
	local text = block.text:gsub(comment_pattern, source.comments):gsub("%s+$", "")
	local first = text:match("^[^\n]*")
	local last = text:match("^.*\n(.*)$") or text
	local _, breaks = text:gsub("\n", "")
	local line = block.line
	local ending = line + breaks
	local start = column_of(source.lines[line] or "", first)
	-- A multiline block may end mid-line (e.g. the first two dollars
	-- of $$$ close display math). Match its closing prefix from the left.
	local finish = column_of(source.lines[ending] or "", last, breaks > 0 and 1 or nil) + #last - 1
	return {
		start = { line = line, column = start },
		finish = { line = ending, column = finish },
	}
end

function positions.resolve_block(node: any, raw: any, source: Source)
	positions.set(node, positions.block_range(raw, source))
	positions.blocks[raw] = nil
end

return positions
