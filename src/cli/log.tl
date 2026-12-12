-- LaTeX logs and source maps: errors and overfull boxes at their Markdown
-- lines, and the pages that show a line (--png).

local lfs = require("lfs")
local type Core = require("kladde.core")
local type Types = require("cli.types")
local type Options = Types.Options
local cli_system = require("cli.system")
local fail = cli_system.fail
local is_file = cli_system.is_file
local load_bundle = cli_system.load_bundle
local make_directories = cli_system.make_directories
local publish = cli_system.publish
local read_file = cli_system.read_file
local script_directory = cli_system.script_directory
local shell_quote = cli_system.shell_quote
local cli_json = require("cli.json")
local json_diagnostic = cli_json.json_diagnostic
local json_line = cli_json.json_line

-- The LaTeX log, or latexmk's transcript when LaTeX never started.
local function log_of(build: string): string
	for _, name in ipairs({ "document.log", "build.log" }) do
		if is_file(build .. "/" .. name) then return build .. "/" .. name end
	end
end

local function copy_log(build: string, log_file: string)
	local log = log_of(build)
	if log_file and log then publish(log, log_file) end
end

local function print_log_tail(build: string)
	local log = log_of(build)
	if not log then return end
	local lines: {string} = {}
	for line in (read_file(log) .. "\n"):gmatch("(.-)\r?\n") do lines[#lines + 1] = line end
	for index = math.max(1, #lines - 40), #lines do io.stderr:write(lines[index], "\n") end
	io.stderr:write("Build files: ", build, "\n")
end

-- The source map beside a fragment (see core.read_map). The latexmk hooks
-- report logs without prepare, so the bundle may not be loaded yet.
local function read_map(fragment: string): Core.SourceMap
	load_bundle(script_directory())
	return require("kladde.core").read_map(fragment)
end

-- A TeX line identifies a block, or a particular line inside a paragraph.
-- At the end of a beamer frame only the whole slide is known.
local function source_position(bases: {string}, file: string, tex_line: integer): string, Core.MapEntry
	local map: Core.SourceMap
	for _, base in ipairs(file:sub(1, 1) == "/" and { "" } or bases) do
		map = read_map((base == "" and "" or base .. "/") .. file:gsub("^%./", ""))
		if map then break end
	end
	if not map then return nil end
	local source = map.source
	local found: Core.MapEntry
	for _, entry in ipairs(map.entries) do
		if entry.tex > tex_line then
			-- Older maps bound a paragraph only by the next block.
			if found and found.kind == "p" and not found.end_line and entry.line > found.line then
				found.end_line = entry.line - 1
			end
			break
		end
		found = entry
	end
	if not source or not found then return nil end
	if found.kind == "p" then
		local line = found.line + tex_line - found.tex
		if found.end_line then line = math.min(line, found.end_line) end
		if line > found.line then found.column = 1 end
		found.line = line
		if not found.end_column then found.end_line = nil end
	end
	return source, found
end

-- The format and audience of a single build, as in --variant.
local function variant_name(options: Options): string
	return options.format .. ":" .. (options.instructor and "instructor" or "student")
end

-- LaTeX errors and overfull boxes in Kladde fragments, at their Markdown
-- lines: "notes.md:LINE:1: error: [latex] ..." and "... warning: [layout] ...".
-- With -file-line-error LaTeX writes errors as "FILE:LINE: message"; the
-- layout callbacks write overfull boxes as "kladde-layout: FILE:LINE: ..."
-- (see kladde.layout). Relative FILEs are looked up in bases.
--
-- wrapped: the log may break long lines at 79 or 80 characters (TeX's
-- default max_print_line), even inside a file name; such lines are joined
-- first.
-- unmapped: also report
-- errors outside Kladde fragments, at their TeX file and line. Returns
-- whether there was an error.
local record LogReport
	bases: {string}
	wrapped: boolean
	unmapped: boolean
	options: Options
	json: boolean
end

local function report_log(log: string, report: LogReport): boolean
	local lines: {string} = {}
	local continued = false
	for line in (read_file(log) .. "\n"):gmatch("(.-)\r?\n") do
		-- A line that does not look like the start of an entry goes on the
		-- previous one when that one was cut at 79 characters.
		-- (A sentence that ends the line, followed by TeX's context, was not cut.)
		if continued and line ~= "" and not line:match("^l%.%d") and not line:match("^[!<(./ ?%[]")
			and not (lines[#lines]:match("%.$") and line:match("^\\")) then
			lines[#lines] = lines[#lines] .. line
		else
			lines[#lines + 1] = line
		end
		-- TeX cuts most lines at 79 characters, "FILE:LINE: message" at 80.
		local length = utf8.len(line) or #line
		continued = report.wrapped and (length == 79 or length == 80 or #line == 79 or #line == 80)
	end
	local seen: {string: boolean} = {}
	local failed = false
	for _, line in ipairs(lines) do
		if line:match("^! ") then failed = true end
		local severity, category = "error", "latex"
		local file, number, message = line:match("^kladde%-layout: (.-%.tex):(%d+): (.*)$")
		if file then
			severity, category = "warning", "layout"
		else
			file, number, message = line:match("^(.-%.tex):(%d+): (.*)$")
		end
		-- -halt-on-error adds "Emergency stop." and "==> Fatal error occurred"
		-- at the same place.
		if file and not message:match("^%s*==>") and not message:match("^Emergency stop") then
			if severity == "error" then failed = true end
			local tex_line = math.tointeger(tonumber(number))
			local source, found = source_position(report.bases, file, tex_line)
			if not source and report.unmapped and severity == "error" then
				source, found = file, { line = tex_line, column = 1 } as Core.MapEntry
			end
			if source then
				if found.kind == "f" and message:match("^Overfull \\vbox") then
					message = message .. ": the slide is too full"
				elseif found.kind == "f" then
					message = message .. " (somewhere on this slide: beamer reports it at its end)"
				end
				local entry = ("%s:%d:%d: %s: [%s] %s"):format(source, found.line, found.column, severity, category, message)
				if not seen[entry] then
					seen[entry] = true
					if report.json then
						io.write(json_diagnostic(source, found.line, found.column, severity, category, message,
							report.options and variant_name(report.options) or nil, found.end_line, found.end_column))
					else
						io.stderr:write(entry, "\n")
					end
				end
			end
		end
	end
	return failed
end

-- After a CLI build: the build directory's log, unbroken (max_print_line).
local function report_source_lines(build: string, options?: Options)
	local log = log_of(build)
	if not log then return end
	report_log(log, { bases = { build }, options = options, json = options and options.json })
end

-- The fragment of a build and its source map.
local function fragment_map(build: string): string, Core.SourceMap
	for name in lfs.dir(build .. "/kladde") do
		if name:match("%.map$") then
			local fragment = "kladde/" .. name:gsub("%.map$", ".tex")
			local map = read_map(build .. "/" .. fragment)
			if map then return fragment, map end
		end
	end
	return nil
end

-- The pages that show Markdown line line: SyncTeX names the pages of the
-- TeX line the source map gives for it. beamer typesets a frame at its end,
-- where SyncTeX records all of it, so on slides that line is asked first.
local function pages_of_line(build: string, line: integer): {integer}
	local fragment, map = fragment_map(build)
	if not fragment then return {} end
	local entries = map.entries
	-- The block the line is in: the last one starting at or before it.
	local found: integer
	for index, entry in ipairs(entries) do
		if entry.kind ~= "f" then
			if entry.line > line then break end
			found = index
		end
	end
	local tex_lines: {integer} = {}
	if found then
		local entry = entries[found]
		-- The end of the frame it is in, if any, comes first.
		for index = found + 1, #entries do
			if entries[index].kind == "f" then
				tex_lines[1] = entries[index].tex
				break
			end
		end
		tex_lines[#tex_lines + 1] = entry.kind == "p" and entry.tex + math.min(line, entry.end_line or line) - entry.line or entry.tex
	end
	local pages: {integer} = {}
	local seen: {integer: boolean} = {}
	for _, tex_line in ipairs(tex_lines) do
		local pipe = io.popen("cd " .. shell_quote(build) .. " && synctex view -i "
			.. shell_quote(tex_line .. ":1:" .. fragment) .. " -o document.pdf 2>/dev/null")
		for page in pipe:read("a"):gmatch("Page:(%d+)") do
			local number = math.tointeger(tonumber(page))
			if not seen[number] then seen[number] = true; pages[#pages + 1] = number end
		end
		pipe:close()
		if #pages > 0 then break end
	end
	table.sort(pages)
	return pages
end

-- Render the pages --png asks for into BUILD/png and name the files.
local function render_pages(build: string, options: Options)
	local pipe = io.popen("pdfinfo " .. shell_quote(build .. "/document.pdf") .. " 2>/dev/null")
	local count = math.tointeger(tonumber(pipe:read("a"):match("Pages:%s*(%d+)"))) or 0
	pipe:close()
	local pages: {integer} = {}
	local spec = options.png
	if spec == "all" then
		for page = 1, count do pages[page] = page end
	elseif spec:match("^line:") then
		local line = math.tointeger(tonumber(spec:sub(6)))
		local _, newlines = read_file(options.source):gsub("\n", "")
		-- A line past the end would land on the last block.
		if line >= 1 and line <= newlines + 1 then pages = pages_of_line(build, line) end
		if #pages == 0 then io.stderr:write("kladde: no page shows line ", spec:sub(6), "\n") end
	else
		local first, last = spec:match("^(%d+)%-?(%d*)$")
		for page = math.tointeger(tonumber(first)), math.tointeger(tonumber(last ~= "" and last or first)) do
			if page >= 1 and page <= count then pages[#pages + 1] = page end
		end
		if #pages == 0 then io.stderr:write("kladde: the PDF has ", tostring(count), " pages\n") end
	end
	make_directories(build .. "/png")
	for _, page in ipairs(pages) do
		local prefix = build .. "/png/page-" .. page
		local command = ("pdftoppm -png -r 110 -singlefile -f %d -l %d %s %s"):format(page, page,
			shell_quote(build .. "/document.pdf"), shell_quote(prefix))
		if not os.execute(command) then fail("pdftoppm could not render page " .. page) end
		if options.json then
			io.write(json_line("type", "image", "page", page, "path", prefix .. ".png", "variant", variant_name(options)))
		else
			print(prefix .. ".png")
		end
	end
end

return {
	log_of = log_of,
	copy_log = copy_log,
	print_log_tail = print_log_tail,
	variant_name = variant_name,
	report_log = report_log,
	report_source_lines = report_source_lines,
	render_pages = render_pages,
}
