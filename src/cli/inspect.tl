-- Commands that read a file without building: --check, --outline and
-- --explain-log.

local type FrontMatter = require("kladde.front_matter")
local type Lint = require("kladde.lint")
local cli_system = require("cli.system")
local absolute = cli_system.absolute
local directory_of = cli_system.directory_of
local fail = cli_system.fail
local is_file = cli_system.is_file
local load_bundle = cli_system.load_bundle
local read_file = cli_system.read_file
local cli_json = require("cli.json")
local json_diagnostic = cli_json.json_diagnostic
local json_line = cli_json.json_line
local cli_log = require("cli.log")
local report_log = cli_log.report_log

-- The .kladde file in the directory of path or above, if any. It marks a
-- project's Markdown as Kladde documents and may hold settings in the front
-- matter's form (such as format: slides) for files without their own.
local function kladde_marker(path: string): string
	local directory = directory_of(absolute(path))
	while directory and directory ~= "" do
		if is_file(directory .. "/.kladde") then return directory .. "/.kladde" end
		local parent = directory:match("^(.*)/[^/]*$")
		if parent == directory then break end
		directory = parent
	end
	return nil
end

-- Whether a Markdown file is a Kladde document: a .kladde file in its
-- directory or above, a front matter key only Kladde reads, or a ::: div.
-- Hooks and pre-commit checks (--only-kladde) leave other Markdown alone.
local function is_kladde_document(path: string, content: string): boolean
	if kladde_marker(path) then return true end
	local front_matter = require("kladde.front_matter")
	local metadata = front_matter.split((content:gsub("\r\n", "\n")))
	for _, key in ipairs(require("kladde.settings").marking_keys()) do
		if metadata and metadata[key] ~= nil then return true end
	end
	local outline = require("kladde.outline")
	for _, entry in ipairs(outline.read(content)) do
		if entry.type == "div" then return true end
	end
	return false
end

local function inspection_arguments(arguments: {string}): string, boolean, string, boolean
	local command = arguments[1]
	local is_log = command == "--explain-log"
	local kind = is_log and "log file" or "source file"
	local path, name: string, string
	local json, only_kladde = false, false
	local index = 2
	while index <= #arguments do
		local argument = arguments[index]
		if argument == "--json" then
			json = true
		elseif command == "--check" and argument == "--only-kladde" then
			only_kladde = true
		elseif command == "--check" and argument == "--stdin-name" then
			index = index + 1
			name = arguments[index]
			if not name then fail("--stdin-name expects a value") end
		elseif command == "--check" and argument:match("^%-%-stdin%-name=") then
			name = argument:sub(#"--stdin-name=" + 1)
		elseif argument:sub(1, 1) == "-" and (is_log or argument ~= "-") then
			fail("unknown option for " .. command .. ": " .. argument)
		elseif path then
			fail("expected one " .. kind .. ", got " .. path .. " and " .. argument)
		else
			path = argument
		end
		index = index + 1
	end
	if not path then fail(command .. (is_log and " expects a LaTeX log file" or " expects a source file or -")) end
	return path, json, name or path, only_kladde
end

local function read_source(path: string): string
	if path == "-" then return io.read("a") end
	return read_file(path, "source file not found: ")
end

-- kladde --check SOURCE: print the parser's warnings and the error that
-- would stop a conversion, one per line, without building anything. SOURCE
-- - reads standard input; --stdin-name names it in the output. The status
-- is 1 when there is an error. With --only-kladde, a file that is no Kladde
-- document (see is_kladde_document) is skipped silently.
local function check(arguments: {string}, root: string): integer
	local source, json, name, only_kladde = inspection_arguments(arguments)
	local content = read_source(source)
	load_bundle(root)
	if only_kladde and not is_kladde_document(name, content) then return 0 end
	local lint = require("kladde.lint")
	local exit_code = 0
	local counts: {string: integer} = { error = 0, warning = 0 }
	local function report(file: string, diagnostic: Lint.Diagnostic)
		if json then
			io.write(json_diagnostic(file, diagnostic.line, diagnostic.column, diagnostic.severity,
				diagnostic.category, diagnostic.message, nil, diagnostic.end_line, diagnostic.end_column))
		else
			io.write(lint.format(diagnostic, file), "\n")
		end
		counts[diagnostic.severity] = counts[diagnostic.severity] + 1
		if diagnostic.severity == "error" then exit_code = 1 end
	end
	local defaults: {string: FrontMatter.Value} = nil
	local marker = kladde_marker(name)
	if marker then
		local front_matter = require("kladde.front_matter")
		local metadata, problem, line, lines = front_matter.read(read_file(marker))
		if not metadata and problem then fail(("%s:%d: %s"):format(marker, line or 1, problem)) end
		-- A value of the wrong kind is the .kladde file's error, reported at
		-- its line there; the check goes on without it.
		local settings = require("kladde.settings")
		for _, key in ipairs(settings.keys(metadata)) do
			local wrong = settings.problem(key, metadata[key])
			if wrong then
				report(marker, { line = lines[key] or 1, column = 1, end_line = lines[key] or 1, end_column = #key,
					severity = "error", category = "front-matter",
					message = wrong })
				metadata[key] = nil
			end
		end
		defaults = metadata
	end
	for _, diagnostic in ipairs(lint.check(content, name, defaults)) do
		report(name, diagnostic)
	end
	if json then
		io.write(json_line("type", "result", "ok", exit_code == 0, "errors", counts.error, "warnings", counts.warning))
	end
	return exit_code
end

-- kladde --outline SOURCE [--json]: the headings, ::: divs and slide
-- breaks of SOURCE with their lines (see kladde.outline).
local function outline_command(arguments: {string}, root: string): integer
	local source, json = inspection_arguments(arguments)
	if source ~= "-" and not is_file(source) then fail("source file not found: " .. source) end
	local content = read_source(source)
	load_bundle(root)
	local outline = require("kladde.outline")
	local entries = outline.read(content)
	if not json then
		io.write(outline.format(entries))
		return 0
	end
	for _, entry in ipairs(entries) do
		io.write(json_line("type", entry.type, "line", entry.line, "column", entry.column,
			"end_line", entry.end_line, "end_column", entry.end_column,
			"level", entry.level, "text", entry.text))
	end
	return 0
end

-- kladde --explain-log LOG [--json]: the errors and overfull boxes of a
-- LaTeX log (any build, such as a LaTeX project with \mdinput) at their
-- Markdown lines, from the source maps beside the fragments (see
-- core.read_map). Errors outside fragments keep their TeX file and line.
-- Overfull boxes need the layout-warnings package option. Exit 1 when the
-- log has an error.
local function explain_log_command(arguments: {string}): integer
	local log, json = inspection_arguments(arguments)
	if not is_file(log) then fail("log file not found: " .. log) end
	-- Paths in a log are relative to where LaTeX ran: here, or beside the log.
	local failed = report_log(log, { bases = { ".", directory_of(log) }, wrapped = true, unmapped = true, json = json })
	if json then io.write(json_line("type", "result", "ok", not failed)) end
	return failed and 1 or 0
end

return {
	check = check,
	outline_command = outline_command,
	explain_log_command = explain_log_command,
}
