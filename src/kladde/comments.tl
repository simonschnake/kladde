-- Hide HTML comments from Markdown parsing, then restore them as TeX comments.
local spans = require("kladde.spans")
local record CommentToken
	token: string
	content: string
	source_end: integer
	protected_position: integer
	-- false for a comment that runs to the end without -->.
	closed: boolean
	-- The comment as written, <!-- and --> included.
	original: string
end

local record CodeFence
	last_line: integer
	closed: boolean
end

local record comments
	type Fence = CodeFence
	type Token = CommentToken
end

function comments.protect(source: string, find_fences: function(string): {integer: CodeFence}): string, {CommentToken}, string, {integer: CodeFence}
	local prefix = "KLADDECOMMENT"
	while source:find(prefix, 1, true) do
		prefix = prefix .. "X"
	end
	local output, masked: {string}, {string} = {}, {}
	local tokens: {CommentToken} = {}
	local fences: {integer: CodeFence} = {}
	local starts: {integer} = {}
	local fence_source = source
	if source:find("```", 1, true) or source:find("~~~", 1, true) then
		local start = 1
		while start do
			starts[#starts + 1] = start
			local newline = source:find("\n", start, true)
			start = newline and newline + 1
		end
		fences = find_fences(fence_source)
	end
	local position, protected_position, line = 1, 1, 1
	while position <= #source do
		-- Comments inside fenced code and code spans stay literal (see spans).
		local fence = position == starts[line] and fences[line]
		local code_end = fence and ((starts[fence.last_line + 1] or (#source + 1)) - 1) or nil
		local literal_end: integer
		if not code_end and source:sub(position, position) == "`" then
			code_end = spans.code_end(source, position)
			literal_end = position + spans.run_length(source, position) - 1
			local next_line = line + 1
			while code_end and starts[next_line] and starts[next_line] <= code_end do
				if fences[next_line] then
					code_end = nil
					break
				end
				next_line = next_line + 1
			end
		end
		if code_end then
			local code = source:sub(position, code_end)
			output[#output + 1] = code
			masked[#masked + 1] = code:gsub("[^\n]", " ")
			position = code_end + 1
		elseif source:sub(position, position + 3) == "<!--" then
			-- <!--> and <!---> are complete, empty comments (CommonMark 0.31).
			local closing = source:find("-->", position + 2, true)
			local ending = closing and closing + 2 or #source
			local original = source:sub(position, ending)
			local content = source:sub(position + 4, closing and math.max(closing, position + 4) - 1 or #source)
			local token = prefix .. tostring(#tokens + 1) .. "END"
			tokens[#tokens + 1] = {
				token = token,
				content = content,
				source_end = ending + 1,
				protected_position = protected_position,
				closed = closing ~= nil,
				original = original,
			}
			output[#output + 1] = token
			-- Preserve locations for diagnostics in the remaining source.
			local blank = original:gsub("[^\r\n]", " ")
			masked[#masked + 1] = blank
			-- A fence-looking line inside an HTML comment may have hidden a
			-- real fence later in the prescan. Rescan without that comment.
			local comment_line = line + 1
			while starts[comment_line] and starts[comment_line] <= ending do
				if fences[comment_line] then
					fence_source = fence_source:sub(1, position - 1) .. blank .. fence_source:sub(ending + 1)
					fences = find_fences(fence_source)
					break
				end
				comment_line = comment_line + 1
			end
			position = ending + 1
		else
			local ending = literal_end or position
			local literal = source:sub(position, ending)
			output[#output + 1], masked[#masked + 1] = literal, literal
			position = ending + 1
		end
		while starts[line + 1] and starts[line + 1] <= position do line = line + 1 end
		protected_position = protected_position + #output[#output]
	end
	return table.concat(output), tokens, table.concat(masked), fences
end

-- The source line of every line of the protected text: entry i is the
-- number of newlines in source before the start of protected line i, so
-- the line after the leading newline of "\n" .. body is body line 1. A
-- comment spanning lines shifts every line after it.
function comments.line_numbers(source: string, protected: string, tokens: {CommentToken}): {integer}
	local numbers: {integer} = {}
	local token_index, offset = 1, 0
	local source_line, scanned = 0, 1
	local line_start = 1
	while line_start do
		while tokens[token_index] and tokens[token_index].protected_position < line_start do
			local comment = tokens[token_index]
			offset = comment.source_end - comment.protected_position - #comment.token
			token_index = token_index + 1
		end
		local position = line_start + offset
		local newline = source:find("\n", scanned, true)
		while newline and newline < position do
			source_line = source_line + 1
			newline = source:find("\n", newline + 1, true)
		end
		scanned = position
		numbers[#numbers + 1] = source_line
		local next_newline = protected:find("\n", line_start, true)
		line_start = next_newline and next_newline + 1
	end
	return numbers
end

-- text without its comment placeholders.
function comments.strip(text: string): string
	return (text:gsub("KLADDECOMMENTX*%d+END", ""))
end

-- Whether text is blank once its comment placeholders are left out.
function comments.blank(text: string): boolean
	return not comments.strip(text):find("%S")
end

-- Whether a line of protected source starts with a comment placeholder.
-- Such a line starts a block, as an HTML comment does in CommonMark.
function comments.starts_line(line: string): boolean
	return line:match("^[ \t]*KLADDECOMMENTX*%d+END") ~= nil
end

function comments.restore(output: string, tokens?: {CommentToken}): string
	for _, comment in ipairs(tokens or {}) do
		local content = comment.content:gsub("\r\n", "\n"):gsub("\r", "\n")
		local parts: {string} = {}
		local position = 1
		while true do
			local start, finish = output:find(comment.token, position, true)
			if not start then break end
			parts[#parts + 1] = output:sub(position, start - 1)
			local cursor = finish + 1
			local spaces = output:match("^[ \t]*", cursor)
			cursor = cursor + #spaces
			-- Source line markers (see write) after a comment belong to the
			-- next line: they move behind its newline.
			local markers: {string} = {}
			while true do
				local marker = output:match("^\1[^\2]*\2", cursor)
				if not marker then break end
				markers[#markers + 1] = marker
				cursor = cursor + #marker
			end
			local newline = output:match("^\r?\n?", cursor)
			cursor = cursor + #newline
			-- Terminate every comment before any following text or generated brace.
			-- Move following spaces before the comment: TeX ignores line-leading spaces.
			parts[#parts + 1] = spaces .. "%" .. content:gsub("\n", "\n%%") .. (newline ~= "" and newline or "\n")
				.. table.concat(markers)
			position = cursor
		end
		parts[#parts + 1] = output:sub(position)
		output = table.concat(parts)
	end
	return output
end

return comments
