-- Check tests/latex-smoke/pandoc.tex after LuaLaTeX, biber and LuaLaTeX:
-- every citation resolved, and Kladde wrote what the document exercises.
local function read(path)
	local file = assert(io.open(path, "rb"), "missing " .. path)
	local content = file:read("a")
	file:close()
	return content
end

local log = read("tests/latex-smoke/pandoc.log")
assert(not log:find("undefined", 1, true), "a citation or reference is undefined in pandoc.log")
local bbl = read("tests/latex-smoke/pandoc.bbl")
for _, key in ipairs({ "baehr", "schroeder", "doi:10.1000/x.y" }) do
	assert(bbl:find("\\entry{" .. key .. "}", 1, true), "biber did not resolve " .. key)
end

local fragment
for name in io.popen("ls tests/latex-smoke/kladde-output"):lines() do
	if name:match("^pandoc_.*%.tex$") then fragment = read("tests/latex-smoke/kladde-output/" .. name) end
end
assert(fragment, "no fragment of pandoc.md")
for _, expected in ipairs({
	"(see \\cite{schroeder})",
	"\\parencites[cf.][p. 12]{baehr}[ch. 3]{schroeder}{doi:10.1000/x.y}",
	"\\parencite*{schroeder}",
	"\\parencite[see][ch. 2]{schroeder}",
	"\\parencite[50 \\% \\& more]{baehr}",
	"\\item[\\KladdeTaskOpen] open",
	"\\item[\\KladdeTaskDone] done",
	"\\item\\relax [y]",
	"\\includegraphics[alt={A described image: 50 \\% \\{braces\\}}]{pixel.png}",
}) do
	assert(fragment:find(expected, 1, true), "pandoc.md fragment lacks " .. expected)
end
print("Pandoc citations, task lists and image descriptions verified")
