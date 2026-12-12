-- The one set of rules every pass uses to decide what is code, math or raw
-- TeX: comment protection, diagnostics, footnotes, links, math, the inline
-- grammar and table cells. Passes that disagree desynchronise each other, so
-- no pass may scan these constructs on its own.

local placeholders = require("kladde.tokens")

local spans = {}

-- Whether the character at position is escaped by an odd run of backslashes.
function spans.is_escaped(input: string, position: integer): boolean
	local index = position - 1
	while index >= 1 and input:byte(index) == 92 do index = index - 1 end
	return (position - 1 - index) % 2 == 1
end

-- The next unescaped occurrence of delimiter at or after start.
function spans.find_unescaped(input: string, delimiter: string, start: integer): integer
	local index = input:find(delimiter, start, true)
	while index and spans.is_escaped(input, index) do
		index = input:find(delimiter, index + #delimiter, true)
	end
	return index
end

-- Inline passes see several paragraphs at once; no inline construct may run
-- past the next blank line.
local function paragraph_end(source: string, position: integer): integer
	return (source:find("\n[ \t]*\n", position))
end

-- Length of the backtick run at position (0 when there is none).
function spans.run_length(source: string, position: integer): integer
	local run = source:match("^`+", position)
	return run and #run or 0
end

-- A CommonMark code span: a run of n backticks is closed by the next run of
-- exactly n backticks in the same paragraph. Returns the index of the last
-- closing backtick, or nil when the run at position is escaped or has no
-- partner; such a run is literal text and callers skip all of it.
function spans.code_end(source: string, position: integer): integer
	if source:sub(position, position) ~= "`" or spans.is_escaped(source, position) then
		return nil
	end
	local length = spans.run_length(source, position)
	local limit = paragraph_end(source, position + length) or #source + 1
	local index = position + length
	while true do
		local first, last = source:find("`+", index)
		if not first or first >= limit then return nil end
		if last - first + 1 == length then return last end
		index = last + 1
	end
end

-- Where a construct starting at position ends when it is not a code span: a
-- matched span, or the whole unmatched run as literal text.
function spans.code_or_run_end(source: string, position: integer): integer
	return spans.code_end(source, position) or position + spans.run_length(source, position) - 1
end

-- The next unescaped delimiter at or after start within the same paragraph.
function spans.find_closing(source: string, delimiter: string, start: integer): integer
	local limit = paragraph_end(source, start) or #source + 1
	local found = spans.find_unescaped(source, delimiter, start)
	if found and found < limit then return found end
	return nil
end

-- Math at position: its opening delimiter and where the closing one starts,
-- or just the opening delimiter when it is never closed in the paragraph.
-- A single $ is not closed by the first half of a $$.
function spans.math_span(source: string, position: integer): string, integer
	local character = source:sub(position, position)
	local pair = source:sub(position, position + 1)
	if (pair == "\\(" or pair == "\\[") and not spans.is_escaped(source, position) then
		return pair, spans.find_closing(source, pair == "\\(" and "\\)" or "\\]", position + 2)
	end
	if character ~= "$" or spans.is_escaped(source, position) then return nil end
	if pair == "$$" then
		return "$$", spans.find_closing(source, "$$", position + 2)
	end
	local closing = spans.find_closing(source, "$", position + 1)
	while closing and source:sub(closing, closing + 1) == "$$" do
		closing = spans.find_closing(source, "$", closing + 2)
	end
	return "$", closing
end

-- The closing delimiter for an opening one from math_span.
function spans.math_closer(opening: string): string
	if opening == "\\(" then return "\\)" end
	if opening == "\\[" then return "\\]" end
	return opening
end

-- One argument starting at index, read as TeX reads it: in {...} only braces
-- count; in [...] braces nest and the first ] outside them (brackets nest,
-- forgivingly) closes it. Returns the index of its last character, or nil and
-- why: "unclosed", "invalid" (a } with no {, or a % whose comment would hide
-- the closing ], neither of which TeX reads as an optional argument) or
-- "placeholder" (an earlier pass replaced characters inside it, so the
-- placeholder belongs to that pass).
local function argument_end(source: string, index: integer): integer, string
	local optional = source:sub(index, index) == "["
	local braces, brackets = optional and 0 or 1, optional and 1 or 0
	local group = index + 1
	while group <= #source do
		local character = source:sub(group, group)
		if placeholders.markers:find(character, 1, true) then return nil, "placeholder" end
		if character == "\\" then
			local escaped = source:sub(group + 1, group + 1)
			if escaped ~= "" and placeholders.markers:find(escaped, 1, true) then return nil, "placeholder" end
			group = group + 1
		elseif character == "{" then
			braces = braces + 1
		elseif character == "%" and optional then
			return nil, "invalid"
		elseif character == "}" then
			if braces == 0 then return nil, "invalid" end
			braces = braces - 1
			if not optional and braces == 0 then return group end
		elseif optional and braces == 0 then
			if character == "[" then brackets = brackets + 1 end
			if character == "]" then
				brackets = brackets - 1
				if brackets == 0 then return group end
			end
		end
		group = group + 1
	end
	return nil, "unclosed"
end

-- A TeX command (backslash, letters or @, optional star) with its bracket and
-- brace arguments, which every pass treats as opaque raw TeX. Returns the
-- index of its last character, or nil when no command starts at position.
function spans.command_end(source: string, position: integer): integer
	local command = source:match("^\\[%a@]+%*?", position)
	if not command then return nil end
	local index = position + #command
	while source:sub(index, index) == "{" or source:sub(index, index) == "[" do
		local optional = source:sub(index, index) == "["
		local last, problem = argument_end(source, index)
		-- An unclosed mandatory argument runs to the end of the source; an
		-- unclosed or unreadable optional one is ordinary text.
		if problem == "unclosed" and not optional then return #source end
		if not last then break end
		-- [label](destination) after a command is a Markdown link, not an argument.
		-- Later passes see a placeholder where the link pass kept "(...)" as
		-- literal text, which counts the same. Other placeholders stand for
		-- constructs that never start with "(" (a whole link starts with "[").
		if optional and (source:sub(last + 1, last + 1) == "(" or placeholders.is_paren(source, last + 1)) then break end
		index = last + 1
	end
	return index - 1
end

-- A fence starts at this line of the enclosing container. Return the first
-- byte after the block, opening indentation, content start, closing line
-- start (nil for an unclosed fence), and info string.
function spans.line_fence(source: string, position: integer): integer, integer, integer, integer, string
	local indent = #source:match("^ ? ? ?", position)
	local opening = position + indent
	local character = source:sub(opening, opening)
	if character ~= "`" and character ~= "~" then return nil end
	local run, info = source:match("^(" .. character .. "+)([^\n]*)", opening)
	if #run < 3 or (character == "`" and info:find("`", 1, true)) then return nil end
	local newline = source:find("\n", opening, true) or #source + 1
	local content = math.min(newline + 1, #source + 1)
	local line = content
	local closing = "^ ? ? ?(" .. character .. "+)[ \t]*$"
	while line <= #source do
		local stop = source:find("\n", line, true) or #source + 1
		local candidate = source:sub(line, stop - 1):match(closing)
		if candidate and #candidate >= #run then return stop, indent, content, line, info end
		line = stop + 1
	end
	return #source + 1, indent, content, nil, info
end

return spans
