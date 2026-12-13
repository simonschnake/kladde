-- Compile fuzzing: the TeX Kladde writes for generated documents must get
-- through LuaLaTeX. The other tests check strings; this one lets LaTeX read
-- them, as an article and as beamer slides.
--
--   texlua tests/compile_fuzz.lua CORPUS_DIR
--
-- CORPUS_DIR holds documents from tests/fuzz.lua --tex-corpus, whose raw TeX
-- is valid. Each document becomes one fragment per profile; one LuaLaTeX run
-- inputs all fragments of a profile. When it stops, -file-line-error names
-- the fragment; that fragment is compiled alone to confirm it, saved to
-- tests/tmp/compile-fuzz-failure-N.md with LaTeX's message, and left out of
-- the next run. Images are drawn as boxes, so their files need not exist,
-- but their keys still go through graphicx.
package.path = "./?.lua;" .. package.path
dofile("kladde.lua")
local lfs = require("lfs")
local core = require("kladde.core")

local corpus = assert(arg[1], "usage: texlua tests/compile_fuzz.lua CORPUS_DIR")
local WORK = "tests/tmp/compile-fuzz"
local MAX_FAILURES = 10

local PROFILES = {
	{
		name = "article", config = {},
		preamble = "\\documentclass{article}\n\\usepackage{amsmath}\n\\usepackage{biblatex}\n",
	},
	{
		name = "slides", config = { profile = "slides" },
		preamble = "\\documentclass{beamer}\n\\usepackage{biblatex}\n",
	},
}

local PREAMBLE_END = [[
\usepackage{kladde}
\usepackage{hyperref}
\makeatletter
\renewcommand{\includegraphics}[2][]{\setkeys{Gin}{#1}\fbox{\detokenize{#2}}}
\makeatother
\begin{document}
]]

local function write_file(path, content)
	local file = assert(io.open(path, "wb"))
	file:write(content)
	file:close()
end

local function read_file(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local content = file:read("a")
	file:close()
	return content
end

-- The TeX of a source in a profile, or nil when Kladde rejects it on purpose
-- (malformed div fences raise errors with a line).
local function fragment(source, profile)
	local config = assert(core.resolve_config(profile.config))
	local ok, ast = pcall(core.parse, source, config)
	if not ok then return nil end
	-- core.write gives a lecture profile its slides itself.
	return (core.write(ast, config))
end

-- Compile the given fragments of a profile in one document; nil when LaTeX
-- finished, otherwise the fragment named in the error and the message.
local function compile(profile, names)
	local lines = { profile.preamble, PREAMBLE_END }
	for _, name in ipairs(names) do
		lines[#lines + 1] = "\\input{" .. name .. "}\n\\clearpage\n"
	end
	lines[#lines + 1] = "\\end{document}\n"
	local job = profile.name
	write_file(WORK .. "/" .. job .. ".tex", table.concat(lines))
	local command = ("cd %s && TEXINPUTS=.:../../..: LUAINPUTS=../../..: lualatex -interaction=nonstopmode "
		.. "-halt-on-error -file-line-error %s.tex > /dev/null 2>&1"):format(WORK, job)
	local finished = os.execute(command)
	if finished == true or finished == 0 then return nil end
	local log = read_file(WORK .. "/" .. job .. ".log") or ""
	local file, message = log:match("%./(f%d+%-%a+)%.tex:%d+: ([^\n]*)")
	if not file then
		-- An error outside a fragment, such as one at \end{document}.
		message = log:match("\n! ([^\n]*)") or log:match("([^\n]*Error[^\n]*)") or "LaTeX stopped"
	end
	return file or "?", message
end

lfs.mkdir("tests/tmp")
lfs.mkdir(WORK)
local sources = {}
for entry in lfs.dir(corpus) do
	if entry:match("%.md$") then sources[#sources + 1] = entry end
end
table.sort(sources)

local failures, compiled = 0, 0
for _, profile in ipairs(PROFILES) do
	local names, source_of = {}, {}
	for index, entry in ipairs(sources) do
		local source = read_file(corpus .. "/" .. entry)
		local tex = fragment(source, profile)
		if tex then
			local name = ("f%05d-%s"):format(index, profile.name)
			write_file(WORK .. "/" .. name .. ".tex", tex)
			names[#names + 1], source_of[name] = name, source
		end
	end
	compiled = compiled + #names
	while #names > 0 do
		local culprit, message = compile(profile, names)
		if not culprit then break end
		local alone = culprit ~= "?" and compile(profile, { culprit })
		failures = failures + 1
		local path = ("tests/tmp/compile-fuzz-failure-%d.md"):format(failures)
		write_file(path, source_of[culprit] or "")
		print(("%s (%s): %s%s\n  input: %s"):format(culprit, profile.name, message,
			alone and "" or " (only together with the fragments before it)", path))
		if culprit == "?" or failures >= MAX_FAILURES then break end
		for index, name in ipairs(names) do
			if name == culprit then table.remove(names, index) break end
		end
	end
	if failures >= MAX_FAILURES then break end
end

if failures > 0 then
	print(("Compile fuzz: %d failures in %d fragments"):format(failures, compiled))
	os.exit(1)
end
print(("Compile fuzz: %d fragments of %d documents compile as article and slides"):format(compiled, #sources))
