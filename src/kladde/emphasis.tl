local nodes = require("kladde.nodes")
local positions = require("kladde.positions")
local placeholders = require("kladde.tokens")
local boundaries = require("kladde.punctuation")
local type Inline = nodes.Inline
local emphasis = {}

-- Return whitespace and punctuation/symbol flags for a neighbouring code point.
local function classify(source: string, index: integer): boolean, boolean
	if index < 1 or index > #source then return true, false end
	-- Protected links, notes and math have punctuation at both edges.
	local char = source:sub(index, index)
	if placeholders.markers:find(char, 1, true) then return false, true end
	local first = utf8.offset(source, 0, index)
	if char:byte() < 128 then
		local n = char:byte()
		return n == 32 or (n >= 9 and n <= 13), n >= 33 and n <= 126 and not char:match("%w")
	end
	local ok, n = pcall(utf8.codepoint, source, first)
	if not ok then return false, false end
	if n == 160 or n == 5760 or (n >= 8192 and n <= 8202) or n == 8239 or n == 8287 or n == 12288 then
		return true, false
	end
	local low, high = 0, #boundaries + 1
	while low + 1 < high do
		local mid = (low + high) // 2
		if boundaries[mid] <= n then low = mid else high = mid end
	end
	return false, low % 2 == 1
end

local function flanking(source: string, first: integer, last: integer, marker: string): boolean, boolean
	local ls, lp = classify(source, first - 1)
	local rs, rp = classify(source, last + 1)
	local opens = not rs and (not rp or ls or lp)
	local closes = not ls and (not lp or rs or rp)
	if marker == "_" then return opens and (not closes or lp), closes and (not opens or rp) end
	return opens, closes
end

local record Opener
	marker: string
	original: integer
	remaining: integer
	closes: boolean
	index: integer
	first: integer
	run: Run
end

local function compatible(op: Opener, marker: string, length: integer, opens: boolean): boolean
	if op.marker ~= marker then return false end
	-- Rule of three uses the original lengths, even after partial consumption.
	return marker == "~" or not (op.closes or opens) or (op.original + length) % 3 ~= 0
		or (op.original % 3 == 0 and length % 3 == 0)
end

-- A run of two or more that could open but found no partner, as in
-- **Label:**text, is almost always a typo the reader only sees in the PDF.
-- Runs that can only close (a blank „__ / N“) are often meant literally.
local record Run
	node: Inline
	marker: string
	length: integer
	used: boolean
end

local function literal(marker: string, first: integer, size: integer): Inline
	local node = nodes.text(marker:rep(size))
	positions.offsets[node] = { first = first, last = first + size - 1 }
	return node
end

-- Openers point into the output prefix. Wrapping a suffix invalidates every
-- intervening opener, so no pair can cross an already resolved span.
-- Also returns the unmatched runs worth a warning (see Run).
function emphasis.resolve(source: string, input: {Inline}): {Inline}, {Inline}
	local runs: {Run} = {}
	local out: {Inline} = {}
	local stack: {Opener} = {}
	local bottom: {string: integer} = {}
	for _, node in ipairs(input) do
		local marker = ""
		if node is nodes.Text then marker = node.content:sub(1, 1) end
		if marker ~= "*" and marker ~= "_" and not (node is nodes.Text and node.content == "~~") then
			out[#out + 1] = node
		else
			local span = positions.offsets[node]
			local first, last = span.first, span.last
			local length = last - first + 1
			local opens, closes = flanking(source, first, last, marker)
			local run: Run = { node = node, marker = marker, length = length, used = false }
			if opens and length >= 2 then runs[#runs + 1] = run end
			-- Cache failed searches by closer class and source position, since
			-- stack indices can be reused after a successful match.
			local key = marker .. tostring(opens) .. tostring(length % 3)
			while closes and first <= last do
				local i = #stack
				while i > 0 and stack[i].first > (bottom[key] or 0) do
					if stack[i].index < #out and compatible(stack[i], marker, length, opens) then break end
					i = i - 1
				end
				if i == 0 or stack[i].first <= (bottom[key] or 0) then
					bottom[key] = span.first - 1
					break
				end
				local op = stack[i]
				op.run.used, run.used = true, true
				local width = op.remaining >= 2 and first < last and 2 or 1
				local children: {Inline} = {}
				for j = op.index + 1, #out do
					children[#children + 1] = out[j]
					out[j] = nil
				end
				op.remaining = op.remaining - width
				for j = #stack, i + 1, -1 do stack[j] = nil end
				if op.remaining == 0 then
					stack[i] = nil
					out[op.index] = nil
				elseif first + width > last then
					-- Materialize a leftover only once, after this closer is exhausted.
					out[op.index] = literal(marker, op.first, op.remaining)
				end
				local wrapped: Inline
				if marker == "~" then wrapped = nodes.strikethrough(children)
				elseif width == 2 then wrapped = nodes.bold(children)
				else wrapped = nodes.italic(children) end
				first = first + width
				positions.offsets[wrapped] = { first = op.first + op.remaining, last = first - 1 }
				out[#out + 1] = wrapped
			end
			if first <= last then
				local remaining = last - first + 1
				out[#out + 1] = first == span.first and node or literal(marker, first, remaining)
				if opens then
					stack[#stack + 1] = { marker = marker, original = length, remaining = remaining,
						closes = closes, index = #out, first = first, run = run }
				end
			end
		end
	end
	local unmatched: {Inline} = {}
	for _, run in ipairs(runs) do
		if not run.used and run.marker ~= "~" then unmatched[#unmatched + 1] = run.node end
	end
	return out, unmatched
end

return emphasis
