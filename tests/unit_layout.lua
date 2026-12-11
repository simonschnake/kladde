-- kladde.layout: overfull boxes in the log, with a line for --explain-log.
-- LuaTeX's globals are stood in for; the callbacks are called directly.

local layout = require("kladde.layout")

local function with_luatex(body)
	local saved = { luatexbase = luatexbase, texio = texio, status = status, tex = tex }
	local log, callbacks = {}, {}
	luatexbase = {
		add_to_callback = function(name, callback, description)
			if callbacks.taken == name then error("callback " .. name .. " is taken") end
			callbacks[name] = callback
			assert(description == "kladde layout")
		end,
	}
	texio = { write_nl = function(target, text) assert(target == "log"); log[#log + 1] = text end }
	status = { filename = "./kladde/notes_abc.tex" }
	tex = { inputlineno = 42 }
	local ok, problem = pcall(body, callbacks, log)
	luatexbase, texio, status, tex = saved.luatexbase, saved.texio, saved.status, saved.tex
	assert(ok, problem)
end

return function(luaunit)
	function test_layout_writes_overfull_boxes_for_explain_log()
		with_luatex(function(callbacks, log)
			luaunit.assertEquals(layout.install(), true)
			luaunit.assertEquals(callbacks.hpack_quality("overfull", 65536 * 12.5, nil, 7, 9), nil)
			callbacks.vpack_quality("overfull", 65536 * 3, nil, 0)
			callbacks.hpack_quality("underfull", 10000, nil, 3, 3)
			luaunit.assertEquals(log, {
				"Overfull \\hbox (12.5pt too wide) in paragraph at lines 7--9",
				"kladde-layout: ./kladde/notes_abc.tex:7: Overfull \\hbox (12.5pt too wide)", "",
				-- A box without its own line takes the line being read.
				"Overfull \\vbox (3.0pt too high) detected at line 42",
				"kladde-layout: ./kladde/notes_abc.tex:42: Overfull \\vbox (3.0pt too high)", "",
				-- Other reports keep TeX's message only.
				"Underfull \\hbox (badness 10000) in paragraph at lines 3--3", "",
			})
		end)
	end

	function test_layout_leaves_taken_callbacks_alone()
		with_luatex(function(callbacks)
			callbacks.taken = "hpack_quality"
			luaunit.assertEquals(layout.install(), false)
		end)
		with_luatex(function(callbacks)
			callbacks.taken = "vpack_quality"
			luaunit.assertEquals(layout.install(), false)
		end)
		local saved = luatexbase
		luatexbase = nil
		luaunit.assertEquals(layout.install(), false)
		luatexbase = saved
	end
end
