#!/usr/bin/env texlua
-- Kladde's command line interface.
-- Generated from src/cli/*.tl by Teal 0.24.1 and scripts/bundle.lua.
-- Do not edit; change the Teal sources and run 'make teal-gen'.

package.preload["cli.builds"] = function(...)
	return assert(load([[









local lfs = require("lfs")


local cli_system = require("cli.system")
local absolute = cli_system.absolute
local fail = cli_system.fail
local hex = cli_system.hex
local is_directory = cli_system.is_directory
local is_file = cli_system.is_file
local read_file = cli_system.read_file
local shell_output = cli_system.shell_output
local update_file = cli_system.update_file
local write_file = cli_system.write_file

local MARKER = "kladde-build"
local LOCK = "kladde-lock"
local MAX_AGE = 30 * 24 * 60 * 60

local function builds_directory()
   local base = os.getenv("XDG_CACHE_HOME")
   if not base or base == "" then base = (os.getenv("HOME") or "/tmp") .. "/.cache" end
   return absolute(base) .. "/kladde/builds"
end

local function build_directory(options)
   return builds_directory() .. "/" .. hex(sha2.digest256(options.output)):sub(1, 32)
end



local function own_pid()
   return shell_output("echo $PPID")
end

local function is_alive(pid)
   return pid:match("^%d+$") ~= nil and shell_output("kill -0 " .. pid .. " 2>/dev/null && echo alive") == "alive"
end

local function remove_tree(path)
   local mode = lfs.symlinkattributes(path, "mode")
   if mode == "directory" then
      for name in lfs.dir(path) do
         if name ~= "." and name ~= ".." then remove_tree(path .. "/" .. name) end
      end
      local ok, err = lfs.rmdir(path)
      if not ok then error(err, 0) end
   elseif mode then
      local ok, err = os.remove(path)
      if not ok then error(err, 0) end
   end
end


local function lock_holder(build)
   local lock = build .. "/" .. LOCK
   if not is_directory(lock) then return nil end
   local pid_file = lock .. "/pid"

   if not is_file(pid_file) then return nil end
   local pid = read_file(pid_file):gsub("%s+$", "")
   if is_alive(pid) then return pid end
   return nil
end





local function acquire_lock(build, output)
   local lock = build .. "/" .. LOCK
   local pid = own_pid()
   local staging = ("%s.%s"):format(lock, pid)
   pcall(remove_tree, staging)
   local ok, err = lfs.mkdir(staging)
   if not ok then error(err, 0) end
   write_file(staging .. "/pid", pid .. "\n")
   for _ = 1, 2 do
      if os.rename(staging, lock) then return end
      local holder = lock_holder(build)
      if holder then
         pcall(remove_tree, staging)
         fail(("another kladde process (PID %s) is building %s"):format(holder, output))
      end
      remove_tree(lock)
   end
   pcall(remove_tree, staging)
   fail("could not lock the build directory " .. build)
end

local function release_lock(build)
   pcall(remove_tree, build .. "/" .. LOCK)
end

local function mark_used(build, options)
   update_file(build .. "/" .. MARKER, options.source .. "\n" .. options.output .. "\n")
   lfs.touch(build .. "/" .. MARKER)
end


local function known_builds()
   local found = {}
   local builds = builds_directory()
   if not is_directory(builds) then return found end
   for name in lfs.dir(builds) do
      local path = builds .. "/" .. name
      local marker = path .. "/" .. MARKER
      if #name == 32 and name:match("^%x+$") and lfs.symlinkattributes(path, "mode") == "directory" and
         is_file(marker) then
         found[#found + 1] = { path, read_file(marker):match("^([^\n]*)") }
      end
   end
   return found
end



local function prune(keep, verbose)
   local ok, builds = pcall(known_builds)
   if not ok then return end
   for _, entry in ipairs(builds) do
      local path, source = entry[1], entry[2]
      local used = lfs.attributes(path .. "/" .. MARKER, "modification")
      local stale = not is_file(source) or (used and os.time() - used > MAX_AGE)
      if path ~= keep and stale and not lock_holder(path) then
         if pcall(remove_tree, path) and verbose then
            io.stderr:write("Removed unused build files for ", source, "\n")
         end
      end
   end
end

local function clean(options)
   local build = build_directory(options)
   if not is_directory(build) then
      io.stderr:write("No build files for ", options.output, "\n")
      return 0
   end
   local holder = lock_holder(build)
   if holder then fail(("build files for %s are in use by PID %s"):format(options.output, holder)) end
   remove_tree(build)
   io.stderr:write("Removed ", build, "\n")
   return 0
end

local function clean_all()
   local removed, busy = 0, 0
   for _, entry in ipairs(known_builds()) do
      if lock_holder(entry[1]) then
         busy = busy + 1
      else
         remove_tree(entry[1])
         removed = removed + 1
      end
   end
   io.stderr:write(("Removed %d build directories"):format(removed))
   io.stderr:write(busy > 0 and ("; %d in use were kept.\n"):format(busy) or ".\n")
   return 0
end

return {
   MARKER = MARKER,
   build_directory = build_directory,
   acquire_lock = acquire_lock,
   release_lock = release_lock,
   mark_used = mark_used,
   prune = prune,
   clean = clean,
   clean_all = clean_all,
}
]], "@src/cli/builds.tl"))(...)
end

package.preload["cli.inspect"] = function(...)
	return assert(load([[





local cli_system = require("cli.system")
local absolute = cli_system.absolute
local directory_of = cli_system.directory_of
local fail = cli_system.fail
local is_file = cli_system.is_file
local load_bundle = cli_system.load_bundle
local read_file = cli_system.read_file
local cli_json = require("cli.json")
local json_diagnostic = cli_json.json_diagnostic
local json_line = cli_json.json_line
local cli_log = require("cli.log")
local report_log = cli_log.report_log




local function kladde_marker(path)
   local directory = directory_of(absolute(path))
   while directory and directory ~= "" do
      if is_file(directory .. "/.kladde") then return directory .. "/.kladde" end
      local parent = directory:match("^(.*)/[^/]*$")
      if parent == directory then break end
      directory = parent
   end
   return nil
end




local function is_kladde_document(path, content)
   if kladde_marker(path) then return true end
   local front_matter = require("kladde.front_matter")
   local metadata = front_matter.split((content:gsub("\r\n", "\n")))
   for _, key in ipairs(require("kladde.settings").marking_keys()) do
      if metadata and metadata[key] ~= nil then return true end
   end
   local outline = require("kladde.outline")
   for _, entry in ipairs(outline.read(content)) do
      if entry.type == "div" then return true end
   end
   return false
end

local function inspection_arguments(arguments)
   local command = arguments[1]
   local is_log = command == "--explain-log"
   local kind = is_log and "log file" or "source file"
   local path, name
   local json, only_kladde = false, false
   local index = 2
   while index <= #arguments do
      local argument = arguments[index]
      if argument == "--json" then
         json = true
      elseif command == "--check" and argument == "--only-kladde" then
         only_kladde = true
      elseif command == "--check" and argument == "--stdin-name" then
         index = index + 1
         name = arguments[index]
         if not name then fail("--stdin-name expects a value") end
      elseif command == "--check" and argument:match("^%-%-stdin%-name=") then
         name = argument:sub(#"--stdin-name=" + 1)
      elseif argument:sub(1, 1) == "-" and (is_log or argument ~= "-") then
         fail("unknown option for " .. command .. ": " .. argument)
      elseif path then
         fail("expected one " .. kind .. ", got " .. path .. " and " .. argument)
      else
         path = argument
      end
      index = index + 1
   end
   if not path then fail(command .. (is_log and " expects a LaTeX log file" or " expects a source file or -")) end
   return path, json, name or path, only_kladde
end

local function read_source(path)
   if path == "-" then return io.read("a") end
   return read_file(path, "source file not found: ")
end






local function check(arguments, root)
   local source, json, name, only_kladde = inspection_arguments(arguments)
   local content = read_source(source)
   load_bundle(root)
   if only_kladde and not is_kladde_document(name, content) then return 0 end
   local lint = require("kladde.lint")
   local exit_code = 0
   local counts = { error = 0, warning = 0 }
   local function report(file, diagnostic)
      if json then
         io.write(json_diagnostic(file, diagnostic.line, diagnostic.column, diagnostic.severity,
         diagnostic.category, diagnostic.message, nil, diagnostic.end_line, diagnostic.end_column))
      else
         io.write(lint.format(diagnostic, file), "\n")
      end
      counts[diagnostic.severity] = counts[diagnostic.severity] + 1
      if diagnostic.severity == "error" then exit_code = 1 end
   end
   local defaults = nil
   local marker = kladde_marker(name)
   if marker then
      local front_matter = require("kladde.front_matter")
      local metadata, problem, line, lines = front_matter.read(read_file(marker))
      if not metadata and problem then fail(("%s:%d: %s"):format(marker, line or 1, problem)) end


      local settings = require("kladde.settings")
      for _, key in ipairs(settings.keys(metadata)) do
         local wrong = settings.problem(key, metadata[key])
         if wrong then
            report(marker, { line = lines[key] or 1, column = 1, end_line = lines[key] or 1, end_column = #key,
severity = "error", category = "front-matter",
message = wrong, })
            metadata[key] = nil
         end
      end
      defaults = metadata
   end
   for _, diagnostic in ipairs(lint.check(content, name, defaults)) do
      report(name, diagnostic)
   end
   if json then
      io.write(json_line("type", "result", "ok", exit_code == 0, "errors", counts.error, "warnings", counts.warning))
   end
   return exit_code
end



local function outline_command(arguments, root)
   local source, json = inspection_arguments(arguments)
   if source ~= "-" and not is_file(source) then fail("source file not found: " .. source) end
   local content = read_source(source)
   load_bundle(root)
   local outline = require("kladde.outline")
   local entries = outline.read(content)
   if not json then
      io.write(outline.format(entries))
      return 0
   end
   for _, entry in ipairs(entries) do
      io.write(json_line("type", entry.type, "line", entry.line, "column", entry.column,
      "end_line", entry.end_line, "end_column", entry.end_column,
      "level", entry.level, "text", entry.text))
   end
   return 0
end







local function explain_log_command(arguments)
   local log, json = inspection_arguments(arguments)
   if not is_file(log) then fail("log file not found: " .. log) end

   local failed = report_log(log, { bases = { ".", directory_of(log) }, wrapped = true, unmapped = true, json = json })
   if json then io.write(json_line("type", "result", "ok", not failed)) end
   return failed and 1 or 0
end

return {
   check = check,
   outline_command = outline_command,
   explain_log_command = explain_log_command,
}
]], "@src/cli/inspect.tl"))(...)
end

package.preload["cli.json"] = function(...)
	return assert(load([[










local JSON_ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function json_value(value)
   if type(value) == "string" then
      return '"' .. value:gsub('[%c"\\]', function(character)
         return JSON_ESCAPES[character] or ("\\u%04x"):format(character:byte())
      end) .. '"'
   end
   return tostring(value)
end


local function json_line(...)
   local parts = {}
   for index = 1, select("#", ...), 2 do
      local name, value = select(index, ...)
      if value ~= nil then parts[#parts + 1] = json_value(name) .. ":" .. json_value(value) end
   end
   return "{" .. table.concat(parts, ",") .. "}\n"
end

local function json_diagnostic(file, line, column, severity, category,
   message, variant, end_line, end_column)
   return json_line("type", "diagnostic", "file", file, "line", line, "column", column, "severity", severity,
   "category", category, "message", message, "variant", variant, "end_line", end_line, "end_column", end_column)
end

return {
   json_line = json_line,
   json_diagnostic = json_diagnostic,
}
]], "@src/cli/json.tl"))(...)
end

package.preload["cli.log"] = function(...)
	return assert(load([[



local lfs = require("lfs")



local cli_system = require("cli.system")
local fail = cli_system.fail
local is_file = cli_system.is_file
local load_bundle = cli_system.load_bundle
local make_directories = cli_system.make_directories
local publish = cli_system.publish
local read_file = cli_system.read_file
local script_directory = cli_system.script_directory
local shell_quote = cli_system.shell_quote
local cli_json = require("cli.json")
local json_diagnostic = cli_json.json_diagnostic
local json_line = cli_json.json_line


local function log_of(build)
   for _, name in ipairs({ "document.log", "build.log" }) do
      if is_file(build .. "/" .. name) then return build .. "/" .. name end
   end
end

local function copy_log(build, log_file)
   local log = log_of(build)
   if log_file and log then publish(log, log_file) end
end

local function print_log_tail(build)
   local log = log_of(build)
   if not log then return end
   local lines = {}
   for line in (read_file(log) .. "\n"):gmatch("(.-)\r?\n") do lines[#lines + 1] = line end
   for index = math.max(1, #lines - 40), #lines do io.stderr:write(lines[index], "\n") end
   io.stderr:write("Build files: ", build, "\n")
end



local function read_map(fragment)
   load_bundle(script_directory())
   return require("kladde.core").read_map(fragment)
end



local function source_position(bases, file, tex_line)
   local map
   for _, base in ipairs(file:sub(1, 1) == "/" and { "" } or bases) do
      map = read_map((base == "" and "" or base .. "/") .. file:gsub("^%./", ""))
      if map then break end
   end
   if not map then return nil end
   local source = map.source
   local found
   for _, entry in ipairs(map.entries) do
      if entry.tex > tex_line then

         if found and found.kind == "p" and not found.end_line and entry.line > found.line then
            found.end_line = entry.line - 1
         end
         break
      end
      found = entry
   end
   if not source or not found then return nil end
   if found.kind == "p" then
      local line = found.line + tex_line - found.tex
      if found.end_line then line = math.min(line, found.end_line) end
      if line > found.line then found.column = 1 end
      found.line = line
      if not found.end_column then found.end_line = nil end
   end
   return source, found
end


local function variant_name(options)
   return options.format .. ":" .. (options.instructor and "instructor" or "student")
end





















local function report_log(log, report)
   local lines = {}
   local continued = false
   for line in (read_file(log) .. "\n"):gmatch("(.-)\r?\n") do



      if continued and line ~= "" and not line:match("^l%.%d") and not line:match("^[!<(./ ?%[]") and
         not (lines[#lines]:match("%.$") and line:match("^\\")) then
         lines[#lines] = lines[#lines] .. line
      else
         lines[#lines + 1] = line
      end

      local length = utf8.len(line) or #line
      continued = report.wrapped and (length == 79 or length == 80 or #line == 79 or #line == 80)
   end
   local seen = {}
   local failed = false
   for _, line in ipairs(lines) do
      if line:match("^! ") then failed = true end
      local severity, category = "error", "latex"
      local file, number, message = line:match("^kladde%-layout: (.-%.tex):(%d+): (.*)$")
      if file then
         severity, category = "warning", "layout"
      else
         file, number, message = line:match("^(.-%.tex):(%d+): (.*)$")
      end


      if file and not message:match("^%s*==>") and not message:match("^Emergency stop") then
         if severity == "error" then failed = true end
         local tex_line = math.tointeger(tonumber(number))
         local source, found = source_position(report.bases, file, tex_line)
         if not source and report.unmapped and severity == "error" then
            source, found = file, { line = tex_line, column = 1 }
         end
         if source then
            if found.kind == "f" and message:match("^Overfull \\vbox") then
               message = message .. ": the slide is too full"
            elseif found.kind == "f" then
               message = message .. " (somewhere on this slide: beamer reports it at its end)"
            end
            local entry = ("%s:%d:%d: %s: [%s] %s"):format(source, found.line, found.column, severity, category, message)
            if not seen[entry] then
               seen[entry] = true
               if report.json then
                  io.write(json_diagnostic(source, found.line, found.column, severity, category, message,
                  report.options and variant_name(report.options) or nil, found.end_line, found.end_column))
               else
                  io.stderr:write(entry, "\n")
               end
            end
         end
      end
   end
   return failed
end


local function report_source_lines(build, options)
   local log = log_of(build)
   if not log then return end
   report_log(log, { bases = { build }, options = options, json = options and options.json })
end


local function fragment_map(build)
   for name in lfs.dir(build .. "/kladde") do
      if name:match("%.map$") then
         local fragment = "kladde/" .. name:gsub("%.map$", ".tex")
         local map = read_map(build .. "/" .. fragment)
         if map then return fragment, map end
      end
   end
   return nil
end




local function pages_of_line(build, line)
   local fragment, map = fragment_map(build)
   if not fragment then return {} end
   local entries = map.entries

   local found
   for index, entry in ipairs(entries) do
      if entry.kind ~= "f" then
         if entry.line > line then break end
         found = index
      end
   end
   local tex_lines = {}
   if found then
      local entry = entries[found]

      for index = found + 1, #entries do
         if entries[index].kind == "f" then
            tex_lines[1] = entries[index].tex
            break
         end
      end
      tex_lines[#tex_lines + 1] = entry.kind == "p" and entry.tex + math.min(line, entry.end_line or line) - entry.line or entry.tex
   end
   local pages = {}
   local seen = {}
   for _, tex_line in ipairs(tex_lines) do
      local pipe = io.popen("cd " .. shell_quote(build) .. " && synctex view -i " ..
      shell_quote(tex_line .. ":1:" .. fragment) .. " -o document.pdf 2>/dev/null")
      for page in pipe:read("a"):gmatch("Page:(%d+)") do
         local number = math.tointeger(tonumber(page))
         if not seen[number] then seen[number] = true; pages[#pages + 1] = number end
      end
      pipe:close()
      if #pages > 0 then break end
   end
   table.sort(pages)
   return pages
end


local function render_pages(build, options)
   local pipe = io.popen("pdfinfo " .. shell_quote(build .. "/document.pdf") .. " 2>/dev/null")
   local count = math.tointeger(tonumber(pipe:read("a"):match("Pages:%s*(%d+)"))) or 0
   pipe:close()
   local pages = {}
   local spec = options.png
   if spec == "all" then
      for page = 1, count do pages[page] = page end
   elseif spec:match("^line:") then
      local line = math.tointeger(tonumber(spec:sub(6)))
      local _, newlines = read_file(options.source):gsub("\n", "")

      if line >= 1 and line <= newlines + 1 then pages = pages_of_line(build, line) end
      if #pages == 0 then io.stderr:write("kladde: no page shows line ", spec:sub(6), "\n") end
   else
      local first, last = spec:match("^(%d+)%-?(%d*)$")
      for page = math.tointeger(tonumber(first)), math.tointeger(tonumber(last ~= "" and last or first)) do
         if page >= 1 and page <= count then pages[#pages + 1] = page end
      end
      if #pages == 0 then io.stderr:write("kladde: the PDF has ", tostring(count), " pages\n") end
   end
   make_directories(build .. "/png")
   for _, page in ipairs(pages) do
      local prefix = build .. "/png/page-" .. page
      local command = ("pdftoppm -png -r 110 -singlefile -f %d -l %d %s %s"):format(page, page,
      shell_quote(build .. "/document.pdf"), shell_quote(prefix))
      if not os.execute(command) then fail("pdftoppm could not render page " .. page) end
      if options.json then
         io.write(json_line("type", "image", "page", page, "path", prefix .. ".png", "variant", variant_name(options)))
      else
         print(prefix .. ".png")
      end
   end
end

return {
   log_of = log_of,
   copy_log = copy_log,
   print_log_tail = print_log_tail,
   variant_name = variant_name,
   report_log = report_log,
   report_source_lines = report_source_lines,
   render_pages = render_pages,
}
]], "@src/cli/log.tl"))(...)
end

package.preload["cli.options"] = function(...)
	return assert(load([=[







local cli_system = require("cli.system")
local absolute = cli_system.absolute
local directory_of = cli_system.directory_of
local extension_of = cli_system.extension_of
local fail = cli_system.fail
local front_matter_module = cli_system.front_matter_module
local is_directory = cli_system.is_directory
local is_file = cli_system.is_file
local load_bundle = cli_system.load_bundle
local read_file = cli_system.read_file
local script_directory = cli_system.script_directory

local BIBLIOGRAPHY_VARIABLE = "KLADDE_BIBLIOGRAPHY"

local USAGE = [[
usage: kladde SOURCE [options]
       kladde --clean SOURCE [-o FILE | --format ... --instructor]
       kladde --clean-all
       kladde --check SOURCE|- [--stdin-name NAME] [--only-kladde] [--json]
       kladde --outline SOURCE|- [--json]
       kladde --explain-log LOG [--json]

Compile a Markdown file to PDF with LuaLaTeX. Build files live in
$XDG_CACHE_HOME/kladde (default ~/.cache/kladde), one directory per
output PDF. Directories whose source is gone or that have not been used for
30 days are removed automatically.

Settings can also come from a block at the very top of SOURCE; options on
the command line take precedence. Paths there are relative to SOURCE.

  ---
  title: "Lecture 5: Heat"
  author: Jane Doe
  format: [handout, slides]
  audience: [student, instructor]
  bibliography: [refs.bib]
  toc: true
  ---

Several formats or audiences build one PDF for each combination, in
parallel; settings that do not apply to a format, such as toc for slides,
are left out there.

Keys: title, author, date, format, audience, paper, language, font-size, template,
title-image, toc, numbered, writing-margin, no-footer, slide-level, h1,
bibliography, no-bibliography, citation-style.

A standard template is a folder with a template.yaml in
$KLADDE_TEMPLATES or ~/.config/kladde/templates. It names a LaTeX file
per format (text, handout, slides), TeX and font search folders (texinputs,
fonts; $NAME and ${NAME} come from the environment, and a folder under an
unset variable is left out) and defaults for the keys above:

  description: Lectures in the house style
  slides: slides.tex
  handout: handout.tex
  texinputs: [~/latex/house-style]
  author: Jane Doe

extends: NAME (or a folder) builds on another template: its own entries come
first, the other one fills in the rest.

options:
  -o, --output FILE        output PDF (default: beside the input)
  --format FORMAT[,...]    text, handout or slides (default: text)
  --audience WHO[,...]     student or instructor (default: student)
  --title TEXT             document title as plain text
  --author TEXT            author as plain text
  --date TEXT              date as plain text
  --paper a4|letter        paper size (default: a4)
  --language NAME          Babel language (default: ngerman)
  --font-size 10|11|12     body size in points
  --template NAME|FILE     stix (built-in), a standard template or a LaTeX file
  --title-image FILE       title image for a custom template (PNG, JPEG, PDF)
  --toc                    insert a table of contents
  --numbered               number section headings
  --writing-margin         reserve a 72 mm right margin
  --no-footer              hide the footer and page numbers
  --slide-level 1-6        slide heading level (default: 2)
  --h1 section|frame|hide|outline  H1 handling on slides (default: section)
  --instructor             build the instructor edition (--audience instructor)
  --speaker-notes          show presenter notes on a second screen
  --bibliography FILE      cite from this .bib file; repeatable, added to
                           the files in $KLADDE_BIBLIOGRAPHY
  --no-bibliography        ignore $KLADDE_BIBLIOGRAPHY
  --citation-style STYLE   biblatex style (default: numeric)
  --log-file FILE          copy the LaTeX log to a .log file
  --watch                  rebuild whenever an input changes
  -v, --verbose            stream the LaTeX output
  --clean                  remove the build directory for this output
  --clean-all              remove every build directory not in use
  --templates              list the standard templates
  --check SOURCE|-         print the parser's warnings and errors as
                           FILE:LINE:COLUMN: error|warning: [category] text,
                           build nothing; exit 1 on an error. - reads
                           standard input; --stdin-name NAME names it;
                           --only-kladde skips Markdown that is no Kladde
                           document (no .kladde file above it, no Kladde
                           front matter key, no ::: div)
  --outline SOURCE|-       print the headings, ::: divs and slide breaks
                           with their lines
  --explain-log LOG        print the errors (and, with the layout-warnings
                           package option, overfull boxes) of any LaTeX log
                           at their Markdown lines; exit 1 on an error
  --png PAGES              after the build, render pages as PNG files and
                           print their paths: all, PAGE, FIRST-LAST, or
                           line:LINE for the pages showing a Markdown line
  --json                   with a build, --check or --outline: diagnostics,
                           results or entries as JSON Lines on standard output
  --version                print the version
  -h, --help               print this help
]]


local DEFAULTS = {
   author = "", date = "", paper = "a4", language = "ngerman",
   template = "stix", citation_style = "numeric",
}

local function parse_arguments(arguments)
   local options = { bibliography = {}, document_bibliography = {} }

   load_bundle(script_directory())
   local by_flag = {}
   for _, option in ipairs(require("kladde.settings").options) do
      for _, flag in ipairs(option.flags or {}) do by_flag[flag] = option end
   end
   local fields = options
   local index = 1
   while index <= #arguments do
      local argument = arguments[index]
      local name, inline = argument:match("^(%-%-[%w-]+)=(.*)$")
      name = name or argument
      local option = by_flag[name]
      if option and option.kind ~= "flag" then
         local value = inline
         if value == nil then
            index = index + 1
            value = arguments[index]
            if value == nil then fail(name .. " expects a value") end
         end
         if option.kind == "paths" then
            table.insert(fields[option.field], value)
         elseif option.kind == "list" then

            local list = (fields[option.field] or {})
            for item in value:gmatch("[^,%s]+") do list[#list + 1] = item end
            fields[option.field] = list
         else
            fields[option.field] = value
         end
      elseif by_flag[argument] then
         fields[by_flag[argument].field] = true
      elseif argument == "--version" then


         print("kladde " .. require("kladde.build").version)
         os.exit(0)
      elseif argument == "-h" or argument == "--help" then
         io.write(USAGE)
         os.exit(0)
      elseif argument:sub(1, 1) == "-" and argument ~= "-" then
         fail("unknown option " .. argument .. "\n" .. USAGE)
      elseif options.source then
         fail("expected one source file, got " .. options.source .. " and " .. argument)
      else
         options.source = argument
      end
      index = index + 1
   end
   if options.clean_all then
      if options.source or options.clean or options.watch then fail("--clean-all takes no source or other mode") end
      return options
   end
   if options.clean and options.watch then fail("--clean and --watch exclude each other") end
   if not options.source then fail("expected a source file\n" .. USAGE) end

   if options.instructor then
      options.audiences = options.audiences or {}
      table.insert(options.audiences, "instructor")
      options.instructor = nil
   end
   return options
end



local function check_argument_values(options, settings)
   local fields = options
   for _, option in ipairs(settings.options) do
      local value = fields[option.field]
      if option.values and value ~= nil then
         local flag = option.flags[#option.flags]
         local items = option.kind == "list" and value or { value }
         if #items == 0 then fail(flag .. " expects a value") end
         for _, item in ipairs(items) do
            local expected = settings.value_error(option.field, item)
            if expected then fail(("%s expects %s"):format(flag, expected)) end
         end
      end
   end
end


local function bibliography_files(options)
   local entries = {}
   if not options.no_bibliography then
      for entry in (os.getenv(BIBLIOGRAPHY_VARIABLE) or ""):gmatch("[^:]+") do entries[#entries + 1] = entry end
   end
   for _, entry in ipairs(options.document_bibliography) do entries[#entries + 1] = entry end
   for _, entry in ipairs(options.bibliography) do entries[#entries + 1] = entry end
   local files = {}
   local seen = {}
   for _, entry in ipairs(entries) do
      local path = absolute(entry)
      if extension_of(path) ~= "bib" then fail("bibliography must be a .bib file: " .. path) end
      if not is_file(path) then fail("bibliography file not found: " .. path) end
      if not seen[path] then
         seen[path] = true
         files[#files + 1] = path
      end
   end
   return files
end

local function validate(options)
   if options.png and options.png ~= "all" and not options.png:match("^%d+$") and not options.png:match("^%d+%-%d+$") and
      not options.png:match("^line:%d+$") then
      fail("--png expects all, PAGE, FIRST-LAST or line:LINE")
   end
   if options.png and options.watch then fail("--png and --watch exclude each other") end
   local source = absolute(options.source)
   local extension = extension_of(source)
   if extension ~= "md" and extension ~= "markdown" then fail("input must be a .md or .markdown file") end

   if not is_file(source) and not options.clean then fail("source file not found: " .. source) end
   options.source = source

   if options.output then
      options.output = absolute(options.output)
   else
      local suffix = options.format == "text" and "" or "-" .. options.format
      if options.instructor then suffix = suffix .. "-instructor" end
      if options.speaker_notes then suffix = suffix .. "-speaker-notes" end
      options.output = source:gsub("%.[^./]+$", "") .. suffix .. ".pdf"
   end
   if not options.output:lower():match("%.pdf$") or is_directory(options.output) or
      not is_directory(directory_of(options.output)) or options.output == source then
      fail("expected a separate .pdf file in an existing directory: " .. options.output)
   end
   if options.clean then return end

   local template = options.template
   if options.template_files then
      template = options.template_files[options.format]
      if not template then
         fail(("template %s has no %s layout; add %s: FILE.tex to %s/template.yaml"):format(
         options.template_name, options.format, options.format, options.template_dir))
      end
   end
   if template ~= "stix" then
      options.custom_template = absolute(template)
      if extension_of(options.custom_template) ~= "tex" then fail("--template expects stix, a .tex file or a standard template") end
      if not is_file(options.custom_template) then fail("template not found: " .. options.custom_template) end
   end
   if options.title_image then
      options.title_image = absolute(options.title_image)
      if not options.custom_template then fail("--title-image requires a custom LaTeX template") end
      local image = extension_of(options.title_image)
      if image ~= "png" and image ~= "jpg" and image ~= "jpeg" and image ~= "pdf" then
         fail("--title-image expects a PNG, JPEG or PDF file")
      end
      if not is_file(options.title_image) then fail("title image not found: " .. options.title_image) end
   end
   for _, input in ipairs({ options.custom_template, options.title_image }) do
      if input == options.output then fail("output PDF must be separate from template inputs") end
   end
   local slides = options.format == "slides"
   if slides and not options.custom_template and
      (options.paper ~= "a4" or options.writing_margin or options.numbered or options.toc) then
      fail("--paper letter, --writing-margin, --numbered and --toc apply to text and handout")
   end
   if options.speaker_notes and not slides then fail("--speaker-notes requires --format slides") end
   if options.h1 and not slides then fail("--h1 requires --format slides") end
   if options.slide_level and options.format == "text" then fail("--slide-level requires --format handout or slides") end
   local schema = require("kladde.settings")
   local language_error = schema.value_error("language", options.language)
   if language_error then fail("--language must be " .. language_error) end
   local style_error = schema.value_error("citation_style", options.citation_style)
   if style_error then fail("--citation-style must be " .. style_error) end
   if options.no_bibliography and #options.bibliography > 0 then
      fail("--no-bibliography only turns off $" .. BIBLIOGRAPHY_VARIABLE .. "; drop one of them")
   end
   options.bibliography_files = bibliography_files(options)
   if options.log_file then
      options.log_file = absolute(options.log_file)
      if extension_of(options.log_file) ~= "log" or is_directory(options.log_file) or
         not is_directory(directory_of(options.log_file)) or options.log_file == source then
         fail("expected a separate .log file in an existing directory: " .. options.log_file)
      end
   end

   local commands = { "latexmk", "lualatex" }
   if #options.bibliography_files > 0 then commands[#commands + 1] = "biber" end
   for _, command in ipairs(commands) do
      local probe = io.popen("command -v " .. command .. " 2>/dev/null")
      local found = probe:read("a")
      probe:close()
      if found == "" then fail(command .. " is not on PATH") end
   end
end

local QUIET_VARIABLE = "KLADDE_VARIANT_CHILD"


local function is_template_name(value)
   return value ~= "stix" and not value:find("/", 1, true) and not value:match("%.tex$") and
   value:sub(1, 1) ~= "~" and value:sub(1, 1) ~= "."
end



local function apply_settings(options, metadata, base, where,
   lines, front_matter)
   local schema = require("kladde.settings")
   local function path_of(value)
      if value:sub(1, 1) == "/" or value:sub(1, 1) == "~" then return absolute(value) end
      return absolute(base .. "/" .. value)
   end
   local fields = options
   for _, key in ipairs(schema.keys(metadata)) do
      local value = metadata[key]
      local entry = schema.entry(key)
      local problem = schema.problem(key, value)
      local location = ("%s:%d%s"):format(where, lines[key] or 1, front_matter and ": front matter" or "")
      if problem then fail(location .. ": " .. problem) end
      if not entry then

         if not os.getenv(QUIET_VARIABLE) then
            io.stderr:write(("kladde: %s: key %s is not used\n"):format(location, key))
         end
      elseif entry.kind == "flag" then
         if fields[entry.field] == nil then fields[entry.field] = value end
      elseif entry.kind == "list" then
         local list = schema.list(value)
         if #list > 0 and fields[entry.field] == nil then fields[entry.field] = list end
      elseif entry.kind == "paths" then
         local list = schema.list(value)
         for _, path in ipairs(list) do
            if path ~= "" then table.insert(fields[entry.field], path_of(path)) end
         end
      else
         local setting = tostring(value)
         if entry.kind == "path" and not (entry.field == "template" and (setting == "stix" or is_template_name(setting))) then
            setting = path_of(setting)
         end
         if fields[entry.field] == nil then fields[entry.field] = setting end
      end
   end
end


local function apply_front_matter(options, root)
   local source = absolute(options.source)
   if not is_file(source) then return end
   local text = read_file(source)
   if not text:match("^%-%-%-") then return end
   local metadata, _, err, line, lines = front_matter_module(root).split((text:gsub("\r\n", "\n")))
   if err then fail(("%s:%d: front matter: %s"):format(source, line, err)) end
   if not metadata then return end
   apply_settings(options, metadata, directory_of(source), source, lines, true)
end



local function drop_inapplicable(options)
   if options.format == "slides" and options.template == "stix" then
      options.paper, options.writing_margin, options.numbered, options.toc = "a4", nil, nil, nil
   end
   if options.format ~= "slides" then options.h1, options.speaker_notes = nil, nil end
   if options.format == "text" then options.slide_level = nil end
end

return {
   DEFAULTS = DEFAULTS,
   parse_arguments = parse_arguments,
   check_argument_values = check_argument_values,
   validate = validate,
   QUIET_VARIABLE = QUIET_VARIABLE,
   is_template_name = is_template_name,
   apply_settings = apply_settings,
   apply_front_matter = apply_front_matter,
   drop_inapplicable = drop_inapplicable,
}
]=], "@src/cli/options.tl"))(...)
end

package.preload["cli.stage"] = function(...)
	return assert(load([=[



local lfs = require("lfs")


local cli_system = require("cli.system")
local absolute = cli_system.absolute
local directory_of = cli_system.directory_of
local extension_of = cli_system.extension_of
local link_file = cli_system.link_file
local read_file = cli_system.read_file
local remove_file = cli_system.remove_file
local texos = cli_system.texos
local update_file = cli_system.update_file
local cli_templates = require("cli.templates")
local template_file = cli_templates.template_file

local SLIDE_FOOTER = [[\setbeamertemplate{footline}{%
  \leavevmode\hbox to \paperwidth{\hskip10mm\sffamily\scriptsize
    \KladdeFooter\hfil\insertframenumber\hskip10mm}\vskip3mm}
]]





local CONTENT_LOADER = [[
local settings = dofile("kladde-settings.lua")
local path = kpse.find_file("kladde.lua", "lua") or kpse.find_file("kladde.lua")
if not path then
  tex.error("kladde.lua not found", { "Install the Kladde Lua files where Kpathsea can find them." })
  return
end
local kladde = dofile(path)
-- Overfull boxes at their Markdown lines (see kladde.layout). A template
-- may have taken the callbacks; then TeX reports as usual.
kladde.report_layout()
-- Record the fragment as written before anything reads it. latexmk then treats
-- it as generated and does not run LuaLaTeX again just because it changed.
if kpse.record_output_file then
  kpse.record_output_file(kladde.get_output_path(settings.source, settings.config))
end
local output, err = kladde.convert(settings.source, settings.config)
if not output then
  -- The reason goes in the message: -halt-on-error never shows the help.
  tex.error("Kladde failed to convert " .. settings.source .. ": " .. (err or "unknown error"))
  return
end
local file = io.open(output, "rb")
local fragment = file and file:read("a") or ""
if file then file:close() end
if fragment:find("\\%a*cite%a*%*?%s*[%[{]") then
  tex.sprint("\\gdef\\KladdeHasCitations{}")
end
tex.sprint("\\input{" .. output:gsub("\\", "/") .. "}")
]]


local PRINT_BIBLIOGRAPHY = "\\ifdefined\\KladdeHasCitations\\printbibliography\\fi"
local PRINT_SLIDE_BIBLIOGRAPHY = "\\ifdefined\\KladdeHasCitations{\\setbeamertemplate{frametitle continuation}{}" ..
"\\begin{frame}[t,allowframebreaks]{\\refname}\\printbibliography[heading=none]\\end{frame}}\\fi"

local function latex_text(value)
   local escapes = {
      ["\\"] = "\\textbackslash{}", ["{"] = "\\{", ["}"] = "\\}", ["$"] = "\\$", ["&"] = "\\&",
      ["#"] = "\\#", ["%"] = "\\%", ["_"] = "\\_", ["~"] = "\\textasciitilde{}", ["^"] = "\\textasciicircum{}",
   }
   return (value:gsub("%s", " "):gsub("[\\{}$&#%%_~^]", escapes))
end

local function render(template, values)
   return (template:gsub("@([A-Z]+)@", function(name)
      local value = values[name]
      if value == nil then error("template placeholder without a value: " .. name, 0) end
      return value
   end))
end


local function lua_literal(value)
   if type(value) == "string" then
      return ("%q"):format(value)
   elseif type(value) == "table" then
      local keys = {}
      for key in pairs(value) do keys[#keys + 1] = key end
      table.sort(keys)
      local items = {}
      for _, key in ipairs(keys) do
         items[#items + 1] = ("[%q] = %s"):format(key, lua_literal(value[key]))
      end
      return "{" .. table.concat(items, ", ") .. "}"
   end
   return tostring(value)
end


local function bibliography_setup(options, resources)
   local lines = {
      "\\usepackage[autostyle]{csquotes}",
      "\\usepackage[backend=biber,style=" .. options.citation_style .. "]{biblatex}",
   }
   for _, name in ipairs(resources) do lines[#lines + 1] = "\\addbibresource{" .. name .. "}" end
   return table.concat(lines, "\n")
end


local function stage_bibliography(build, options)
   local resources = {}
   for index, path in ipairs(options.bibliography_files) do
      resources[index] = ("kladde-bibliography-%d.bib"):format(index)
      link_file(path, build .. "/" .. resources[index])
   end
   for name in lfs.dir(build) do
      local index = tonumber(name:match("^kladde%-bibliography%-(%d+)%.bib$"))
      if index and index > #resources then remove_file(build .. "/" .. name) end
   end
   return resources
end

local function stage_builtin(build, options, root, resources)
   local slides = options.format == "slides"
   local body = "\\fontsize{12.75bp}{19.125bp}\\selectfont"
   if options.font_size then
      local size = tonumber(options.font_size)
      body = ("\\fontsize{%dpt}{%gpt}\\selectfont"):format(size, size * 1.5)
   end
   update_file(build .. "/common.tex", render(read_file(template_file(root, "kladde-common.tex")), { BODY = body }))

   local footer = slides and SLIDE_FOOTER or ""
   if options.no_footer then
      footer = slides and "\\setbeamertemplate{footline}{}" or "\\pagestyle{empty}"
   end
   local values = {
      PAPER = options.paper, SIZE = options.font_size or "11", LANGUAGE = options.language,
      MARGINS = options.writing_margin and "left=18mm,right=72mm,top=20mm,bottom=20mm" or
      "textwidth=155mm,top=27mm,bottom=25mm",
      NUMBERING = options.numbered and "3" or "0",
      TOC = options.toc and "\\tableofcontents\\clearpage" or "",
      TITLE = latex_text(options.title or ""), AUTHOR = latex_text(options.author), DATE = latex_text(options.date),
      TITLEPAGE = options.title and (slides and "\\begin{frame}\\titlepage\\end{frame}" or "\\maketitle") or "",
      FRAGMENT = "kladde-content", FOOTER = footer,
      NOTES = options.speaker_notes and "\\setbeameroption{show notes on second screen=right}" or "",


      BIBLIOGRAPHY = #resources > 0 and bibliography_setup(options, resources) or
      "\\ProvideDocumentCommand{\\parencite}{o m}{\\IfValueTF{#1}{\\cite[#1]{#2}}{\\cite{#2}}}",
      PRINTBIBLIOGRAPHY = #resources == 0 and "" or (slides and PRINT_SLIDE_BIBLIOGRAPHY or PRINT_BIBLIOGRAPHY),
   }
   local template = read_file(template_file(root, slides and "kladde-slides.tex" or "kladde-article.tex"))
   update_file(build .. "/document.tex", render(template, values))
   remove_file(build .. "/kladde-template.tex")
end



local function stage_custom(build, options, resources)
   local image_name = ""
   for _, extension in ipairs({ "png", "jpg", "jpeg", "pdf" }) do
      remove_file(build .. "/kladde-title-image." .. extension)
   end
   if options.title_image then
      image_name = "kladde-title-image." .. extension_of(options.title_image)
      link_file(options.title_image, build .. "/" .. image_name)
   end
   local values = {
      { "Title", latex_text(options.title or "") }, { "Author", latex_text(options.author) },
      { "Date", latex_text(options.date) }, { "Paper", options.paper },
      { "Language", options.language }, { "FontSize", options.font_size or "" },
      { "SlideLevel", options.slide_level or "2" }, { "TitleImage", image_name },
      { "Content", "\\input{kladde-content}" },
      { "BibliographySetup", #resources > 0 and bibliography_setup(options, resources) or "" },
   }
   local switches = {
      { "HasTitle", options.title ~= nil }, { "HasTitleImage", image_name ~= "" },
      { "SpeakerNotes", options.speaker_notes or false },
      { "NoFooter", options.no_footer or false }, { "WritingMargin", options.writing_margin or false },
      { "Numbered", options.numbered or false }, { "TOC", options.toc or false },
      { "HasBibliography", #resources > 0 },
   }
   local lines = {}
   for _, entry in ipairs(values) do
      lines[#lines + 1] = ("\\newcommand{\\Kladde%s}{%s}"):format(entry[1], entry[2])
   end
   for _, entry in ipairs(switches) do
      local name = entry[1]
      lines[#lines + 1] = "\\newif\\ifKladde" .. name
      if entry[2] then lines[#lines + 1] = "\\Kladde" .. name .. "true" end
   end
   update_file(build .. "/kladde-template.tex", table.concat(lines, "\n") .. "\n")
   link_file(options.custom_template, build .. "/document.tex")
   remove_file(build .. "/common.tex")
end


local function stage(build, options, root)
   local resources = stage_bibliography(build, options)
   if options.custom_template then
      stage_custom(build, options, resources)
   else
      stage_builtin(build, options, root, resources)
   end



   local config = require("kladde.settings").converter_config(options.format, options.slide_level, options.h1)
   config.document_id, config.final_par = options.source, true
   if options.instructor then config.audience = "instructor" end
   update_file(build .. "/kladde-settings.lua",
   "return " .. lua_literal({ source = options.source, config = config }) .. "\n")
   update_file(build .. "/kladde-content-loader.lua", CONTENT_LOADER)
   update_file(build .. "/kladde-content.tex", "\\directlua{dofile('kladde-content-loader.lua')}\n")
end




local function set_search_paths(root, options)
   local local_directories = { directory_of(options.source) }
   if options.custom_template and directory_of(options.custom_template) ~= local_directories[1] then
      local_directories[2] = directory_of(options.custom_template)
   end

   for _, directory in ipairs(options.template_paths or {}) do local_directories[#local_directories + 1] = directory end
   local locals = table.concat(local_directories, ":")
   local fonts = table.concat(options.template_fonts or {}, ":")
   for _, entry in ipairs({
         { "TEXINPUTS", ".:" .. root .. ":" .. locals },
         { "LUAINPUTS", root .. ":" .. locals },
         { "OPENTYPEFONTS", fonts },
         { "TTFONTS", fonts },
      }) do
      local parts = {}
      if entry[2] ~= "" then parts[1] = entry[2] end
      for part in ((os.getenv(entry[1]) or "") .. ":"):gmatch("([^:]*):") do
         if part ~= "" then parts[#parts + 1] = part:sub(1, 1) == "/" and part or absolute(part) end
      end

      texos.setenv(entry[1], table.concat(parts, ":") .. ":")
   end


   texos.setenv("max_print_line", "10000")
end

return {
   lua_literal = lua_literal,
   stage = stage,
   set_search_paths = set_search_paths,
}
]=], "@src/cli/stage.tl"))(...)
end

package.preload["cli.system"] = function(...)
	return assert(load([[


local lfs = require("lfs")







local texos = os

local function fail(message)
   io.stderr:write("kladde: ", message, "\n")
   os.exit(2)
end

local function shell_quote(value)
   return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function hex(data)
   return (data:gsub(".", function(char) return ("%02x"):format(char:byte()) end))
end

local function directory_of(path)
   return path:match("^(.*)/[^/]*$") or "."
end

local function absolute(path)
   if path:sub(1, 2) == "~/" then
      path = (os.getenv("HOME") or "") .. path:sub(2)
   end
   if path:sub(1, 1) ~= "/" then
      path = lfs.currentdir() .. "/" .. path
   end
   local parts = {}
   for part in path:gmatch("[^/]+") do
      if part == ".." then
         table.remove(parts)
      elseif part ~= "." then
         parts[#parts + 1] = part
      end
   end
   return "/" .. table.concat(parts, "/")
end

local function is_file(path)
   return lfs.attributes(path, "mode") == "file"
end

local function is_directory(path)
   return lfs.attributes(path, "mode") == "directory"
end

local function read_file(path, missing)
   local file, err = io.open(path, "rb")
   if not file and missing then fail(missing .. path) end
   if not file then error(err, 0) end
   local content = file:read("a")
   file:close()
   return content
end

local function write_file(path, content)
   local file, err = io.open(path, "wb")
   if not file then error(err, 0) end
   file:write(content)
   file:close()
end



local function update_file(path, content)
   if lfs.symlinkattributes(path, "mode") == "link" then os.remove(path) end
   if not is_file(path) or read_file(path) ~= content then
      write_file(path, content)
   end
end


local function link_file(target, path)

   if lfs.symlinkattributes(path, "mode") then os.remove(path) end
   local ok, err = lfs.link(target, path, true)
   if not ok then error(err, 0) end
end


local function remove_file(path)
   if lfs.symlinkattributes(path, "mode") then os.remove(path) end
end

local function make_directories(path)
   local current = ""
   for part in path:gmatch("[^/]+") do
      current = current .. "/" .. part
      if not is_directory(current) then
         local ok, err = lfs.mkdir(current)
         if not ok and not is_directory(current) then error(err, 0) end
      end
   end
end




local function resolve_links(path)
   while lfs.symlinkattributes(path, "mode") == "link" do
      local pipe = io.popen("readlink " .. shell_quote(path))
      local target = pipe:read("l")
      pipe:close()
      if not target or target == "" then return path end
      if target:sub(1, 1) ~= "/" then target = directory_of(path) .. "/" .. target end
      path = absolute(target)
   end
   return path
end



local function script_directory()
   return directory_of(resolve_links(absolute(arg[0])))
end



local bundle_loaded = false
local function load_bundle(root)
   if bundle_loaded then return end
   local bundle = root .. "/kladde.lua"
   if not is_file(bundle) then
      kpse.set_program_name("luatex")
      bundle = kpse.find_file("kladde.lua", "lua")
      if not bundle then fail("kladde.lua not found beside the CLI or in the TeX tree") end
   end
   dofile(bundle)
   bundle_loaded = true
end

local function extension_of(path)
   return (path:match("%.([^./]+)$") or ""):lower()
end




local function publish(source, destination)
   load_bundle(script_directory())
   local saved, err = require("kladde.fileutils").save_file(destination, read_file(source), true)
   if not saved then error(err, 0) end
end

local function front_matter_module(root)
   load_bundle(root)
   return require("kladde.front_matter")
end

local function unique(list)
   local result = {}
   local seen = {}
   for _, item in ipairs(list) do
      if not seen[item] then
         seen[item] = true
         result[#result + 1] = item
      end
   end
   return result
end

local function shell_output(command)
   local pipe = io.popen(command)
   local output = pipe:read("a")
   pipe:close()
   return (output:gsub("%s+$", ""))
end

return {
   texos = texos,
   fail = fail,
   shell_quote = shell_quote,
   hex = hex,
   directory_of = directory_of,
   absolute = absolute,
   is_file = is_file,
   is_directory = is_directory,
   read_file = read_file,
   write_file = write_file,
   update_file = update_file,
   link_file = link_file,
   remove_file = remove_file,
   make_directories = make_directories,
   resolve_links = resolve_links,
   script_directory = script_directory,
   load_bundle = load_bundle,
   extension_of = extension_of,
   publish = publish,
   front_matter_module = front_matter_module,
   unique = unique,
   shell_output = shell_output,
}
]], "@src/cli/system.tl"))(...)
end

package.preload["cli.templates"] = function(...)
	return assert(load([[



local lfs = require("lfs")



local cli_system = require("cli.system")
local absolute = cli_system.absolute
local fail = cli_system.fail
local front_matter_module = cli_system.front_matter_module
local is_directory = cli_system.is_directory
local is_file = cli_system.is_file
local read_file = cli_system.read_file
local cli_options = require("cli.options")
local apply_settings = cli_options.apply_settings
local is_template_name = cli_options.is_template_name



local function template_file(root, name)
   local local_copy = root .. "/templates/" .. name
   if is_file(local_copy) then return local_copy end
   kpse.set_program_name("luatex")
   local found = kpse.find_file(name, "tex")
   if found then return found end
   fail("built-in template not found: " .. name)
end

local TEMPLATES_VARIABLE = "KLADDE_TEMPLATES"




local function template_directories()
   local directories = {}
   for entry in (os.getenv(TEMPLATES_VARIABLE) or ""):gmatch("[^:]+") do directories[#directories + 1] = absolute(entry) end
   local config = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
   directories[#directories + 1] = absolute(config) .. "/kladde/templates"
   return directories
end



local function expand_variables(path)
   local missing = false
   local function value(name)
      local found = os.getenv(name)
      if not found or found == "" then
         missing = true
         return ""
      end
      return found
   end
   local expanded = path:gsub("%${([%w_]+)}", value):gsub("%$([%a_][%w_]*)", value)
   if missing then return nil end
   return expanded
end


local function search_directory(path, base)
   local recursive = path:match("//$") ~= nil
   path = path:gsub("/+$", "")
   if path:sub(1, 1) ~= "/" and path:sub(1, 1) ~= "~" then path = base .. "/" .. path end
   return absolute(path) .. (recursive and "//" or "")
end




local TEMPLATE_KEYS = {
   text = "file", handout = "file", slides = "file",
   texinputs = "directories", fonts = "directories", description = "text",
}

local template_folder



local apply_template_file
apply_template_file = function(options, root, directory)
   local file = directory .. "/template.yaml"
   local metadata, err, line, lines = front_matter_module(root).read(read_file(file))
   if not metadata then fail(("%s:%d: %s"):format(file, line, err)) end
   local settings = {}
   local parent
   local keys = {}
   for key in pairs(metadata) do keys[#keys + 1] = key end
   table.sort(keys)
   for _, key in ipairs(keys) do
      local setting = metadata[key]
      local kind = TEMPLATE_KEYS[key]
      if key == "extends" then
         if not (type(setting) == "string") or setting == "" then fail(file .. ": key extends expects a template name or folder") end
         parent = template_folder(setting, directory)
      elseif kind == "file" then
         if not (type(setting) == "string") then fail(("%s: key %s expects a .tex file or stix"):format(file, key)) end
         local path = expand_variables(setting)
         if not path then fail(("%s: key %s uses an unset environment variable: %s"):format(file, key, setting)) end
         if not options.template_files[key] then
            options.template_files[key] = path == "stix" and "stix" or search_directory(path, directory)
         end
      elseif kind == "directories" then
         if type(setting) == "boolean" then fail(("%s: key %s expects a folder or a list of folders"):format(file, key)) end
         local list = type(setting) == "string" and { setting } or setting
         local target = key == "fonts" and options.template_fonts or options.template_paths
         for _, entry in ipairs(list) do


            local path = expand_variables(entry)
            if path then target[#target + 1] = search_directory(path, directory) end
         end
      elseif key == "template" then
         fail(file .. ": a template cannot name another template; use extends")
      elseif kind ~= "text" then
         settings[key] = setting
      end
   end
   apply_settings(options, settings, directory, file, lines)
   return parent
end



template_folder = function(value, base)
   if is_template_name(value) then
      for _, candidate in ipairs(template_directories()) do
         if is_file(candidate .. "/" .. value .. "/template.yaml") then return candidate .. "/" .. value end
      end
      fail(("template %s not found; looked for %s/template.yaml in %s"):format(value, value,
      table.concat(template_directories(), ", ")))
   end
   local directory = search_directory(value, base or lfs.currentdir())
   if not is_file(directory .. "/template.yaml") then
      fail("expected stix, a .tex file or a template folder with a template.yaml: " .. directory)
   end
   return directory
end






local function apply_template(options, root)
   local value = options.template
   if not value or value == "stix" or value:match("%.tex$") then return end
   local directory = template_folder(value)
   options.template_name, options.template_dir = value, directory
   options.template_files, options.template_paths, options.template_fonts = {}, {}, {}
   local read = {}
   while directory do
      if read[directory] then fail("templates extend each other in a circle: " .. directory) end
      read[directory] = true
      directory = apply_template_file(options, root, directory)
   end
end


local function list_templates(root)
   local found = 0
   for _, directory in ipairs(template_directories()) do
      if is_directory(directory) then
         local names = {}
         for name in lfs.dir(directory) do
            if is_file(directory .. "/" .. name .. "/template.yaml") then names[#names + 1] = name end
         end
         table.sort(names)
         for _, name in ipairs(names) do
            local metadata = front_matter_module(root).read(read_file(directory .. "/" .. name .. "/template.yaml"))
            local description = metadata and metadata.description
            print(("%-20s %s"):format(name, type(description) == "string" and description or ""))
            found = found + 1
         end
      end
   end
   if found == 0 then
      io.stderr:write("No standard templates; add a folder with a template.yaml to " ..
      table.concat(template_directories(), " or ") .. "\n")
   end
   return 0
end

return {
   template_file = template_file,
   apply_template = apply_template,
   list_templates = list_templates,
}
]], "@src/cli/templates.tl"))(...)
end

assert(load([[









local lfs = require("lfs")


local cli_system = require("cli.system")
local absolute = cli_system.absolute
local fail = cli_system.fail
local is_file = cli_system.is_file
local make_directories = cli_system.make_directories
local publish = cli_system.publish
local read_file = cli_system.read_file
local resolve_links = cli_system.resolve_links
local script_directory = cli_system.script_directory
local shell_quote = cli_system.shell_quote
local texos = cli_system.texos
local unique = cli_system.unique
local update_file = cli_system.update_file
local cli_json = require("cli.json")
local json_line = cli_json.json_line
local cli_options = require("cli.options")
local DEFAULTS = cli_options.DEFAULTS
local QUIET_VARIABLE = cli_options.QUIET_VARIABLE
local apply_front_matter = cli_options.apply_front_matter
local check_argument_values = cli_options.check_argument_values
local drop_inapplicable = cli_options.drop_inapplicable
local parse_arguments = cli_options.parse_arguments
local validate = cli_options.validate
local cli_templates = require("cli.templates")
local apply_template = cli_templates.apply_template
local list_templates = cli_templates.list_templates
local cli_builds = require("cli.builds")
local MARKER = cli_builds.MARKER
local acquire_lock = cli_builds.acquire_lock
local build_directory = cli_builds.build_directory
local clean = cli_builds.clean
local clean_all = cli_builds.clean_all
local mark_used = cli_builds.mark_used
local prune = cli_builds.prune
local release_lock = cli_builds.release_lock
local cli_stage = require("cli.stage")
local lua_literal = cli_stage.lua_literal
local set_search_paths = cli_stage.set_search_paths
local stage = cli_stage.stage
local cli_log = require("cli.log")
local copy_log = cli_log.copy_log
local log_of = cli_log.log_of
local print_log_tail = cli_log.print_log_tail
local render_pages = cli_log.render_pages
local report_source_lines = cli_log.report_source_lines
local variant_name = cli_log.variant_name
local cli_inspect = require("cli.inspect")
local check = cli_inspect.check
local explain_log_command = cli_inspect.explain_log_command
local outline_command = cli_inspect.outline_command




local function prepare(arguments, root)
   local options = parse_arguments(arguments)
   if options.clean_all then return options end
   check_argument_values(options, require("kladde.settings"))
   apply_front_matter(options, root)
   apply_template(options, root)
   local fields = options
   for field, value in pairs(DEFAULTS) do
      if fields[field] == nil then fields[field] = value end
   end
   local formats = unique(options.formats or { "text" })
   local audiences = unique(options.audiences or { "student" })
   if options.variant then
      local format, audience = options.variant:match("^(%a+):(%a+)$")
      if not format then fail("--variant expects FORMAT:AUDIENCE") end
      options.format, options.instructor = format, audience == "instructor"
      drop_inapplicable(options)
   elseif #formats * #audiences > 1 then
      if options.output then fail("-o names one PDF; leave it out to build several formats or audiences") end
      if options.log_file then fail("--log-file names one log; leave it out to build several formats or audiences") end
      options.variants = {}
      for _, format in ipairs(formats) do
         for _, audience in ipairs(audiences) do
            options.variants[#options.variants + 1] = format .. ":" .. audience
         end
      end
      return options
   else
      options.format, options.instructor = formats[1], audiences[1] == "instructor"
   end
   validate(options)
   return options
end


local function latexmk_command(options)
   return {
      "latexmk", "-norc", "-lualatex", "-recorder",
      #options.bibliography_files > 0 and "-bibtex" or "-bibtex-",
      "-halt-on-error", "-file-line-error", "-no-shell-escape", "-synctex=1",
   }
end




local function forget_incomplete_run(build, source)
   local database = build .. "/document.fdb_latexmk"
   if is_file(database) and not read_file(database):find('"' .. source .. '"', 1, true) then
      os.remove(database)
   end
end

local function build_once(build, options)
   local variant = options.variant and (" (" .. options.variant:gsub(":", ", ") .. ")") or ""
   io.stderr:write("Compiling ", options.source:match("[^/]+$"), variant, "…\n")
   local command = {}
   for _, part in ipairs(latexmk_command(options)) do command[#command + 1] = shell_quote(part) end
   command[#command + 1] = "-interaction=nonstopmode"
   command[#command + 1] = "document.tex"

   local pipe = io.popen("cd " .. shell_quote(build) .. " && exec " .. table.concat(command, " ") .. " 2>&1")
   local log = assert(io.open(build .. "/build.log", "wb"))
   for line in pipe:lines() do
      log:write(line, "\n")
      if options.verbose then io.stderr:write(line, "\n") end
   end
   log:close()
   local _, _, exit_code = pipe:close()
   copy_log(build, options.log_file)
   if exit_code ~= 0 or not is_file(build .. "/document.pdf") then
      if not options.verbose then print_log_tail(build) end
      report_source_lines(build, options)
      if options.json then
         io.write(json_line("type", "result", "ok", false, "log", log_of(build), "variant", variant_name(options)))
      end
      io.stderr:write("kladde: LaTeX compilation failed\n")
      return 1
   end
   report_source_lines(build, options)
   publish(build .. "/document.pdf", options.output)
   if options.json then
      io.write(json_line("type", "result", "ok", true, "pdf", options.output, "variant", variant_name(options)))
   else
      print(options.output)
   end
   if options.png then render_pages(build, options) end
   return 0
end

local function perl_string(value)
   return "'" .. value:gsub("\\", "\\\\"):gsub("'", "\\'") .. "'"
end








local INVOCATION = "kladde-invocation.lua"




local function watch(build, options, arguments)
   local texlua = "texlua"
   local script = resolve_links(absolute(arg[0]))
   local function hook(...)
      local parts = { shell_quote(texlua), shell_quote(script) }
      for _, part in ipairs({ ... }) do parts[#parts + 1] = shell_quote(part) end
      return table.concat(parts, " ")
   end
   update_file(build .. "/" .. INVOCATION, "return " .. lua_literal({
      cwd = lfs.currentdir(), arguments = arguments, output = options.output,
      template = options.custom_template or "",
   }) .. "\n")
   update_file(build .. "/kladde.latexmkrc", table.concat({
      "$lualatex = " .. perl_string(hook("--hook-stage", build) .. " && lualatex %O %S") .. ";",
      "$success_cmd = " .. perl_string(hook("--hook-success", build, options.output, options.log_file)) .. ";",
      "$failure_cmd = " .. perl_string(hook("--hook-failure", build, options.log_file)) .. ";",
      "$sleep_time = 0.3;",
      "",
   }, "\n"))
   assert(lfs.chdir(build))
   local command = {}
   for _, part in ipairs(latexmk_command(options)) do command[#command + 1] = part end
   for _, part in ipairs({ "-r", "kladde.latexmkrc", "-pvc", "-view=none" }) do command[#command + 1] = part end
   if not options.verbose then command[#command + 1] = "-silent" end
   command[#command + 1] = "-interaction=nonstopmode"
   command[#command + 1] = "document.tex"
   io.stderr:write("Watching ", options.source, " (Ctrl-C to stop).\n")
   io.stderr:flush()
   local _, err = texos.exec(command)
   fail("could not start latexmk: " .. tostring(err))
end

local function run_hook(arguments)
   if arguments[1] == "--hook-stage" and arguments[2] then
      local build = arguments[2]
      local saved = dofile(build .. "/" .. INVOCATION)
      assert(lfs.chdir(saved.cwd))
      local root = script_directory()
      local options = prepare(saved.arguments, root)


      if options.output ~= saved.output or (options.custom_template or "") ~= saved.template then
         fail("the output PDF or the template changed; restart kladde --watch to use it")
      end
      stage(build, options, root)
      return 0
   end

   if arguments[2] then lfs.touch(arguments[2] .. "/" .. MARKER) end
   if arguments[1] == "--hook-success" and arguments[2] and arguments[3] then
      copy_log(arguments[2], arguments[4])
      publish(arguments[2] .. "/document.pdf", arguments[3])
      report_source_lines(arguments[2])
      print(arguments[3])
      return 0
   elseif arguments[1] == "--hook-failure" and arguments[2] then
      copy_log(arguments[2], arguments[3])
      print_log_tail(arguments[2])
      report_source_lines(arguments[2])
      io.stderr:write("kladde: LaTeX compilation failed; waiting for changes\n")
      return 0
   end
   fail("invalid hook call")
end



local function run_variants(arguments, options, root)
   local runs = {}
   local any_slides = false
   for _, variant in ipairs(options.variants) do
      local child = {}
      for _, argument in ipairs(arguments) do child[#child + 1] = argument end
      child[#child + 1] = "--variant"
      child[#child + 1] = variant


      texos.setenv(QUIET_VARIABLE, "1")
      prepare(child, root)
      any_slides = any_slides or variant:match("^slides:") ~= nil
      runs[#runs + 1] = child
   end
   if options.speaker_notes and not any_slides then fail("--speaker-notes requires a slides format") end
   if options.h1 and not any_slides then fail("--h1 requires a slides format") end

   local script = resolve_links(absolute(arg[0]))
   local commands = {}
   for index, child in ipairs(runs) do
      local parts = { "texlua", shell_quote(script) }
      for _, argument in ipairs(child) do parts[#parts + 1] = shell_quote(argument) end
      commands[index] = table.concat(parts, " ")
   end

   if options.watch then



      local script_lines = { "pids=", "trap 'trap - INT TERM; kill $pids 2>/dev/null' INT TERM" }
      for _, command in ipairs(commands) do
         script_lines[#script_lines + 1] = command .. " </dev/null & pids=\"$pids $!\""
      end
      script_lines[#script_lines + 1] = "wait"
      io.stderr:write(("Watching %d variants of %s (Ctrl-C to stop).\n"):format(#commands, options.source))
      io.stderr:flush()
      local _, err = texos.exec({ "sh", "-c", table.concat(script_lines, "\n") })
      fail("could not start the watches: " .. tostring(err))
   end



   local pipes = {}
   local messages = {}
   for index, command in ipairs(commands) do
      messages[index] = os.tmpname()
      pipes[index] = assert(io.popen(command .. " 2>" .. shell_quote(messages[index])))
   end
   local exit_code = 0
   for index, pipe in ipairs(pipes) do
      local output = pipe:read("a")
      local _, _, code = pipe:close()
      io.stderr:write(read_file(messages[index]) or "")
      os.remove(messages[index])
      io.write(output)
      io.stdout:flush()
      if code == 2 or (code ~= 0 and exit_code == 0) then exit_code = code end
   end
   return exit_code
end

local function main(arguments)
   if arguments[1] and arguments[1]:match("^%-%-hook%-") then
      return run_hook(arguments)
   end
   math.randomseed(os.time())
   local root = script_directory()
   if arguments[1] == "--templates" and #arguments == 1 then return list_templates(root) end
   if arguments[1] == "--check" then return check(arguments, root) end
   if arguments[1] == "--outline" then return outline_command(arguments, root) end
   if arguments[1] == "--explain-log" then return explain_log_command(arguments) end
   local options = prepare(arguments, root)
   if options.clean_all then return clean_all() end
   if options.variants then return run_variants(arguments, options, root) end
   if options.clean then return clean(options) end
   local build = build_directory(options)
   make_directories(build)

   acquire_lock(build, options.output)

   local ok, result = pcall(function()
      mark_used(build, options)
      prune(build, options.verbose)
      stage(build, options, root)
      set_search_paths(root, options)
      forget_incomplete_run(build, options.source)
      if options.watch then
         watch(build, options, arguments)
      end
      return build_once(build, options)
   end)
   release_lock(build)
   if not ok then error(result, 0) end
   return result
end

local ok, result = pcall(main, arg)
if not ok then
   io.stderr:write("kladde: ", tostring(result), "\n")
   os.exit(1)
end
os.exit(result)
]], "@src/cli/kladde-cli.tl"))(...)
