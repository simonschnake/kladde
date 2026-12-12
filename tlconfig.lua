-- Teal compiler settings, shared by `tl`, the Makefile and editor tooling.
return {
	include_dir = { "src" },
	-- LuaTeX globals (kpse, tex, texio, ...), see src/luatex.d.tl.
	global_env_def = "luatex",
	-- LuaTeX runs Lua 5.3.
	gen_target = "5.3",
	gen_compat = "off",
}
