local inline_tokens = require("kladde.inline_tokens")
local delimiters = require("kladde.delimiters")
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

-- The math placeholders of one pass. The prefix comes from tokens.prefix, so
-- text in the source that looks like a placeholder is never replaced.
local record Tokens
	prefix: string
	nodes: {Inline}
end

-- Types are exported as aliases: nested records would emit runtime tables.
local record math_parser
	type Options = Options
	type Tokens = Tokens
	type WarningCategory = WarningCategory
	type WarningKind = WarningKind
	type Warning = Warning
end

local function add_token(tokens: Tokens, node: Inline): string
	tokens.nodes[#tokens.nodes + 1] = node
	return placeholders.make(tokens.prefix, #tokens.nodes)
end

local function warn(warnings: {Warning}, kind: WarningKind, delimiter: string, position: integer)
	warnings[#warnings + 1] = {
		category = "math-delimiter",
		kind = kind,
		delimiter = delimiter,
		position = position,
	}
end

-- Protect math before the general inline grammar runs.  This keeps Markdown
-- markers inside math literal and lets malformed delimiters coexist with other
-- inline constructs instead of making the entire line fall back to plain text.
function math_parser.protect_inlines(input: string, options?: Options): string, Tokens, {Warning}
	options = options or {}
	local allow_display = options.allow_display ~= false
	local tokens: Tokens = { prefix = placeholders.prefix(input, "M"), nodes = {} }
	local warnings: {Warning} = {}
	local output: {string} = {}
	local index = 1

	while index <= #input do
		local character = input:sub(index, index)
		-- Code spans and TeX commands with their arguments stay opaque, exactly as
		-- in every other pass (see spans).
		local opaque = (character == "`" and not delimiters.is_escaped(input, index)
			and spans.code_or_run_end(input, index))
			or (character == "\\" and spans.command_end(input, index))

		-- Delimiters pair exactly as in every other pass (spans.math_span).
		local opening, closing = spans.math_span(input, index)

		if opaque then
			output[#output + 1] = input:sub(index, opaque)
			index = opaque + 1
		elseif opening == "\\(" then
			if closing and closing > index + 2 then
				output[#output + 1] = add_token(tokens, nodes.inline_math(input:sub(index, closing + 1)))
				index = closing + 2
			else
				warn(warnings, closing and "empty" or "unclosed", "\\(", index)
				local ending = closing and closing + 1 or index + 1
				output[#output + 1] = add_token(tokens, nodes.text(input:sub(index, ending)))
				index = ending + 1
			end
		elseif opening == "\\[" then
			if closing and closing > index + 2 and allow_display then
				output[#output + 1] = add_token(tokens, nodes.display_math(input:sub(index + 2, closing - 1)))
				index = closing + 2
			elseif closing and closing > index + 2 then
				warn(warnings, "display-in-table", "\\[", index)
				output[#output + 1] = add_token(tokens, nodes.text(input:sub(index, closing + 1)))
				index = closing + 2
			else
				warn(warnings, closing and "empty" or "unclosed", "\\[", index)
				local ending = closing and closing + 1 or index + 1
				output[#output + 1] = add_token(tokens, nodes.text(input:sub(index, ending)))
				index = ending + 1
			end
		elseif opening == "$$" then
			if closing and closing > index + 2 and allow_display then
				output[#output + 1] = add_token(tokens, nodes.display_math(input:sub(index + 2, closing - 1)))
				index = closing + 2
			elseif closing and closing > index + 2 then
				warn(warnings, "display-in-table", "$$", index)
				output[#output + 1] = add_token(tokens, nodes.text(input:sub(index, closing + 1)))
				index = closing + 2
			else
				warn(warnings, closing and "empty" or "unclosed", "$$", index)
				local ending = closing and closing + 1 or index + 1
				output[#output + 1] = add_token(tokens, nodes.text(input:sub(index, ending)))
				index = ending + 1
			end
		elseif opening == "$" then
			if closing and closing > index + 1 then
				output[#output + 1] = add_token(tokens, nodes.inline_math(input:sub(index, closing)))
				index = closing + 1
			else
				warn(warnings, closing and "empty" or "unclosed", "$", index)
				local ending = closing or index
				output[#output + 1] = add_token(tokens, nodes.text(input:sub(index, ending)))
				index = ending + 1
			end
		else
			output[#output + 1] = character
			index = index + 1
		end
	end

	return table.concat(output), tokens, warnings
end

function math_parser.expand_tokens(ast: {Inline}, tokens: Tokens): {Inline}
	local replacements: {string: Inline} = {}
	for index, node in ipairs(tokens.nodes) do
		replacements[placeholders.make(tokens.prefix, index)] = node
	end
	return inline_tokens.expand(ast, replacements, true)
end

return math_parser
