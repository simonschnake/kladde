-- Compile a Markdown file to PDF with Kladde, LuaLaTeX and latexmk.
--
-- Each output PDF gets a persistent build directory, so latexmk decides what
-- is out of date. The Markdown is converted inside the LuaLaTeX run, which
-- records the source in the .fls file. A custom template, title image and
-- bibliography files are symlinked into the build directory under fixed
-- names. TeX never sees the user's paths, and latexmk -pvc in --watch mode
-- notices changes to every input.

local lfs = require("lfs")
local type Types = require("cli.types")
local type Options = Types.Options
local cli_system = require("cli.system")
local absolute = cli_system.absolute
local fail = cli_system.fail
local is_file = cli_system.is_file
local make_directories = cli_system.make_directories
local publish = cli_system.publish
local read_file = cli_system.read_file
local resolve_links = cli_system.resolve_links
local script_directory = cli_system.script_directory
local shell_quote = cli_system.shell_quote
local texos = cli_system.texos
local unique = cli_system.unique
local update_file = cli_system.update_file
local cli_json = require("cli.json")
local json_line = cli_json.json_line
local cli_options = require("cli.options")
local DEFAULTS = cli_options.DEFAULTS
local QUIET_VARIABLE = cli_options.QUIET_VARIABLE
local apply_front_matter = cli_options.apply_front_matter
local check_argument_values = cli_options.check_argument_values
local drop_inapplicable = cli_options.drop_inapplicable
local parse_arguments = cli_options.parse_arguments
local validate = cli_options.validate
local cli_templates = require("cli.templates")
local apply_template = cli_templates.apply_template
local list_templates = cli_templates.list_templates
local cli_builds = require("cli.builds")
local MARKER = cli_builds.MARKER
local acquire_lock = cli_builds.acquire_lock
local build_directory = cli_builds.build_directory
local clean = cli_builds.clean
local clean_all = cli_builds.clean_all
local mark_used = cli_builds.mark_used
local prune = cli_builds.prune
local release_lock = cli_builds.release_lock
local cli_stage = require("cli.stage")
local lua_literal = cli_stage.lua_literal
local set_search_paths = cli_stage.set_search_paths
local stage = cli_stage.stage
local cli_log = require("cli.log")
local copy_log = cli_log.copy_log
local log_of = cli_log.log_of
local print_log_tail = cli_log.print_log_tail
local render_pages = cli_log.render_pages
local report_source_lines = cli_log.report_source_lines
local variant_name = cli_log.variant_name
local cli_inspect = require("cli.inspect")
local check = cli_inspect.check
local explain_log_command = cli_inspect.explain_log_command
local outline_command = cli_inspect.outline_command

-- The options of one invocation: command line, front matter, defaults. With
-- several formats or audiences and no --variant, options.variants lists the
-- combinations and nothing else is validated yet.
local function prepare(arguments: {string}, root: string): Options
	local options = parse_arguments(arguments)
	if options.clean_all then return options end
	check_argument_values(options, require("kladde.settings"))
	apply_front_matter(options, root)
	apply_template(options, root)
	local fields = options as {string: any}
	for field, value in pairs(DEFAULTS) do
		if fields[field] == nil then fields[field] = value end
	end
	local formats = unique(options.formats or { "text" })
	local audiences = unique(options.audiences or { "student" })
	if options.variant then
		local format, audience = options.variant:match("^(%a+):(%a+)$")
		if not format then fail("--variant expects FORMAT:AUDIENCE") end
		options.format, options.instructor = format, audience == "instructor"
		drop_inapplicable(options)
	elseif #formats * #audiences > 1 then
		if options.output then fail("-o names one PDF; leave it out to build several formats or audiences") end
		if options.log_file then fail("--log-file names one log; leave it out to build several formats or audiences") end
		options.variants = {}
		for _, format in ipairs(formats) do
			for _, audience in ipairs(audiences) do
				options.variants[#options.variants + 1] = format .. ":" .. audience
			end
		end
		return options
	else
		options.format, options.instructor = formats[1], audiences[1] == "instructor"
	end
	validate(options)
	return options
end

-- Biber runs only with a bibliography; latexmk then decides when it is needed.
local function latexmk_command(options: Options): {string}
	return {
		"latexmk", "-norc", "-lualatex", "-recorder",
		#options.bibliography_files > 0 and "-bibtex" or "-bibtex-",
		"-halt-on-error", "-file-line-error", "-no-shell-escape", "-synctex=1",
	}
end

-- latexmk only rebuilds when a recorded input changes. A first run cut short
-- before the conversion never recorded the Markdown, so later edits would go
-- unnoticed and latexmk would only repeat the old failure. Start afresh then.
local function forget_incomplete_run(build: string, source: string)
	local database = build .. "/document.fdb_latexmk"
	if is_file(database) and not read_file(database):find('"' .. source .. '"', 1, true) then
		os.remove(database)
	end
end

local function build_once(build: string, options: Options): integer
	local variant = options.variant and (" (" .. options.variant:gsub(":", ", ") .. ")") or ""
	io.stderr:write("Compiling ", options.source:match("[^/]+$"), variant, "…\n")
	local command: {string} = {}
	for _, part in ipairs(latexmk_command(options)) do command[#command + 1] = shell_quote(part) end
	command[#command + 1] = "-interaction=nonstopmode"
	command[#command + 1] = "document.tex"
	-- No new session: Ctrl-C reaches latexmk and LuaLaTeX with the CLI.
	local pipe = io.popen("cd " .. shell_quote(build) .. " && exec " .. table.concat(command, " ") .. " 2>&1")
	local log = assert(io.open(build .. "/build.log", "wb"))
	for line in pipe:lines() do
		log:write(line, "\n")
		if options.verbose then io.stderr:write(line, "\n") end
	end
	log:close()
	local _, _, exit_code = pipe:close()
	copy_log(build, options.log_file)
	if exit_code ~= 0 or not is_file(build .. "/document.pdf") then
		if not options.verbose then print_log_tail(build) end
		report_source_lines(build, options)
		if options.json then
			io.write(json_line("type", "result", "ok", false, "log", log_of(build), "variant", variant_name(options)))
		end
		io.stderr:write("kladde: LaTeX compilation failed\n")
		return 1
	end
	report_source_lines(build, options)
	publish(build .. "/document.pdf", options.output)
	if options.json then
		io.write(json_line("type", "result", "ok", true, "pdf", options.output, "variant", variant_name(options)))
	else
		print(options.output)
	end
	if options.png then render_pages(build, options) end
	return 0
end

local function perl_string(value: string): string
	return "'" .. value:gsub("\\", "\\\\"):gsub("'", "\\'") .. "'"
end

-- What --hook-stage needs to prepare a watched build again.
local record Invocation
	cwd: string
	arguments: {string}
	output: string
	template: string
end
local INVOCATION = "kladde-invocation.lua"

-- Replace this process with latexmk -pvc; the hooks below run after each pass.
-- Before every LaTeX run, --hook-stage reads the front matter again, so a new
-- title or layout setting shows up without a restart.
local function watch(build: string, options: Options, arguments: {string})
	local texlua = "texlua"
	local script = resolve_links(absolute(arg[0]))
	local function hook(...: string): string
		local parts = { shell_quote(texlua), shell_quote(script) }
		for _, part in ipairs({ ... }) do parts[#parts + 1] = shell_quote(part) end
		return table.concat(parts, " ")
	end
	update_file(build .. "/" .. INVOCATION, "return " .. lua_literal({
		cwd = lfs.currentdir(), arguments = arguments, output = options.output,
		template = options.custom_template or "",
	} as {string: any}) .. "\n")
	update_file(build .. "/kladde.latexmkrc", table.concat({
		"$lualatex = " .. perl_string(hook("--hook-stage", build) .. " && lualatex %O %S") .. ";",
		"$success_cmd = " .. perl_string(hook("--hook-success", build, options.output, options.log_file)) .. ";",
		"$failure_cmd = " .. perl_string(hook("--hook-failure", build, options.log_file)) .. ";",
		"$sleep_time = 0.3;", -- latexmk polls every 2 s by default
		"",
	}, "\n"))
	assert(lfs.chdir(build))
	local command: {string} = {}
	for _, part in ipairs(latexmk_command(options)) do command[#command + 1] = part end
	for _, part in ipairs({ "-r", "kladde.latexmkrc", "-pvc", "-view=none" }) do command[#command + 1] = part end
	if not options.verbose then command[#command + 1] = "-silent" end
	command[#command + 1] = "-interaction=nonstopmode"
	command[#command + 1] = "document.tex"
	io.stderr:write("Watching ", options.source, " (Ctrl-C to stop).\n")
	io.stderr:flush()
	local _, err = texos.exec(command)
	fail("could not start latexmk: " .. tostring(err))
end

local function run_hook(arguments: {string}): integer
	if arguments[1] == "--hook-stage" and arguments[2] then
		local build = arguments[2]
		local saved = dofile(build .. "/" .. INVOCATION) as Invocation
		assert(lfs.chdir(saved.cwd))
		local root = script_directory()
		local options = prepare(saved.arguments, root)
		-- The output names the build directory, and the template's directory is
		-- on the search path latexmk started with.
		if options.output ~= saved.output or (options.custom_template or "") ~= saved.template then
			fail("the output PDF or the template changed; restart kladde --watch to use it")
		end
		stage(build, options, root)
		return 0
	end
	-- Each pass counts as a use, so a long watch session does not age out.
	if arguments[2] then lfs.touch(arguments[2] .. "/" .. MARKER) end
	if arguments[1] == "--hook-success" and arguments[2] and arguments[3] then
		copy_log(arguments[2], arguments[4])
		publish(arguments[2] .. "/document.pdf", arguments[3])
		report_source_lines(arguments[2])
		print(arguments[3])
		return 0
	elseif arguments[1] == "--hook-failure" and arguments[2] then
		copy_log(arguments[2], arguments[3])
		print_log_tail(arguments[2])
		report_source_lines(arguments[2])
		io.stderr:write("kladde: LaTeX compilation failed; waiting for changes\n")
		return 0
	end
	fail("invalid hook call")
end

-- Build, watch or clean every variant, each in a child process of its own
-- (with its own build directory and lock), all at once.
local function run_variants(arguments: {string}, options: Options, root: string): integer
	local runs: {{string}} = {}
	local any_slides = false
	for _, variant in ipairs(options.variants) do
		local child: {string} = {}
		for _, argument in ipairs(arguments) do child[#child + 1] = argument end
		child[#child + 1] = "--variant"
		child[#child + 1] = variant
		-- Check every variant here, so an error is reported once and before
		-- any build starts.
		texos.setenv(QUIET_VARIABLE, "1")
		prepare(child, root)
		any_slides = any_slides or variant:match("^slides:") ~= nil
		runs[#runs + 1] = child
	end
	if options.speaker_notes and not any_slides then fail("--speaker-notes requires a slides format") end
	if options.h1 and not any_slides then fail("--h1 requires a slides format") end

	local script = resolve_links(absolute(arg[0]))
	local commands: {string} = {}
	for index, child in ipairs(runs) do
		local parts = { "texlua", shell_quote(script) }
		for _, argument in ipairs(child) do parts[#parts + 1] = shell_quote(argument) end
		commands[index] = table.concat(parts, " ")
	end

	if options.watch then
		-- A shell runs the watches and stops them all on Ctrl-C or SIGTERM. Its
		-- background jobs ignore SIGINT, so the trap sends them SIGTERM, by PID:
		-- kill 0 could reach whoever started kladde.
		local script_lines = { "pids=", "trap 'trap - INT TERM; kill $pids 2>/dev/null' INT TERM" }
		for _, command in ipairs(commands) do
			script_lines[#script_lines + 1] = command .. " </dev/null & pids=\"$pids $!\""
		end
		script_lines[#script_lines + 1] = "wait"
		io.stderr:write(("Watching %d variants of %s (Ctrl-C to stop).\n"):format(#commands, options.source))
		io.stderr:flush()
		local _, err = texos.exec({ "sh", "-c", table.concat(script_lines, "\n") })
		fail("could not start the watches: " .. tostring(err))
	end

	-- Each child's messages go to a file of their own and are shown in order,
	-- so the log tails of two failing builds do not interleave.
	local pipes: {FILE} = {}
	local messages: {string} = {}
	for index, command in ipairs(commands) do
		messages[index] = os.tmpname()
		pipes[index] = assert(io.popen(command .. " 2>" .. shell_quote(messages[index])))
	end
	local exit_code = 0
	for index, pipe in ipairs(pipes) do
		local output = pipe:read("a")
		local _, _, code = pipe:close()
		io.stderr:write(read_file(messages[index]) or "")
		os.remove(messages[index])
		io.write(output)
		io.stdout:flush()
		if code == 2 or (code ~= 0 and exit_code == 0) then exit_code = code as integer end
	end
	return exit_code
end

local function main(arguments: {string}): integer
	if arguments[1] and arguments[1]:match("^%-%-hook%-") then
		return run_hook(arguments)
	end
	math.randomseed(os.time())
	local root = script_directory()
	if arguments[1] == "--templates" and #arguments == 1 then return list_templates(root) end
	if arguments[1] == "--check" then return check(arguments, root) end
	if arguments[1] == "--outline" then return outline_command(arguments, root) end
	if arguments[1] == "--explain-log" then return explain_log_command(arguments) end
	local options = prepare(arguments, root)
	if options.clean_all then return clean_all() end
	if options.variants then return run_variants(arguments, options, root) end
	if options.clean then return clean(options) end
	local build = build_directory(options)
	make_directories(build)
	-- A lock left by a killed process names a dead PID and is taken over.
	acquire_lock(build, options.output)
	-- The watch lock passes to latexmk with the PID and is released when it exits.
	local ok, result = pcall(function(): integer
		mark_used(build, options)
		prune(build, options.verbose)
		stage(build, options, root)
		set_search_paths(root, options)
		forget_incomplete_run(build, options.source)
		if options.watch then
			watch(build, options, arguments)
		end
		return build_once(build, options)
	end)
	release_lock(build)
	if not ok then error(result, 0) end
	return result as integer
end

local ok, result = pcall(main, arg as {string})
if not ok then
	io.stderr:write("kladde: ", tostring(result), "\n")
	os.exit(1)
end
os.exit(result as integer)
