-- Div fences (::: class ... :::) as Kladde reads them, for the editor: which
-- fence opens or closes what, and how deep every line sits.
--
-- The scan mirrors the parser closely enough to draw nesting while typing:
-- it skips the front matter, fenced code and HTML comments, and it reads
-- fences inside block quotes and list items. Errors are --check's job.

local M = {}

-- "> > ", list markers and indentation before a fence.
local function strip_container(line)
	local rest = line
	while true do
		local after = rest:match("^%s*>%s?(.*)$")
		if not after then break end
		rest = after
	end
	rest = rest:gsub("^%s*[-+*]%s+", ""):gsub("^%s*%d+[.)]%s+", "")
	return rest:match("^%s*(.*)$")
end

-- The colons of a div fence and what follows them, or nil.
local function fence(line)
	local colons, rest = strip_container(line):match("^(:::+)%s*(.-)%s*$")
	if not colons then return nil end
	return #colons, rest
end

-- The class names of a fence's attributes: "note" or "{.note #id key=v}".
local function label(attributes)
	if attributes:sub(1, 1) ~= "{" then
		return attributes:match("^(%S+)") or attributes
	end
	local inner = attributes:match("^{(.-)}") or attributes
	local names = {}
	for class in inner:gmatch("%.([%w_-]+)") do names[#names + 1] = class end
	if #names == 0 then
		local first = inner:match("^%s*([%w_-]+)%s*$")
		if first then names[1] = first end
	end
	return #names > 0 and table.concat(names, " ") or inner
end

-- Scan lines (a list of strings). Returns:
--   depth[i]    nesting depth of line i (fence lines count as inside)
--   fences      { line, depth, length, label, open, partner } in order
--   headings[i] level of the ATX heading on line i, if any
function M.scan(lines)
	local depth, fences, stack, headings = {}, {}, {}, {}
	local code -- the fence that opened a code block: "```" or "~~~~"...
	local in_comment = false
	local first = 1
	if lines[1] and lines[1]:match("^%-%-%-%s*$") then
		for i = 2, #lines do
			if lines[i]:match("^%-%-%-%s*$") or lines[i]:match("^%.%.%.%s*$") then
				for j = 1, i do depth[j] = 0 end
				first = i + 1
				break
			end
		end
	end
	for i = first, #lines do
		local line = lines[i]
		local current = #stack
		if code then
			local closing = strip_container(line):match("^([`~]+)%s*$")
			if closing and closing:sub(1, 1) == code:sub(1, 1) and #closing >= #code then code = nil end
		elseif in_comment then
			if line:find("-->", 1, true) then in_comment = false end
		else
			local stripped = strip_container(line)
			local opening = stripped:match("^(```+)") or stripped:match("^(~~~+)")
			if opening then
				code = opening
			elseif line:match("^ ? ? ?#+%s") or line:match("^ ? ? ?#+$") then
				local hashes = #line:match("^%s*(#+)")
				if hashes <= 6 then headings[i] = hashes end
			elseif line:find("<!--", 1, true) and not line:find("-->", (line:find("<!--", 1, true)) + 4, true) then
				in_comment = true
			else
				local length, rest = fence(line)
				if length and rest == "" and #stack > 0 then
					local open = table.remove(stack)
					local entry = { line = i, depth = #stack + 1, length = length, label = open.label,
						open = false, partner = open }
					open.partner = entry
					fences[#fences + 1] = entry
				elseif length and rest ~= "" then
					local entry = { line = i, depth = #stack + 1, length = length, label = label(rest), open = true,
						attributes = rest }
					stack[#stack + 1] = entry
					fences[#fences + 1] = entry
					current = #stack
				elseif length then
					-- A closing fence with nothing open: shown, but nested nowhere.
					fences[#fences + 1] = { line = i, depth = 0, length = length, label = nil, open = false }
				end
			end
		end
		depth[i] = current
	end
	return depth, fences, headings
end

return M
