local core = require("kladde.core")
local fileutils = require("kladde.fileutils")
local lfs = require("lfs")
local helpers = require("tests.helpers")

return function(luaunit)
	function test_save_file_reports_write_and_close_failures_without_replacing_the_file()
		local path = helpers.TMP_DIR .. "/failed-write.txt"
		helpers.write_file(path, "previous complete file")
		local open = io.open
		for _, failure in ipairs({ "write", "close" }) do
			io.open = function(name, mode)
				local file = assert(open(name, mode))
				return {
					write = function(_, content)
						if failure == "write" then
							assert(file:write(content:sub(1, 1)))
							return nil, "simulated write error"
						end
						return file:write(content)
					end,
					close = function()
						assert(file:close())
						if failure == "close" then return nil, "simulated close error" end
						return true
					end,
				}
			end
			local ok, saved, err = pcall(fileutils.save_file, path, "replacement")
			io.open = open
			luaunit.assertEquals(ok, true)
			luaunit.assertEquals(saved, nil)
			luaunit.assertStrContains(err, "simulated " .. failure .. " error")
			luaunit.assertEquals(helpers.read_file(path), "previous complete file")
		end
	end

	-- LuaLaTeX (openout_any=p) refuses to create dot folders; \mdinput writes
	-- every fragment through save_file, so its staging folder must not be one.
	function test_save_file_stages_without_dot_folders()
		local path = helpers.TMP_DIR .. "/no-dot-folder.txt"
		local mkdir = lfs.mkdir
		lfs.mkdir = function(name)
			if name:match("[/\\]%.[^/\\]*$") or name:match("^%.") then return nil, "operation not permitted" end
			return mkdir(name)
		end
		local ok, saved, err = pcall(fileutils.save_file, path, "content")
		lfs.mkdir = mkdir
		luaunit.assertEquals(ok, true)
		luaunit.assertEquals({ saved, err }, { true })
		luaunit.assertEquals(helpers.read_file(path), "content")
	end

	-- A crash leaves its staging folder behind; the next save removes it
	-- once it is an hour old, and leaves younger ones to their runs.
	function test_save_file_removes_stale_staging_folders()
		local folder = helpers.TMP_DIR .. "/stale-stages"
		assert(fileutils.create_directory(folder))
		local old = folder .. "/kladde-tmp-1000-1"
		local hidden = folder .. "/.kladde-tmp-1000-2"
		local young = folder .. ("/kladde-tmp-%d-1"):format(os.time() - 60)
		for _, stage in ipairs({ old, hidden, young }) do
			lfs.mkdir(stage)
			helpers.write_file(stage .. "/output", "partial")
		end
		luaunit.assertEquals(fileutils.save_file(folder .. "/file.txt", "content"), true)
		luaunit.assertEquals(lfs.attributes(old, "mode"), nil)
		luaunit.assertEquals(lfs.attributes(hidden, "mode"), nil)
		luaunit.assertEquals(lfs.attributes(young, "mode"), "directory")
		luaunit.assertEquals(helpers.read_file(folder .. "/file.txt"), "content")
		os.remove(young .. "/output")
		lfs.rmdir(young)
		-- The CLI stages hidden, beside a PDF in the user's folder.
		local mkdir, made = lfs.mkdir, {}
		lfs.mkdir = function(name) made[#made + 1] = name; return mkdir(name) end
		local saved = fileutils.save_file(folder .. "/document.pdf", "%PDF\0binary", true)
		lfs.mkdir = mkdir
		luaunit.assertEquals(saved, true)
		luaunit.assertStrContains(made[1], "/.kladde-tmp-")
		luaunit.assertEquals(helpers.read_file(folder .. "/document.pdf"), "%PDF\0binary")
	end

	-- A folder that cannot be made is reported, not raised.
	function test_save_file_and_create_directory_report_a_failed_mkdir()
		local mkdir = lfs.mkdir
		lfs.mkdir = function() return nil, "simulated mkdir error" end
		local saved, save_error = fileutils.save_file(helpers.TMP_DIR .. "/unwritable.txt", "x")
		local created, create_error = fileutils.create_directory(helpers.TMP_DIR .. "/not-made/below")
		lfs.mkdir = mkdir
		luaunit.assertEquals(saved, nil)
		luaunit.assertStrContains(save_error, "simulated mkdir error")
		luaunit.assertEquals(created, nil)
		luaunit.assertStrContains(create_error, "simulated mkdir error")
	end

	-- Outside LuaTeX there is no luatexbase to take the callbacks.
	function test_report_layout_needs_luatexbase()
		luaunit.assertEquals(core.report_layout(), false)
	end

	-- On Windows rename can refuse an existing destination: the complete new
	-- file is ready, so the old one is removed and the rename retried.
	function test_save_file_replaces_an_existing_file_on_windows()
		local path = helpers.TMP_DIR .. "/windows-replace.txt"
		helpers.write_file(path, "old")
		local rename, separator = os.rename, fileutils.path_separator
		local refused = false
		fileutils.path_separator = "\\"
		os.rename = function(from, to)
			if not refused then refused = true; return nil, "file exists" end
			return rename(from, to)
		end
		local ok, saved = pcall(fileutils.save_file, path, "new")
		os.rename, fileutils.path_separator = rename, separator
		luaunit.assertEquals({ ok, saved, refused }, { true, true, true })
		luaunit.assertEquals(helpers.read_file(path), "new")
	end

	-- Every node type has a writer; anything else is a bug, reported as such.
	function test_writer_rejects_an_unknown_node()
		local ok, message = pcall(require("kladde.write"), { { type = "nonsense" } }, assert(core.resolve_config({})))
		luaunit.assertEquals(ok, false)
		luaunit.assertStrContains(message, "Unknown type: nonsense")
	end

	-- divs.select takes every div fence out before the inline stage; one that
	-- got through would be a bug, reported as such.
	function test_inline_stage_rejects_an_unselected_fence()
		local divs = require("kladde.divs")
		local select = divs.select
		divs.select = function(ast) return ast end
		local ok, message = pcall(require("kladde.parse"), "::: note\nText\n:::\n")
		divs.select = select
		luaunit.assertEquals(ok, false)
		luaunit.assertStrContains(message, "unexpected div_fence block")
	end

	function test_get_output_path_uses_configured_save_directory()
		local output_path = core.get_output_path("chapters/introduction.md", {
			save_dir = "generated",
		})

		luaunit.assertEquals(output_path:match("^generated/introduction_[0-9a-f]+%.tex$") ~= nil, true)
	end

	function test_convert_creates_output_directory()
		local input_path = helpers.TMP_DIR .. "/convert_input.md"
		local save_dir = helpers.TMP_DIR .. "/convert-output"

		helpers.write_file(input_path, "# Title\n")

		local output_path, err = core.convert(input_path, { save_dir = save_dir })

		luaunit.assertNotNil(output_path, tostring(err))
		luaunit.assertEquals(lfs.attributes(save_dir, "mode"), "directory")
		luaunit.assertEquals(helpers.file_exists(output_path), true)
	end

	function test_convert_writes_cache_hash_header()
		local input_path = helpers.TMP_DIR .. "/cache_header_input.md"
		local save_dir = helpers.TMP_DIR .. "/cache-header-output"

		helpers.write_file(input_path, "# Title\n")

		local output_path, err = core.convert(input_path, { save_dir = save_dir })

		luaunit.assertNotNil(output_path, tostring(err))

		local first_line = helpers.read_file(output_path):match("([^\n]*)")
		luaunit.assertNotNil(first_line)
		luaunit.assertEquals(first_line:match("^%% cache:[0-9a-f]+$") ~= nil, true)
	end

	function test_convert_re_renders_when_config_changes()
		local input_path = helpers.TMP_DIR .. "/cache_invalidation_input.md"
		local save_dir = helpers.TMP_DIR .. "/cache-invalidation-output"

		helpers.write_file(input_path, "# Title\n")

		local original_output, err = core.convert(input_path, { save_dir = save_dir })
		luaunit.assertNotNil(original_output, tostring(err))

		local original_content = helpers.read_file(original_output)

		local updated_output, updated_err = core.convert(input_path, {
			save_dir = save_dir,
			header = { "chapter", "section", "subsection", "paragraph", "subparagraph" },
		})

		luaunit.assertNotNil(updated_output, tostring(updated_err))
		luaunit.assertEquals(updated_output, original_output)

		local updated_content = helpers.read_file(updated_output)
		luaunit.assertEquals(updated_content ~= original_content, true)
		luaunit.assertEquals(updated_content:match("\\chapter{Title}") ~= nil, true)
	end

	function test_convert_returns_error_for_missing_input()
		local output_path, err = core.convert(helpers.TMP_DIR .. "/missing-input.md", {
			save_dir = helpers.TMP_DIR .. "/missing-input-output",
		})

		luaunit.assertEquals(output_path, nil)
		luaunit.assertNotNil(err)
	end

	function test_convert_records_successful_inputs_on_every_call()
		local input_path = helpers.TMP_DIR .. "/recorded_input.md"
		local save_dir = helpers.TMP_DIR .. "/recorded-input-output"
		local missing_path = helpers.TMP_DIR .. "/missing-recorded-input.md"
		local recorded_paths = {}
		local original_kpse = _G.kpse

		helpers.write_file(input_path, "# Recorded\n")
		_G.kpse = {
			record_input_file = function(path)
				table.insert(recorded_paths, path)
			end,
		}

		local ok, test_err = pcall(function()
			local first_output, first_err = core.convert(input_path, { save_dir = save_dir })
			luaunit.assertNotNil(first_output, tostring(first_err))

			local cached_output, cached_err = core.convert(input_path, { save_dir = save_dir })
			luaunit.assertNotNil(cached_output, tostring(cached_err))
			luaunit.assertEquals(cached_output, first_output)

			local missing_output, missing_err = core.convert(missing_path, { save_dir = save_dir })
			luaunit.assertEquals(missing_output, nil)
			luaunit.assertNotNil(missing_err)
		end)

		_G.kpse = original_kpse
		if not ok then
			error(test_err, 0)
		end

		luaunit.assertEquals(recorded_paths, { input_path, input_path })
		luaunit.assertEquals(_G.kpse, original_kpse)
	end

	function test_save_dir_shell_metacharacters_are_treated_as_path()
		local input_path = helpers.TMP_DIR .. "/shell_meta_input.md"
		local marker_path = helpers.TMP_DIR .. "/shell-meta-marker"
		local save_dir = helpers.TMP_DIR .. "/literal;touch shell-meta-marker"

		helpers.write_file(input_path, "Plain text.\n")

		local output_path, err = core.convert(input_path, { save_dir = save_dir })

		luaunit.assertNotNil(output_path, tostring(err))
		luaunit.assertEquals(lfs.attributes(save_dir, "mode"), "directory")
		luaunit.assertEquals(helpers.file_exists(marker_path), false)
		luaunit.assertEquals(helpers.read_file(output_path):match("Plain text%."), "Plain text.")
	end
end
