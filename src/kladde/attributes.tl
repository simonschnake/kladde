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

-- An image or figure size as written: "60%" or a length such as "3cm".
local record Size
	width: string
	height: string
end

local record attributes
	type Attributes = Attributes
	type Size = Size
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

-- The attributes of a div fence, read once for divs.select and the outline.
-- A bare word is the one class. In braces the classes are read even when
-- other parts are malformed, so a typo in a value does not change which
-- environment the div is; the id, overlay and pairs need a valid list.
function attributes.fence(text: string): Attributes
	if text == "" then return { classes = {}, pairs = {} } end
	if text:sub(1, 1) ~= "{" then return { classes = { text }, pairs = {} } end
	local parsed = attributes.parse(text:sub(2, -2))
	local result: Attributes = { classes = {}, pairs = parsed and parsed.pairs or {},
		id = parsed and parsed.id, overlay = parsed and parsed.overlay }
	-- Quoted values may themselves contain dots.
	local unquoted = text:gsub('"[^"]*"', '""'):gsub("'[^']*'", "''")
	for class in unquoted:sub(2, -2):gmatch("%S+") do
		if class:match("^%.[%w_-]+$") then result.classes[#result.classes + 1] = class:sub(2) end
	end
	return result
end

local length_units: {string: boolean} = { em = true, ex = true, cm = true, mm = true, pt = true, ["in"] = true }

-- Whether value is a size: a length in one of length_units or a percentage.
local function is_size(value: string): boolean
	local unit = value:match("^%d*%.?%d+(%a*)$")
	if unit then return length_units[unit] == true end
	return value:match("^%d*%.?%d+%%$") ~= nil
end

local size_hint = "use a percentage (width=60%, height=60%) or a length in em, ex, cm, mm, pt or in"

-- The width= and height= of pairs_list as written (each may be nil), or nil
-- and a message naming the first value that is not a size.
function attributes.size(pairs_list: {{string}}): Size, string
	local size: Size = {}
	for _, pair in ipairs(pairs_list) do
		local key, value = pair[1], pair[2]
		if key == "width" or key == "height" then
			if not is_size(value) then return nil, key .. "=" .. value .. " is not a size; " .. size_hint end
			if key == "width" then size.width = value else size.height = value end
		end
	end
	return size
end

-- The size of an image's {...}, text being the part between the braces.
-- nil and nil when text is no attribute list (it stays text, as {x} does);
-- nil and a message for attributes an image cannot take.
function attributes.image_size(text: string): Size, string
	local parsed = attributes.parse(text)
	if not parsed then return nil, nil end
	if parsed.id or #parsed.classes > 0 or parsed.overlay then
		return nil, "image attributes {" .. text .. "}: only width= and height= are supported"
	end
	for _, pair in ipairs(parsed.pairs) do
		if pair[1] ~= "width" and pair[1] ~= "height" then
			return nil, "image attribute " .. pair[1] .. "= is not supported; only width= and height= are"
		end
	end
	local size, problem = attributes.size(parsed.pairs)
	if problem then return nil, "image attribute " .. problem end
	return size
end

-- The overlay specification as Beamer writes it, or "".
function attributes.overlay(spec: string): string
	if not spec or spec == "" then return "" end
	return "<" .. spec .. ">"
end

return attributes
