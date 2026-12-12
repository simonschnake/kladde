-- Footnote syntax is protected before ordinary inline formatting is parsed.
local nodes = require("kladde.nodes")
local links = require("kladde.links")
local placeholders = require("kladde.tokens")
local type diagnostics = require("kladde.diagnostics")

local type Inline = nodes.Inline
local type Token = links.Token
local type Issue = diagnostics.Issue

local enum WarningCategory "footnote" end
local enum WarningKind
	"duplicate"
	"undefined"
	"nested-or-restricted"
	"unclosed"
end

local record Warning is Issue
	category: WarningCategory
	kind: WarningKind
end

-- Types are exported as aliases: nested records would emit runtime tables.
local record footnotes
	type WarningKind = WarningKind
	type Warning = Warning
end

local function literal(source: string): {Inline}
	local result: {Inline} = {}
	for character in source:gmatch(".") do
		result[#result + 1] = nodes.literal(character)
	end
	return result
end

-- Unclosed openers use "inline" or "reference" as the identifier.
local function footnote_warning(kind: WarningKind, identifier: string, position: integer): Warning
	return { category = "footnote", kind = kind, identifier = identifier, position = position }
end

-- Warnings from parse_content are passed through alongside footnote warnings.
function footnotes.protect<W is Issue>(
	source: string,
	resolve: function(identifier: string): nodes.Footnote,
	parse_content: function(content: string, position: integer): ({Inline}, {W}),
	disabled?: boolean
): string, {Token}, {Issue}
	local prefix = placeholders.prefix(source, "F")
	local output: {string} = {}
	local tokens: {Token} = {}
	local warnings: {Issue} = {}
	local function add(node: Inline, first: integer, last: integer)
		local token = placeholders.make(prefix, #tokens + 1)
		tokens[#tokens + 1] = { token = token, node = node, source_start = first, source_end = last }
		output[#output + 1] = token
	end
	local index = 1
	while index <= #source do
		local last = links.protected_end(source, index)
		local link = not last and links.match(source, index)
		local identifier, content: string, string
		local finish: integer
		if not last and not link then
			identifier = source:match("^%[%^([^%[%]%s]+)%]", index)
			if identifier then finish = index + #identifier + 2 end
			if source:sub(index, index + 1) == "^[" then
				local cursor, depth = index + 2, 1
				while cursor <= #source do
					local protected = links.protected_end(source, cursor)
					local character = source:sub(cursor, cursor)
					if protected then cursor = protected + 1
					else
						if character == "[" then depth = depth + 1 end
						if character == "]" then depth = depth - 1 end
						if depth == 0 then finish = cursor; break end
						cursor = cursor + 1
					end
				end
				if finish then content = source:sub(index + 2, finish - 1) end
			end
		end
		if finish then
			local node: Inline
			local kind: WarningKind
			if disabled then kind = "nested-or-restricted"
			elseif identifier then
				node = resolve and resolve(identifier)
				if not node then kind = "undefined" end
			else
				local parsed, inner_warnings = parse_content(content, index + 2)
				for _, warning in ipairs(inner_warnings) do warnings[#warnings + 1] = warning end
				local footnote = nodes.footnote(parsed)
				footnote.inline = true
				node = footnote
			end
			if not node then
				node = nodes.other(literal(source:sub(index, finish)))
				warnings[#warnings + 1] = footnote_warning(kind, identifier or "inline", index)
			end
			add(node, index, finish)
			index = finish + 1
		elseif last or link then
			local ending = last or link.finish
			output[#output + 1], index = source:sub(index, ending), ending + 1
		elseif source:sub(index, index + 1) == "^[" then
			-- A malformed opener must not introduce an unescaped TeX superscript.
			add(nodes.literal("^"), index, index)
			warnings[#warnings + 1] = footnote_warning("unclosed", "inline", index)
			index = index + 1
		elseif source:sub(index, index + 1) == "[^" then
			output[#output + 1] = "["
			add(nodes.literal("^"), index + 1, index + 1)
			warnings[#warnings + 1] = footnote_warning("unclosed", "reference", index)
			index = index + 2
		else
			output[#output + 1], index = source:sub(index, index), index + 1
		end
	end
	return table.concat(output), tokens, warnings
end

return footnotes
