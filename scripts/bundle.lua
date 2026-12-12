-- Combine the Lua modules generated from the Teal sources into one file.
--
--   lua scripts/bundle.lua OUTPUT VERSION TEAL_VERSION MODULE.lua...
--   lua scripts/bundle.lua --cli OUTPUT TEAL_VERSION MAIN.lua [MODULE.lua...]
--
-- The library (src/kladde/*.tl) becomes kladde.lua: each module a
-- package.preload entry named kladde.<file name>, so the bundle is a single
-- file that Kpathsea, Overleaf and the CLI can load without knowing the
-- source layout. Loading it returns kladde.core. kladde.build holds VERSION
-- and a fingerprint of the modules' code (see src/kladde/build.d.tl), so the
-- version is kept in the Makefile only and cached fragments are converted
-- again whenever the code changes.
--
-- With --cli, the CLI (src/cli/*.tl) becomes the executable kladde-cli.lua:
-- the modules as package.preload entries named cli.<file name>, then MAIN,
-- which runs.
--
-- Modules are embedded as strings and compiled with the chunk name of their
-- Teal source. Teal keeps line numbers, so errors and tracebacks point to
-- the .tl file at the right line instead of into the bundle.

local cli = arg[1] == "--cli"
local output_path, version, teal_version, first
if cli then
	output_path, teal_version, first = arg[2], arg[3], 4
	assert(output_path and teal_version and arg[first], "usage: bundle.lua --cli OUTPUT TEAL_VERSION MAIN.lua [MODULE.lua...]")
else
	output_path, version, teal_version, first = arg[1], arg[2], arg[3], 4
	assert(output_path and version and teal_version and arg[first], "usage: bundle.lua OUTPUT VERSION TEAL_VERSION MODULE.lua...")
end
local namespace, source_dir = cli and "cli" or "kladde", cli and "src/cli/" or "src/kladde/"

local function read(path)
	local file = assert(io.open(path, "rb"))
	local code = file:read("a")
	file:close()
	assert(not code:find("\r", 1, true), path .. ": carriage returns would change inside a long string")
	return code
end

local function name_of(path)
	return assert(path:match("([^/\\]+)%.lua$"), "not a Lua file: " .. path)
end

local main
local modules = {}
for index = first, #arg do
	local module = { name = name_of(arg[index]), path = arg[index] }
	if cli and index == first then main = module else modules[#modules + 1] = module end
end
table.sort(modules, function(left, right) return left.name < right.name end)

-- The shortest long-bracket level whose closing bracket does not occur in code.
local function long_bracket(code)
	local level = 0
	while code:find("]" .. ("="):rep(level) .. "]", 1, true) do
		level = level + 1
	end
	local equals = ("="):rep(level)
	return "[" .. equals .. "[", "]" .. equals .. "]"
end

-- The module compiled under its Teal source's name, called with "...".
-- A newline directly after the opening bracket is not part of the string,
-- so the module's first line stays line 1 of its chunk.
local function chunk(module, code)
	local open, close = long_bracket(code)
	return "assert(load(" .. open .. "\n" .. code .. close
		.. (", %q))(...)"):format("@" .. source_dir .. module.name .. ".tl")
end

-- FNV-1a over 64-bit integers, which wrap around in Lua 5.3 and later.
local function fingerprint(text)
	local hash = -3750763034362895579 -- 14695981039346656037 as a signed integer
	for index = 1, #text do
		hash = (hash ~ text:byte(index)) * 1099511628211
	end
	return ("%016x"):format(hash)
end

local parts
if cli then
	parts = {
		"#!/usr/bin/env texlua\n",
		"-- Kladde's command line interface.\n",
		"-- Generated from src/cli/*.tl by Teal ", teal_version, " and scripts/bundle.lua.\n",
		"-- Do not edit; change the Teal sources and run 'make teal-gen'.\n",
	}
else
	parts = {
		"-- Kladde ", version, ": Markdown-like fragments for LuaLaTeX.\n",
		"-- Generated from src/kladde/*.tl by Teal ", teal_version, " and scripts/bundle.lua.\n",
		"-- Do not edit; change the Teal sources and run 'make teal-gen'.\n",
	}
end
local sources = {}
for _, module in ipairs(modules) do
	local code = read(module.path)
	sources[#sources + 1] = module.name .. "\0" .. code
	parts[#parts + 1] = ("\npackage.preload[%q] = function(...)\n"):format(namespace .. "." .. module.name)
	parts[#parts + 1] = "\treturn " .. chunk(module, code) .. "\nend\n"
end
if cli then
	parts[#parts + 1] = "\n" .. chunk(main, read(main.path)) .. "\n"
else
	parts[#parts + 1] = ("\npackage.preload[\"kladde.build\"] = function()\n\treturn { version = %q, fingerprint = %q }\nend\n")
		:format(version, fingerprint(table.concat(sources, "\0")))
	parts[#parts + 1] = '\nreturn require("kladde.core")\n'
end

local output = assert(io.open(output_path, "wb"))
output:write(table.concat(parts))
output:close()
