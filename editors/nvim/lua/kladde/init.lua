-- Kladde support for Neovim: marks Kladde buffers (vim.b.kladde), shows the
-- nesting of ::: divs, jumps between matching fences, defines the nvim-lint
-- linters "kladde" (kladde --check) and "markdownlint-kladde", sets the
-- LTeX language from the front matter and hides fences and attributes from
-- LTeX.
--
-- Buffers keep the markdown filetype, so Treesitter, LSP servers and
-- markdown plugins attach as before.

local divs = require("kladde.divs")

local M = {}

local root = debug.getinfo(1, "S").source:sub(2):match("^(.*)/lua/kladde/init%.lua$")

M.options = {
	-- The command for --check: a list, as for vim.system.
	cmd = { "kladde" },
	-- A file that marks a directory tree as Kladde documents.
	markers = { ".kladde" },
	-- Front matter keys that only Kladde reads.
	front_matter_keys = { "format", "audience", "slide-level", "h1", "template", "writing-margin" },
	-- A ::: div anywhere in the file also makes it a Kladde document.
	detect_divs = true,
	-- LSP servers whose diagnostics misread Kladde (marksman takes LaTeX
	-- arguments such as \tocframe[false] for reference links). Their other
	-- features stay.
	quiet_lsp = { "marksman" },
	-- "guides": lines in front of the text, one colour per level, ╭ at an
	-- opening fence and ╰ at its closing one; "sign": depth in the sign
	-- column; "none": only the labels at fences.
	depth = "guides",
	-- At the end of fence lines: the class a closing fence closes, and
	-- fences without a partner.
	labels = true,
	-- % on a fence line jumps to its partner.
	jump = true,
	-- LTeX language from the front matter language key (Babel names), LaTeX
	-- command names in its dictionary, and fences and attributes hidden.
	ltex = true,
	ltex_default = "en-US",
	markdownlint_config = root and (root .. "/markdownlint-kladde.jsonc") or nil,
}

local namespace = vim.api.nvim_create_namespace("kladde-divs")
local scans = {}

local BABEL = {
	ngerman = "de-DE", german = "de-DE", naustrian = "de-AT", austrian = "de-AT",
	nswissgerman = "de-CH", swissgerman = "de-CH",
	english = "en-US", american = "en-US", USenglish = "en-US", british = "en-GB", UKenglish = "en-GB",
	french = "fr", spanish = "es", italian = "it", dutch = "nl",
}

-- The front matter as key -> raw value (scalars and [lists] as written).
local function front_matter(lines)
	local result = {}
	if not lines[1] or not lines[1]:match("^%-%-%-%s*$") then return result end
	for i = 2, math.min(#lines, 200) do
		local line = lines[i]
		if line:match("^%-%-%-%s*$") or line:match("^%.%.%.%s*$") then return result end
		local key, value = line:match("^([%a_][%w_-]*):%s*(.-)%s*$")
		if key then result[key] = value:gsub("^[\"'](.*)[\"']$", "%1") end
	end
	return {}
end

function M.is_kladde(buf)
	local name = vim.api.nvim_buf_get_name(buf)
	if name ~= "" and vim.fs.find(M.options.markers, { path = vim.fs.dirname(name), upward = true })[1] then
		return true
	end
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local metadata = front_matter(lines)
	for _, key in ipairs(M.options.front_matter_keys) do
		if metadata[key] then return true end
	end
	if M.options.detect_divs then
		local _, fences = divs.scan(lines)
		for _, fence in ipairs(fences) do
			if fence.open then return true end
		end
	end
	return false
end

local function highlights()
	local colors = { "DiagnosticInfo", "DiagnosticHint", "DiagnosticOk", "DiagnosticWarn", "Special", "Constant" }
	for index, link in ipairs(colors) do
		vim.api.nvim_set_hl(0, "KladdeDiv" .. index, { link = link, default = true })
	end
	vim.api.nvim_set_hl(0, "KladdeDivLabel", { link = "Comment", default = true })
	vim.api.nvim_set_hl(0, "KladdeDivUnmatched", { link = "DiagnosticError", default = true })
end

local function group(depth)
	return "KladdeDiv" .. ((depth - 1) % 6 + 1)
end

function M.render(buf)
	if not vim.api.nvim_buf_is_valid(buf) then return end
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local depth, fences = divs.scan(lines)
	scans[buf] = fences
	if M.options.depth == "guides" then
		local at = {}
		for _, fence in ipairs(fences) do at[fence.line] = fence end
		for line = 1, #lines do
			local level = depth[line] or 0
			if level > 0 then
				local fence, chunks = at[line], {}
				for l = 1, level do
					local mark = "│ "
					if l == level and fence and fence.depth == level then
						mark = fence.open and "╭╴" or "╰╴"
					end
					local hl = group(l)
					if l == level and fence and fence.depth == level and not fence.partner then
						hl = "KladdeDivUnmatched"
					end
					chunks[#chunks + 1] = { mark, hl }
				end
				vim.api.nvim_buf_set_extmark(buf, namespace, line - 1, 0, {
					virt_text = chunks, virt_text_pos = "inline", priority = 5,
				})
			end
		end
	elseif M.options.depth == "sign" then
		for line = 1, #lines do
			local level = depth[line] or 0
			if level > 0 then
				vim.api.nvim_buf_set_extmark(buf, namespace, line - 1, 0, {
					sign_text = level > 1 and (tostring(math.min(level, 9)) .. "┃") or "┃",
					sign_hl_group = group(level), priority = 5,
				})
			end
		end
	end
	if M.options.labels then
		for _, fence in ipairs(fences) do
			local text, hl
			if fence.open and not fence.partner then
				text, hl = "▸ " .. fence.label .. " (offen)", "KladdeDivUnmatched"
			elseif not fence.open and fence.partner then
				text, hl = "◂ " .. fence.label, group(fence.depth)
			elseif not fence.open then
				text, hl = "◂ ohne Gegenstück", "KladdeDivUnmatched"
			end
			if text then
				vim.api.nvim_buf_set_extmark(buf, namespace, fence.line - 1, 0, {
					virt_text = { { text, hl } }, virt_text_pos = "eol", hl_mode = "combine", priority = 5,
				})
			end
		end
	end
end

-- The line of the fence matching the one under the cursor, or nil.
function M.partner()
	local buf = vim.api.nvim_get_current_buf()
	local line = vim.api.nvim_win_get_cursor(0)[1]
	for _, fence in ipairs(scans[buf] or {}) do
		if fence.line == line and fence.partner then return fence.partner.line end
	end
	return nil
end

-- The fence whose div contains the cursor line, innermost first.
function M.enclosing(buf, line)
	local result
	for _, fence in ipairs(scans[buf] or {}) do
		if fence.open and fence.line <= line and (not fence.partner or fence.partner.line >= line) then
			result = fence
		end
	end
	return result
end

-- LaTeX command names, which LTeX reads as prose and should accept.
local function ltex_words(buf)
	local words, seen = {}, {}
	for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
		for command in line:gmatch("\\(%a+)") do
			if #command > 1 and not seen[command] then
				seen[command] = true
				words[#words + 1] = command
			end
		end
	end
	return words
end

-- The text LTeX checks. In a Kladde buffer fence lines are empty, so the
-- first line of a div starts a sentence, and attribute blocks such as
-- {.figure width=12em} become an HTML tag of the same length (<aaaaaaaaa>),
-- which LTeX skips without leaving a gap, so their names are not
-- spell-checked.
-- Lines and columns stay those of the buffer, and with them the positions
-- of LTeX's diagnostics.
local function ltex_text(buf, encoding)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	if vim.b[buf].kladde then
		local _, fences = divs.scan(lines)
		for _, fence in ipairs(fences) do
			lines[fence.line] = lines[fence.line]:match("^[%s>]*")
		end
		for i, line in ipairs(lines) do
			lines[i] = line:gsub("%b{}", function(block)
				if block:match("^{%s*[.#]") or block:match("^{%s*[%a_][%w_-]*=") then
					return "<" .. string.rep("a", vim.str_utfindex(block, encoding) - 2) .. ">"
				end
			end)
		end
	end
	local ending = ({ dos = "\r\n", mac = "\r" })[vim.bo[buf].fileformat] or "\n"
	return table.concat(lines, ending) .. (vim.bo[buf].eol and ending or "")
end

-- Send LTeX ltex_text in place of the buffer text, always as the full text.
local function ltex_filter(client)
	if client.kladde_sent then return end
	client.kladde_sent = {}
	local notify = client.notify
	client.notify = function(self, method, params, buf)
		if buf and (method == "textDocument/didOpen" or method == "textDocument/didChange") then
			local text = ltex_text(buf, self.offset_encoding)
			if method == "textDocument/didOpen" then
				params.textDocument.text = text
			else
				params.contentChanges = { { text = text } }
			end
			self.kladde_sent[buf] = vim.b[buf].kladde or false
		end
		return notify(self, method, params, buf)
	end
end

-- LTeX settings belong to the client, not to a buffer: when a buffer becomes
-- current (or its words change), set its language and add its words. The
-- buffer text goes again when it became or stopped being a Kladde document.
local function ltex_sync(buf)
	if not M.options.ltex or not vim.api.nvim_buf_is_valid(buf) then return end
	local code = vim.b[buf].kladde_language or M.options.ltex_default
	local words = vim.b[buf].kladde and ltex_words(buf) or {}
	for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
		if client.name == "ltex_plus" or client.name == "ltex" then
			ltex_filter(client)
			if client.kladde_sent[buf] ~= (vim.b[buf].kladde or false) then
				client:notify("textDocument/didChange", {
					textDocument = { uri = vim.uri_from_bufnr(buf), version = vim.lsp.util.buf_versions[buf] },
					contentChanges = {},
				}, buf)
			end
			local settings = vim.deepcopy(client.settings or {})
			settings.ltex = settings.ltex or {}
			local changed = settings.ltex.language ~= code
			settings.ltex.language = code
			settings.ltex.dictionary = settings.ltex.dictionary or {}
			local dictionary = settings.ltex.dictionary[code] or {}
			local known = {}
			for _, word in ipairs(dictionary) do known[word] = true end
			for _, word in ipairs(words) do
				if not known[word] then
					dictionary[#dictionary + 1] = word
					changed = true
				end
			end
			settings.ltex.dictionary[code] = dictionary
			if changed then
				client.settings = settings
				client:notify("workspace/didChangeConfiguration", { settings = settings })
			end
		end
	end
end

-- Hide (or show again) the diagnostics of the quiet_lsp servers in buf.
local function quiet_lsp(buf, quiet)
	for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
		if vim.tbl_contains(M.options.quiet_lsp, client.name) then
			for _, pull in ipairs({ false, true }) do
				vim.diagnostic.enable(not quiet,
					{ bufnr = buf, ns_id = vim.lsp.diagnostic.get_namespace(client.id, pull) })
			end
		end
	end
end

local function attach(buf)
	if vim.b[buf].kladde_attached then return end
	vim.b[buf].kladde_attached = true
	local timer, ltex_timer = vim.uv.new_timer(), vim.uv.new_timer()
	vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
		buffer = buf,
		group = vim.api.nvim_create_augroup("kladde-buffer-" .. buf, { clear = true }),
		callback = function()
			timer:start(150, 0, vim.schedule_wrap(function() M.render(buf) end))
			-- New classes or commands go to LTeX's dictionary less often.
			if M.options.ltex then
				ltex_timer:start(2000, 0, vim.schedule_wrap(function() ltex_sync(buf) end))
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufWipeout", {
		buffer = buf,
		group = "kladde-buffer-" .. buf,
		callback = function()
			for _, t in ipairs({ timer, ltex_timer }) do
				t:stop()
				t:close()
			end
			scans[buf] = nil
		end,
	})
	if M.options.jump then
		-- G sets the jump mark and works as a motion; with a count, % is N%.
		vim.keymap.set({ "n", "x", "o" }, "%", function()
			local line = vim.v.count == 0 and M.partner()
			return line and (line .. "G") or "%"
		end, { buffer = buf, expr = true, desc = "Kladde: jump to the matching div fence or %" })
	end
	M.render(buf)
	quiet_lsp(buf, true)
end

local function detach(buf)
	if not vim.b[buf].kladde_attached then return end
	vim.b[buf].kladde_attached = nil
	pcall(vim.api.nvim_del_augroup_by_name, "kladde-buffer-" .. buf)
	pcall(vim.keymap.del, { "n", "x", "o" }, "%", { buffer = buf })
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	scans[buf] = nil
	quiet_lsp(buf, false)
end

-- Decide (again) whether buf is a Kladde buffer.
function M.refresh(buf)
	buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
	if vim.bo[buf].filetype ~= "markdown" then return end
	vim.b[buf].kladde = M.is_kladde(buf)
	local language = vim.b[buf].kladde
		and front_matter(vim.api.nvim_buf_get_lines(buf, 0, 200, false)).language
	vim.b[buf].kladde_language = language and BABEL[language] or nil
	if vim.b[buf].kladde then attach(buf) else detach(buf) end
	if buf == vim.api.nvim_get_current_buf() then ltex_sync(buf) end
end

-- nvim-lint linter for kladde --check.
function M.linter()
	local cmd = M.options.cmd
	return {
		name = "kladde",
		cmd = cmd[1],
		stdin = true,
		append_fname = false,
		args = vim.list_extend(vim.list_slice(cmd, 2), {
			"--check", "-", "--stdin-name", function() return vim.api.nvim_buf_get_name(0) end,
		}),
		stream = "both",
		-- 1 means an error was found; the output says which.
		ignore_exitcode = true,
		condition = function() return vim.b.kladde == true end,
		parser = function(output)
			local result = {}
			for line in output:gmatch("[^\n]+") do
				local file, lnum, col, severity, category, message =
					line:match("^(.-):(%d+):(%d+): (%a+): %[([^%]]+)%] (.*)$")
				if file and (file == ".kladde" or file:match("[/\\]%.kladde$")) then
					-- A wrong setting in the project's .kladde file: shown at the
					-- top of the buffer, naming the file and line.
					result[#result + 1] = { lnum = 0, col = 0,
						severity = severity == "error" and vim.diagnostic.severity.ERROR or vim.diagnostic.severity.WARN,
						source = "kladde", code = category, message = file .. ":" .. lnum .. ": " .. message }
				elseif lnum then
					result[#result + 1] = {
						lnum = tonumber(lnum) - 1, col = tonumber(col) - 1,
						severity = severity == "error" and vim.diagnostic.severity.ERROR or vim.diagnostic.severity.WARN,
						source = "kladde", code = category, message = message,
					}
				elseif line:match("^kladde: ") then
					-- A usage error (exit 2), such as an outdated kladde without --check.
					result[#result + 1] = { lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR,
						source = "kladde", message = line }
				end
			end
			return result
		end,
	}
end

-- nvim-lint linter: markdownlint-cli2 with the rules that misread Kladde
-- syntax (math, LaTeX, spans, labels) turned off.
function M.markdownlint_linter(base)
	local linter = vim.deepcopy(base)
	linter.args = { "--config", M.options.markdownlint_config, "-" }
	linter.condition = function() return vim.b.kladde == true end
	return linter
end

local build_namespace = vim.api.nvim_create_namespace("kladde-build")

local function same_file(a, b)
	return vim.fn.resolve(vim.fn.fnamemodify(a, ":p")) == vim.fn.resolve(vim.fn.fnamemodify(b, ":p"))
end

-- Build the PDF of the current buffer (kladde FILE ARGS...) in the
-- background and show LaTeX errors and overfull boxes at their Markdown
-- lines until the text changes.
function M.build(args)
	local buf = vim.api.nvim_get_current_buf()
	local name = vim.api.nvim_buf_get_name(buf)
	if name == "" then
		vim.notify("kladde: save the buffer first", vim.log.levels.WARN)
		return
	end
	if vim.bo[buf].modified then vim.cmd("silent write") end
	vim.diagnostic.reset(build_namespace, buf)
	local command = vim.list_extend(vim.deepcopy(M.options.cmd), { name })
	vim.list_extend(command, args or {})
	vim.notify("kladde: building " .. vim.fn.fnamemodify(name, ":t") .. " …")
	vim.system(command, { text = true, cwd = vim.fs.dirname(name) }, vim.schedule_wrap(function(result)
		if not vim.api.nvim_buf_is_valid(buf) then return end
		local diagnostics = {}
		for line in (result.stderr or ""):gmatch("[^\n]+") do
			local path, lnum, col, severity, category, message =
				line:match("^(.-):(%d+):(%d+): (%a+): %[(%a+)%] (.*)$")
			if path and (category == "latex" or category == "layout") and same_file(path, name) then
				diagnostics[#diagnostics + 1] = { lnum = tonumber(lnum) - 1, col = tonumber(col) - 1,
					severity = severity == "error" and vim.diagnostic.severity.ERROR or vim.diagnostic.severity.WARN,
					source = "LaTeX", code = category, message = message }
			end
		end
		vim.diagnostic.set(build_namespace, buf, diagnostics)
		if result.code == 0 then
			local layout = #diagnostics > 0 and (" (" .. #diagnostics .. " layout warnings)") or ""
			vim.notify("kladde: " .. vim.trim(result.stdout or "") .. layout)
		else
			local where = #diagnostics > 0 and (" (" .. #diagnostics .. " at their Markdown line)") or ""
			vim.notify("kladde: LaTeX failed" .. where, vim.log.levels.ERROR)
		end
		if #diagnostics > 0 then
			-- They are about the text as it was: gone with the first change.
			vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
				buffer = buf, once = true,
				callback = function() vim.diagnostic.reset(build_namespace, buf) end,
			})
		end
	end))
end

function M.setup(options)
	M.options = vim.tbl_deep_extend("force", M.options, options or {})
	highlights()
	local augroup = vim.api.nvim_create_augroup("kladde", { clear = true })
	vim.api.nvim_create_autocmd("ColorScheme", { group = augroup, callback = highlights })
	vim.api.nvim_create_autocmd({ "FileType" }, {
		group = augroup, pattern = "markdown",
		callback = function(event) M.refresh(event.buf) end,
	})
	-- A front matter key added or removed changes the verdict.
	vim.api.nvim_create_autocmd("BufWritePost", {
		group = augroup, pattern = { "*.md", "*.markdown" },
		callback = function(event) M.refresh(event.buf) end,
	})
	vim.api.nvim_create_autocmd({ "BufEnter", "LspAttach" }, {
		group = augroup,
		callback = function(event)
			if vim.b[event.buf].kladde then quiet_lsp(event.buf, true) end
			ltex_sync(event.buf)
		end,
	})
	vim.api.nvim_create_user_command("KladdeBuild", function(command) M.build(command.fargs) end,
		{ nargs = "*", desc = "Build the PDF; LaTeX errors show at their Markdown lines" })
	vim.api.nvim_create_user_command("KladdeRefresh", function() M.refresh(0) end,
		{ desc = "Check again whether this buffer is a Kladde document" })
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) then M.refresh(buf) end
	end
end

return M
