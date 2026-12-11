-- Overfull boxes at their Markdown lines. While LuaTeX typesets, the
-- hpack_quality and vpack_quality callbacks write each overfull box to the
-- log a second time as "kladde-layout: FILE:LINE: message"; with the source
-- map beside a fragment, kladde (after a CLI build, or --explain-log) names
-- the Markdown line. FILE is the file being read when the box is packed: for
-- a paragraph the file where it ends, in a beamer frame the line of
-- \end{frame}, where beamer typesets the whole frame.
--
-- The callbacks replace TeX's own reports. TeX's message is written to the
-- log as before, without the listing of the box's content.

local record Texio
	write_nl: function(string, string)
end

local record Status
	filename: string
end

local record Tex
	inputlineno: integer
end

local type Callback = function(...: any): any

local record Luatexbase
	add_to_callback: function(name: string, callback: Callback, description: string)
end

local record layout
end

local function global_table<T>(name: string): T
	return rawget(_G as {string: any}, name) as T
end

local function report(kind: string, incident: string, detail: integer, first: integer, last?: integer)
	local texio = global_table("texio") as Texio
	local line = (first and first > 0) and first or (global_table("tex") as Tex).inputlineno
	local what: string
	if incident == "overfull" then
		what = string.format("Overfull \\%s (%.1fpt too %s)", kind, detail / 65536, kind == "hbox" and "wide" or "high")
	else
		what = string.format("%s \\%s (badness %d)", incident:sub(1, 1):upper() .. incident:sub(2), kind, detail)
	end
	local where = (last and last > 0) and (" in paragraph at lines " .. first .. "--" .. last)
		or (" detected at line " .. line)
	texio.write_nl("log", what .. where)
	if incident == "overfull" then
		local filename = (global_table("status") as Status).filename
		texio.write_nl("log", "kladde-layout: " .. filename .. ":" .. line .. ": " .. what)
	end
	texio.write_nl("log", "")
end

-- Take over the callbacks; false when a template or package already has
-- them, and TeX reports as usual.
function layout.install(): boolean
	local luatexbase = global_table("luatexbase") as Luatexbase
	if not luatexbase then return false end
	local ok = pcall(function()
		luatexbase.add_to_callback("hpack_quality", function(...: any): any
			local incident, detail, _, first, last = ...
			report("hbox", incident as string, detail as integer, first as integer, last as integer)
			return nil
		end, "kladde layout")
	end)
	if not ok then return false end
	return (pcall(function()
		luatexbase.add_to_callback("vpack_quality", function(...: any): any
			local incident, detail, _, first = ...
			report("vbox", incident as string, detail as integer, first as integer)
			return nil
		end, "kladde layout")
	end))
end

return layout
