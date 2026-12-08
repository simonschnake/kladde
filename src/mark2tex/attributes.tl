-- Pandoc-style attributes, {#id .class key=value key="a value"}, as headings,
-- div fences and spans carry them. One reader for all three, so a class or an
-- overlay means the same wherever it is written.
--
-- How they map to LaTeX (see LATEX-MAPPING.md):
--   heading at slide level  classes and key=value become frame options
--   div fence               the first non-reserved class is an environment
--   span                    every class is a command around the text
-- on=<spec> is a Beamer overlay specification <spec> everywhere.

local record Attributes
	id: string
	classes: {string}
	-- key=value pairs in source order, except on and the id.
	pairs: {{string}}
	-- The value of on=, the overlay specification.
	overlay: string
end

local record attributes
	type Attributes = Attributes
	visibility: {string: boolean}
	reserved_divs: {string: boolean}
end

-- Classes that select content or annotate a slide; they never become LaTeX.
attributes.visibility = { slides = true, script = true, instructor = true, student = true }
attributes.reserved_divs = { slides = true, script = true, instructor = true, student = true,
	notes = true, footer = true, columns = true, column = true, figure = true, caption = true }

local function unquote(value: string): string
	local quote = value:sub(1, 1)
	if (quote == '"' or quote == "'") and value:sub(-1) == quote and #value >= 2 then
		return value:sub(2, -2)
	end
	return value
end

-- text is the part between the braces. Returns nil when any token is not an
-- attribute, so text such as {x} or {a b} stays what it was.
function attributes.parse(text: string): Attributes
	local result: Attributes = { classes = {}, pairs = {} }
	local index = 1
	local found = false
	while true do
		local start = text:find("%S", index)
		if not start then break end
		local token_end: integer
		local _, quote_at = text:find("^[%a][%w_-]*=[\"']", start)
		if quote_at then
			local quote = text:sub(quote_at, quote_at)
			local close = text:find(quote, quote_at + 1, true)
			if not close then return nil end
			token_end = close
		else
			token_end = (text:find("%s", start) or #text + 1) - 1
		end
		local token = text:sub(start, token_end)
		local prefix, name = token:match("^([#.])([%w][%w_:.-]*)$")
		local pair_key, value = token:match("^([%a][%w_-]*)=(.+)$")
		if prefix == "#" and not result.id then
			result.id = name
		elseif prefix == "." then
			result.classes[#result.classes + 1] = name
		elseif pair_key then
			value = unquote(value)
			if pair_key == "on" then
				result.overlay = value
			else
				result.pairs[#result.pairs + 1] = { pair_key, value }
			end
		else
			return nil
		end
		found = true
		index = token_end + 1
	end
	if not found then return nil end
	return result
end

-- The overlay specification as Beamer writes it, or "".
function attributes.overlay(spec: string): string
	if not spec or spec == "" then return "" end
	return "<" .. spec .. ">"
end

return attributes
