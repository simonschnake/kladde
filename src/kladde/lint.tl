-- Check a Markdown source without writing anything: the warnings the parser
-- gives and the error that would stop a conversion, each with its line, for
-- editors (kladde --check) and CI.
--
-- What a div shows depends on the format and audience (::: slides,
-- ::: instructor, ...), so the source is parsed once for every format its
-- front matter names (text without one) and, where it matters, both
-- audiences.

local parse = require("kladde.parse")
local write = require("kladde.write")
local lecture = require("kladde.lecture")
local core = require("kladde.core")
local diagnostics = require("kladde.diagnostics")
local front_matter = require("kladde.front_matter")
local settings = require("kladde.settings")

local enum Severity
	"error"
	"warning"
end

local record Diagnostic
	line: integer
	column: integer
	severity: Severity
	category: string
	message: string
end

local record lint
	type Diagnostic = Diagnostic
	type Severity = Severity
end

-- The parser configurations to check: each format the front matter names
-- (text by default), for students and instructors. Without a div or heading
-- for one audience both read the same, and one pass is enough.
local function variants(source: string, metadata: {string: front_matter.Value}): {{string: any}}
	local formats: {string} = {}
	for _, format in ipairs(settings.list(metadata and metadata.format)) do
		if not settings.choice_error("format", format) then formats[#formats + 1] = format end
	end
	if #formats == 0 then formats = { "text" } end
	local audiences = { "student" }
	if source:find("instructor", 1, true) or source:find("student", 1, true) then
		audiences[2] = "instructor"
	end
	local result: {{string: any}} = {}
	for _, format in ipairs(formats) do
		for _, audience in ipairs(audiences) do
			local config: {string: any} = { audience = audience, collect_errors = true }
			if format ~= "text" then
				config.profile = format
				config.slide_level = metadata and metadata["slide-level"]
				if format == "slides" then config.h1 = metadata and metadata.h1 end
			end
			result[#result + 1] = config
		end
	end
	return result
end

-- An error raised as "source:line: message" (or "source: message").
local function from_error(text: string, source_id: string): Diagnostic
	local message = text
	local prefix = source_id .. ":"
	if text:sub(1, #prefix) == prefix then message = text:sub(#prefix + 1) end
	local line, rest = message:match("^(%d+):%s*(.*)$")
	if line then message = rest else message = message:gsub("^%s+", "") end
	local category = "error"
	local named, after = message:match("^(front matter): (.*)$")
	if named then category, message = "front-matter", after end
	return { line = math.tointeger(tonumber(line)) or 1, column = 1, severity = "error",
		category = category, message = message }
end

-- The line and column of the nth occurrence of text in source, if any.
local function locate(source: string, text: string, nth: integer): integer, integer
	local position = 0
	for _ = 1, nth do
		position = source:find(text, position + 1, true)
		if not position then return nil end
	end
	local prefix = source:sub(1, position - 1)
	local _, newlines = prefix:gsub("\n", "")
	return newlines + 1, position - ((prefix:match(".*()\n") as integer) or 0)
end

-- Footnote and link warnings carry no position: find what they name.
local function position_of(source: string, warning: diagnostics.Issue): integer, integer
	if warning.line then return warning.line, warning.column or 1 end
	if warning.category == "footnote" and warning.identifier and warning.identifier ~= "inline" then
		local reference = "[^" .. warning.identifier .. "]"
		if warning.kind == "duplicate" then
			local line = locate(source, "\n" .. reference .. ":", 2)
			if line then return line + 1, 1 end
		end
		local line, column = locate(source, reference, 1)
		if line then return line, column end
	elseif warning.category == "link" and warning.message then
		local label = warning.message:match("%[(.-)%]")
		local line = label and locate(source, "[" .. label .. "]:", 1)
		if line then return line, 1 end
	end
	return 1, 1
end

-- defaults: settings for a file without them in its front matter, such as
-- those of the project's .kladde file (kladde --check).
function lint.check(source: string, source_id?: string, defaults?: {string: front_matter.Value}): {Diagnostic}
	source_id = source_id or "Markdown"
	local own, _, _, _, key_lines = front_matter.split((source:gsub("\r\n", "\n")))
	local metadata: {string: front_matter.Value} = {}
	local result: {Diagnostic} = {}
	local seen: {string: boolean} = {}
	local function add(diagnostic: Diagnostic)
		local key = table.concat({ tostring(diagnostic.line), tostring(diagnostic.column),
			diagnostic.severity, diagnostic.category, diagnostic.message }, "\0")
		if seen[key] then return end
		seen[key] = true
		result[#result + 1] = diagnostic
	end
	for _, key in ipairs(settings.keys(own or {})) do
		local value = own[key]
		local canonical = (key:gsub("_", "-"))
		local problem = settings.problem(key, value)
		if problem then
			add({ line = key_lines[key], column = 1, severity = "error", category = "front-matter", message = problem })
		elseif metadata[canonical] == nil then
			metadata[canonical] = value
		end
	end
	for _, key in ipairs(settings.keys(defaults or {})) do
		local canonical = (key:gsub("_", "-"))
		if metadata[canonical] == nil then metadata[canonical] = defaults[key] end
	end

	for _, overrides in ipairs(variants(source, metadata)) do
		local config, config_error = core.resolve_config(overrides)
		if not config then
			add({ line = 1, column = 1, severity = "error", category = "front-matter", message = config_error })
			config = core.resolve_config({ audience = overrides.audience, collect_errors = true })
		end
		local ok, document = pcall(parse, source, config, source_id)
		if not ok then
			add(from_error(tostring(document), source_id))
		else
			local failed = false
			for _, warning in ipairs(document.warnings or {}) do
				local line, column = position_of(source, warning)
				failed = failed or warning.kind == "error"
				add({ line = line, column = column,
					severity = warning.kind == "error" and "error" or "warning",
					category = warning.category, message = diagnostics.describe(warning) })
			end
			-- After a collected error the tree is incomplete; writing it would
			-- only report that again.
			if not failed then
				local written, failure = pcall(function(): string
					if config.profile then document = lecture.structure(document, config) end
					return (write(document, config))
				end)
				if not written then add(from_error(tostring(failure), source_id)) end
			end
		end
	end

	table.sort(result, function(a: Diagnostic, b: Diagnostic): boolean
		if a.line ~= b.line then return a.line < b.line end
		if a.column ~= b.column then return a.column < b.column end
		-- Errors before warnings.
		if a.severity ~= b.severity then return a.severity == "error" end
		return a.message < b.message
	end)
	return result
end

-- One line per diagnostic: "path:line:column: severity: [category] message".
function lint.format(diagnostic: Diagnostic, path: string): string
	return string.format("%s:%d:%d: %s: [%s] %s", path, diagnostic.line, diagnostic.column,
		diagnostic.severity, diagnostic.category, (diagnostic.message:gsub("\n", " ")))
end

return lint
