-- Templates: the built-in files, standard templates (template.yaml) and
-- --templates.

local lfs = require("lfs")
local type FrontMatter = require("kladde.front_matter")
local type Types = require("cli.types")
local type Options = Types.Options
local cli_system = require("cli.system")
local absolute = cli_system.absolute
local fail = cli_system.fail
local front_matter_module = cli_system.front_matter_module
local is_directory = cli_system.is_directory
local is_file = cli_system.is_file
local read_file = cli_system.read_file
local cli_options = require("cli.options")
local apply_settings = cli_options.apply_settings
local is_template_name = cli_options.is_template_name

-- A built-in template: templates/ beside the script in a checkout, else the
-- TeX tree, where an installation puts the files.
local function template_file(root: string, name: string): string
	local local_copy = root .. "/templates/" .. name
	if is_file(local_copy) then return local_copy end
	kpse.set_program_name("luatex")
	local found = kpse.find_file(name, "tex")
	if found then return found end
	fail("built-in template not found: " .. name)
end

local TEMPLATES_VARIABLE = "KLADDE_TEMPLATES"

-- Where standard templates live: the folders in $KLADDE_TEMPLATES, then
-- ${XDG_CONFIG_HOME:-~/.config}/kladde/templates. Each template is a
-- folder with a template.yaml.
local function template_directories(): {string}
	local directories: {string} = {}
	for entry in (os.getenv(TEMPLATES_VARIABLE) or ""):gmatch("[^:]+") do directories[#directories + 1] = absolute(entry) end
	local config = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
	directories[#directories + 1] = absolute(config) .. "/kladde/templates"
	return directories
end

-- $NAME and ${NAME} in a template.yaml path, from the environment; nil when
-- one of them is unset or empty, so an optional search folder drops out.
local function expand_variables(path: string): string
	local missing = false
	local function value(name: string): string
		local found = os.getenv(name)
		if not found or found == "" then
			missing = true
			return ""
		end
		return found
	end
	local expanded = path:gsub("%${([%w_]+)}", value):gsub("%$([%a_][%w_]*)", value)
	if missing then return nil end
	return expanded
end

-- A directory, keeping a trailing // (search below it, as kpathsea does).
local function search_directory(path: string, base: string): string
	local recursive = path:match("//$") ~= nil
	path = path:gsub("/+$", "")
	if path:sub(1, 1) ~= "/" and path:sub(1, 1) ~= "~" then path = base .. "/" .. path end
	return absolute(path) .. (recursive and "//" or "")
end

-- The keys of a template.yaml beyond the document settings: a LaTeX file for
-- each format (or stix for the built-in layout), TeX and font search
-- directories, and a description for --templates.
local TEMPLATE_KEYS: {string: string} = {
	text = "file", handout = "file", slides = "file",
	texinputs = "directories", fonts = "directories", description = "text",
}

local template_folder: function(value: string, base?: string): string

-- One template.yaml: entries not set yet by the templates extending it, and
-- the folder of the template it extends, if any.
local apply_template_file: function(options: Options, root: string, directory: string): string
apply_template_file = function(options: Options, root: string, directory: string): string
	local file = directory .. "/template.yaml"
	local metadata, err, line, lines = front_matter_module(root).read(read_file(file))
	if not metadata then fail(("%s:%d: %s"):format(file, line, err)) end
	local settings: {string: FrontMatter.Value} = {}
	local parent: string
	local keys: {string} = {}
	for key in pairs(metadata) do keys[#keys + 1] = key end
	table.sort(keys)
	for _, key in ipairs(keys) do
		local setting = metadata[key]
		local kind = TEMPLATE_KEYS[key]
		if key == "extends" then
			if not setting is string or setting == "" then fail(file .. ": key extends expects a template name or folder") end
			parent = template_folder(setting as string, directory)
		elseif kind == "file" then
			if not setting is string then fail(("%s: key %s expects a .tex file or stix"):format(file, key)) end
			local path = expand_variables(setting as string)
			if not path then fail(("%s: key %s uses an unset environment variable: %s"):format(file, key, setting as string)) end
			if not options.template_files[key] then
				options.template_files[key] = path == "stix" and "stix" or search_directory(path, directory)
			end
		elseif kind == "directories" then
			if setting is boolean then fail(("%s: key %s expects a folder or a list of folders"):format(file, key)) end
			local list: {string} = setting is string and { setting } or setting as {string}
			local target = key == "fonts" and options.template_fonts or options.template_paths
			for _, entry in ipairs(list) do
				-- A folder under an unset variable is left out: TeX may find the
				-- files elsewhere, e.g. in an installed tree.
				local path = expand_variables(entry)
				if path then target[#target + 1] = search_directory(path, directory) end
			end
		elseif key == "template" then
			fail(file .. ": a template cannot name another template; use extends")
		elseif kind ~= "text" then
			settings[key] = setting
		end
	end
	apply_settings(options, settings, directory, file, lines)
	return parent
end

-- The folder of the standard template value names: a name in the template
-- directories, or a folder, relative to base when given.
template_folder = function(value: string, base?: string): string
	if is_template_name(value) then
		for _, candidate in ipairs(template_directories()) do
			if is_file(candidate .. "/" .. value .. "/template.yaml") then return candidate .. "/" .. value end
		end
		fail(("template %s not found; looked for %s/template.yaml in %s"):format(value, value,
			table.concat(template_directories(), ", ")))
	end
	local directory = search_directory(value, base or lfs.currentdir())
	if not is_file(directory .. "/template.yaml") then
		fail("expected stix, a .tex file or a template folder with a template.yaml: " .. directory)
	end
	return directory
end

-- Read the standard template options.template names, if it names one: its
-- files and search directories, and its settings for whatever the command
-- line and the front matter left open. A template may extend another
-- (extends: NAME or a folder, relative to its own): its own entries come
-- first, and the other one fills in the rest.
local function apply_template(options: Options, root: string)
	local value = options.template
	if not value or value == "stix" or value:match("%.tex$") then return end
	local directory = template_folder(value)
	options.template_name, options.template_dir = value, directory
	options.template_files, options.template_paths, options.template_fonts = {}, {}, {}
	local read: {string: boolean} = {}
	while directory do
		if read[directory] then fail("templates extend each other in a circle: " .. directory) end
		read[directory] = true
		directory = apply_template_file(options, root, directory)
	end
end

-- The standard templates there are, for --templates.
local function list_templates(root: string): integer
	local found = 0
	for _, directory in ipairs(template_directories()) do
		if is_directory(directory) then
			local names: {string} = {}
			for name in lfs.dir(directory) do
				if is_file(directory .. "/" .. name .. "/template.yaml") then names[#names + 1] = name end
			end
			table.sort(names)
			for _, name in ipairs(names) do
				local metadata = front_matter_module(root).read(read_file(directory .. "/" .. name .. "/template.yaml"))
				local description = metadata and metadata.description
				print(("%-20s %s"):format(name, description is string and description or ""))
				found = found + 1
			end
		end
	end
	if found == 0 then
		io.stderr:write("No standard templates; add a folder with a template.yaml to " ..
			table.concat(template_directories(), " or ") .. "\n")
	end
	return 0
end

return {
	template_file = template_file,
	apply_template = apply_template,
	list_templates = list_templates,
}
