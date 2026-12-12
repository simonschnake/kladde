-- Staging a build: the LaTeX document, its settings and bibliography in the
-- build directory, and the TeX search paths.

local lfs = require("lfs")
local type Types = require("cli.types")
local type Options = Types.Options
local cli_system = require("cli.system")
local absolute = cli_system.absolute
local directory_of = cli_system.directory_of
local extension_of = cli_system.extension_of
local link_file = cli_system.link_file
local read_file = cli_system.read_file
local remove_file = cli_system.remove_file
local texos = cli_system.texos
local update_file = cli_system.update_file
local cli_templates = require("cli.templates")
local template_file = cli_templates.template_file

local SLIDE_FOOTER = [[\setbeamertemplate{footline}{%
  \leavevmode\hbox to \paperwidth{\hskip10mm\sffamily\scriptsize
    \KladdeFooter\hfil\insertframenumber\hskip10mm}\vskip3mm}
]]

-- Loaded by the generated content file inside the LuaLaTeX run. It converts
-- the source with the same settings the CLI passes and inputs the result.
-- \KladdeHasCitations tells the end of the document whether to print the
-- bibliography: Kladde's \cite and \parencite or any raw biblatex command.
local CONTENT_LOADER = [[
local settings = dofile("kladde-settings.lua")
local path = kpse.find_file("kladde.lua", "lua") or kpse.find_file("kladde.lua")
if not path then
  tex.error("kladde.lua not found", { "Install the Kladde Lua files where Kpathsea can find them." })
  return
end
local kladde = dofile(path)
-- Overfull boxes at their Markdown lines (see kladde.layout). A template
-- may have taken the callbacks; then TeX reports as usual.
kladde.report_layout()
-- Record the fragment as written before anything reads it. latexmk then treats
-- it as generated and does not run LuaLaTeX again just because it changed.
if kpse.record_output_file then
  kpse.record_output_file(kladde.get_output_path(settings.source, settings.config))
end
local output, err = kladde.convert(settings.source, settings.config)
if not output then
  -- The reason goes in the message: -halt-on-error never shows the help.
  tex.error("Kladde failed to convert " .. settings.source .. ": " .. (err or "unknown error"))
  return
end
local file = io.open(output, "rb")
local fragment = file and file:read("a") or ""
if file then file:close() end
if fragment:find("\\%a*cite%a*%*?%s*[%[{]") then
  tex.sprint("\\gdef\\KladdeHasCitations{}")
end
tex.sprint("\\input{" .. output:gsub("\\", "/") .. "}")
]]

-- The end of a built-in document prints the bibliography only after a citation.
local PRINT_BIBLIOGRAPHY = "\\ifdefined\\KladdeHasCitations\\printbibliography\\fi"
local PRINT_SLIDE_BIBLIOGRAPHY = "\\ifdefined\\KladdeHasCitations{\\setbeamertemplate{frametitle continuation}{}"
	.. "\\begin{frame}[t,allowframebreaks]{\\refname}\\printbibliography[heading=none]\\end{frame}}\\fi"

local function latex_text(value: string): string
	local escapes: {string: string} = {
		["\\"] = "\\textbackslash{}", ["{"] = "\\{", ["}"] = "\\}", ["$"] = "\\$", ["&"] = "\\&",
		["#"] = "\\#", ["%"] = "\\%", ["_"] = "\\_", ["~"] = "\\textasciitilde{}", ["^"] = "\\textasciicircum{}",
	}
	return (value:gsub("%s", " "):gsub("[\\{}$&#%%_~^]", escapes))
end

local function render(template: string, values: {string: string}): string
	return (template:gsub("@([A-Z]+)@", function(name: string): string
		local value = values[name]
		if value == nil then error("template placeholder without a value: " .. name, 0) end
		return value
	end))
end

-- A Lua literal for settings the LuaLaTeX run reads back.
local function lua_literal(value: any): string
	if value is string then
		return ("%q"):format(value)
	elseif value is {string: any} then
		local keys: {string} = {}
		for key in pairs(value) do keys[#keys + 1] = key end
		table.sort(keys)
		local items: {string} = {}
		for _, key in ipairs(keys) do
			items[#items + 1] = ("[%q] = %s"):format(key, lua_literal(value[key]))
		end
		return "{" .. table.concat(items, ", ") .. "}"
	end
	return tostring(value)
end

-- Write document.tex and its inputs; unchanged files are left alone.
local function bibliography_setup(options: Options, resources: {string}): string
	local lines = {
		"\\usepackage[autostyle]{csquotes}",
		"\\usepackage[backend=biber,style=" .. options.citation_style .. "]{biblatex}",
	}
	for _, name in ipairs(resources) do lines[#lines + 1] = "\\addbibresource{" .. name .. "}" end
	return table.concat(lines, "\n")
end

-- Link the bibliography files under fixed names and drop links from earlier builds.
local function stage_bibliography(build: string, options: Options): {string}
	local resources: {string} = {}
	for index, path in ipairs(options.bibliography_files) do
		resources[index] = ("kladde-bibliography-%d.bib"):format(index)
		link_file(path, build .. "/" .. resources[index])
	end
	for name in lfs.dir(build) do
		local index = tonumber(name:match("^kladde%-bibliography%-(%d+)%.bib$"))
		if index and index > #resources then remove_file(build .. "/" .. name) end
	end
	return resources
end

local function stage_builtin(build: string, options: Options, root: string, resources: {string})
	local slides = options.format == "slides"
	local body = "\\fontsize{12.75bp}{19.125bp}\\selectfont"
	if options.font_size then
		local size = tonumber(options.font_size)
		body = ("\\fontsize{%dpt}{%gpt}\\selectfont"):format(size, size * 1.5)
	end
	update_file(build .. "/common.tex", render(read_file(template_file(root, "kladde-common.tex")), { BODY = body }))

	local footer = slides and SLIDE_FOOTER or ""
	if options.no_footer then
		footer = slides and "\\setbeamertemplate{footline}{}" or "\\pagestyle{empty}"
	end
	local values: {string: string} = {
		PAPER = options.paper, SIZE = options.font_size or "11", LANGUAGE = options.language,
		MARGINS = options.writing_margin and "left=18mm,right=72mm,top=20mm,bottom=20mm"
			or "textwidth=155mm,top=27mm,bottom=25mm",
		NUMBERING = options.numbered and "3" or "0",
		TOC = options.toc and "\\tableofcontents\\clearpage" or "",
		TITLE = latex_text(options.title or ""), AUTHOR = latex_text(options.author), DATE = latex_text(options.date),
		TITLEPAGE = options.title and (slides and "\\begin{frame}\\titlepage\\end{frame}" or "\\maketitle") or "",
		FRAGMENT = "kladde-content", FOOTER = footer,
		NOTES = options.speaker_notes and "\\setbeameroption{show notes on second screen=right}" or "",
		-- Without biblatex, \parencite (Kladde's [@key]) falls back to \cite, so
		-- the document still compiles and shows the citation as unresolved.
		BIBLIOGRAPHY = #resources > 0 and bibliography_setup(options, resources)
			or "\\ProvideDocumentCommand{\\parencite}{o m}{\\IfValueTF{#1}{\\cite[#1]{#2}}{\\cite{#2}}}",
		PRINTBIBLIOGRAPHY = #resources == 0 and "" or (slides and PRINT_SLIDE_BIBLIOGRAPHY or PRINT_BIBLIOGRAPHY),
	}
	local template = read_file(template_file(root, slides and "kladde-slides.tex" or "kladde-article.tex"))
	update_file(build .. "/document.tex", render(template, values))
	remove_file(build .. "/kladde-template.tex")
end

-- The template becomes document.tex through a symlink; kladde-template.tex
-- carries the CLI settings as \Kladde... macros and \ifKladde... switches.
local function stage_custom(build: string, options: Options, resources: {string})
	local image_name = ""
	for _, extension in ipairs({ "png", "jpg", "jpeg", "pdf" }) do
		remove_file(build .. "/kladde-title-image." .. extension)
	end
	if options.title_image then
		image_name = "kladde-title-image." .. extension_of(options.title_image)
		link_file(options.title_image, build .. "/" .. image_name)
	end
	local values: {{string}} = {
		{ "Title", latex_text(options.title or "") }, { "Author", latex_text(options.author) },
		{ "Date", latex_text(options.date) }, { "Paper", options.paper },
		{ "Language", options.language }, { "FontSize", options.font_size or "" },
		{ "SlideLevel", options.slide_level or "2" }, { "TitleImage", image_name },
		{ "Content", "\\input{kladde-content}" },
		{ "BibliographySetup", #resources > 0 and bibliography_setup(options, resources) or "" },
	}
	local switches: {{string | boolean}} = {
		{ "HasTitle", options.title ~= nil }, { "HasTitleImage", image_name ~= "" },
		{ "SpeakerNotes", options.speaker_notes or false },
		{ "NoFooter", options.no_footer or false }, { "WritingMargin", options.writing_margin or false },
		{ "Numbered", options.numbered or false }, { "TOC", options.toc or false },
		{ "HasBibliography", #resources > 0 },
	}
	local lines: {string} = {}
	for _, entry in ipairs(values) do
		lines[#lines + 1] = ("\\newcommand{\\Kladde%s}{%s}"):format(entry[1], entry[2])
	end
	for _, entry in ipairs(switches) do
		local name = entry[1] as string
		lines[#lines + 1] = "\\newif\\ifKladde" .. name
		if entry[2] then lines[#lines + 1] = "\\Kladde" .. name .. "true" end
	end
	update_file(build .. "/kladde-template.tex", table.concat(lines, "\n") .. "\n")
	link_file(options.custom_template, build .. "/document.tex")
	remove_file(build .. "/common.tex")
end

-- Write document.tex and its inputs; unchanged files are left alone.
local function stage(build: string, options: Options, root: string)
	local resources = stage_bibliography(build, options)
	if options.custom_template then
		stage_custom(build, options, resources)
	else
		stage_builtin(build, options, root, resources)
	end

	-- final_par: the last paragraph ends in the fragment, so TeX reports an
	-- overfull line there and the source map can place it.
	local config = require("kladde.settings").converter_config(options.format, options.slide_level, options.h1)
	config.document_id, config.final_par = options.source, true
	if options.instructor then config.audience = "instructor" end
	update_file(build .. "/kladde-settings.lua",
		"return " .. lua_literal({ source = options.source, config = config } as {string: any}) .. "\n")
	update_file(build .. "/kladde-content-loader.lua", CONTENT_LOADER)
	update_file(build .. "/kladde-content.tex", "\\directlua{dofile('kladde-content-loader.lua')}\n")
end

-- latexmk runs in the build directory, so inherited relative entries are made
-- absolute. The source and template directories hold relative inputs such as
-- images and a template's own include files.
local function set_search_paths(root: string, options: Options)
	local local_directories = { directory_of(options.source) }
	if options.custom_template and directory_of(options.custom_template) ~= local_directories[1] then
		local_directories[2] = directory_of(options.custom_template)
	end
	-- A standard template's directories follow the source and template ones.
	for _, directory in ipairs(options.template_paths or {}) do local_directories[#local_directories + 1] = directory end
	local locals = table.concat(local_directories, ":")
	local fonts = table.concat(options.template_fonts or {}, ":")
	for _, entry in ipairs({
		{ "TEXINPUTS", ".:" .. root .. ":" .. locals },
		{ "LUAINPUTS", root .. ":" .. locals },
		{ "OPENTYPEFONTS", fonts },
		{ "TTFONTS", fonts },
	}) do
		local parts: {string} = {}
		if entry[2] ~= "" then parts[1] = entry[2] end
		for part in ((os.getenv(entry[1]) or "") .. ":"):gmatch("([^:]*):") do
			if part ~= "" then parts[#parts + 1] = part:sub(1, 1) == "/" and part or absolute(part) end
		end
		-- The trailing colon keeps the default TeX search path.
		texos.setenv(entry[1], table.concat(parts, ":") .. ":")
	end
	-- Unbroken log lines, so an error message is one line (see
	-- report_source_errors); Kpathsea reads it like a texmf.cnf setting.
	texos.setenv("max_print_line", "10000")
end

return {
	lua_literal = lua_literal,
	stage = stage,
	set_search_paths = set_search_paths,
}
