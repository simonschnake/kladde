-- HTML character references in Markdown text, link destinations and titles:
-- &ouml;, &#246; and &#xF6; all stand for ö (CommonMark, "Entity and
-- numeric character references"). Code and raw TeX keep them literally.
local character_references = {}

local REPLACEMENT = "\u{FFFD}"
local NAMES_FILE = "luaxml-namedentities"

-- HTML's named references come from LuaXML's table, which TeX Live ships, so
-- Kladde carries no copy of its 2125 names. It is read at the first name, by
-- kpse inside TeX or else from package.path; without it names stay text.
local names: {string: string}
local function named(name: string): string
	if not names then
		names = {}
		local found, path = pcall(function(): string return kpse.find_file(NAMES_FILE .. ".lua", "lua") end)
		path = found and path or package.searchpath(NAMES_FILE, package.path)
		if path then
			local loaded, result = pcall(dofile, path)
			if loaded and type(result) == "table" then names = result as {string: string} end
		end
	end
	return names[name]
end

-- TeX reads a control character as invalid input, so a reference to one that
-- HTML shows as white space becomes a space, and any other a replacement
-- character, as the null character always is.
local function character(code: integer): string
	if code == 9 or code == 10 or code == 12 or code == 13 then return " " end
	if code < 32 or code == 127 or (code >= 0xD800 and code <= 0xDFFF) or code > 0x10FFFF then
		return REPLACEMENT
	end
	return utf8.char(code)
end

-- The characters a reference names, from its text between & and ;, or nil
-- when it names none: a known entity name, # and up to seven decimal digits,
-- or #x and up to six hexadecimal digits.
function character_references.decode(body: string): string
	local digits = body:match("^#(%d+)$")
	if digits and #digits <= 7 then return character(math.tointeger(tonumber(digits))) end
	digits = body:match("^#[xX](%x+)$")
	if digits and #digits <= 6 then return character(math.tointeger(tonumber(digits, 16))) end
	return body:match("^%a%w*$") and named(body)
end

-- The reference at position in text: its characters and the position after
-- the closing semicolon, or nil.
function character_references.at(text: string, position: integer): string, integer
	local body = text:match("^&(#?%w+);", position)
	local characters = body and character_references.decode(body)
	if characters then return characters, position + #body + 2 end
	return nil
end

return character_references
