local default_config = require "kladde.default_config"

local type Config = default_config

-- Configuration overrides and cache keys can contain arbitrary Lua values.
-- User-supplied settings before validation; keys are option names.
local type ConfigOverrides = {string: any}

local record Kpse
    record_input_file: function(string)
end

global kpse: Kpse

local parse = require("kladde.parse")
local diagnostics = require("kladde.diagnostics")
local write = require("kladde.write")
local lecture = require "kladde.lecture"
local fu = require "kladde.fileutils"
local layout = require "kladde.layout"
local md5 = require("md5")

local record core
    resolve_config: function(cfg?: ConfigOverrides): Config, string
end
-- Increase this whenever parser or writer behavior changes so existing output
-- files are regenerated instead of serving stale LaTeX from the cache.
local CACHE_VERSION = "v32"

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

    if config.profile ~= nil then
        if config.profile ~= "handout" and config.profile ~= "slides" then
            return nil, "profile must be handout or slides"
        end
        local level = config.slide_level == nil and 2 or tonumber(config.slide_level)
        if not level or level % 1 ~= 0 or level < 1 or level > 6 then
            return nil, "slide-level must be an integer from 1 to 6"
        end
        config.slide_level = math.floor(level)
    elseif config.slide_level ~= nil then
        return nil, "slide-level requires a handout or slides profile"
    end

    if config.slide_audience ~= nil then
        if config.profile ~= "slides" then
            return nil, "slide-audience requires the slides profile"
        end
        if config.slide_audience ~= "regular" and config.slide_audience ~= "dozent" then
            return nil, "slide-audience must be regular or dozent"
        end
        if config.slide_audience == "regular" then config.slide_audience = nil end
    end

    if config.h1 ~= nil then
        if config.profile ~= "slides" then return nil, "h1 requires the slides profile" end
        if config.h1 ~= "section" and config.h1 ~= "frame" and config.h1 ~= "hide" and config.h1 ~= "outline" then
            return nil, "h1 must be section, frame, hide or outline"
        end
        if config.h1 == "section" then config.h1 = nil end
    end
    if config.subtitles ~= nil then
        local value = config.subtitles
        if value == "true" then value = true elseif value == "false" then value = false end
        if value ~= true and value ~= false then return nil, "subtitles must be true or false" end
        if value and config.profile ~= "slides" then return nil, "subtitles requires the slides profile" end
        config.subtitles = value or nil
    end
    if config.code ~= nil then
        if config.code ~= "verbatim" and config.code ~= "listings" then
            return nil, "code must be verbatim or listings"
        end
        if config.code == "verbatim" then config.code = nil end
    end
    if config.audience ~= nil and config.audience ~= "instructor" and config.audience ~= "student" then
        return nil, "audience must be student or instructor"
    end

    return config as Config
end

core.resolve_config = resolve_config

function core.get_output_path(input_path: string, cfg?: ConfigOverrides): string, string
    local config, err = resolve_config(cfg)
    if not config then return nil, err end
    local path = fu.get_output_filename(input_path, config.save_dir)
    local variant = config.audience == "instructor" or config.slide_audience == "dozent"
    local suffix = config.profile and ("-" .. config.profile .. "-" .. config.slide_level) or ""
    if variant then suffix = suffix .. "-dozent" end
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
    elseif value_type == "nil" then
        return "nil"
    end

    return string.format("%s:%s", value_type, tostring(value))
end

local function build_cache_key(content: string, config: Config): string
    local serialized = table.concat({
        CACHE_VERSION,
        serialize_value(content),
        serialize_value(config),
    }, "\n")

    return md5.sumhexa(serialized)
end

-- Beside each fragment, which TeX line starts the block from which source
-- line, so a LaTeX error can be reported at its Markdown line (kladde CLI):
--
--   % kladde source map 1
--   source notes.md
--   12 4 p
--
-- One "TEXLINE SOURCELINE" entry per block, in order; a line between two
-- entries belongs to the earlier one. "p" marks a paragraph, whose TeX lines
-- follow its source lines one to one; "f" the end of a slide frame, where
-- beamer reports the errors of the whole frame, with the slide's line.
function core.map_path(output_path: string): string
    return (output_path:gsub("%.tex$", "")) .. ".map"
end

function core.format_map(source: string, map: {{integer}}, offset: integer): string
    local lines = { "% kladde source map 1", "source " .. source }
    for _, pair in ipairs(map) do
        local kind = pair[3] == 1 and " p" or pair[3] == 2 and " f" or ""
        lines[#lines + 1] = (pair[1] + offset) .. " " .. pair[2] .. kind
    end
    return table.concat(lines, "\n") .. "\n"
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

    local cache_key = build_cache_key(content, config)

    -- Check whether the cached output matches the current content and config.
    local last_conversion = fu.getFirstLine(output_path)
    -- A fragment without its source map (written before there were maps, or
    -- removed) is converted again.
    if last_conversion == "% cache:" .. cache_key and fu.getFirstLine(core.map_path(output_path)) then
        return output_path
    end

	local ok, ast = pcall(parse, content, config, input_path)
	if not ok then return nil, ast as string end
	for _, warning in ipairs(ast.warnings or {}) do
		local location = warning.line and (input_path .. ":" .. warning.line .. ":" .. warning.column .. ": ") or ""
		io.stderr:write("kladde warning [" .. warning.category .. "] " .. location .. diagnostics.describe(warning) .. "\n")
	end
	if config.profile then ast = lecture.structure(ast, config) end
	local tex, map = write(ast, config)
	if config.final_par then tex = tex .. "\n\\par\n" end

    -- Add a cache fingerprint to the first line of the output file.
    tex = "% cache:" .. cache_key .. "\n" .. tex

    local success, err = fu.save_file(output_path, tex)
    if success then
        -- The cache line moves every TeX line down by one.
        success, err = fu.save_file(core.map_path(output_path), core.format_map(input_path, map, 1))
    end
    if not success then
        return nil, err
    elseif config.verbose then
        print("\nFile processed and saved to " .. output_path)
    end
    return output_path
end

return core
