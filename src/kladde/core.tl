local build = require("kladde.build")
local positions = require("kladde.positions")
local settings = require("kladde.settings")
local default_config = require "kladde.default_config"

local type Config = default_config

-- Configuration overrides and cache keys can contain arbitrary Lua values.
-- User-supplied settings before validation; keys are option names.
local type ConfigOverrides = {string: any}

local nodes = require("kladde.nodes")
local diagnostics = require("kladde.diagnostics")
local write_latex = require("kladde.write")
local lecture = require "kladde.lecture"
local fu = require "kladde.fileutils"
local layout = require "kladde.layout"
local md5 = require("md5")

-- One block of a source map (see format_map). Maps of versions 1 and 2
-- have only tex, line and kind.
local record MapEntry
	tex: integer
	line: integer
	kind: string
	column: integer
	end_line: integer
	end_column: integer
end

local record SourceMap
	source: string
	entries: {MapEntry}
end

local record core
	type MapEntry = MapEntry
	type SourceMap = SourceMap
	resolve_config: function(cfg?: ConfigOverrides): Config, string
	-- The converter's options, for kladde.sty and scripts/convert.lua.
	options: {settings.ConverterOption}
end

local function copy_table(value: any): any
	if type(value) ~= "table" then
		return value
	end

	local copy: {any: any} = {}
	for k, v in pairs(value as {any: any}) do
		copy[k] = copy_table(v)
	end
	return copy
end

local function resolve_config(cfg?: ConfigOverrides): Config, string
	local config = copy_table(default_config) as ConfigOverrides

	if cfg then
		for k, v in pairs(cfg) do
			config[k] = copy_table(v)
		end
	end

	-- Package options and scripts/convert.lua give the headings as one
	-- comma-separated string.
	local header = config.header
	if header is string then
		local headings: {string} = {}
		for entry in (header .. ","):gmatch("(.-),") do
			local heading = entry:match("^%s*(.-)%s*$")
			if heading == "" then return nil, "header must be a comma-separated list of command names without empty entries" end
			headings[#headings + 1] = heading
		end
		config.header = headings
	end

	if config.profile ~= nil then
		local wrong = settings.converter_error("profile", config.profile)
		if wrong then return nil, wrong end
		local level = config.slide_level == nil and 2 or tonumber(config.slide_level)
		if not level or level % 1 ~= 0 or level < 1 or level > 6 then
			return nil, "slide-level must be an integer from 1 to 6"
		end
		config.slide_level = math.floor(level)
	elseif config.slide_level ~= nil then
		return nil, "slide-level requires a handout or slides profile"
	end

	if config.h1 ~= nil then
		if config.profile ~= "slides" then return nil, "h1 requires the slides profile" end
		local wrong = settings.converter_error("h1", config.h1)
		if wrong then return nil, wrong end
		if config.h1 == "section" then config.h1 = nil end
	end
	if config.subtitles ~= nil then
		local value = config.subtitles
		if value == "true" then value = true elseif value == "false" then value = false end
		if value ~= true and value ~= false then return nil, settings.converter_error("subtitles", value) end
		if value and config.profile ~= "slides" then return nil, "subtitles requires the slides profile" end
		config.subtitles = value or nil
	end
	if config.code ~= nil then
		local wrong = settings.converter_error("code", config.code)
		if wrong then return nil, wrong end
		if config.code == "verbatim" then config.code = nil end
	end
	if config.audience ~= nil then
		local wrong = settings.converter_error("audience", config.audience)
		if wrong then return nil, wrong end
	end

	return config as Config
end

core.resolve_config = resolve_config
core.options = settings.converter

-- In-memory pipeline. Pass the same resolved config to parse and write.
-- Walk the parsed document before arranging its blocks into lecture frames.
local parse = require("kladde.parse")
function core.parse(source: string, config?: Config, source_id?: string): nodes.Document
	return parse(source, config or default_config, source_id)
end

function core.position(node: nodes.Any): positions.Range
	return positions.ranges[node]
end

function core.walk(document: nodes.Document, visit: nodes.Visitor, leave?: function(nodes.Any))
	nodes.walk(document, visit, leave)
end

function core.write(document: nodes.Document, config?: Config): string, {{integer}}
	config = config or default_config
	if config.profile then document = lecture.structure(document, config) end
	return write_latex(document, config)
end

function core.get_output_path(input_path: string, cfg?: ConfigOverrides): string, string
	local config, err = resolve_config(cfg)
	if not config then return nil, err end
	local path = fu.get_output_filename(input_path, config.save_dir)
	local variant = config.audience == "instructor"
	local suffix = config.profile and ("-" .. config.profile .. "-" .. config.slide_level) or ""
	if variant then suffix = suffix .. "-instructor" end
	if config.h1 then suffix = suffix .. "-h1-" .. config.h1 end
	if config.code then suffix = suffix .. "-" .. config.code end
	if config.subtitles then suffix = suffix .. "-subtitles" end
	return (path:gsub("%.tex$", suffix .. ".tex"))
end

local function sort_keys(left: any, right: any): boolean
	local left_type = type(left)
	local right_type = type(right)

	if left_type == right_type then
		if left_type == "number" then
			return (left as number) < (right as number)
		end
		return tostring(left) < tostring(right)
	end

	return left_type < right_type
end

local function serialize_value(value: any): string
	local value_type = type(value)

	if value_type == "table" then
		local entries = value as {any: any}
		local keys: {any} = {}
		for key in pairs(entries) do
			keys[#keys + 1] = key
		end

		table.sort(keys, sort_keys)

		local parts = { "{" }
		for _, key in ipairs(keys) do
			parts[#parts + 1] = serialize_value(key)
			parts[#parts + 1] = "="
			parts[#parts + 1] = serialize_value(entries[key])
			parts[#parts + 1] = ";"
		end
		parts[#parts + 1] = "}"
		return table.concat(parts)
	elseif value_type == "string" then
		return string.format("%q", value as string)
	elseif value_type == "number" or value_type == "boolean" then
		return tostring(value)
	end

	return string.format("%s:%s", value_type, tostring(value))
end

local function build_cache_key(source: string, content: string, config: Config): string
	local serialized = table.concat({
		-- Any change to the code converts cached fragments again.
		build.fingerprint,
		serialize_value(source),
		serialize_value(content),
		serialize_value(config),
	}, "\n")

	return md5.sumhexa(serialized)
end

-- Beside each fragment, which TeX line starts the block from which source
-- line, so a LaTeX error can be reported at its Markdown line (kladde CLI):
--
--   % kladde source map 3 <cache key>
--   source notes.md
--   12 4 p 3 6 18
--
-- One "TEXLINE SOURCELINE [KIND] COLUMN ENDLINE ENDCOLUMN" entry per block, in order; a line between two
-- entries belongs to the earlier one. "p" marks a paragraph, whose TeX lines
-- follow its source lines one to one; "f" the end of a slide frame, where
-- beamer reports the errors of the whole frame, with the slide's line.
function core.map_path(output_path: string): string
	return (output_path:gsub("%.tex$", "")) .. ".map"
end

local MAP_HEADER = "% kladde source map 3 "

local function format_map(source: string, map: {{integer}}, offset: integer, cache_key: string): string
	local lines = { MAP_HEADER .. cache_key, "source " .. source }
	for _, pair in ipairs(map) do
		local kind = pair[3] == 1 and " p" or pair[3] == 2 and " f" or ""
		local range = pair[4] and (" %d %d %d"):format(pair[4], pair[5], pair[6]) or ""
		lines[#lines + 1] = (pair[1] + offset) .. " " .. pair[2] .. kind .. range
	end
	return table.concat(lines, "\n") .. "\n"
end

-- The source map beside a fragment, or nil when there is none or it belongs
-- to another conversion: a map of version 2 or 3 is read only beside the
-- fragment with the same cache key. Version 1 maps had no key; they are
-- read as they are, for older logs.
function core.read_map(fragment: string): SourceMap
	local file = io.open(core.map_path(fragment), "r")
	if not file then return nil end
	local text = file:read("a")
	file:close()
	local header = text and text:match("^([^\r\n]+)")
	if header ~= "% kladde source map 1" then
		local key = header and header:match("^%% kladde source map [23] ([0-9a-f]+)$")
		if not key or fu.first_line(fragment) ~= "% cache:" .. key then return nil end
	end
	local map: SourceMap = { source = text:match("\nsource ([^\n]*)"), entries = {} }
	for row in text:gmatch("\n(%d+ [^\n]+)") do
		local tex_line, line, kind, column, end_line, end_column = row:match("^(%d+) (%d+) ?([pf]?) ?(%d*) ?(%d*) ?(%d*)$")
		if tex_line then
			map.entries[#map.entries + 1] = {
				tex = math.tointeger(tonumber(tex_line)), line = math.tointeger(tonumber(line)), kind = kind,
				column = math.tointeger(tonumber(column)) or 1,
				end_line = math.tointeger(tonumber(end_line)), end_column = math.tointeger(tonumber(end_column)),
			}
		end
	end
	return map
end

-- Report overfull boxes at their Markdown lines (see kladde.layout).
function core.report_layout(): boolean
	return layout.install()
end

-- Main function
function core.convert(input_path: string, cfg?: ConfigOverrides): string, string
	local config, config_error = resolve_config(cfg)
	if not config then return nil, config_error end

	-- Create mdtex directory if it does not exist
	local created, directory_error = fu.create_directory(config.save_dir)
	if not created then
		return nil, directory_error
	end

	-- Output file path
	local output_path = core.get_output_path(input_path, config as ConfigOverrides)

	local content, read_error = fu.read_file(input_path)
	if not content then
		return nil, read_error
	end

	if kpse and kpse.record_input_file then
		kpse.record_input_file(input_path)
	end

	local cache_key = build_cache_key(input_path, content, config)
	local tex_header = "% cache:" .. cache_key
	local map_path = core.map_path(output_path)

	-- Each file is published after a successful close. Check both versions
	-- because a failed or interrupted conversion can publish just one file.
	if fu.first_line(output_path) == tex_header and fu.first_line(map_path) == MAP_HEADER .. cache_key then
		return output_path
	end

	local ok, ast = pcall(core.parse, content, config, input_path)
	if not ok then return nil, ast as string end
	for _, warning in ipairs(ast.warnings or {}) do
		local range = positions.ranges[warning]
		local line = range and range.start.line or warning.line
		local column = range and range.start.column or warning.column or 1
		local location = line and (input_path .. ":" .. line .. ":" .. column .. ": ") or ""
		io.stderr:write("kladde warning [" .. warning.category .. "] " .. location .. diagnostics.describe(warning) .. "\n")
	end
	local fragment, map = core.write(ast, config)
	if config.final_par then fragment = fragment .. "\n\\par\n" end

	-- Add a cache fingerprint to the first line of the output file.
	fragment = tex_header .. "\n" .. fragment

	-- Publish the fragment only once its source map is ready. The cache line
	-- moves every TeX line down by one.
	local success, err = fu.save_file(map_path, format_map(input_path, map, 1, cache_key))
	if success then
		success, err = fu.save_file(output_path, fragment)
	end
	if not success then
		return nil, err
	elseif config.verbose then
		print("\nFile processed and saved to " .. output_path)
	end
	return output_path
end

return core
