-- The settings of Kladde in one place.
--
-- settings.options: what the CLI takes on the command line and from the
-- front matter (and a .kladde file) to build a PDF. parse_arguments, the
-- front matter checks of the CLI and kladde --check, and the list of keys
-- that mark a Kladde document all come from it.
--
-- settings.converter: the options of the converter itself, as \mdinput's
-- package options (kladde.sty), scripts/convert.lua and core.resolve_config
-- know them.
--
-- The two share the value lists of the slide level, h1 and the audience.
local type FrontMatter = require("kladde.front_matter")
local type Value = FrontMatter.Value

local enum Kind
	"text"  -- one value
	"path"  -- one file, relative to the file that names it
	"paths" -- files; on the command line the option repeats
	"list"  -- values; a command line value may list several: handout,slides
	"flag"  -- true or false; on the command line the flag alone
end

local record Option
	-- The field of the CLI's options.
	field: string
	kind: Kind
	-- The command line names; none for a front matter key only.
	flags: {string}
	-- The front matter key; none for a command line option only.
	key: string
	-- The allowed values (of each item, for a list).
	values: {string}
	-- A value must match pattern; expects says what it must be.
	pattern: string
	expects: string
	-- No other Markdown tool reads the key, so it marks a Kladde document
	-- (kladde --check --only-kladde, editors).
	marks: boolean
end

local record ConverterOption
	-- The field of the converter's configuration (see kladde.default_config).
	field: string
	-- The package option of kladde.sty and the key=value name of
	-- scripts/convert.lua.
	key: string
	values: {string}
end

local record settings
	type Option = Option
	type ConverterOption = ConverterOption
	options: {Option}
	converter: {ConverterOption}
end

local FORMATS = { "text", "handout", "slides" }
local SLIDE_LEVELS = { "1", "2", "3", "4", "5", "6" }
local H1 = { "section", "frame", "hide", "outline" }
local AUDIENCES = { "student", "instructor" }

settings.options = {
	{ field = "output", kind = "text", flags = { "-o", "--output" } },
	{ field = "formats", kind = "list", flags = { "--format" }, key = "format", values = FORMATS, marks = true },
	{ field = "audiences", kind = "list", flags = { "--audience" }, key = "audience", values = AUDIENCES, marks = true },
	{ field = "variant", kind = "text", flags = { "--variant" } },
	{ field = "title", kind = "text", flags = { "--title" }, key = "title" },
	{ field = "author", kind = "text", flags = { "--author" }, key = "author" },
	{ field = "date", kind = "text", flags = { "--date" }, key = "date" },
	{ field = "paper", kind = "text", flags = { "--paper" }, key = "paper", values = { "a4", "letter" } },
	{ field = "language", kind = "text", flags = { "--language" }, key = "language",
		pattern = "^%a[%w-]*$", expects = "one Babel language name" },
	{ field = "font_size", kind = "text", flags = { "--font-size" }, key = "font-size", values = { "10", "11", "12" } },
	{ field = "template", kind = "path", flags = { "--template" }, key = "template", marks = true },
	{ field = "title_image", kind = "path", flags = { "--title-image" }, key = "title-image" },
	{ field = "slide_level", kind = "text", flags = { "--slide-level" }, key = "slide-level", values = SLIDE_LEVELS, marks = true },
	{ field = "h1", kind = "text", flags = { "--h1" }, key = "h1", values = H1, marks = true },
	{ field = "citation_style", kind = "text", flags = { "--citation-style" }, key = "citation-style",
		pattern = "^%a[%w-]*$", expects = "one biblatex style name" },
	{ field = "log_file", kind = "text", flags = { "--log-file" } },
	{ field = "png", kind = "text", flags = { "--png" } },
	{ field = "bibliography", kind = "paths", flags = { "--bibliography" } },
	{ field = "document_bibliography", kind = "paths", key = "bibliography" },
	{ field = "instructor", kind = "flag", flags = { "--instructor" } },
	{ field = "watch", kind = "flag", flags = { "--watch" } },
	{ field = "verbose", kind = "flag", flags = { "-v", "--verbose" } },
	{ field = "clean", kind = "flag", flags = { "--clean" } },
	{ field = "clean_all", kind = "flag", flags = { "--clean-all" } },
	{ field = "toc", kind = "flag", flags = { "--toc" }, key = "toc" },
	{ field = "numbered", kind = "flag", flags = { "--numbered" }, key = "numbered" },
	{ field = "writing_margin", kind = "flag", flags = { "--writing-margin" }, key = "writing-margin", marks = true },
	{ field = "no_footer", kind = "flag", flags = { "--no-footer" }, key = "no-footer" },
	{ field = "speaker_notes", kind = "flag", flags = { "--speaker-notes" } },
	{ field = "no_bibliography", kind = "flag", flags = { "--no-bibliography" }, key = "no-bibliography" },
	{ field = "json", kind = "flag", flags = { "--json" } },
}

settings.converter = {
	{ field = "profile", key = "profile", values = { "handout", "slides" } },
	{ field = "slide_level", key = "slide-level", values = SLIDE_LEVELS },
	{ field = "h1", key = "h1", values = H1 },
	{ field = "code", key = "code", values = { "verbatim", "listings" } },
	{ field = "subtitles", key = "subtitles", values = { "true", "false" } },
	{ field = "audience", key = "audience", values = AUDIENCES },
	{ field = "citation", key = "citation" },
	{ field = "paren_citation", key = "paren-citation" },
	-- Heading commands by level, as a list or comma-separated.
	{ field = "header", key = "header" },
	{ field = "save_dir", key = "save-dir" },
	-- The source's name in messages; scripts/convert.lua only.
	{ field = "document_id" },
}

local by_key: {string: Option} = {}
local by_field: {string: Option} = {}
for _, option in ipairs(settings.options) do
	if option.key then by_key[option.key] = option end
	by_field[option.field] = option
end
local converter_by_field: {string: ConverterOption} = {}
for _, option in ipairs(settings.converter) do converter_by_field[option.field] = option end

-- The option of a front matter key (with - or _), or nil.
function settings.entry(key: string): Option
	return by_key[(key:gsub("_", "-"))]
end

-- The front matter keys that mark a Kladde document.
function settings.marking_keys(): {string}
	local keys: {string} = {}
	for _, option in ipairs(settings.options) do
		if option.marks then keys[#keys + 1] = option.key end
	end
	return keys
end

function settings.keys(metadata: {string: Value}): {string}
	local keys: {string} = {}
	for key in pairs(metadata) do keys[#keys + 1] = key end
	table.sort(keys)
	return keys
end

-- What a value of the option must be, or nil when value is fine.
local function option_error(option: Option, value: string): string
	if option.pattern then
		if not value:match(option.pattern) then return option.expects end
	elseif option.values then
		for _, allowed in ipairs(option.values) do
			if value == allowed then return nil end
		end
		return "one of " .. table.concat(option.values, ", ")
	end
	return nil
end

-- What a value of a field (or of each item of a list field) must be, or nil
-- when value is fine.
function settings.value_error(field: string, value: string): string
	local option = by_field[field]
	return option and option_error(option, value)
end

-- What a converter option with values must be, as "KEY must be a, b or c";
-- nil when value is one of them.
function settings.converter_error(field: string, value: any): string
	local option = converter_by_field[field]
	local values = option.values
	for _, allowed in ipairs(values) do
		if value == allowed then return nil end
	end
	return ("%s must be %s or %s"):format(option.key, table.concat(values, ", ", 1, #values - 1), values[#values])
end

function settings.list(value: Value): {string}
	if value is string then return { value } end
	if value is {string} then return value end
	return {}
end

-- The converter configuration for a build: format text, handout or slides,
-- and the slide level and h1 where the format has them. The caller adds the
-- audience and anything else.
function settings.converter_config(format: string, slide_level: Value, h1: Value): {string: any}
	local config: {string: any} = {}
	if format ~= "text" then
		config.profile = format
		config.slide_level = slide_level
		if format == "slides" then config.h1 = h1 end
	end
	return config
end

-- A front matter key with the wrong kind or value, as a message; nil when it
-- is fine or no setting.
function settings.problem(key: string, value: Value): string
	local option = settings.entry(key)
	if not option then return nil end
	local kind = option.kind
	local expected: string
	if kind == "flag" then
		if not (value is boolean) then expected = "true or false" end
	elseif kind == "list" or kind == "paths" then
		if value is boolean then
			expected = kind == "list" and "a value or a list of values" or "a file or a list of files"
		elseif kind == "list" then
			for _, item in ipairs(settings.list(value)) do
				expected = option_error(option, item)
				if expected then break end
			end
		end
	elseif value is {string} then
		expected = "a single value"
	else
		expected = option_error(option, tostring(value))
	end
	if expected then return ("key %s expects %s"):format(key, expected) end
	return nil
end

return settings
