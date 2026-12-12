-- The options of one build: command line, front matter and their checks
-- (see kladde.settings).

local type FrontMatter = require("kladde.front_matter")
local type Settings = require("kladde.settings")
local type Types = require("cli.types")
local type Options = Types.Options
local cli_system = require("cli.system")
local absolute = cli_system.absolute
local directory_of = cli_system.directory_of
local extension_of = cli_system.extension_of
local fail = cli_system.fail
local front_matter_module = cli_system.front_matter_module
local is_directory = cli_system.is_directory
local is_file = cli_system.is_file
local load_bundle = cli_system.load_bundle
local read_file = cli_system.read_file
local script_directory = cli_system.script_directory

local BIBLIOGRAPHY_VARIABLE = "KLADDE_BIBLIOGRAPHY"

local USAGE = [[
usage: kladde SOURCE [options]
       kladde --clean SOURCE [-o FILE | --format ... --instructor]
       kladde --clean-all
       kladde --check SOURCE|- [--stdin-name NAME] [--only-kladde] [--json]
       kladde --outline SOURCE|- [--json]
       kladde --explain-log LOG [--json]

Compile a Markdown file to PDF with LuaLaTeX. Build files live in
$XDG_CACHE_HOME/kladde (default ~/.cache/kladde), one directory per
output PDF. Directories whose source is gone or that have not been used for
30 days are removed automatically.

Settings can also come from a block at the very top of SOURCE; options on
the command line take precedence. Paths there are relative to SOURCE.

  ---
  title: "Lecture 5: Heat"
  author: Jane Doe
  format: [handout, slides]
  audience: [student, instructor]
  bibliography: [refs.bib]
  toc: true
  ---

Several formats or audiences build one PDF for each combination, in
parallel; settings that do not apply to a format, such as toc for slides,
are left out there.

Keys: title, author, date, format, audience, paper, language, font-size, template,
title-image, toc, numbered, writing-margin, no-footer, slide-level, h1,
bibliography, no-bibliography, citation-style.

A standard template is a folder with a template.yaml in
$KLADDE_TEMPLATES or ~/.config/kladde/templates. It names a LaTeX file
per format (text, handout, slides), TeX and font search folders (texinputs,
fonts; $NAME and ${NAME} come from the environment, and a folder under an
unset variable is left out) and defaults for the keys above:

  description: Lectures in the house style
  slides: slides.tex
  handout: handout.tex
  texinputs: [~/latex/house-style]
  author: Jane Doe

extends: NAME (or a folder) builds on another template: its own entries come
first, the other one fills in the rest.

options:
  -o, --output FILE        output PDF (default: beside the input)
  --format FORMAT[,...]    text, handout or slides (default: text)
  --audience WHO[,...]     student or instructor (default: student)
  --title TEXT             document title as plain text
  --author TEXT            author as plain text
  --date TEXT              date as plain text
  --paper a4|letter        paper size (default: a4)
  --language NAME          Babel language (default: ngerman)
  --font-size 10|11|12     body size in points
  --template NAME|FILE     stix (built-in), a standard template or a LaTeX file
  --title-image FILE       title image for a custom template (PNG, JPEG, PDF)
  --toc                    insert a table of contents
  --numbered               number section headings
  --writing-margin         reserve a 72 mm right margin
  --no-footer              hide the footer and page numbers
  --slide-level 1-6        slide heading level (default: 2)
  --h1 section|frame|hide|outline  H1 handling on slides (default: section)
  --instructor             build the instructor edition (--audience instructor)
  --speaker-notes          show presenter notes on a second screen
  --bibliography FILE      cite from this .bib file; repeatable, added to
                           the files in $KLADDE_BIBLIOGRAPHY
  --no-bibliography        ignore $KLADDE_BIBLIOGRAPHY
  --citation-style STYLE   biblatex style (default: numeric)
  --log-file FILE          copy the LaTeX log to a .log file
  --watch                  rebuild whenever an input changes
  -v, --verbose            stream the LaTeX output
  --clean                  remove the build directory for this output
  --clean-all              remove every build directory not in use
  --templates              list the standard templates
  --check SOURCE|-         print the parser's warnings and errors as
                           FILE:LINE:COLUMN: error|warning: [category] text,
                           build nothing; exit 1 on an error. - reads
                           standard input; --stdin-name NAME names it;
                           --only-kladde skips Markdown that is no Kladde
                           document (no .kladde file above it, no Kladde
                           front matter key, no ::: div)
  --outline SOURCE|-       print the headings, ::: divs and slide breaks
                           with their lines
  --explain-log LOG        print the errors (and, with the layout-warnings
                           package option, overfull boxes) of any LaTeX log
                           at their Markdown lines; exit 1 on an error
  --png PAGES              after the build, render pages as PNG files and
                           print their paths: all, PAGE, FIRST-LAST, or
                           line:LINE for the pages showing a Markdown line
  --json                   with a build, --check or --outline: diagnostics,
                           results or entries as JSON Lines on standard output
  --version                print the version
  -h, --help               print this help
]]

-- Defaults apply after the command line and the front matter.
local DEFAULTS: {string: string} = {
	author = "", date = "", paper = "a4", language = "ngerman",
	template = "stix", citation_style = "numeric",
}

local function parse_arguments(arguments: {string}): Options
	local options: Options = { bibliography = {}, document_bibliography = {} }
	-- The command line options (see kladde.settings).
	load_bundle(script_directory())
	local by_flag: {string: Settings.Option} = {}
	for _, option in ipairs(require("kladde.settings").options) do
		for _, flag in ipairs(option.flags or {}) do by_flag[flag] = option end
	end
	local fields = options as {string: any}
	local index = 1
	while index <= #arguments do
		local argument = arguments[index]
		local name, inline = argument:match("^(%-%-[%w-]+)=(.*)$")
		name = name or argument
		local option = by_flag[name]
		if option and option.kind ~= "flag" then
			local value = inline
			if value == nil then
				index = index + 1
				value = arguments[index]
				if value == nil then fail(name .. " expects a value") end
			end
			if option.kind == "paths" then
				table.insert(fields[option.field] as {string}, value)
			elseif option.kind == "list" then
				-- Repeatable, and a value may list several: --format handout,slides.
				local list = (fields[option.field] or {}) as {string}
				for item in value:gmatch("[^,%s]+") do list[#list + 1] = item end
				fields[option.field] = list
			else
				fields[option.field] = value
			end
		elseif by_flag[argument] then
			fields[by_flag[argument].field] = true
		elseif argument == "--version" then
			-- The version is the bundle's, which the Makefile writes (see
			-- scripts/bundle.lua).
			print("kladde " .. require("kladde.build").version)
			os.exit(0)
		elseif argument == "-h" or argument == "--help" then
			io.write(USAGE)
			os.exit(0)
		elseif argument:sub(1, 1) == "-" and argument ~= "-" then
			fail("unknown option " .. argument .. "\n" .. USAGE)
		elseif options.source then
			fail("expected one source file, got " .. options.source .. " and " .. argument)
		else
			options.source = argument
		end
		index = index + 1
	end
	if options.clean_all then
		if options.source or options.clean or options.watch then fail("--clean-all takes no source or other mode") end
		return options
	end
	if options.clean and options.watch then fail("--clean and --watch exclude each other") end
	if not options.source then fail("expected a source file\n" .. USAGE) end
	-- --instructor is short for --audience instructor.
	if options.instructor then
		options.audiences = options.audiences or {}
		table.insert(options.audiences, "instructor")
		options.instructor = nil
	end
	return options
end

-- Options with a fixed set of values; --language and --citation-style
-- follow in check_options.
local function check_argument_values(options: Options, settings: Settings)
	local fields = options as {string: any}
	for _, option in ipairs(settings.options) do
		local value = fields[option.field]
		if option.values and value ~= nil then
			local flag = option.flags[#option.flags]
			local items: {string} = option.kind == "list" and value as {string} or { value as string }
			if #items == 0 then fail(flag .. " expects a value") end
			for _, item in ipairs(items) do
				local expected = settings.value_error(option.field, item)
				if expected then fail(("%s expects %s"):format(flag, expected)) end
			end
		end
	end
end

-- The .bib files for this build: $KLADDE_BIBLIOGRAPHY, then --bibliography.
local function bibliography_files(options: Options): {string}
	local entries: {string} = {}
	if not options.no_bibliography then
		for entry in (os.getenv(BIBLIOGRAPHY_VARIABLE) or ""):gmatch("[^:]+") do entries[#entries + 1] = entry end
	end
	for _, entry in ipairs(options.document_bibliography) do entries[#entries + 1] = entry end
	for _, entry in ipairs(options.bibliography) do entries[#entries + 1] = entry end
	local files: {string} = {}
	local seen: {string: boolean} = {}
	for _, entry in ipairs(entries) do
		local path = absolute(entry)
		if extension_of(path) ~= "bib" then fail("bibliography must be a .bib file: " .. path) end
		if not is_file(path) then fail("bibliography file not found: " .. path) end
		if not seen[path] then
			seen[path] = true
			files[#files + 1] = path
		end
	end
	return files
end

local function validate(options: Options)
	if options.png and options.png ~= "all" and not options.png:match("^%d+$") and not options.png:match("^%d+%-%d+$")
		and not options.png:match("^line:%d+$") then
		fail("--png expects all, PAGE, FIRST-LAST or line:LINE")
	end
	if options.png and options.watch then fail("--png and --watch exclude each other") end
	local source = absolute(options.source)
	local extension = extension_of(source)
	if extension ~= "md" and extension ~= "markdown" then fail("input must be a .md or .markdown file") end
	-- A deleted source can still have its build directory cleaned.
	if not is_file(source) and not options.clean then fail("source file not found: " .. source) end
	options.source = source

	if options.output then
		options.output = absolute(options.output)
	else
		local suffix = options.format == "text" and "" or "-" .. options.format
		if options.instructor then suffix = suffix .. "-instructor" end
		if options.speaker_notes then suffix = suffix .. "-speaker-notes" end
		options.output = source:gsub("%.[^./]+$", "") .. suffix .. ".pdf"
	end
	if not options.output:lower():match("%.pdf$") or is_directory(options.output)
		or not is_directory(directory_of(options.output)) or options.output == source then
		fail("expected a separate .pdf file in an existing directory: " .. options.output)
	end
	if options.clean then return end

	local template = options.template
	if options.template_files then
		template = options.template_files[options.format]
		if not template then
			fail(("template %s has no %s layout; add %s: FILE.tex to %s/template.yaml"):format(
				options.template_name, options.format, options.format, options.template_dir))
		end
	end
	if template ~= "stix" then
		options.custom_template = absolute(template)
		if extension_of(options.custom_template) ~= "tex" then fail("--template expects stix, a .tex file or a standard template") end
		if not is_file(options.custom_template) then fail("template not found: " .. options.custom_template) end
	end
	if options.title_image then
		options.title_image = absolute(options.title_image)
		if not options.custom_template then fail("--title-image requires a custom LaTeX template") end
		local image = extension_of(options.title_image)
		if image ~= "png" and image ~= "jpg" and image ~= "jpeg" and image ~= "pdf" then
			fail("--title-image expects a PNG, JPEG or PDF file")
		end
		if not is_file(options.title_image) then fail("title image not found: " .. options.title_image) end
	end
	for _, input in ipairs({ options.custom_template, options.title_image }) do
		if input == options.output then fail("output PDF must be separate from template inputs") end
	end
	local slides = options.format == "slides"
	if slides and not options.custom_template
		and (options.paper ~= "a4" or options.writing_margin or options.numbered or options.toc) then
		fail("--paper letter, --writing-margin, --numbered and --toc apply to text and handout")
	end
	if options.speaker_notes and not slides then fail("--speaker-notes requires --format slides") end
	if options.h1 and not slides then fail("--h1 requires --format slides") end
	if options.slide_level and options.format == "text" then fail("--slide-level requires --format handout or slides") end
	local schema = require("kladde.settings")
	local language_error = schema.value_error("language", options.language)
	if language_error then fail("--language must be " .. language_error) end
	local style_error = schema.value_error("citation_style", options.citation_style)
	if style_error then fail("--citation-style must be " .. style_error) end
	if options.no_bibliography and #options.bibliography > 0 then
		fail("--no-bibliography only turns off $" .. BIBLIOGRAPHY_VARIABLE .. "; drop one of them")
	end
	options.bibliography_files = bibliography_files(options)
	if options.log_file then
		options.log_file = absolute(options.log_file)
		if extension_of(options.log_file) ~= "log" or is_directory(options.log_file)
			or not is_directory(directory_of(options.log_file)) or options.log_file == source then
			fail("expected a separate .log file in an existing directory: " .. options.log_file)
		end
	end

	local commands = { "latexmk", "lualatex" }
	if #options.bibliography_files > 0 then commands[#commands + 1] = "biber" end
	for _, command in ipairs(commands) do
		local probe = io.popen("command -v " .. command .. " 2>/dev/null")
		local found = probe:read("a")
		probe:close()
		if found == "" then fail(command .. " is not on PATH") end
	end
end

local QUIET_VARIABLE = "KLADDE_VARIANT_CHILD"

-- A --template value that names a standard template, not a file or folder.
local function is_template_name(value: string): boolean
	return value ~= "stix" and not value:find("/", 1, true) and not value:match("%.tex$")
		and value:sub(1, 1) ~= "~" and value:sub(1, 1) ~= "."
end

-- Fill the options still open from settings read in where (the front matter
-- of a source or a template's template.yaml), with paths relative to base.
local function apply_settings(options: Options, metadata: {string: FrontMatter.Value}, base: string, where: string,
		lines: {string: integer}, front_matter?: boolean)
	local schema = require("kladde.settings")
	local function path_of(value: string): string
		if value:sub(1, 1) == "/" or value:sub(1, 1) == "~" then return absolute(value) end
		return absolute(base .. "/" .. value)
	end
	local fields = options as {string: any}
	for _, key in ipairs(schema.keys(metadata)) do
		local value = metadata[key]
		local entry = schema.entry(key)
		local problem = schema.problem(key, value)
		local location = ("%s:%d%s"):format(where, lines[key] or 1, front_matter and ": front matter" or "")
		if problem then fail(location .. ": " .. problem) end
		if not entry then
			-- The children of a build of several variants leave this to the parent.
			if not os.getenv(QUIET_VARIABLE) then
				io.stderr:write(("kladde: %s: key %s is not used\n"):format(location, key))
			end
		elseif entry.kind == "flag" then
			if fields[entry.field] == nil then fields[entry.field] = value end
		elseif entry.kind == "list" then
			local list = schema.list(value)
			if #list > 0 and fields[entry.field] == nil then fields[entry.field] = list end
		elseif entry.kind == "paths" then
			local list = schema.list(value)
			for _, path in ipairs(list) do
				if path ~= "" then table.insert(fields[entry.field] as {string}, path_of(path)) end
			end
		else
			local setting = tostring(value)
			if entry.kind == "path" and not (entry.field == "template" and (setting == "stix" or is_template_name(setting))) then
				setting = path_of(setting)
			end
			if fields[entry.field] == nil then fields[entry.field] = setting end
		end
	end
end

-- Fill the options the command line left open from the source's front matter.
local function apply_front_matter(options: Options, root: string)
	local source = absolute(options.source)
	if not is_file(source) then return end
	local text = read_file(source)
	if not text:match("^%-%-%-") then return end
	local metadata, _, err, line, lines = front_matter_module(root).split((text:gsub("\r\n", "\n")))
	if err then fail(("%s:%d: front matter: %s"):format(source, line, err)) end
	if not metadata then return end
	apply_settings(options, metadata, directory_of(source), source, lines, true)
end

-- In a build of several variants, settings that do not apply to a variant's
-- format are left out there, instead of failing as they do for a single PDF.
local function drop_inapplicable(options: Options)
	if options.format == "slides" and options.template == "stix" then
		options.paper, options.writing_margin, options.numbered, options.toc = "a4", nil, nil, nil
	end
	if options.format ~= "slides" then options.h1, options.speaker_notes = nil, nil end
	if options.format == "text" then options.slide_level = nil end
end

return {
	DEFAULTS = DEFAULTS,
	parse_arguments = parse_arguments,
	check_argument_values = check_argument_values,
	validate = validate,
	QUIET_VARIABLE = QUIET_VARIABLE,
	is_template_name = is_template_name,
	apply_settings = apply_settings,
	apply_front_matter = apply_front_matter,
	drop_inapplicable = drop_inapplicable,
}
