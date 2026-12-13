-- Check the relative links of the documentation: every linked file exists
-- under ROOT, and every #anchor names a heading of its Markdown file, as
-- GitHub and GitLab derive anchors from headings. Links to web addresses are
-- not followed; code blocks and code spans are skipped.
--
--   lua tests/doc_links.lua ROOT FILE.md...
--
-- make test runs it on the repository, and the archives run it on their
-- documentation folder, so a link from the shipped manual to a file that is
-- not shipped fails the build.

local root = assert(arg[1], "usage: lua tests/doc_links.lua ROOT FILE.md...")

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local content = file:read("a")
	file:close()
	return content
end

-- Lines outside fenced code blocks, with their line numbers.
local function prose_lines(text)
	local lines, fence = {}, nil
	local number = 0
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		number = number + 1
		-- As in CommonMark, the info string of a backtick fence holds no
		-- backtick, so ``` ``x`` ``` at a line start is a code span.
		local marker = line:match("^ ? ? ?(```+)[^`]*$") or line:match("^ ? ? ?(~~~+)")
		if fence then
			if marker and marker:sub(1, 1) == fence:sub(1, 1) and #marker >= #fence
				and line:match("^%s*[`~]+%s*$") then
				fence = nil
			end
		elseif marker then
			fence = marker
		else
			lines[#lines + 1] = { number = number, text = line }
		end
	end
	return lines
end

-- The anchor GitHub gives a heading: lower case, punctuation dropped,
-- spaces as hyphens, and -1, -2, ... for repeated headings.
local anchor_cache = {}
local function anchors(path)
	if anchor_cache[path] then return anchor_cache[path] end
	local result, seen = {}, {}
	for _, line in ipairs(prose_lines(read(path) or "")) do
		local heading = line.text:match("^#+%s+(.-)%s*#*%s*$")
		if heading then
			local slug = heading:lower():gsub("[^%w%s%-_\128-\255]", ""):gsub("%s", "-")
			local count = seen[slug]
			seen[slug] = (count or 0) + 1
			result[count and (slug .. "-" .. count) or slug] = true
		end
	end
	anchor_cache[path] = result
	return result
end

-- A file or a folder: opening a folder succeeds on macOS and Linux.
local function exists(path)
	local file = io.open(path, "rb")
	if file then file:close() end
	return file ~= nil
end

local function directory_of(path)
	return path:match("^(.*)/[^/]*$") or "."
end

-- a/b/../c becomes a/c, so a link cannot leave ROOT unnoticed.
local function normalize(path)
	local parts = {}
	for part in path:gmatch("[^/]+") do
		if part == ".." then
			if #parts == 0 then return nil end
			parts[#parts] = nil
		elseif part ~= "." then
			parts[#parts + 1] = part
		end
	end
	return table.concat(parts, "/")
end

local failures = 0
local function fail(file, line, message)
	io.stderr:write(("%s:%d: %s\n"):format(file, line, message))
	failures = failures + 1
end

for index = 2, #arg do
	local file = arg[index]
	local text = assert(read(root .. "/" .. file), "cannot read " .. root .. "/" .. file)
	for _, line in ipairs(prose_lines(text)) do
		local prose = line.text:gsub("``.-``", ""):gsub("`[^`]*`", "")
		for target in prose:gmatch("%]%(<?([^)%s>]+)>?[^)]*%)") do
			if not target:match("^%a[%w+.-]*:") then
				local path, anchor = target:match("^([^#]*)#?(.*)$")
				local resolved = path == "" and file or normalize(directory_of(file) .. "/" .. path)
				if not resolved then
					fail(file, line.number, "link leaves the documentation: " .. target)
				elseif not exists(root .. "/" .. resolved) then
					fail(file, line.number, "missing link target: " .. target)
				elseif anchor ~= "" and resolved:match("%.md$") and not anchors(root .. "/" .. resolved)[anchor] then
					fail(file, line.number, "no heading for anchor: " .. target)
				end
			end
		end
	end
end

if failures > 0 then
	io.stderr:write(("%d broken documentation link(s)\n"):format(failures))
	os.exit(1)
end
print(("Documentation links: %d file(s) checked under %s"):format(#arg - 1, root))
