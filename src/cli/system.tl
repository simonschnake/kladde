-- Files, paths, processes and the Kladde bundle, for the other CLI modules.

local lfs = require("lfs")
local type FrontMatter = require("kladde.front_matter")

-- LuaTeX additions to the Lua standard library.
local record TexOs
	exec: function({string}): boolean, string
	setenv: function(string, string)
end
local texos = os as any as TexOs

local function fail(message: string)
	io.stderr:write("kladde: ", message, "\n")
	os.exit(2)
end

local function shell_quote(value: string): string
	return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function hex(data: string): string
	return (data:gsub(".", function(char: string): string return ("%02x"):format(char:byte()) end))
end

local function directory_of(path: string): string
	return path:match("^(.*)/[^/]*$") or "."
end

local function absolute(path: string): string
	if path:sub(1, 2) == "~/" then
		path = (os.getenv("HOME") or "") .. path:sub(2)
	end
	if path:sub(1, 1) ~= "/" then
		path = lfs.currentdir() .. "/" .. path
	end
	local parts: {string} = {}
	for part in path:gmatch("[^/]+") do
		if part == ".." then
			table.remove(parts)
		elseif part ~= "." then
			parts[#parts + 1] = part
		end
	end
	return "/" .. table.concat(parts, "/")
end

local function is_file(path: string): boolean
	return lfs.attributes(path, "mode") == "file"
end

local function is_directory(path: string): boolean
	return lfs.attributes(path, "mode") == "directory"
end

local function read_file(path: string, missing?: string): string
	local file, err = io.open(path, "rb")
	if not file and missing then fail(missing .. path) end
	if not file then error(err, 0) end
	local content = file:read("a")
	file:close()
	return content
end

local function write_file(path: string, content: string)
	local file, err = io.open(path, "wb")
	if not file then error(err, 0) end
	file:write(content)
	file:close()
end

-- Rewrite only on change, so unchanged files keep their timestamps. A symlink
-- left by an earlier build with other options is replaced, never written through.
local function update_file(path: string, content: string)
	if lfs.symlinkattributes(path, "mode") == "link" then os.remove(path) end
	if not is_file(path) or read_file(path) ~= content then
		write_file(path, content)
	end
end

-- Point a fixed name in the build directory at a user's file.
local function link_file(target: string, path: string)
	-- latexmk compares contents, so a fresh link to the same file costs nothing.
	if lfs.symlinkattributes(path, "mode") then os.remove(path) end
	local ok, err = lfs.link(target, path, true)
	if not ok then error(err, 0) end
end

-- Remove a file this tool wrote, if the current options no longer need it.
local function remove_file(path: string)
	if lfs.symlinkattributes(path, "mode") then os.remove(path) end
end

local function make_directories(path: string)
	local current = ""
	for part in path:gmatch("[^/]+") do
		current = current .. "/" .. part
		if not is_directory(current) then
			local ok, err = lfs.mkdir(current)
			if not ok and not is_directory(current) then error(err, 0) end
		end
	end
end

-- Follow symlinks, so a link such as ~/.local/bin/kladde finds the files
-- installed next to the script it points to. The chain ends: the system
-- resolved it (up to its own limit) when texlua opened the script.
local function resolve_links(path: string): string
	while lfs.symlinkattributes(path, "mode") == "link" do
		local pipe = io.popen("readlink " .. shell_quote(path))
		local target = pipe:read("l")
		pipe:close()
		if not target or target == "" then return path end
		if target:sub(1, 1) ~= "/" then target = directory_of(path) .. "/" .. target end
		path = absolute(target)
	end
	return path
end

-- The directory holding this script. In a checkout it also holds kladde.sty,
-- kladde.lua and templates/; installed, Kpathsea finds those.
local function script_directory(): string
	return directory_of(resolve_links(absolute(arg[0])))
end

-- The Kladde bundle beside the script or in the TeX tree, so the CLI reads
-- Markdown exactly as \mdinput does; its modules are then found by require.
local bundle_loaded = false
local function load_bundle(root: string)
	if bundle_loaded then return end
	local bundle = root .. "/kladde.lua"
	if not is_file(bundle) then
		kpse.set_program_name("luatex")
		bundle = kpse.find_file("kladde.lua", "lua")
		if not bundle then fail("kladde.lua not found beside the CLI or in the TeX tree") end
	end
	dofile(bundle)
	bundle_loaded = true
end

local function extension_of(path: string): string
	return (path:match("%.([^./]+)$") or ""):lower()
end

-- Copy beside the destination, then rename, so readers never see half a
-- PDF (see fileutils.save_file). The latexmk hooks publish without prepare,
-- so the bundle may not be loaded yet.
local function publish(source: string, destination: string)
	load_bundle(script_directory())
	local saved, err = require("kladde.fileutils").save_file(destination, read_file(source), true)
	if not saved then error(err, 0) end
end

local function front_matter_module(root: string): FrontMatter
	load_bundle(root)
	return require("kladde.front_matter")
end

local function unique(list: {string}): {string}
	local result: {string} = {}
	local seen: {string: boolean} = {}
	for _, item in ipairs(list) do
		if not seen[item] then
			seen[item] = true
			result[#result + 1] = item
		end
	end
	return result
end

local function shell_output(command: string): string
	local pipe = io.popen(command)
	local output = pipe:read("a")
	pipe:close()
	return (output:gsub("%s+$", ""))
end

return {
	texos = texos,
	fail = fail,
	shell_quote = shell_quote,
	hex = hex,
	directory_of = directory_of,
	absolute = absolute,
	is_file = is_file,
	is_directory = is_directory,
	read_file = read_file,
	write_file = write_file,
	update_file = update_file,
	link_file = link_file,
	remove_file = remove_file,
	make_directories = make_directories,
	resolve_links = resolve_links,
	script_directory = script_directory,
	load_bundle = load_bundle,
	extension_of = extension_of,
	publish = publish,
	front_matter_module = front_matter_module,
	unique = unique,
	shell_output = shell_output,
}
