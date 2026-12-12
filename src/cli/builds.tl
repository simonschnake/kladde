-- Build directories, their locks, pruning and --clean.
--
-- One directory per output PDF, so changing the title or another option only
-- rewrites document.tex and latexmk rebuilds in place. Each directory holds
--   kladde-build  the source and output paths; its mtime marks the last use
--   kladde-lock/  while a build or watch runs, with the owner's PID inside;
--                   it appears by rename, so it never lacks the PID file
-- Directories without the marker are never touched.

local lfs = require("lfs")
local type Types = require("cli.types")
local type Options = Types.Options
local cli_system = require("cli.system")
local absolute = cli_system.absolute
local fail = cli_system.fail
local hex = cli_system.hex
local is_directory = cli_system.is_directory
local is_file = cli_system.is_file
local read_file = cli_system.read_file
local shell_output = cli_system.shell_output
local update_file = cli_system.update_file
local write_file = cli_system.write_file

local MARKER = "kladde-build"
local LOCK = "kladde-lock"
local MAX_AGE = 30 * 24 * 60 * 60

local function builds_directory(): string
	local base = os.getenv("XDG_CACHE_HOME")
	if not base or base == "" then base = (os.getenv("HOME") or "/tmp") .. "/.cache" end
	return absolute(base) .. "/kladde/builds"
end

local function build_directory(options: Options): string
	return builds_directory() .. "/" .. hex(sha2.digest256(options.output)):sub(1, 32)
end

-- The shell started by io.popen is our child, so its $PPID is our PID. After
-- os.exec in watch mode, latexmk keeps that PID.
local function own_pid(): string
	return shell_output("echo $PPID")
end

local function is_alive(pid: string): boolean
	return pid:match("^%d+$") ~= nil and shell_output("kill -0 " .. pid .. " 2>/dev/null && echo alive") == "alive"
end

local function remove_tree(path: string)
	local mode = lfs.symlinkattributes(path, "mode")
	if mode == "directory" then
		for name in lfs.dir(path) do
			if name ~= "." and name ~= ".." then remove_tree(path .. "/" .. name) end
		end
		local ok, err = lfs.rmdir(path)
		if not ok then error(err, 0) end
	elseif mode then
		local ok, err = os.remove(path)
		if not ok then error(err, 0) end
	end
end

-- The PID holding the lock on a build directory, or nil if it is free or stale.
local function lock_holder(build: string): string
	local lock = build .. "/" .. LOCK
	if not is_directory(lock) then return nil end
	local pid_file = lock .. "/pid"
	-- Only an interrupted removal leaves a lock without its PID file.
	if not is_file(pid_file) then return nil end
	local pid = read_file(pid_file):gsub("%s+$", "")
	if is_alive(pid) then return pid end
	return nil
end

-- The lock is prepared under a private name with its PID file and renamed
-- into place. Renaming a directory onto one that holds a file fails, so of
-- two processes only one gets the lock, and a kill at any point leaves either
-- no lock or a complete one.
local function acquire_lock(build: string, output: string)
	local lock = build .. "/" .. LOCK
	local pid = own_pid()
	local staging = ("%s.%s"):format(lock, pid)
	pcall(remove_tree, staging)
	local ok, err = lfs.mkdir(staging)
	if not ok then error(err, 0) end
	write_file(staging .. "/pid", pid .. "\n")
	for _ = 1, 2 do
		if os.rename(staging, lock) then return end
		local holder = lock_holder(build)
		if holder then
			pcall(remove_tree, staging)
			fail(("another kladde process (PID %s) is building %s"):format(holder, output))
		end
		remove_tree(lock)
	end
	pcall(remove_tree, staging)
	fail("could not lock the build directory " .. build)
end

local function release_lock(build: string)
	pcall(remove_tree, build .. "/" .. LOCK)
end

local function mark_used(build: string, options: Options)
	update_file(build .. "/" .. MARKER, options.source .. "\n" .. options.output .. "\n")
	lfs.touch(build .. "/" .. MARKER)
end

-- Build directories created by this tool, with the source each one builds.
local function known_builds(): {{string}}
	local found: {{string}} = {}
	local builds = builds_directory()
	if not is_directory(builds) then return found end
	for name in lfs.dir(builds) do
		local path = builds .. "/" .. name
		local marker = path .. "/" .. MARKER
		if #name == 32 and name:match("^%x+$") and lfs.symlinkattributes(path, "mode") == "directory"
			and is_file(marker) then
			found[#found + 1] = { path, read_file(marker):match("^([^\n]*)") }
		end
	end
	return found
end

-- Remove directories whose source is gone or that were unused for MAX_AGE.
-- Pruning must never stop a build, so every failure is ignored.
local function prune(keep: string, verbose: boolean)
	local ok, builds = pcall(known_builds)
	if not ok then return end
	for _, entry in ipairs(builds as {{string}}) do
		local path, source = entry[1], entry[2]
		local used = lfs.attributes(path .. "/" .. MARKER, "modification") as integer
		local stale = not is_file(source) or (used and os.time() - used > MAX_AGE)
		if path ~= keep and stale and not lock_holder(path) then
			if pcall(remove_tree, path) and verbose then
				io.stderr:write("Removed unused build files for ", source, "\n")
			end
		end
	end
end

local function clean(options: Options): integer
	local build = build_directory(options)
	if not is_directory(build) then
		io.stderr:write("No build files for ", options.output, "\n")
		return 0
	end
	local holder = lock_holder(build)
	if holder then fail(("build files for %s are in use by PID %s"):format(options.output, holder)) end
	remove_tree(build)
	io.stderr:write("Removed ", build, "\n")
	return 0
end

local function clean_all(): integer
	local removed, busy = 0, 0
	for _, entry in ipairs(known_builds()) do
		if lock_holder(entry[1]) then
			busy = busy + 1
		else
			remove_tree(entry[1])
			removed = removed + 1
		end
	end
	io.stderr:write(("Removed %d build directories"):format(removed))
	io.stderr:write(busy > 0 and ("; %d in use were kept.\n"):format(busy) or ".\n")
	return 0
end

return {
	MARKER = MARKER,
	build_directory = build_directory,
	acquire_lock = acquire_lock,
	release_lock = release_lock,
	mark_used = mark_used,
	prune = prune,
	clean = clean,
	clean_all = clean_all,
}
