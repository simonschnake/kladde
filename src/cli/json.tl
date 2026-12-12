-- --json output: one JSON object per line (JSON Lines).

-- --json writes one JSON object per line (JSON Lines) on standard output,
-- for editors and agents:
--
--   {"type":"diagnostic","file":"notes.md","line":6,"column":1,
--    "severity":"error","category":"latex","message":"...","variant":"text:student"}
--   {"type":"result","ok":true,"pdf":"/path/notes.pdf","variant":"text:student"}
--
-- Fields are written in this order; variant appears with builds only.
local JSON_ESCAPES: {string: string} = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function json_value(value: any): string
	if value is string then
		return '"' .. value:gsub('[%c"\\]', function(character: string): string
			return JSON_ESCAPES[character] or ("\\u%04x"):format(character:byte())
		end) .. '"'
	end
	return tostring(value)
end

-- fields: name, value, name, value, ...; nil values are left out.
local function json_line(...: any): string
	local parts: {string} = {}
	for index = 1, select("#", ...), 2 do
		local name, value = select(index, ...)
		if value ~= nil then parts[#parts + 1] = json_value(name) .. ":" .. json_value(value) end
	end
	return "{" .. table.concat(parts, ",") .. "}\n"
end

local function json_diagnostic(file: string, line: integer, column: integer, severity: string, category: string,
	message: string, variant?: string, end_line?: integer, end_column?: integer): string
	return json_line("type", "diagnostic", "file", file, "line", line, "column", column, "severity", severity,
		"category", category, "message", message, "variant", variant, "end_line", end_line, "end_column", end_column)
end

return {
	json_line = json_line,
	json_diagnostic = json_diagnostic,
}
