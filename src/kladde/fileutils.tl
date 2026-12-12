local lfs = require("lfs")
local md5 = require("md5")

local record fileutils
	-- The directory separator of the running system ("\\" on Windows); a
	-- field, so that tests can take the Windows path on any system.
	path_separator: string
end

fileutils.path_separator = package.config:sub(1, 1)

local function is_windows_absolute_path(path: string): boolean
	return path:match("^%a:[/\\]") ~= nil
end

local function is_absolute_path(path: string): boolean
	return path:sub(1, 1) == "/" or is_windows_absolute_path(path)
end

local function join_path(base: string, part: string): string
	if base == "" then
		return part
	end
	return base .. fileutils.path_separator .. part
end

-- Function to read file content
function fileutils.read_file(path: string): string, string
	local file = io.open(path, "r")
	if not file then
		return nil, "Unable to open file: " .. path
	end
	local content = file:read("*a")
	file:close()
	return content
end


-- A staging folder of save_file (hidden or not) this old was left by a run
-- that crashed.
-- The next save in the same folder removes it; a running save is younger.
local STALE_SECONDS = 3600

local function remove_stale_stages(parent: string, now: integer)
	local folder = parent == "" and "." or parent
	if lfs.attributes(folder, "mode") ~= "directory" then return end
	local stale: {string} = {}
	for name in lfs.dir(folder) do
		local stamp = math.tointeger(tonumber(name:match("^%.?kladde%-tmp%-(%d+)%-%d+$")))
		if stamp and stamp < now - STALE_SECONDS then stale[#stale + 1] = parent .. name end
	end
	for _, stage in ipairs(stale) do
		os.remove(join_path(stage, "output"))
		lfs.rmdir(stage)
	end
end

-- Publish only after both writing and closing succeed. The temporary file
-- lives beside the destination so renaming it stays on the same filesystem.
-- Its folder name must not start with a dot: inside LuaLaTeX, openout_any=p
-- (TeX Live's default) refuses to create or write such paths. Outside TeX,
-- hidden = true stages in .kladde-tmp-* instead, so a user's folder shows
-- no staging folder while the CLI publishes its PDF there. The content is
-- written as given, byte for byte, so it may be binary.
function fileutils.save_file(path: string, content: string, hidden?: boolean): boolean, string
	local message = "Unable to write file: " .. path
	local parent = path:match("^(.*[/\\])") or ""
	local stamp, attempt = os.time(), 0
	remove_stale_stages(parent, stamp)
	local stage: string
	while true do
		attempt = attempt + 1
		stage = parent .. (hidden and ".kladde-tmp-%d-%d" or "kladde-tmp-%d-%d"):format(stamp, attempt)
		local created, problem = lfs.mkdir(stage)
		if created then break end
		if not lfs.symlinkattributes(stage, "mode") then return nil, message .. ": " .. problem end
	end
	local temporary = join_path(stage, "output")
	local file, problem = io.open(temporary, "wb")
	if file then
		local written, write_error = file:write(content)
		local closed, close_error = file:close()
		if not written then
			problem = write_error
		elseif not closed then
			problem = close_error
		else
			local published: boolean
			published, problem = os.rename(temporary, path)
			-- On Windows rename can refuse an existing destination. The
			-- complete replacement is ready, so remove only the old file.
			if not published and fileutils.path_separator == "\\" and lfs.symlinkattributes(path, "mode") == "file" then
				local removed: boolean
				removed, problem = os.remove(path)
				if removed then published, problem = os.rename(temporary, path) end
			end
			if published then
				lfs.rmdir(stage)
				return true
			end
		end
	end
	os.remove(temporary)
	lfs.rmdir(stage)
	return nil, message .. ": " .. tostring(problem)
end

-- Function to create a directory if it doesn't exist
function fileutils.create_directory(path?: string): boolean, string
	if path == nil or path == "" then
		return nil, "Unable to create directory: empty path"
	end

	local current = ""
	if is_absolute_path(path) then
		current = path:sub(1, 1)
	end

	for part in path:gmatch("[^/\\]+") do
		current = join_path(current, part)

		local mode = lfs.attributes(current, "mode")
		if mode == nil then
			local ok, err = lfs.mkdir(current)
			if not ok and lfs.attributes(current, "mode") ~= "directory" then
				return nil, "Unable to create directory '" .. current .. "': " .. tostring(err)
			end
		elseif mode ~= "directory" then
			return nil, "Unable to create directory '" .. current .. "': path exists and is not a directory"
		end
	end

	return true
end

-- Function to get the output filename
function fileutils.get_output_filename(input_path: string, out_dir: string): string
	local _, name_with_ext = string.match(input_path, "(.-)([^\\/]-%.?([^%.\\/]*))$")
	local name = name_with_ext:match("(.+)%..+$") -- Extract name without extension
	local md5_hash = md5.sumhexa(input_path)
	return out_dir .. "/" .. (name or name_with_ext) .. "_" .. md5_hash .. ".tex"
end

-- The first line of a file, or nil when it cannot be read.
function fileutils.first_line(path: string): string
	local file = io.open(path, "r")
	if not file then return nil end
	local line = file:read("*l")
	file:close()
	return line
end

return fileutils
