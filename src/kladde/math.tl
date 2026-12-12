local type Token = require("kladde.inline_tokens").Token
local spans = require("kladde.spans")
local nodes = require("kladde.nodes")
local placeholders = require("kladde.tokens")
local type diagnostics = require("kladde.diagnostics")

local type Inline = nodes.Inline

local record Options
	allow_display: boolean
end

local enum WarningKind
	"empty"
	"unclosed"
	"display-in-table"
end

local enum WarningCategory
	"math-delimiter"
end

local record Warning is diagnostics.Issue
	category: WarningCategory
	kind: WarningKind
end

-- Types are exported as aliases: nested records would emit runtime tables.
local record math_parser
	type Options = Options
	type WarningCategory = WarningCategory
	type WarningKind = WarningKind
	type Warning = Warning
end

-- Whether math opened by this delimiter (from spans.math_span) is display math.
local DISPLAY: {string: boolean} = { ["\\("] = false, ["\\["] = true, ["$$"] = true, ["$"] = false }

-- Protect math before the general inline grammar runs. This keeps Markdown
-- markers inside math literal and lets malformed delimiters coexist with other
-- inline constructs instead of making the entire line fall back to plain text.
-- Malformed math becomes a placeholder for its literal text, so the later
-- grammar does not read its characters either.
function math_parser.protect_inlines(input: string, options?: Options): string, {Token}, {Warning}
	options = options or {}
	local allow_display = options.allow_display ~= false
	local prefix = placeholders.prefix(input, "M")
	local tokens: {Token} = {}
	local warnings: {Warning} = {}
	local output: {string} = {}
	local index = 1

	local function protect(node: Inline, last: integer)
		local token = placeholders.make(prefix, #tokens + 1)
		tokens[#tokens + 1] = { token = token, node = node, source_start = index, source_end = last }
		output[#output + 1] = token
		index = last + 1
	end

	local function warn(kind: WarningKind, delimiter: string)
		warnings[#warnings + 1] = { category = "math-delimiter", kind = kind, delimiter = delimiter, position = index }
	end

	while index <= #input do
		local character = input:sub(index, index)
		-- Code spans and TeX commands with their arguments stay opaque, exactly as
		-- in every other pass (see spans).
		local opaque = (character == "`" and not spans.is_escaped(input, index)
			and spans.code_or_run_end(input, index))
			or (character == "\\" and spans.command_end(input, index))
		-- Delimiters pair exactly as in every other pass (spans.math_span).
		local opening, closing = spans.math_span(input, index)

		if opaque then
			output[#output + 1] = input:sub(index, opaque)
			index = opaque + 1
		elseif opening then
			local width = #opening
			local last = closing and closing + width - 1 or index + width - 1
			if not closing or closing == index + width then
				warn(closing and "empty" or "unclosed", opening)
				protect(nodes.text(input:sub(index, last)), last)
			elseif DISPLAY[opening] and not allow_display then
				warn("display-in-table", opening)
				protect(nodes.text(input:sub(index, last)), last)
			elseif DISPLAY[opening] then
				protect(nodes.display_math(input:sub(index + width, closing - 1)), last)
			else
				protect(nodes.inline_math(input:sub(index, last)), last)
			end
		else
			output[#output + 1] = character
			index = index + 1
		end
	end

	return table.concat(output), tokens, warnings
end

return math_parser
