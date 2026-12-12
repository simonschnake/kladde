local nodes = require("kladde.nodes")
local tokens = require("kladde.tokens")
local positions = require("kladde.positions")

local type Inline = nodes.Inline
local type Locate = positions.Locate

-- Placeholder token in the protected source and the node it stands for.
local record Token
	token: string
	node: Inline
	source_start: integer
	source_end: integer
end

local record inline_tokens
	type Token = Token
end

-- Undo the protection passes in reverse order when mapping a byte.
-- A reference label is plain text; inline labels have their own parser.
function inline_tokens.locator(text: string, group: {Token}, locate: Locate): Locate
	if not locate or #group == 0 then return locate end
	local widths: {string: integer} = {}
	for _, token in ipairs(group) do
		widths[token.token] = token.source_end - token.source_start + 1
		local node = token.node
		local first = token.source_start
		positions.locate(node, first, token.source_end, locate)
		if node is nodes.Link and node.kind ~= "inline" and node.content[1] then
			local label = node.content[1] as nodes.Text
			positions.locate(label, first + 1, first + #label.content, locate)
		elseif node is nodes.Other then
			-- A rejected link suffix or footnote stays literal, byte by byte.
			for _, child in ipairs(node.content) do
				local length = #(nodes.content(child) as string)
				positions.locate(child, first, first + length - 1, locate)
				first = first + length
			end
		end
	end
	return positions.remap(text, tokens.pattern, widths, locate)
end

-- Put the nodes of one pass back in place of its placeholders. Math can also
-- split other leaves, such as a citation locator; links and footnotes occur
-- only in text. The replacements are already located (see locator).
function inline_tokens.expand(list: {Inline}, group: {Token}, any_leaf?: boolean): {Inline}
	if #group == 0 then return list end
	local replacements: {string: Inline} = {}
	for _, token in ipairs(group) do replacements[token.token] = token.node end
	local result: {Inline} = {}
	for _, node in ipairs(list) do
		local content = nodes.content(node)
		if content is string and (any_leaf or node is nodes.Text) then
			local text = content as string
			local first = 1
			local function append(last: integer)
				if last < first then return end
				if first == 1 and last == #text then
					result[#result + 1] = node
					return
				end
				local part: {string: any} = {}
				for key, value in pairs(node as {string: any}) do part[key] = value end
				part.content = text:sub(first, last)
				positions.slice(node, part, first, last)
				result[#result + 1] = part as Inline
			end
			for at, token, after in text:gmatch("()(" .. tokens.pattern .. ")()") do
				local replacement = replacements[token]
				if replacement then
					append((at as integer) - 1)
					first = after as integer
					result[#result + 1] = replacement
				end
			end
			append(#text)
		else
			local inner = nodes.inline_content(node)
			if inner then nodes.refill(inner, inline_tokens.expand(inner, group, any_leaf)) end
			result[#result + 1] = node
		end
	end
	return result
end

return inline_tokens
