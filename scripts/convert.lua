-- Usage: texlua scripts/convert.lua INPUT OUTPUT_DIR [key=value ...]
-- The keys are the converter's options with _ for - (see
-- src/kladde/settings.tl), such as slide_level=3 or header=section,paragraph.
local directory = arg[0]:match("^(.*)[/\\]scripts[/\\][^/\\]+$") or "."
local function convert()
    assert(arg[1] and arg[2], "expected input path and output directory")
    local kladde = dofile(directory .. "/kladde.lua")
    local fields = {}
    for _, option in ipairs(kladde.options) do fields[option.field] = true end
    local config = { save_dir = arg[2] }
    for index = 3, #arg do
        local key, value = arg[index]:match("^([%w_]+)=(.+)$")
        assert(fields[key], "invalid converter option: " .. arg[index])
        config[key] = value
    end
    return assert(kladde.convert(arg[1], config))
end

local success, result = pcall(convert)
if not success then
    io.stderr:write(result .. "\n")
    os.exit(1)
end
io.write(result .. "\n")
