-- The settings shared by front matter checks and builds.
local type FrontMatter = require("kladde.front_matter")
local type Value = FrontMatter.Value

local record settings
	choices: {{string}}
end

-- Options with a fixed set of values: the field, its flag, the values.
settings.choices = {
	{ "format", "--format", "text", "handout", "slides" },
	{ "paper", "--paper", "a4", "letter" },
	{ "font_size", "--font-size", "10", "11", "12" },
	{ "slide_level", "--slide-level", "1", "2", "3", "4", "5", "6" },
	{ "h1", "--h1", "section", "frame", "hide", "outline" },
	{ "audience", "--audience", "student", "instructor" },
}

-- The allowed values of a field as a message, or nil when value is one.
function settings.choice_error(field: string, value: string): string
	for _, choice in ipairs(settings.choices) do
		if choice[1] == field then
			for position = 3, #choice do
				if value == choice[position] then return nil end
			end
			return "one of " .. table.concat(choice, ", ", 3)
		end
	end
	return nil
end

-- The settings a front matter block may give: the option field and its kind
-- (and, for lists, the name their values are checked under).
local FRONT_MATTER: {string: {string}} = {
	title = { "title", "text" }, author = { "author", "text" }, date = { "date", "text" },
	format = { "formats", "list", "format" }, audience = { "audiences", "list", "audience" },
	paper = { "paper", "text" }, language = { "language", "text" },
	["font-size"] = { "font_size", "text" }, ["slide-level"] = { "slide_level", "text" },
	h1 = { "h1", "text" }, ["citation-style"] = { "citation_style", "text" },
	template = { "template", "path" }, ["title-image"] = { "title_image", "path" },
	toc = { "toc", "flag" }, numbered = { "numbered", "flag" },
	["writing-margin"] = { "writing_margin", "flag" }, ["no-footer"] = { "no_footer", "flag" },
	["no-bibliography"] = { "no_bibliography", "flag" }, bibliography = { "document_bibliography", "paths" },
}

function settings.entry(key: string): {string}
	return FRONT_MATTER[(key:gsub("_", "-"))]
end

function settings.keys(metadata: {string: Value}): {string}
	local keys: {string} = {}
	for key in pairs(metadata) do keys[#keys + 1] = key end
	table.sort(keys)
	return keys
end

function settings.value_error(field: string, value: string): string
	if field == "language" or field == "citation_style" then
		if not value:match("^%a[%w-]*$") then
			return field == "language" and "one Babel language name" or "one biblatex style name"
		end
	end
	return settings.choice_error(field, value)
end

function settings.list(value: Value): {string}
	if value is string then return { value } end
	if value is {string} then return value end
	return {}
end

function settings.problem(key: string, value: Value): string
	local entry = settings.entry(key)
	if not entry then return nil end
	local kind = entry[2]
	local expected: string
	if kind == "flag" then
		if not (value is boolean) then expected = "true or false" end
	elseif kind == "list" or kind == "paths" then
		if value is boolean then
			expected = kind == "list" and "a value or a list of values" or "a file or a list of files"
		elseif kind == "list" then
			for _, item in ipairs(settings.list(value)) do
				expected = settings.choice_error(entry[3], item)
				if expected then break end
			end
		end
	elseif value is {string} then
		expected = "a single value"
	else
		expected = settings.value_error(entry[1], tostring(value))
	end
	if expected then return ("key %s expects %s"):format(key, expected) end
	return nil
end

return settings
