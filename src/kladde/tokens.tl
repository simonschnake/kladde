-- Placeholders that the inline passes (footnotes, links, math) put into the
-- source while protecting a construct. They are framed by two control
-- characters that never occur in Markdown, so grammars can exclude them from
-- citation keys and TeX command names and never swallow a placeholder.

local START = string.char(30)
local FINISH = string.char(31)

local record tokens
	-- The two frame characters, for lpeg.S / pattern character classes.
	markers: string
	pattern: string
	-- The kind letter of a placeholder that stands for "(...)" text: the
	-- part after a link label that is no link there (see links.protect).
	PAREN: string
end

tokens.PAREN = "P"

tokens.markers = START .. FINISH
tokens.pattern = START .. "%a+%d+" .. FINISH

-- The placeholder prefix for one protection pass over source. Nested passes
-- (footnote content, link labels) see the placeholders of their outer pass in
-- their source, so each pass extends its kind letter until it is unused.
function tokens.prefix(source: string, kind: string): string
	local prefix = START .. kind
	while source:find(prefix, 1, true) do
		prefix = prefix .. "x"
	end
	return prefix
end

-- Whether a placeholder for "(...)" text starts at position. Every pass must
-- read what follows a [...] as the original source does (spans.command_end),
-- and only such a placeholder replaced a "(".
function tokens.is_paren(source: string, position: integer): boolean
	return source:match("^" .. START .. tokens.PAREN .. "x*%d", position) ~= nil
end

-- The placeholder number index under a prefix from tokens.prefix.
function tokens.make(prefix: string, index: integer): string
	return prefix .. tostring(index) .. FINISH
end

return tokens
