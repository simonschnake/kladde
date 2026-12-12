-- The LuaTeX globals that Kladde uses. tlconfig.lua loads this file as the
-- global environment, so every module and the CLI share one declaration.
-- Outside LuaTeX (plain Lua in the tests) they are nil; check before use.

global record kpse
	find_file: function(name: string, format?: string): string
	record_input_file: function(path: string)
	record_output_file: function(path: string)
	set_program_name: function(name: string)
end

global record tex
	inputlineno: integer
	error: function(message: string, help?: {string})
	sprint: function(...: string)
end

global record texio
	write_nl: function(target: string, text: string)
end

global record status
	filename: string
end

global record luatexbase
	type Callback = function(...: any): any
	add_to_callback: function(name: string, callback: Callback, description: string)
end

global record sha2
	digest256: function(data: string): string
end
