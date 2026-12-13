-- Kladde 0.6.0: Markdown-like fragments for LuaLaTeX.
-- Generated from src/kladde/*.tl by Teal 0.24.1 and scripts/bundle.lua.
-- Do not edit; change the Teal sources and run 'make teal-gen'.

package.preload["kladde.attributes"] = function(...)
	return assert(load([[

























local attributes = {}







attributes.visibility = { slides = true, script = true, instructor = true, student = true }
attributes.reserved_divs = { slides = true, script = true, instructor = true, student = true,
notes = true, footer = true, columns = true, column = true, figure = true, caption = true, }

local function unquote(value)
   local quote = value:sub(1, 1)
   if (quote == '"' or quote == "'") and value:sub(-1) == quote and #value >= 2 then
      return value:sub(2, -2)
   end
   return value
end



function attributes.parse(text)
   local result = { classes = {}, pairs = {} }
   local index = 1
   local found = false
   while true do
      local start = text:find("%S", index)
      if not start then break end
      local token_end
      local _, quote_at = text:find("^[%a][%w_-]*=[\"']", start)
      if quote_at then
         local quote = text:sub(quote_at, quote_at)
         local close = text:find(quote, quote_at + 1, true)
         if not close then return nil end
         token_end = close
      else
         token_end = (text:find("%s", start) or #text + 1) - 1
      end
      local token = text:sub(start, token_end)
      local prefix, name = token:match("^([#.])([%w][%w_:.-]*)$")
      local pair_key, value = token:match("^([%a][%w_-]*)=(.+)$")
      if prefix == "#" and not result.id then
         result.id = name
      elseif prefix == "." then
         result.classes[#result.classes + 1] = name
      elseif pair_key then
         value = unquote(value)
         if pair_key == "on" then
            result.overlay = value
         else
            result.pairs[#result.pairs + 1] = { pair_key, value }
         end
      else
         return nil
      end
      found = true
      index = token_end + 1
   end
   if not found then return nil end
   return result
end





function attributes.fence(text)
   if text == "" then return { classes = {}, pairs = {} } end
   if text:sub(1, 1) ~= "{" then return { classes = { text }, pairs = {} } end
   local parsed = attributes.parse(text:sub(2, -2))
   local result = { classes = {}, pairs = parsed and parsed.pairs or {},
id = parsed and parsed.id, overlay = parsed and parsed.overlay, }

   local unquoted = text:gsub('"[^"]*"', '""'):gsub("'[^']*'", "''")
   for class in unquoted:sub(2, -2):gmatch("%S+") do
      if class:match("^%.[%w_-]+$") then result.classes[#result.classes + 1] = class:sub(2) end
   end
   return result
end

local length_units = { em = true, ex = true, cm = true, mm = true, pt = true, ["in"] = true }


local function is_size(value)
   local unit = value:match("^%d*%.?%d+(%a*)$")
   if unit then return length_units[unit] == true end
   return value:match("^%d*%.?%d+%%$") ~= nil
end

local size_hint = "use a percentage (width=60%, height=60%) or a length in em, ex, cm, mm, pt or in"



function attributes.size(pairs_list)
   local size = {}
   for _, pair in ipairs(pairs_list) do
      local key, value = pair[1], pair[2]
      if key == "width" or key == "height" then
         if not is_size(value) then return nil, key .. "=" .. value .. " is not a size; " .. size_hint end
         if key == "width" then size.width = value else size.height = value end
      end
   end
   return size
end




function attributes.image_size(text)
   local parsed = attributes.parse(text)
   if not parsed then return nil, nil end
   if parsed.id or #parsed.classes > 0 or parsed.overlay then
      return nil, "image attributes {" .. text .. "}: only width= and height= are supported"
   end
   for _, pair in ipairs(parsed.pairs) do
      if pair[1] ~= "width" and pair[1] ~= "height" then
         return nil, "image attribute " .. pair[1] .. "= is not supported; only width= and height= are"
      end
   end
   local size, problem = attributes.size(parsed.pairs)
   if problem then return nil, "image attribute " .. problem end
   return size
end


function attributes.overlay(spec)
   if not spec or spec == "" then return "" end
   return "<" .. spec .. ">"
end

return attributes
]], "@src/kladde/attributes.tl"))(...)
end

package.preload["kladde.autolinks"] = function(...)
	return assert(load([[





















local autolinks = {}





function autolinks.match(source, position)
   local last = source:find(">", position + 1, true)
   if not last then return nil end
   local value = source:sub(position + 1, last - 1)
   if value:find("[%z\1-\32\127<>]") then return nil end
   local scheme = value:match("^([%a][%w+.-]*):")
   if scheme and #scheme >= 2 and #scheme <= 32 then
      return { destination = value, label = value, kind = "autolink", finish = last, label_end = position }
   end
   local localpart, domain = value:match("^([%w.!#$%%&'*+/=?^_`{|}~-]+)@([%w.-]+)$")
   if localpart and domain then
      local valid = true
      for part in (domain .. "."):gmatch("(.-)%.") do
         if #part == 0 or #part > 63 or not part:match("^[%w].*[%w]$") and not part:match("^[%w]$") then valid = false end
      end
      if valid then return { destination = "mailto:" .. value, label = value, kind = "email", finish = last, label_end = position } end
   end
   return nil
end

return autolinks
]], "@src/kladde/autolinks.tl"))(...)
end

package.preload["kladde.character_references"] = function(...)
	return assert(load([[



local character_references = {}

local REPLACEMENT = "\u{FFFD}"
local NAMES_FILE = "luaxml-namedentities"




local names
local function named(name)
   if not names then
      names = {}
      local found, path = pcall(function() return kpse.find_file(NAMES_FILE .. ".lua", "lua") end)
      path = found and path or package.searchpath(NAMES_FILE, package.path)
      if path then
         local loaded, result = pcall(dofile, path)
         if loaded and type(result) == "table" then names = result end
      end
   end
   return names[name]
end




local function character(code)
   if code == 9 or code == 10 or code == 12 or code == 13 then return " " end
   if code < 32 or code == 127 or (code >= 0xD800 and code <= 0xDFFF) or code > 0x10FFFF then
      return REPLACEMENT
   end
   return utf8.char(code)
end




function character_references.decode(body)
   local digits = body:match("^#(%d+)$")
   if digits and #digits <= 7 then return character(math.tointeger(tonumber(digits))) end
   digits = body:match("^#[xX](%x+)$")
   if digits and #digits <= 6 then return character(math.tointeger(tonumber(digits, 16))) end
   return body:match("^%a%w*$") and named(body)
end



function character_references.at(text, position)
   local body = text:match("^&(#?%w+);", position)
   local characters = body and character_references.decode(body)
   if characters then return characters, position + #body + 2 end
   return nil
end

return character_references
]], "@src/kladde/character_references.tl"))(...)
end

package.preload["kladde.comments"] = function(...)
	return assert(load([[

local spans = require("kladde.spans")
















local comments = {}




function comments.protect(source, find_fences)
   local prefix = "KLADDECOMMENT"
   while source:find(prefix, 1, true) do
      prefix = prefix .. "X"
   end
   local output, masked = {}, {}
   local tokens = {}
   local fences = {}
   local starts = {}
   local fence_source = source
   if source:find("```", 1, true) or source:find("~~~", 1, true) then
      local start = 1
      while start do
         starts[#starts + 1] = start
         local newline = source:find("\n", start, true)
         start = newline and newline + 1
      end
      fences = find_fences(fence_source)
   end
   local position, protected_position, line = 1, 1, 1
   while position <= #source do

      local fence = position == starts[line] and fences[line]
      local code_end = fence and ((starts[fence.last_line + 1] or (#source + 1)) - 1) or nil
      local literal_end
      if not code_end and source:sub(position, position) == "`" then
         code_end = spans.code_end(source, position)
         literal_end = position + spans.run_length(source, position) - 1
         local next_line = line + 1
         while code_end and starts[next_line] and starts[next_line] <= code_end do
            if fences[next_line] then
               code_end = nil
               break
            end
            next_line = next_line + 1
         end
      end
      if code_end then
         local code = source:sub(position, code_end)
         output[#output + 1] = code
         masked[#masked + 1] = code:gsub("[^\n]", " ")
         position = code_end + 1
      elseif source:sub(position, position + 3) == "<!--" then

         local closing = source:find("-->", position + 2, true)
         local ending = closing and closing + 2 or #source
         local original = source:sub(position, ending)
         local content = source:sub(position + 4, closing and math.max(closing, position + 4) - 1 or #source)
         local token = prefix .. tostring(#tokens + 1) .. "END"
         tokens[#tokens + 1] = {
            token = token,
            content = content,
            source_end = ending + 1,
            protected_position = protected_position,
            closed = closing ~= nil,
            original = original,
         }
         output[#output + 1] = token

         local blank = original:gsub("[^\r\n]", " ")
         masked[#masked + 1] = blank


         local comment_line = line + 1
         while starts[comment_line] and starts[comment_line] <= ending do
            if fences[comment_line] then
               fence_source = fence_source:sub(1, position - 1) .. blank .. fence_source:sub(ending + 1)
               fences = find_fences(fence_source)
               break
            end
            comment_line = comment_line + 1
         end
         position = ending + 1
      else
         local ending = literal_end or position
         local literal = source:sub(position, ending)
         output[#output + 1], masked[#masked + 1] = literal, literal
         position = ending + 1
      end
      while starts[line + 1] and starts[line + 1] <= position do line = line + 1 end
      protected_position = protected_position + #output[#output]
   end
   return table.concat(output), tokens, table.concat(masked), fences
end





function comments.line_numbers(source, protected, tokens)
   local numbers = {}
   local token_index, offset = 1, 0
   local source_line, scanned = 0, 1
   local line_start = 1
   while line_start do
      while tokens[token_index] and tokens[token_index].protected_position < line_start do
         local comment = tokens[token_index]
         offset = comment.source_end - comment.protected_position - #comment.token
         token_index = token_index + 1
      end
      local position = line_start + offset
      local newline = source:find("\n", scanned, true)
      while newline and newline < position do
         source_line = source_line + 1
         newline = source:find("\n", newline + 1, true)
      end
      scanned = position
      numbers[#numbers + 1] = source_line
      local next_newline = protected:find("\n", line_start, true)
      line_start = next_newline and next_newline + 1
   end
   return numbers
end


function comments.strip(text)
   return (text:gsub("KLADDECOMMENTX*%d+END", ""))
end


function comments.blank(text)
   return not comments.strip(text):find("%S")
end



function comments.starts_line(line)
   return line:match("^[ \t]*KLADDECOMMENTX*%d+END") ~= nil
end

function comments.restore(output, tokens)
   for _, comment in ipairs(tokens or {}) do
      local content = comment.content:gsub("\r\n", "\n"):gsub("\r", "\n")
      local parts = {}
      local position = 1
      while true do
         local start, finish = output:find(comment.token, position, true)
         if not start then break end
         parts[#parts + 1] = output:sub(position, start - 1)
         local cursor = finish + 1
         local spaces = output:match("^[ \t]*", cursor)
         cursor = cursor + #spaces


         local markers = {}
         while true do
            local marker = output:match("^\1[^\2]*\2", cursor)
            if not marker then break end
            markers[#markers + 1] = marker
            cursor = cursor + #marker
         end
         local newline = output:match("^\r?\n?", cursor)
         cursor = cursor + #newline


         parts[#parts + 1] = spaces .. "%" .. content:gsub("\n", "\n%%") .. (newline ~= "" and newline or "\n") ..
         table.concat(markers)
         position = cursor
      end
      parts[#parts + 1] = output:sub(position)
      output = table.concat(parts)
   end
   return output
end

return comments
]], "@src/kladde/comments.tl"))(...)
end

package.preload["kladde.core"] = function(...)
	return assert(load([[
local build = require("kladde.build")
local positions = require("kladde.positions")
local settings = require("kladde.settings")
local default_config = require("kladde.default_config")







local nodes = require("kladde.nodes")
local diagnostics = require("kladde.diagnostics")
local write_latex = require("kladde.write")
local lecture = require("kladde.lecture")
local fu = require("kladde.fileutils")
local layout = require("kladde.layout")
local md5 = require("md5")

















local core = {}







local function copy_table(value)
   if type(value) ~= "table" then
      return value
   end

   local copy = {}
   for k, v in pairs(value) do
      copy[k] = copy_table(v)
   end
   return copy
end

local function resolve_config(cfg)
   local config = copy_table(default_config)

   if cfg then
      for k, v in pairs(cfg) do
         config[k] = copy_table(v)
      end
   end



   local header = config.header
   if type(header) == "string" then
      local headings = {}
      for entry in (header .. ","):gmatch("(.-),") do
         local heading = entry:match("^%s*(.-)%s*$")
         if heading == "" then return nil, "header must be a comma-separated list of command names without empty entries" end
         headings[#headings + 1] = heading
      end
      config.header = headings
   end

   if config.profile ~= nil then
      local wrong = settings.converter_error("profile", config.profile)
      if wrong then return nil, wrong end
      local level = config.slide_level == nil and 2 or tonumber(config.slide_level)
      if not level or level % 1 ~= 0 or level < 1 or level > 6 then
         return nil, "slide-level must be an integer from 1 to 6"
      end
      config.slide_level = math.floor(level)
   elseif config.slide_level ~= nil then
      return nil, "slide-level requires a handout or slides profile"
   end

   if config.h1 ~= nil then
      if config.profile ~= "slides" then return nil, "h1 requires the slides profile" end
      local wrong = settings.converter_error("h1", config.h1)
      if wrong then return nil, wrong end
      if config.h1 == "section" then config.h1 = nil end
   end
   if config.subtitles ~= nil then
      local value = config.subtitles
      if value == "true" then value = true elseif value == "false" then value = false end
      if value ~= true and value ~= false then return nil, settings.converter_error("subtitles", value) end
      if value and config.profile ~= "slides" then return nil, "subtitles requires the slides profile" end
      config.subtitles = value or nil
   end
   if config.code ~= nil then
      local wrong = settings.converter_error("code", config.code)
      if wrong then return nil, wrong end
      if config.code == "verbatim" then config.code = nil end
   end
   if config.audience ~= nil then
      local wrong = settings.converter_error("audience", config.audience)
      if wrong then return nil, wrong end
   end

   return config
end

core.resolve_config = resolve_config
core.options = settings.converter



local parse = require("kladde.parse")
function core.parse(source, config, source_id)
   return parse(source, config or default_config, source_id)
end

function core.position(node)
   return positions.ranges[node]
end

function core.walk(document, visit, leave)
   nodes.walk(document, visit, leave)
end

function core.write(document, config)
   config = config or default_config
   if config.profile then document = lecture.structure(document, config) end
   return write_latex(document, config)
end

function core.get_output_path(input_path, cfg)
   local config, err = resolve_config(cfg)
   if not config then return nil, err end
   local path = fu.get_output_filename(input_path, config.save_dir)
   local variant = config.audience == "instructor"
   local suffix = config.profile and ("-" .. config.profile .. "-" .. config.slide_level) or ""
   if variant then suffix = suffix .. "-instructor" end
   if config.h1 then suffix = suffix .. "-h1-" .. config.h1 end
   if config.code then suffix = suffix .. "-" .. config.code end
   if config.subtitles then suffix = suffix .. "-subtitles" end
   return (path:gsub("%.tex$", suffix .. ".tex"))
end

local function sort_keys(left, right)
   local left_type = type(left)
   local right_type = type(right)

   if left_type == right_type then
      if left_type == "number" then
         return (left) < (right)
      end
      return tostring(left) < tostring(right)
   end

   return left_type < right_type
end

local function serialize_value(value)
   local value_type = type(value)

   if value_type == "table" then
      local entries = value
      local keys = {}
      for key in pairs(entries) do
         keys[#keys + 1] = key
      end

      table.sort(keys, sort_keys)

      local parts = { "{" }
      for _, key in ipairs(keys) do
         parts[#parts + 1] = serialize_value(key)
         parts[#parts + 1] = "="
         parts[#parts + 1] = serialize_value(entries[key])
         parts[#parts + 1] = ";"
      end
      parts[#parts + 1] = "}"
      return table.concat(parts)
   elseif value_type == "string" then
      return string.format("%q", value)
   elseif value_type == "number" or value_type == "boolean" then
      return tostring(value)
   end

   return string.format("%s:%s", value_type, tostring(value))
end

local function build_cache_key(source, content, config)
   local serialized = table.concat({

      build.fingerprint,
      serialize_value(source),
      serialize_value(content),
      serialize_value(config),
   }, "\n")

   return md5.sumhexa(serialized)
end












function core.map_path(output_path)
   return (output_path:gsub("%.tex$", "")) .. ".map"
end

local MAP_HEADER = "% kladde source map 3 "

local function format_map(source, map, offset, cache_key)
   local lines = { MAP_HEADER .. cache_key, "source " .. source }
   for _, pair in ipairs(map) do
      local kind = pair[3] == 1 and " p" or pair[3] == 2 and " f" or ""
      local range = pair[4] and (" %d %d %d"):format(pair[4], pair[5], pair[6]) or ""
      lines[#lines + 1] = (pair[1] + offset) .. " " .. pair[2] .. kind .. range
   end
   return table.concat(lines, "\n") .. "\n"
end





function core.read_map(fragment)
   local file = io.open(core.map_path(fragment), "r")
   if not file then return nil end
   local text = file:read("a")
   file:close()
   local header = text and text:match("^([^\r\n]+)")
   if header ~= "% kladde source map 1" then
      local key = header and header:match("^%% kladde source map [23] ([0-9a-f]+)$")
      if not key or fu.first_line(fragment) ~= "% cache:" .. key then return nil end
   end
   local map = { source = text:match("\nsource ([^\n]*)"), entries = {} }
   for row in text:gmatch("\n(%d+ [^\n]+)") do
      local tex_line, line, kind, column, end_line, end_column = row:match("^(%d+) (%d+) ?([pf]?) ?(%d*) ?(%d*) ?(%d*)$")
      if tex_line then
         map.entries[#map.entries + 1] = {
            tex = math.tointeger(tonumber(tex_line)), line = math.tointeger(tonumber(line)), kind = kind,
            column = math.tointeger(tonumber(column)) or 1,
            end_line = math.tointeger(tonumber(end_line)), end_column = math.tointeger(tonumber(end_column)),
         }
      end
   end
   return map
end


function core.report_layout()
   return layout.install()
end


function core.convert(input_path, cfg)
   local config, config_error = resolve_config(cfg)
   if not config then return nil, config_error end


   local created, directory_error = fu.create_directory(config.save_dir)
   if not created then
      return nil, directory_error
   end


   local output_path = core.get_output_path(input_path, config)

   local content, read_error = fu.read_file(input_path)
   if not content then
      return nil, read_error
   end

   if kpse and kpse.record_input_file then
      kpse.record_input_file(input_path)
   end

   local cache_key = build_cache_key(input_path, content, config)
   local tex_header = "% cache:" .. cache_key
   local map_path = core.map_path(output_path)



   if fu.first_line(output_path) == tex_header and fu.first_line(map_path) == MAP_HEADER .. cache_key then
      return output_path
   end

   local ok, ast = pcall(core.parse, content, config, input_path)
   if not ok then return nil, ast end
   for _, warning in ipairs(ast.warnings or {}) do
      local range = positions.ranges[warning]
      local line = range and range.start.line or warning.line
      local column = range and range.start.column or warning.column or 1
      local location = line and (input_path .. ":" .. line .. ":" .. column .. ": ") or ""
      io.stderr:write("kladde warning [" .. warning.category .. "] " .. location .. diagnostics.describe(warning) .. "\n")
   end
   local fragment, map = core.write(ast, config)
   if config.final_par then fragment = fragment .. "\n\\par\n" end


   fragment = tex_header .. "\n" .. fragment



   local success, err = fu.save_file(map_path, format_map(input_path, map, 1, cache_key))
   if success then
      success, err = fu.save_file(output_path, fragment)
   end
   if not success then
      return nil, err
   elseif config.verbose then
      print("\nFile processed and saved to " .. output_path)
   end
   return output_path
end

return core
]], "@src/kladde/core.tl"))(...)
end

package.preload["kladde.default_config"] = function(...)
	return assert(load([[


local Config = {}













































Config.header = {
   "section",
   "subsection",
   "subsubsection",
   "paragraph",
   "subparagraph",
}

Config.paren_citation = "parencite"
Config.citation = "cite"

Config.save_dir = "kladde"

return Config
]], "@src/kladde/default_config.tl"))(...)
end

package.preload["kladde.diagnostics"] = function(...)
	return assert(load([[

local spans = require("kladde.spans")


















local diagnostics = {}











local links = require("kladde.links")

local function source_position(source, position)
   local prefix = source:sub(1, position - 1)
   local _, newlines = prefix:gsub("\n", "")
   local last_newline = (prefix:match(".*()\n")) or 0
   return newlines + 1, position - last_newline
end

local function warning(source, position, fields)
   fields.line, fields.column = source_position(source, position)
   return fields
end

local function display_warnings(scanned, source, warnings)
   local position = 1
   while position <= #scanned do
      local dollar = spans.find_unescaped(scanned, "$$", position)
      local bracket = spans.find_unescaped(scanned, "\\[", position)
      local opening
      local closing_delimiter
      if dollar and (not bracket or dollar < bracket) then
         opening, closing_delimiter = dollar, "$$"
      elseif bracket then
         opening, closing_delimiter = bracket, "\\]"
      else
         break
      end

      local closing = spans.find_unescaped(scanned, closing_delimiter, opening + 2)
      if not closing then
         warnings[#warnings + 1] = warning(source, opening, {
            category = "math-delimiter",
            kind = "unclosed",
            delimiter = source:sub(opening, opening + 1),
         })
         break
      end
      position = closing + 2
   end
end


local find_environment = string.find

local function environment_warnings(scanned, source, warnings)
   local stack = {}
   local position = 1
   while true do
      local first, last, command, name = find_environment(scanned, "\\(begin)%s*{([^}]+)}", position)
      local end_first, end_last, end_command, end_name = find_environment(scanned, "\\(end)%s*{([^}]+)}", position)
      if end_first and (not first or end_first < first) then
         first, last, command, name = end_first, end_last, end_command, end_name
      end
      if not first then
         break
      end

      if command == "begin" then
         stack[#stack + 1] = { name = name, position = first }
      elseif #stack == 0 then
         warnings[#warnings + 1] = warning(source, first, {
            category = "latex-environment",
            kind = "unexpected-end",
            environment = name,
         })
      elseif stack[#stack].name == name then
         table.remove(stack)
      else
         local opened = table.remove(stack)
         warnings[#warnings + 1] = warning(source, opened.position, {
            category = "latex-environment",
            kind = "mismatched",
            environment = opened.name,
            expected_end = opened.name,
            actual_end = name,
         })
      end
      position = last + 1
   end

   for _, opened in ipairs(stack) do
      warnings[#warnings + 1] = warning(source, opened.position, {
         category = "latex-environment",
         kind = "unclosed",
         environment = opened.name,
      })
   end
end


function diagnostics.describe(issue)
   if issue.message then return issue.message end
   local subject = issue.identifier and ("footnote " .. issue.identifier) or
   issue.delimiter and ("delimiter " .. issue.delimiter) or ("environment " .. issue.environment)
   if issue.kind == "mismatched" then
      subject = subject .. " (expected \\end{" .. issue.expected_end .. "}, found \\end{" .. issue.actual_end .. "})"
   end
   local action = issue.kind == "duplicate" and "; first definition used" or "; kept literal"
   return issue.kind .. " " .. subject .. action
end

function diagnostics.collect(source)
   local warnings = {}
   local scanned = links.mask_destinations(source)
   display_warnings(scanned, source, warnings)
   environment_warnings(scanned, source, warnings)
   return warnings
end

return diagnostics
]], "@src/kladde/diagnostics.tl"))(...)
end

package.preload["kladde.divs"] = function(...)
	return assert(load([[
local positions = require("kladde.positions")
local nodes = require("kladde.nodes")
local attributes = require("kladde.attributes")














local divs = {}









































local annotations = { notes = "slide_note", footer = "slide_footer" }

local function append_block(output, node)
   local previous = output[#output]


   if node.type == "list" then
      local before = previous
      if before and before.type == "blank" then before = output[#output - 1] end
      if before and before.type == "list" and before.kind == node.kind and before.delimiter == node.delimiter then
         before.loose = before.loose or node.loose or before ~= previous
         local first, last = positions.blocks[before], positions.blocks[node]
         if first and last then
            local _, breaks = first.text:gsub("\n", "")
            first.text = first.text .. string.rep("\n", last.line - first.line - breaks) .. last.text
         end
         for _, item in ipairs(node.content) do before.content[#before.content + 1] = item end
         if before ~= previous then output[#output] = nil end
         return
      end
   end
   if previous and previous.type == "paragraph" and node.type == "paragraph" then
      local gap = previous.content:match("%s*$") .. node.content:match("^%s*")
      local _, newlines = gap:gsub("\n", "")
      if newlines < 2 then node.content = string.rep("\n", 2 - newlines) .. node.content end
   end
   output[#output + 1] = node
end


local function environment(attr)
   for _, class in ipairs(attr.classes) do
      if not attributes.reserved_divs[class] then return class end
   end
   return nil
end


local function visibility_class(attr)
   for _, class in ipairs(attr.classes) do
      if attributes.visibility[class] then return true end
   end
   return false
end

local function has_fence(blocks)
   for _, block in ipairs(blocks) do
      if block.type == "div_fence" or (block.type == "header" and block.attr and visibility_class(block.attr)) then return true end
   end
   return false
end

local function is_empty(blocks)
   for _, block in ipairs(blocks) do
      if not (block.type == "blank") then return false end
   end
   return true
end


local function has_code(blocks)
   for _, block in ipairs(blocks) do
      if block.type == "code" then return true end
      if block.type == "blockquote" and block.blocks and has_code(block.blocks) then return true end
      if block.type == "list" then
         for _, item in ipairs(block.content) do
            if item.blocks and has_code(item.blocks) then return true end
         end
      end
   end
   return false
end







function divs.select(
   ast,
   protected,
   config,
   source_id,
   warnings,
   nested)

   local slides = config and config.profile == "slides"
   local lecture = slides or (config and config.profile == "handout")
   local instructor = config and config.audience == "instructor"
   local enabled = { slides = slides == true, script = not slides,
instructor = instructor == true, student = not instructor, }
   local output = {}
   local stack = {}
   local current
   local function add(block)
      positions.blocks[block] = positions.blocks[current]
      output[#output + 1] = block
      return block
   end

   local function open(fence, div)
      div.type, div.blocks, div.closing = "div", {}, {}
      add(div)

      if div.kind == "columns" and not slides then positions.blocks[div] = nil end
      fence.div, fence.div_outer, output = div, output, div.blocks
      return div
   end

   local function enclosing_div()
      for index = #stack, 1, -1 do
         if stack[index].div then return stack[index].div end
      end
      return nil
   end
   local previous_fence_end
   local hidden_level

   local function warn(message, at_line, at_column)
      local warning = { category = "div-fence", message = message,
line = at_line, column = at_column, }
      warnings[#warnings + 1] = warning
   end



   local function fail(message, at_line)
      if config and config.collect_errors then
         local issue = { category = "div-fence", kind = "error", message = message,
line = at_line, column = 1, }
         warnings[#warnings + 1] = issue
         return
      end
      error((source_id or "Markdown") .. ":" .. at_line .. ": " .. message, 0)
   end


   local function select_children(block)
      if block.type == "blockquote" and block.blocks then
         block.blocks = divs.select(block.blocks, "\n" .. block.content, config, source_id, warnings, true)
      elseif block.type == "list" then
         local items = {}
         for _, item in ipairs(block.content) do
            local keep = true
            if item.blocks then
               local fenced = has_fence(item.blocks)
               item.blocks = divs.select(item.blocks, "\n" .. item.content, config, source_id, warnings, true)
               keep = not (fenced and is_empty(item.blocks))
            end
            if keep then items[#items + 1] = item end
         end
         block.content = items
         return #items > 0
      end
      return true
   end

   for _, block in ipairs(ast) do
      local parent = stack[#stack]
      if block.type ~= "div_fence" then
         if block.type == "header" and (not hidden_level or block.level <= hidden_level) then
            hidden_level = nil
            for _, class in ipairs(block.attr and block.attr.classes or {}) do
               if enabled[class] == false then hidden_level = block.level end
            end
         end
         if not hidden_level and (not parent or (parent.visible and not parent.annotation)) and select_children(block) then


            local div = lecture and enclosing_div()
            if div and ((block.type == "header" and not block.indented and block.level <= config.slide_level) or
               block.type == "slide_break") then
               fail((block.type == "slide_break" and "a slide break" or "a slide heading") ..
               " cannot be inside ::: " .. (div.name or div.kind) .. "; close the div first", positions.line(block) or 1)
            end
            append_block(output, block)
         end
      else
         local node = block
         current = node
         if parent and parent.visible and parent.annotation then
            local chunks = parent.annotation.chunks
            chunks[#chunks + 1] = protected:sub(previous_fence_end, node.position - 1)
         end
         previous_fence_end = node.ending
         if node.attributes == "" then
            if not parent then
               fail("unexpected div closing fence", node.line)
               goto continue
            end
            if parent.length ~= node.length then
               warn("expected " .. parent.length .. " closing colons, found " .. node.length, node.line, node.column)
            end
            stack[#stack] = nil
            hidden_level = parent.outer_hidden_level
            local div = parent.div
            if div then
               if div.kind == "columns" then
                  if #parent.columns < 2 then fail("columns needs at least two visible column blocks", parent.line) end

                  if slides then
                     for _, column in ipairs(parent.columns) do column.count = #parent.columns end
                  end
               end

               if div.kind ~= "caption" and (div.kind ~= "columns" or slides) then
                  positions.blocks[div.closing] = positions.blocks[node]
               end
               output = parent.div_outer
            end
            if parent.note then
               positions.block(parent.note, parent.line, protected:sub(parent.position, node.ending - 1))
               output = parent.outer_output

               if is_empty(parent.note.blocks) then output[#output] = nil end
               if has_code(parent.note.blocks) then
                  warn("code in notes is not supported; written as \\texttt", parent.line, parent.column)
               end
            end
            if lecture and parent.visible and parent.annotation and parent.annotation.owner == parent then
               local title = table.concat(parent.annotation.chunks):match("^%s*(.-)%s*$")
               if title ~= "" then
                  local footer = { type = "slide_footer", title = title }
                  positions.block(footer, parent.line, protected:sub(parent.position, node.ending - 1))
                  output[#output + 1] = footer
               end
            end
         else
            if parent and node.length <= parent.length then
               warn("inner div fence should be longer than its enclosing fence", node.line, node.column)
            end
            node.annotation = parent and parent.annotation
            node.in_note = parent and (parent.in_note or parent.note ~= nil)
            node.outer_hidden_level = hidden_level
            node.visible = not hidden_level and (not parent or parent.visible)
            hidden_level = nil
            for _, class in ipairs(node.attr.classes) do
               if enabled[class] == false then node.visible = false end

               if nested and lecture and annotations[class] then
                  fail(class .. " divs belong at the top level, not in a list or quote", node.line)
               end
               if annotations[class] and node.in_note then
                  fail(class .. " divs cannot be inside notes", node.line)
               end
               if annotations[class] and not node.annotation then
                  node.annotation = { kind = annotations[class], chunks = {}, owner = node }
               end
            end


            if node.annotation and node.annotation.owner == node and node.annotation.kind == "slide_note" and
               lecture and node.visible then
               node.annotation = nil
               node.note = { type = "slide_note", blocks = {} }
               add(node.note)
               node.outer_output, output = output, node.note.blocks
            end
            if node.visible and not node.annotation then
               for _, class in ipairs(node.attr.classes) do
                  if class == "columns" then
                     node.layout, node.columns = class, {}
                     open(node, { kind = "columns", arguments = node.arguments })
                  elseif class == "column" then
                     if not parent or not parent.columns then
                        fail("column requires columns", node.line)
                     else
                        node.layout = class
                        table.insert(parent.columns, open(node, { kind = "column", arguments = node.arguments }))
                     end
                  elseif class == "figure" then
                     node.layout = class
                     local size, problem = attributes.size(node.attr.pairs)
                     if problem then fail("figure " .. problem, node.line) end
                     open(node, { kind = "figure", width = size and size.width, height = size and size.height })
                  elseif class == "caption" then
                     if not parent or parent.layout ~= "figure" or parent.caption then
                        fail("expected one caption in figure", node.line)
                     else
                        parent.caption, parent.div.caption = true, true
                        open(node, { kind = "caption" })

                        node.visible = not slides
                     end
                  end
               end
               local name = nil
               if not node.layout then name = environment(node.attr) end
               if name then
                  node.layout, node.environment = "environment", name
                  local arguments, title = node.arguments, nil


                  if arguments ~= "" and not arguments:match("^[%[{]") then
                     arguments, title = "", arguments
                  end
                  open(node, { kind = "environment", name = name, overlay = slides and node.attr.overlay or nil,
arguments = arguments, title = title, })
               elseif node.arguments ~= "" and node.layout ~= "columns" and node.layout ~= "column" then
                  warn("arguments after a div that is no LaTeX environment are ignored", node.line, node.column)
               end
            end
            stack[#stack + 1] = node
         end
      end
      ::continue::
   end
   for index = #stack, 1, -1 do
      fail("unclosed div fence (" .. stack[index].attributes .. ")", stack[index].line)
      if not (config and config.collect_errors) then break end
   end
   return output
end

return divs
]], "@src/kladde/divs.tl"))(...)
end

package.preload["kladde.emphasis"] = function(...)
	return assert(load([[
local nodes = require("kladde.nodes")
local positions = require("kladde.positions")
local placeholders = require("kladde.tokens")
local boundaries = require("kladde.punctuation")

local emphasis = {}


local function classify(source, index)
   if index < 1 or index > #source then return true, false end

   local char = source:sub(index, index)
   if placeholders.markers:find(char, 1, true) then return false, true end
   local first = utf8.offset(source, 0, index)
   if char:byte() < 128 then
      local n = char:byte()
      return n == 32 or (n >= 9 and n <= 13), n >= 33 and n <= 126 and not char:match("%w")
   end
   local ok, n = pcall(utf8.codepoint, source, first)
   if not ok then return false, false end
   if n == 160 or n == 5760 or (n >= 8192 and n <= 8202) or n == 8239 or n == 8287 or n == 12288 then
      return true, false
   end
   local low, high = 0, #boundaries + 1
   while low + 1 < high do
      local mid = (low + high) // 2
      if boundaries[mid] <= n then low = mid else high = mid end
   end
   return false, low % 2 == 1
end

local function flanking(source, first, last, marker)
   local ls, lp = classify(source, first - 1)
   local rs, rp = classify(source, last + 1)
   local opens = not rs and (not rp or ls or lp)
   local closes = not ls and (not lp or rs or rp)
   if marker == "_" then return opens and (not closes or lp), closes and (not opens or rp) end
   return opens, closes
end











local function compatible(op, marker, length, opens)
   if op.marker ~= marker then return false end

   return marker == "~" or not (op.closes or opens) or (op.original + length) % 3 ~= 0 or
   (op.original % 3 == 0 and length % 3 == 0)
end











local function literal(marker, first, size)
   local node = nodes.text(marker:rep(size))
   positions.offsets[node] = { first = first, last = first + size - 1 }
   return node
end




function emphasis.resolve(source, input)
   local runs = {}
   local out = {}
   local stack = {}
   local bottom = {}
   for _, node in ipairs(input) do
      local marker = ""
      if node.type == "text" then marker = node.content:sub(1, 1) end
      if marker ~= "*" and marker ~= "_" and not (node.type == "text" and node.content == "~~") then
         out[#out + 1] = node
      else
         local span = positions.offsets[node]
         local first, last = span.first, span.last
         local length = last - first + 1
         local opens, closes = flanking(source, first, last, marker)
         local run = { node = node, marker = marker, length = length, used = false }
         if opens and length >= 2 then runs[#runs + 1] = run end


         local key = marker .. tostring(opens) .. tostring(length % 3)
         while closes and first <= last do
            local i = #stack
            while i > 0 and stack[i].first > (bottom[key] or 0) do
               if stack[i].index < #out and compatible(stack[i], marker, length, opens) then break end
               i = i - 1
            end
            if i == 0 or stack[i].first <= (bottom[key] or 0) then
               bottom[key] = span.first - 1
               break
            end
            local op = stack[i]
            op.run.used, run.used = true, true
            local width = op.remaining >= 2 and first < last and 2 or 1
            local children = {}
            for j = op.index + 1, #out do
               children[#children + 1] = out[j]
               out[j] = nil
            end
            op.remaining = op.remaining - width
            for j = #stack, i + 1, -1 do stack[j] = nil end
            if op.remaining == 0 then
               stack[i] = nil
               out[op.index] = nil
            elseif first + width > last then

               out[op.index] = literal(marker, op.first, op.remaining)
            end
            local wrapped
            if marker == "~" then wrapped = nodes.strikethrough(children)
            elseif width == 2 then wrapped = nodes.bold(children)
            else wrapped = nodes.italic(children) end
            first = first + width
            positions.offsets[wrapped] = { first = op.first + op.remaining, last = first - 1 }
            out[#out + 1] = wrapped
         end
         if first <= last then
            local remaining = last - first + 1
            out[#out + 1] = first == span.first and node or literal(marker, first, remaining)
            if opens then
               stack[#stack + 1] = { marker = marker, original = length, remaining = remaining,
closes = closes, index = #out, first = first, run = run, }
            end
         end
      end
   end
   local unmatched = {}
   for _, run in ipairs(runs) do
      if not run.used and run.marker ~= "~" then unmatched[#unmatched + 1] = run.node end
   end
   return out, unmatched
end

return emphasis
]], "@src/kladde/emphasis.tl"))(...)
end

package.preload["kladde.fileutils"] = function(...)
	return assert(load([[
local lfs = require("lfs")
local md5 = require("md5")

local fileutils = {}





fileutils.path_separator = package.config:sub(1, 1)

local function is_windows_absolute_path(path)
   return path:match("^%a:[/\\]") ~= nil
end

local function is_absolute_path(path)
   return path:sub(1, 1) == "/" or is_windows_absolute_path(path)
end

local function join_path(base, part)
   if base == "" then
      return part
   end
   return base .. fileutils.path_separator .. part
end


function fileutils.read_file(path)
   local file = io.open(path, "r")
   if not file then
      return nil, "Unable to open file: " .. path
   end
   local content = file:read("*a")
   file:close()
   return content
end





local STALE_SECONDS = 3600

local function remove_stale_stages(parent, now)
   local folder = parent == "" and "." or parent
   if lfs.attributes(folder, "mode") ~= "directory" then return end
   local stale = {}
   for name in lfs.dir(folder) do
      local stamp = math.tointeger(tonumber(name:match("^%.?kladde%-tmp%-(%d+)%-%d+$")))
      if stamp and stamp < now - STALE_SECONDS then stale[#stale + 1] = parent .. name end
   end
   for _, stage in ipairs(stale) do
      os.remove(join_path(stage, "output"))
      lfs.rmdir(stage)
   end
end








function fileutils.save_file(path, content, hidden)
   local message = "Unable to write file: " .. path
   local parent = path:match("^(.*[/\\])") or ""
   local stamp, attempt = os.time(), 0
   remove_stale_stages(parent, stamp)
   local stage
   while true do
      attempt = attempt + 1
      stage = parent .. (hidden and ".kladde-tmp-%d-%d" or "kladde-tmp-%d-%d"):format(stamp, attempt)
      local created, problem = lfs.mkdir(stage)
      if created then break end
      if not lfs.symlinkattributes(stage, "mode") then return nil, message .. ": " .. problem end
   end
   local temporary = join_path(stage, "output")
   local file, problem = io.open(temporary, "wb")
   if file then
      local written, write_error = file:write(content)
      local closed, close_error = file:close()
      if not written then
         problem = write_error
      elseif not closed then
         problem = close_error
      else
         local published
         published, problem = os.rename(temporary, path)


         if not published and fileutils.path_separator == "\\" and lfs.symlinkattributes(path, "mode") == "file" then
            local removed
            removed, problem = os.remove(path)
            if removed then published, problem = os.rename(temporary, path) end
         end
         if published then
            lfs.rmdir(stage)
            return true
         end
      end
   end
   os.remove(temporary)
   lfs.rmdir(stage)
   return nil, message .. ": " .. tostring(problem)
end


function fileutils.create_directory(path)
   if path == nil or path == "" then
      return nil, "Unable to create directory: empty path"
   end

   local current = ""
   if is_absolute_path(path) then
      current = path:sub(1, 1)
   end

   for part in path:gmatch("[^/\\]+") do
      current = join_path(current, part)

      local mode = lfs.attributes(current, "mode")
      if mode == nil then
         local ok, err = lfs.mkdir(current)
         if not ok and lfs.attributes(current, "mode") ~= "directory" then
            return nil, "Unable to create directory '" .. current .. "': " .. tostring(err)
         end
      elseif mode ~= "directory" then
         return nil, "Unable to create directory '" .. current .. "': path exists and is not a directory"
      end
   end

   return true
end


function fileutils.get_output_filename(input_path, out_dir)
   local _, name_with_ext = string.match(input_path, "(.-)([^\\/]-%.?([^%.\\/]*))$")
   local name = name_with_ext:match("(.+)%..+$")
   local md5_hash = md5.sumhexa(input_path)
   return out_dir .. "/" .. (name or name_with_ext) .. "_" .. md5_hash .. ".tex"
end


function fileutils.first_line(path)
   local file = io.open(path, "r")
   if not file then return nil end
   local line = file:read("*l")
   file:close()
   return line
end

return fileutils
]], "@src/kladde/fileutils.tl"))(...)
end

package.preload["kladde.footnotes"] = function(...)
	return assert(load([[

local nodes = require("kladde.nodes")
local links = require("kladde.links")
local placeholders = require("kladde.tokens")




















local footnotes = {}




local function literal(source)
   local result = {}
   for character in source:gmatch(".") do
      result[#result + 1] = nodes.literal(character)
   end
   return result
end


local function footnote_warning(kind, identifier, position)
   return { category = "footnote", kind = kind, identifier = identifier, position = position }
end


function footnotes.protect(
   source,
   resolve,
   parse_content,
   disabled)

   local prefix = placeholders.prefix(source, "F")
   local output = {}
   local tokens = {}
   local warnings = {}
   local function add(node, first, last)
      local token = placeholders.make(prefix, #tokens + 1)
      tokens[#tokens + 1] = { token = token, node = node, source_start = first, source_end = last }
      output[#output + 1] = token
   end
   local index = 1
   while index <= #source do
      local last = links.protected_end(source, index)
      local link = not last and links.match(source, index)
      local identifier, content
      local finish
      if not last and not link then
         identifier = source:match("^%[%^([^%[%]%s]+)%]", index)
         if identifier then finish = index + #identifier + 2 end
         if source:sub(index, index + 1) == "^[" then
            finish = links.closing_bracket(source, index + 1)
            if finish then content = source:sub(index + 2, finish - 1) end
         end
      end
      if finish then
         local node
         local kind
         if disabled then kind = "nested-or-restricted"
         elseif identifier then
            node = resolve and resolve(identifier)
            if not node then kind = "undefined" end
         else
            local parsed, inner_warnings = parse_content(content, index + 2)
            for _, warning in ipairs(inner_warnings) do warnings[#warnings + 1] = warning end
            local footnote = nodes.footnote(parsed)
            footnote.inline = true
            node = footnote
         end
         if not node then
            node = nodes.other(literal(source:sub(index, finish)))
            warnings[#warnings + 1] = footnote_warning(kind, identifier or "inline", index)
         end
         add(node, index, finish)
         index = finish + 1
      elseif last or link then
         local ending = last or link.finish
         output[#output + 1], index = source:sub(index, ending), ending + 1
      elseif source:sub(index, index + 1) == "^[" then

         add(nodes.literal("^"), index, index)
         warnings[#warnings + 1] = footnote_warning("unclosed", "inline", index)
         index = index + 1
      elseif source:sub(index, index + 1) == "[^" then
         output[#output + 1] = "["
         add(nodes.literal("^"), index + 1, index + 1)
         warnings[#warnings + 1] = footnote_warning("unclosed", "reference", index)
         index = index + 2
      else
         output[#output + 1], index = source:sub(index, index), index + 1
      end
   end
   return table.concat(output), tokens, warnings
end

return footnotes
]], "@src/kladde/footnotes.tl"))(...)
end

package.preload["kladde.front_matter"] = function(...)
	return assert(load([=[
















local front_matter = {}










local KEY = "^([%a_][%w_-]*):(.*)$"

local function trim(text)
   return (text:match("^%s*(.-)%s*$"))
end

local function quote_end(text, start)
   local quote = text:sub(start, start)
   local position = start + 1
   while position <= #text do
      local character = text:sub(position, position)
      if character == "\\" and quote == '"' then
         position = position + 1
      elseif character == quote then
         if quote ~= "'" or text:sub(position + 1, position + 1) ~= "'" then return position end
         position = position + 1
      end
      position = position + 1
   end
   return nil
end

local function empty_or_comment(text)
   return text:match("^%s*$") ~= nil or text:match("^%s+#") ~= nil
end


local function scalar(text)
   text = trim(text)
   local quote = text:sub(1, 1)
   if quote == '"' or quote == "'" then
      local ending = quote_end(text, 1)
      if not ending then return nil, "unclosed quoted value" end
      if not empty_or_comment(text:sub(ending + 1)) then return nil, "unexpected text after quoted value" end
      local inner = text:sub(2, ending - 1)
      if quote == "'" then return (inner:gsub("''", "'")) end
      return (inner:gsub('\\(.)', { ['"'] = '"', ["\\"] = "\\", n = "\n", t = "\t" }))
   end
   text = text:gsub("%s+#.*$", "")
   local lower = text:lower()
   if lower == "true" or lower == "yes" then return true end
   if lower == "false" or lower == "no" then return false end
   return text
end


local function flow_list(text)
   local items = {}
   local start = 2
   while true do
      local first = text:find("%S", start)
      local quote = first and text:sub(first, first)
      local scan = start
      if quote == '"' or quote == "'" then
         local ending = quote_end(text, first)
         if not ending then return nil, "unclosed quoted value" end
         scan = ending + 1
      end
      local boundary = text:find("[,%]]", scan)
      if not boundary then return nil, "unclosed list" end
      local closing = text:sub(boundary, boundary) == "]"
      local item = text:sub(start, boundary - 1)
      if not closing or #items > 0 or trim(item) ~= "" then
         local value, problem = scalar(item)
         if problem then return nil, problem end
         items[#items + 1] = tostring(value)
      end
      if closing then
         if not empty_or_comment(text:sub(boundary + 1)) then return nil, "unexpected text after list" end
         return items
      end
      start = boundary + 1
   end
end

local function is_fence(line, closing)
   local text = line:gsub("%s+$", "")
   return text == "---" or (closing and text == "...")
end


local function entries(lines, first, last)
   local metadata = {}
   local key_lines = {}
   local list_key
   for index = first, last do
      local line = lines[index]
      local text = trim(line)
      local function fail(message)
         return nil, message, index
      end
      if text == "" or text:sub(1, 1) == "#" then

      elseif line:match("^%s+%-%s") or line:match("^%-%s") then
         if not list_key then return fail("list item without a key above it") end
         local items = metadata[list_key]
         local value, problem = scalar(text:match("^%-%s+(.*)$"))
         if problem then return fail(problem .. " for " .. list_key) end
         items[#items + 1] = tostring(value)
      else
         local key, rest = line:match(KEY)
         if not key then return fail("expected key: value, got " .. text) end
         if metadata[key] ~= nil then return fail("duplicate key " .. key) end
         key_lines[key] = index
         rest = trim(rest)
         list_key = nil
         if rest == "" then

            metadata[key] = {}
            list_key = key
         else
            local value
            local problem
            if rest:sub(1, 1) == "[" then
               value, problem = flow_list(rest)
            else
               value, problem = scalar(rest)
            end
            if problem then return fail(problem .. " for " .. key) end
            metadata[key] = value
         end
      end
   end
   for key, value in pairs(metadata) do
      if type(value) == "table" and #value == 0 then metadata[key] = "" end
   end
   return metadata, nil, nil, key_lines
end

local function split_lines(text)
   local lines = {}
   for line in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
   return lines
end

function front_matter.read(text)
   local lines = split_lines((text:gsub("\r\n", "\n")))
   return entries(lines, 1, #lines)
end

function front_matter.split(source)
   local lines = split_lines(source)
   if not lines[1] or not is_fence(lines[1], false) then return nil, source end

   local closing
   for index = 2, #lines do
      if is_fence(lines[index], true) then
         closing = index
         break
      end
   end
   if not closing then return nil, source end
   local first_entry
   for index = 2, closing - 1 do
      local text = trim(lines[index])
      if text ~= "" and text:sub(1, 1) ~= "#" then
         first_entry = lines[index]
         break
      end
   end
   if not first_entry or not first_entry:match(KEY) then return nil, source end

   local metadata, err, line, key_lines = entries(lines, 2, closing - 1)
   if not metadata then return nil, source, err, line end

   local body = {}
   for index = 1, #lines do body[index] = index <= closing and "" or lines[index] end
   return metadata, table.concat(body, "\n"), nil, nil, key_lines
end

return front_matter
]=], "@src/kladde/front_matter.tl"))(...)
end

package.preload["kladde.inline_tokens"] = function(...)
	return assert(load([[
local nodes = require("kladde.nodes")
local tokens = require("kladde.tokens")
local positions = require("kladde.positions")












local inline_tokens = {}





function inline_tokens.locator(text, group, locate)
   if not locate or #group == 0 then return locate end
   local widths = {}
   for _, token in ipairs(group) do
      widths[token.token] = token.source_end - token.source_start + 1
      local node = token.node
      local first = token.source_start
      positions.locate(node, first, token.source_end, locate)
      if node.type == "link" and node.kind ~= "inline" and node.content[1] then
         local label = node.content[1]
         positions.locate(label, first + 1, first + #label.content, locate)
      elseif node.type == "other" then

         for _, child in ipairs(node.content) do
            local length = #(nodes.content(child))
            positions.locate(child, first, first + length - 1, locate)
            first = first + length
         end
      end
   end
   return positions.remap(text, tokens.pattern, widths, locate)
end




function inline_tokens.expand(list, group, any_leaf)
   if #group == 0 then return list end
   local replacements = {}
   for _, token in ipairs(group) do replacements[token.token] = token.node end
   local result = {}
   for _, node in ipairs(list) do
      local content = nodes.content(node)
      if type(content) == "string" and (any_leaf or node.type == "text") then
         local text = content
         local first = 1
         local function append(last)
            if last < first then return end
            if first == 1 and last == #text then
               result[#result + 1] = node
               return
            end
            local part = {}
            for key, value in pairs(node) do part[key] = value end
            part.content = text:sub(first, last)
            positions.slice(node, part, first, last)
            result[#result + 1] = part
         end
         for at, token, after in text:gmatch("()(" .. tokens.pattern .. ")()") do
            local replacement = replacements[token]
            if replacement then
               append((at) - 1)
               first = after
               result[#result + 1] = replacement
            end
         end
         append(#text)
      else
         local inner = nodes.inline_content(node)
         if inner then nodes.refill(inner, inline_tokens.expand(inner, group, any_leaf)) end
         result[#result + 1] = node
      end
   end
   return result
end

return inline_tokens
]], "@src/kladde/inline_tokens.tl"))(...)
end

package.preload["kladde.layout"] = function(...)
	return assert(load([[











local layout = {}


local function report(kind, incident, detail, first, last)
   local line = (first and first > 0) and first or tex.inputlineno
   local what
   if incident == "overfull" then
      what = string.format("Overfull \\%s (%.1fpt too %s)", kind, detail / 65536, kind == "hbox" and "wide" or "high")
   else
      what = string.format("%s \\%s (badness %d)", incident:sub(1, 1):upper() .. incident:sub(2), kind, detail)
   end
   local where = (last and last > 0) and (" in paragraph at lines " .. first .. "--" .. last) or
   (" detected at line " .. line)
   texio.write_nl("log", what .. where)
   if incident == "overfull" then
      texio.write_nl("log", "kladde-layout: " .. status.filename .. ":" .. line .. ": " .. what)
   end
   texio.write_nl("log", "")
end



function layout.install()
   if not luatexbase then return false end
   local ok = pcall(function()
      luatexbase.add_to_callback("hpack_quality", function(...)
         local incident, detail, _, first, last = ...
         report("hbox", incident, detail, first, last)
         return nil
      end, "kladde layout")
   end)
   if not ok then return false end
   return (pcall(function()
      luatexbase.add_to_callback("vpack_quality", function(...)
         local incident, detail, _, first = ...
         report("vbox", incident, detail, first)
         return nil
      end, "kladde layout")
   end))
end

return layout
]], "@src/kladde/layout.tl"))(...)
end

package.preload["kladde.lecture"] = function(...)
	return assert(load([[
local positions = require("kladde.positions")
local nodes = require("kladde.nodes")
local comments = require("kladde.comments")







local lecture = {}

local function slide_paragraph()
   return { type = "slide_paragraph" }
end

local function slide_pause()
   return { type = "slide_pause" }
end



local function is_whitespace(node)
   if node.type == "blank" then return true end
   if node.type == "paragraph" then
      for _, inline in ipairs(node.content) do
         if not (inline.type == "text") or not comments.blank(inline.content) then return false end
      end
      return true
   end
   return false
end



local function frame_command(content)
   local name = content:match("^\\([%a@]+)%*?")
   return name ~= nil and name:sub(-5) == "frame" and name ~= "frame"
end



local function builds_frames(node)
   if node.type == "latex" then
      return node.content:match("^%s*\\begin%s*{frame}") ~= nil
   end
   if not (node.type == "paragraph") then return false end
   local found = false
   for _, inline in ipairs(node.content) do
      if inline.type == "latex_cmd" and frame_command(inline.content) then
         found = true
      elseif not (inline.type == "text" and comments.blank(inline.content)) then
         return false
      end
   end
   return found
end

function lecture.structure(ast, config)
   local output = { comments = ast.comments }
   local body = {}
   local title = nil
   local subtitle = nil
   local subtitle_id = nil


   local frame_attr = nil
   local has_content, pending_pause = false, false

   local footer = nil
   local frame_range
   local function include(node)
      local range = positions.ranges[node]
      if range then
         frame_range = { start = frame_range and frame_range.start or range.start, finish = range.finish }
      end
   end
   local notes = {}
   local section_only = false
   local handout = config.profile == "handout"
   local function finish()
      if handout then
         if (title or has_content) and (footer or #notes > 0) then
            local annotations = { type = "lecture_annotations", footer = footer, notes = notes }
            output[#output + 1] = annotations
         end
      elseif title or has_content then
         local frame = { type = "slide_frame", content = body, title = title, attr = frame_attr,
subtitle = subtitle, subtitle_id = subtitle_id, footer = footer, notes = notes, }
         positions.set(frame, frame_range)
         output[#output + 1] = frame
      end
      frame_range = nil
      body, title, frame_attr, footer, notes = {}, nil, nil, nil, {}
      subtitle, subtitle_id = nil, nil
      has_content, pending_pause, section_only = false, false, false
   end




   local add_content
   local function div_content(div)
      local children = div.content
      div.content = {}
      for _, child in ipairs(children) do

         if not (child.type == "slide_break") then add_content(child, div.content) end
      end


      if not handout and pending_pause and div.kind ~= "caption" then
         div.content[#div.content + 1] = slide_pause()
         pending_pause = false
      end
      include(div.closing)
   end
   add_content = function(node, target)
      if node.type == "slide_footer" then
         include(node)
         footer = footer or node.title
      elseif node.type == "slide_note" then
         include(node)
         notes[#notes + 1] = node.content
      elseif node.type == "slide_pause" then
         if handout then
            target[#target + 1] = slide_paragraph()
         else
            pending_pause = has_content
         end
      elseif handout then
         if node.type == "div" then div_content(node) end
         target[#target + 1] = node
         has_content = has_content or not is_whitespace(node)
      else
         if not is_whitespace(node) then
            if pending_pause then target[#target + 1] = slide_pause() end
            pending_pause, has_content = false, true
         end
         local block = node
         if node.type == "header" then
            local subheading = { type = "slide_subheading", id = node.attr and node.attr.id, content = node.content }
            positions.set(subheading, positions.ranges[node])
            block = subheading
         end
         include(node)
         if node.type == "div" then div_content(node) end
         target[#target + 1] = block
      end
   end

   for _, node in ipairs(ast) do
      local h1 = false
      if not handout and node.type == "header" then
         h1 = not node.indented and node.level == 1
      end
      if h1 and config.h1 == "hide" then goto continue end

      if h1 and config.h1 == "outline" then
         finish()
         output[#output + 1] = node
         goto continue
      end
      if section_only and node.type ~= "slide_footer" and node.type ~= "slide_note" and
         not is_whitespace(node) then          finish() end
      if node.type == "header" and not node.indented and node.level <= config.slide_level then
         finish()
         include(node)
         title = node.content
         if handout then output[#output + 1] = node end
         section_only = node.level < config.slide_level and not (h1 and config.h1 == "frame")
         frame_attr = node.attr
         if section_only and node.attr then frame_attr = { id = node.attr.id, classes = {}, pairs = {} } end
      elseif config.subtitles and not handout and node.type == "header" and not node.indented and node.level == config.slide_level + 1 and
         title and not section_only and not subtitle and not has_content then

         include(node)
         subtitle, subtitle_id = node.content, node.attr and node.attr.id
      elseif node.type == "slide_break" then
         finish()
         if handout then output[#output + 1] = slide_paragraph() end
      elseif not handout and builds_frames(node) then
         finish()
         output[#output + 1] = node
      else
         add_content(node, handout and output or body)
      end
      ::continue::
   end

   finish()
   return output
end

return lecture
]], "@src/kladde/lecture.tl"))(...)
end

package.preload["kladde.links"] = function(...)
	return assert(load([[
local inline_tokens = require("kladde.inline_tokens")

local autolinks = require("kladde.autolinks")
local character_references = require("kladde.character_references")
local placeholders = require("kladde.tokens")
local spans = require("kladde.spans")
local nodes = require("kladde.nodes")
local attributes = require("kladde.attributes")



























local links = {}







local punctuation = "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"



local function unescape(value)
   local parts, index = {}, 1
   while true do
      local start = value:find("[\\&]", index)
      if not start then break end
      parts[#parts + 1] = value:sub(index, start - 1)
      local escaped = value:sub(start + 1, start + 1)
      local characters, after = character_references.at(value, start)
      if value:sub(start, start) == "\\" and escaped ~= "" and punctuation:find(escaped, 1, true) then
         parts[#parts + 1], index = escaped, start + 2
      elseif characters then
         parts[#parts + 1], index = characters, after
      else
         parts[#parts + 1], index = value:sub(start, start), start + 1
      end
   end
   parts[#parts + 1] = value:sub(index)
   return table.concat(parts)
end



local function protected_end(source, position)
   local character = source:sub(position, position)
   if character == "`" and not spans.is_escaped(source, position) then
      return spans.code_or_run_end(source, position)
   end
   local opening, closing = spans.math_span(source, position)
   if opening then

      return closing and closing + #spans.math_closer(opening) - 1 or position + #opening - 1
   end
   if character == "\\" then
      local command = spans.command_end(source, position)
      if command then return command end
      if punctuation:find(source:sub(position + 1, position + 1), 1, true) then
         return position + 1
      end
   end
   return nil
end




local function closing_bracket(source, position, single_line)
   local index, depth = position + 1, 1
   while index <= #source do
      local character = source:sub(index, index)
      local last = protected_end(source, index)
      if single_line and character == "\n" then return nil end


      local autolink = not last and character == "<" and autolinks.match(source, index)
      if last then
         index = last
      elseif autolink then
         index = autolink.finish
      elseif character == "[" then
         depth = depth + 1
         if depth > 128 then return nil end
      elseif character == "]" then
         depth = depth - 1
         if depth == 0 then return index end
      end
      index = index + 1
   end
   return nil
end

local function spaces(source, index)
   local start, lines = index, 0
   while source:sub(index, index):match("[ \t\r\n]") do
      if source:sub(index, index) == "\n" then lines = lines + 1 end
      index = index + 1
   end
   if lines > 1 then return nil end
   return index, index > start
end




local function malformed_end(source, position)
   if source:sub(position, position) ~= "[" then return nil end


   local label_end = closing_bracket(source, position, true)
   if not label_end or source:sub(label_end + 1, label_end + 1) ~= "(" then return nil end
   local finish = source:find(")", label_end + 2, true)
   local newline = source:find("\n", label_end + 2, true)
   if finish and (not newline or finish < newline) then return finish, label_end end
   local space = source:find("[ \t\r\n]", label_end + 2)
   return space and space - 1 or #source, label_end
end



local function literal_suffix(source, first, last)
   local kept = {}
   local text = source:sub(first, last)
   local index = 1
   while index <= #text do
      local character = text:sub(index, index)
      local token_end = placeholders.markers:sub(1, 1) == character and text:find(placeholders.markers:sub(2, 2), index, true)
      if token_end then

         kept[#kept + 1] = nodes.text(text:sub(index, token_end))
         index = token_end + 1
      else

         local characters, after = character_references.at(text, index)
         kept[#kept + 1] = nodes.literal(characters or character)
         index = after or index + 1
      end
   end
   return nodes.other(kept)
end

local function suffix(source, start)
   local index = spaces(source, start)
   if not index then return nil end
   local first, last = index, index - 1
   if source:sub(index, index) == "<" then
      first, index = index + 1, index + 1
      while index <= #source do
         local c = source:sub(index, index)
         if c == "\\" and punctuation:find(source:sub(index + 1, index + 1), 1, true) then
            index = index + 2
         elseif c == ">" then break
         elseif c == "<" or c == "\n" or c == "\r" then return nil
         else index = index + 1 end
      end
      if source:sub(index, index) ~= ">" then return nil end
      last, index = index - 1, index + 1
   else
      local depth = 0
      while index <= #source do
         local c = source:sub(index, index)
         if c == "\\" and punctuation:find(source:sub(index + 1, index + 1), 1, true) then
            index = index + 2
         elseif c == "(" then
            depth, index = depth + 1, index + 1
            if depth > 128 then return nil end
         elseif c == ")" and depth > 0 then depth, index = depth - 1, index + 1
         elseif c == ")" or c:match("[%z\1-\32\127]") then break
         elseif c == "<" or c == ">" then return nil
         else index = index + 1 end
      end
      if depth ~= 0 then return nil end
      last = index - 1
   end
   local destination = unescape(source:sub(first, last))
   local separated
   index, separated = spaces(source, index)
   if not index then return nil end
   local title
   local quote = source:sub(index, index)
   if separated and (quote == '"' or quote == "'" or quote == "(") then
      local finish = quote == "(" and ")" or quote
      local title_start = index + 1
      index = title_start
      while index <= #source do
         local c = source:sub(index, index)
         if c == "\\" and punctuation:find(source:sub(index + 1, index + 1), 1, true) then index = index + 2
         elseif c == finish then break
         elseif quote == "(" and c == "(" then return nil
         else index = index + 1 end
      end
      if source:sub(index, index) ~= finish then return nil end
      local raw = source:sub(title_start, index - 1)
      if raw:find("\n[ \t\r]*\n") then return nil end
      title = unescape(raw)
      index = spaces(source, index + 1)
   end
   if not index or source:sub(index, index) ~= ")" then return nil end
   return { destination = destination, title = title, finish = index }
end




local function fold(code)
   if code < 128 then return string.char(code):lower() end
   if code == 0xDF or code == 0x1E9E then return "ss" end
   if (code >= 0xC0 and code <= 0xDE and code ~= 0xD7) or
      (code >= 0x391 and code <= 0x3AB and code ~= 0x3A2) or
      (code >= 0x410 and code <= 0x42F) then
      return utf8.char(code + 0x20)
   end
   if code >= 0x400 and code <= 0x40F then return utf8.char(code + 0x50) end
   if code == 0x178 then return utf8.char(0xFF) end
   if code >= 0x100 and code <= 0x17F and code ~= 0x130 and code ~= 0x131 and code ~= 0x138 and code ~= 0x149 then

      local odd_capital = (code >= 0x139 and code <= 0x148) or (code >= 0x179 and code <= 0x17E)
      if (code % 2 == 1) == odd_capital then return utf8.char(code + 1) end
   end
   if code == 0x3C2 then return utf8.char(0x3C3) end
   return utf8.char(code)
end


function links.normalize_label(label)
   local collapsed = label:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
   if not utf8.len(collapsed) then return collapsed:lower() end
   local folded = {}
   for _, code in utf8.codes(collapsed) do folded[#folded + 1] = fold(math.tointeger(code)) end
   return table.concat(folded)
end




function links.definition(line)
   local indent, rest = line:match("^( *)(%[.*)$")
   if not rest or #indent > 3 or rest:sub(2, 2) == "^" then return nil end
   local index = 2
   while index <= #rest do
      local c = rest:sub(index, index)
      if c == "\\" then index = index + 2
      elseif c == "[" then return nil
      elseif c == "]" then break
      else index = index + 1 end
   end
   if rest:sub(index, index + 1) ~= "]:" then return nil end
   local label = rest:sub(2, index - 1)
   if not label:find("%S") or #label > 999 then return nil end


   local destination_start = rest:find("%S", index + 2)
   if not destination_start then return nil end
   local closed = rest:gsub("%s+$", "") .. ")"
   local result = suffix(closed, index + 2)
   if not result or result.finish ~= #closed then return nil end
   if result.destination == "" and rest:sub(destination_start, destination_start + 1) ~= "<>" then return nil end
   return links.normalize_label(label), { destination = result.destination, title = result.title }
end



local function reference_suffix(source, position, label_end,
   resolve)
   local label = source:sub(position + 1, label_end - 1)
   local key, finish = label, label_end
   if source:sub(label_end + 1, label_end + 1) == "[" then

      local close = spans.find_unescaped(source, "]", label_end + 2)
      local reference = close and source:sub(label_end + 2, close - 1)
      local bracket = reference and spans.find_unescaped(reference, "[", 1)
      if reference and not bracket and not reference:find("\n") then
         if reference:find("%S") then key = reference end
         finish = close
      end
   end
   if not key:find("%S") then return nil end
   local target = resolve(links.normalize_label(key))
   if not target then return nil end
   return { destination = target.destination, title = target.title, label = label,
kind = "inline", label_end = label_end, finish = finish, }
end

function links.match(source, position, resolve)
   if source:sub(position, position) == "<" then
      return autolinks.match(source, position)
   end
   if source:sub(position, position) ~= "[" then return nil end
   local index = closing_bracket(source, position)
   if not index then return nil end

   if source:sub(index + 1, index + 1) == "{" then
      local close = source:find("[}\n]", index + 2)
      local parsed = close and source:sub(close, close) == "}" and attributes.parse(source:sub(index + 2, close - 1))
      if parsed and #parsed.classes > 0 then
         return { label = source:sub(position + 1, index - 1), kind = "span", label_end = index, finish = close,
classes = parsed.classes, overlay = parsed.overlay, }
      end
   end
   local result = source:sub(index + 1, index + 1) == "(" and suffix(source, index + 2)
   if not result then
      return resolve and reference_suffix(source, position, index, resolve) or nil
   end
   result.label, result.kind, result.label_end = source:sub(position + 1, index - 1), "inline", index
   return result
end





function links.image_alt(label)
   local text = label:gsub(placeholders.pattern, ""):gsub("[*`]", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
   return text ~= "" and text or nil
end

function links.image_path(destination)
   return destination ~= "" and not destination:match("^[%a][%w+.-]*:") and
   not destination:find("[%%#{}\\%^~]")
end






local function holds_link(label, resolve)
   local index = 1
   while index <= #label do
      local last = protected_end(label, index)
      if last then
         index = last + 1
      else
         if label:sub(index, index) == "[" and not spans.is_escaped(label, index) and
            label:sub(index - 1, index - 1) ~= "!" then
            local match = links.match(label, index, resolve)
            if match and match.kind ~= "span" then return true end
         end
         index = index + 1
      end
   end
   return false
end


function links.protect(source, parse_label, options)
   options = options or {}
   local prefix = placeholders.prefix(source, "L")
   local paren_prefix = placeholders.prefix(source, placeholders.PAREN)
   local tokens = {}
   local output = {}
   local warnings = {}
   local index = 1
   local function add(node, first, last, token_prefix)
      local token = placeholders.make(token_prefix or prefix, #tokens + 1)
      tokens[#tokens + 1] = { token = token, node = node, source_start = first, source_end = last }
      output[#output + 1] = token
   end



   local literal_until = {}
   while index <= #source do
      local literal_end = literal_until[index]
      local last = not literal_end and protected_end(source, index)
      local match = not literal_end and not last and links.match(source, index, options.resolve_reference)
      local malformed, malformed_label
      if not literal_end and not last and not match then malformed, malformed_label = malformed_end(source, index) end
      if literal_end then


         add(literal_suffix(source, index, literal_end), index, literal_end,
         source:sub(index, index) == "(" and paren_prefix or nil)
         index = literal_end + 1
      elseif match and match.kind == "span" then
         local content, label_warnings = parse_label(match.label, index + 1)
         for _, warning in ipairs(label_warnings) do warnings[#warnings + 1] = warning end
         add(nodes.span(match.classes, match.overlay, content), index, match.finish)
         index = match.finish + 1
      elseif match then
         local image = index > 1 and source:sub(index - 1, index - 1) == "!" and not spans.is_escaped(source, index - 1) and
         output[#output] == "!" and match.kind == "inline"
         if image and links.image_path(match.destination) then

            output[#output] = nil
            local braces = source:match("^{([^}\n]*)}", match.finish + 1)
            local size
            local problem
            if braces then size, problem = attributes.image_size(braces) end
            if problem then
               local image_error = { line = options.line_at and options.line_at(index - 1),
message = problem, }
               error(image_error, 0)
            end
            local finish = match.finish + (size and #braces + 2 or 0)
            add(nodes.inline_image(match.destination, size, links.image_alt(match.label)), index - 1, finish)
            index = finish + 1
         elseif not image and not options.disable_links and match.kind == "inline" and
            holds_link(match.label, options.resolve_reference) then

            output[#output + 1] = source:sub(index, index)
            index = index + 1
         elseif image or options.disable_links then

            output[#output + 1] = source:sub(index, index)


            if match.finish > match.label_end then literal_until[match.label_end + 1] = match.finish end
            index = index + 1
         else
            local content = { nodes.text(match.label) }
            if match.kind == "inline" then
               local label_warnings
               content, label_warnings = parse_label(match.label, index + 1)
               for _, warning in ipairs(label_warnings) do warnings[#warnings + 1] = warning end
            end
            add(nodes.link(match.destination, content, match.title, match.kind), index, match.finish)
            index = match.finish + 1
         end
      elseif malformed then

         output[#output + 1] = source:sub(index, index)
         literal_until[malformed_label + 1] = malformed
         index = index + 1
      elseif options.link_label and not (last and source:sub(index, index + 1) == "\\(") and source:sub(index, index) == "\\" and punctuation:find(source:sub(index + 1, index + 1), 1, true) then
         add(nodes.literal(source:sub(index + 1, index + 1)), index, index + 1)
         index = index + 2
      elseif last then
         output[#output + 1] = source:sub(index, last)
         index = last + 1
      else
         output[#output + 1] = source:sub(index, index)
         index = index + 1
      end
   end
   return table.concat(output), tokens, warnings
end


function links.mask_destinations(source)
   local output = {}
   local index = 1
   while index <= #source do
      local last = protected_end(source, index)
      local match = not last and links.match(source, index)
      if match then
         output[#output + 1] = source:sub(index, match.label_end)
         output[#output + 1] = source:sub(match.label_end + 1, match.finish):gsub("[^\r\n]", " ")
         index = match.finish + 1
      elseif last then output[#output + 1], index = source:sub(index, last), last + 1
      else output[#output + 1], index = source:sub(index, index), index + 1 end
   end
   return table.concat(output)
end



function links.tex_destination(value)
   local output = {}
   local start = 1
   for index = 1, #value do
      local c = value:sub(index, index)
      if c:find("[%%#{}\\%^]") then
         if index > start then output[#output + 1] = "\\detokenize{" .. value:sub(start, index - 1) .. "}" end
         output[#output + 1] = (c == "%" or c == "#") and "\\" .. c or "\\Uchar" .. c:byte() .. " "
         start = index + 1
      end
   end
   if start <= #value then output[#output + 1] = "\\detokenize{" .. value:sub(start) .. "}" end
   return table.concat(output)
end


links.protected_end = protected_end
links.closing_bracket = closing_bracket

return links
]], "@src/kladde/links.tl"))(...)
end

package.preload["kladde.lint"] = function(...)
	return assert(load([[









local positions = require("kladde.positions")
local core = require("kladde.core")
local diagnostics = require("kladde.diagnostics")
local front_matter = require("kladde.front_matter")
local settings = require("kladde.settings")
















local lint = {}







local function variants(source, metadata)
   local formats = {}
   for _, format in ipairs(settings.list(metadata and metadata.format)) do
      if not settings.value_error("formats", format) then formats[#formats + 1] = format end
   end
   if #formats == 0 then formats = { "text" } end
   local audiences = { "student" }
   if source:find("instructor", 1, true) or source:find("student", 1, true) then
      audiences[2] = "instructor"
   end
   local result = {}
   for _, format in ipairs(formats) do
      for _, audience in ipairs(audiences) do
         local config = settings.converter_config(format, metadata and metadata["slide-level"], metadata and metadata.h1)
         config.audience, config.collect_errors = audience, true
         result[#result + 1] = config
      end
   end
   return result
end


local function from_error(text, source_id)
   local message = text
   local prefix = source_id .. ":"
   if text:sub(1, #prefix) == prefix then message = text:sub(#prefix + 1) end
   local line, rest = message:match("^(%d+):%s*(.*)$")
   if line then message = rest else message = message:gsub("^%s+", "") end
   local category = "error"
   local named, after = message:match("^(front matter): (.*)$")
   if named then category, message = "front-matter", after end
   return { line = math.tointeger(tonumber(line)) or 1, column = 1, severity = "error",
category = category, message = message, }
end



function lint.check(source, source_id, defaults)
   source_id = source_id or "Markdown"
   local normalized = source:gsub("\r\n", "\n")
   local own, _, _, _, key_lines = front_matter.split(normalized)
   local lines = {}
   for text in (normalized .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = text end
   local metadata = {}
   local result = {}
   local seen = {}
   local function add(diagnostic)

      if not diagnostic.end_line then
         diagnostic.end_line = diagnostic.line
         diagnostic.end_column = math.max(diagnostic.column, #(lines[diagnostic.line] or ""))
      end
      local key = table.concat({ tostring(diagnostic.line), tostring(diagnostic.column),
diagnostic.severity, diagnostic.category, diagnostic.message, }, "\0")
      if seen[key] then return end
      seen[key] = true
      result[#result + 1] = diagnostic
   end
   for _, key in ipairs(settings.keys(own or {})) do
      local value = own[key]
      local canonical = (key:gsub("_", "-"))
      local problem = settings.problem(key, value)
      if problem then
         add({ line = key_lines[key], column = 1, severity = "error", category = "front-matter", message = problem })
      elseif metadata[canonical] == nil then
         metadata[canonical] = value
      end
   end
   for _, key in ipairs(settings.keys(defaults or {})) do
      local canonical = (key:gsub("_", "-"))
      if metadata[canonical] == nil then metadata[canonical] = defaults[key] end
   end

   for _, overrides in ipairs(variants(source, metadata)) do
      local config, config_error = core.resolve_config(overrides)
      if not config then
         add({ line = 1, column = 1, severity = "error", category = "front-matter", message = config_error })
         config = core.resolve_config({ audience = overrides.audience, collect_errors = true })
      end
      local ok, document = pcall(core.parse, source, config, source_id)
      if not ok then
         add(from_error(tostring(document), source_id))
      else
         local failed = false
         for _, warning in ipairs(document.warnings or {}) do
            local range = positions.ranges[warning]
            local line = range and range.start.line or warning.line or 1
            local column = range and range.start.column or warning.column or 1
            local ending, final
            if range then
               ending, final = range.finish.line, range.finish.column
            elseif warning.delimiter then
               ending, final = line, column + #warning.delimiter - 1
            elseif warning.environment then
               local command = warning.kind == "unexpected-end" and "end" or "begin"
               local _, last = (lines[line] or ""):find("\\" .. command .. "%s*{[^}]+}", column)
               if last then ending, final = line, last end
            end
            failed = failed or warning.kind == "error"
            add({ line = line, column = column, end_line = ending, end_column = final,
severity = warning.kind == "error" and "error" or "warning",
category = warning.category, message = diagnostics.describe(warning), })
         end


         if not failed then
            local written, failure = pcall(core.write, document, config)
            if not written then add(from_error(tostring(failure), source_id)) end
         end
      end
   end

   table.sort(result, function(a, b)
      if a.line ~= b.line then return a.line < b.line end
      if a.column ~= b.column then return a.column < b.column end

      if a.severity ~= b.severity then return a.severity == "error" end
      return a.message < b.message
   end)
   return result
end


function lint.format(diagnostic, path)
   return string.format("%s:%d:%d: %s: [%s] %s", path, diagnostic.line, diagnostic.column,
   diagnostic.severity, diagnostic.category, (diagnostic.message:gsub("\n", " ")))
end

return lint
]], "@src/kladde/lint.tl"))(...)
end

package.preload["kladde.math"] = function(...)
	return assert(load([[

local spans = require("kladde.spans")
local nodes = require("kladde.nodes")
local placeholders = require("kladde.tokens")
























local math_parser = {}







local DISPLAY = { ["\\("] = false, ["\\["] = true, ["$$"] = true, ["$"] = false }






function math_parser.protect_inlines(input, options)
   options = options or {}
   local allow_display = options.allow_display ~= false
   local prefix = placeholders.prefix(input, "M")
   local tokens = {}
   local warnings = {}
   local output = {}
   local index = 1

   local function protect(node, last)
      local token = placeholders.make(prefix, #tokens + 1)
      tokens[#tokens + 1] = { token = token, node = node, source_start = index, source_end = last }
      output[#output + 1] = token
      index = last + 1
   end

   local function warn(kind, delimiter)
      warnings[#warnings + 1] = { category = "math-delimiter", kind = kind, delimiter = delimiter, position = index }
   end

   while index <= #input do
      local character = input:sub(index, index)


      local opaque = (character == "`" and not spans.is_escaped(input, index) and
      spans.code_or_run_end(input, index)) or
      (character == "\\" and spans.command_end(input, index))

      local opening, closing = spans.math_span(input, index)

      if opaque then
         output[#output + 1] = input:sub(index, opaque)
         index = opaque + 1
      elseif opening then
         local width = #opening
         local last = closing and closing + width - 1 or index + width - 1
         if not closing or closing == index + width then
            warn(closing and "empty" or "unclosed", opening)
            protect(nodes.text(input:sub(index, last)), last)
         elseif DISPLAY[opening] and not allow_display then
            warn("display-in-table", opening)
            protect(nodes.text(input:sub(index, last)), last)
         elseif DISPLAY[opening] then
            protect(nodes.display_math(input:sub(index + width, closing - 1)), last)
         else
            protect(nodes.inline_math(input:sub(index, last)), last)
         end
      else
         output[#output + 1] = character
         index = index + 1
      end
   end

   return table.concat(output), tokens, warnings
end

return math_parser
]], "@src/kladde/math.tl"))(...)
end

package.preload["kladde.nodes"] = function(...)
	return assert(load([[

local attributes = require("kladde.attributes")
































































































































































































































































































































































































local nodes = {}

































































function nodes.content(node)
   return (node).content
end





local NO_CHILDREN = {}




function nodes.children(node)
   if node.type == "bold" or node.type == "italic" or node.type == "strikethrough" or node.type == "link" or node.type == "other" or node.type == "span" or node.type == "paragraph" or node.type == "header" or node.type == "slide_subheading" then
      return { node.content }
   elseif node.type == "blockquote" or node.type == "list_item" or node.type == "slide_note" then
      return { node.content }
   elseif node.type == "list" then
      return { node.content }
   elseif node.type == "footnote" then
      local lists = {}
      if node.content then lists[#lists + 1] = node.content end
      if node.blocks then lists[#lists + 1] = node.blocks end
      return lists
   elseif node.type == "div" then
      if node.heading then return { node.heading, node.content } end
      return { node.content }
   elseif node.type == "table" then
      local lists = {}
      for _, cell in ipairs(node.headers) do lists[#lists + 1] = cell end
      for _, row in ipairs(node.rows) do
         for _, cell in ipairs(row) do lists[#lists + 1] = cell end
      end
      return lists
   elseif node.type == "slide_frame" then
      local lists = {}
      if node.title then lists[#lists + 1] = node.title end
      if node.subtitle then lists[#lists + 1] = node.subtitle end
      lists[#lists + 1] = node.content
      for _, note in ipairs(node.notes or {}) do lists[#lists + 1] = note end
      return lists
   elseif node.type == "lecture_annotations" then
      local lists = {}
      for _, note in ipairs(node.notes) do lists[#lists + 1] = note end
      return lists
   end
   return NO_CHILDREN
end




function nodes.walk(list, visit, leave)
   for _, node in ipairs(list) do
      if visit(node) ~= false then
         for _, children in ipairs(nodes.children(node)) do nodes.walk(children, visit, leave) end
      end
      if leave then leave(node) end
   end
end


function nodes.any(list, test)
   for _, node in ipairs(list) do
      if test(node) then return true end
      for _, children in ipairs(nodes.children(node)) do
         if nodes.any(children, test) then return true end
      end
   end
   return false
end




function nodes.inline_content(node)
   if node.type == "bold" or node.type == "italic" or node.type == "strikethrough" or node.type == "link" or node.type == "other" or node.type == "span" then
      return node.content
   end
   return nil
end


function nodes.refill(list, items)
   for index = #list, 1, -1 do list[index] = nil end
   for index, item in ipairs(items) do list[index] = item end
end





function nodes.footnote(content, label, repeated)
   return { type = "footnote", content = content, label = label, repeated = repeated }
end


function nodes.footnote_blocks(blocks, label)
   return { type = "footnote", blocks = blocks, label = label }
end

function nodes.footnote_definition(identifier, content)
   return { type = "footnote_definition", identifier = identifier, content = content }
end

function nodes.link(destination, content, title, kind)
   return { type = "link", destination = destination, content = content, title = title, kind = kind or "inline" }
end

function nodes.header(level, content)
   local header = { type = "header", level = level, content = content }
   local title, text = content:match("^(.-)%s+{([^{}]+)}%s*$")
   if not title or not title:find("%S") then return header end
   local parsed = attributes.parse(text)
   if not parsed then return header end
   header.content, header.attr = title, parsed
   return header
end

function nodes.span(classes, overlay, content)
   return { type = "span", classes = classes, overlay = overlay, content = content }
end

function nodes.horizontal_rule()
   return { type = "horizontal_rule" }
end

function nodes.latex(content)
   return { type = "latex", content = content }
end

function nodes.raw_list(kind, start, delimiter)
   return { type = "list", kind = kind, start = start, delimiter = delimiter, loose = false, content = {} }
end

function nodes.raw_list_item(content)
   return { type = "list_item", content = content }
end

function nodes.code(code_type, content)
   return { type = "code", code_type = code_type, content = content }
end

function nodes.blockquote(content)
   return { type = "blockquote", content = content }
end

function nodes.table(headers, alignments, rows)
   return { type = "table", headers = headers, alignments = alignments, rows = rows }
end

function nodes.raw_paragraph(content)
   return { type = "paragraph", content = content }
end

function nodes.paragraph(content)
   return { type = "paragraph", content = content }
end

function nodes.blank(content)
   return { type = "blank", content = content }
end

function nodes.other(content)
   return { type = "other", content = content }
end

function nodes.paren_citation(items)
   local keys = {}
   for index, item in ipairs(items) do keys[index] = item.key end
   return { type = "paren_citation", content = keys, items = items }
end

function nodes.citation(content)
   return { type = "citation", content = content }
end

function nodes.verbatim(content)
   return { type = "verbatim", content = content }
end

function nodes.inline_math(content)
   return { type = "inline_math", content = content }
end

function nodes.display_math(content)
   return { type = "display_math", content = content }
end

function nodes.latex_cmd(content)
   return { type = "latex_cmd", content = content }
end

function nodes.italic(content)
   return { type = "italic", content = content }
end

function nodes.bold(content)
   return { type = "bold", content = content }
end

function nodes.strikethrough(content)
   return { type = "strikethrough", content = content }
end

function nodes.text(content)
   return { type = "text", content = content }
end

function nodes.line_break()
   return { type = "line_break" }
end

function nodes.inline_image(path, size, alt)
   return { type = "inline_image", path = path, width = size and size.width, height = size and size.height, alt = alt }
end

function nodes.literal(content)
   return { type = "literal", content = content }
end

return nodes
]], "@src/kladde/nodes.tl"))(...)
end

package.preload["kladde.outline"] = function(...)
	return assert(load([[
local positions = require("kladde.positions")





local parse_blocks = require("kladde.parse_blocks")
local comments = require("kladde.comments")
local nodes = require("kladde.nodes")






















local outline = {}



function outline.read(source)
   local prepared = parse_blocks.prepare(source, true)
   local tokens, original = prepared.comments, prepared.original
   local entries = {}
   local function add(block, entry)
      local range = positions.block_range(block, original)
      entry.line, entry.column = range.start.line, range.start.column
      if entry.type ~= "div" then
         entry.end_line, entry.end_column = range.finish.line, range.finish.column
      end
      entries[#entries + 1] = entry
   end





   local function walk(blocks, depth)
      local open = {}
      for _, block in ipairs(blocks or {}) do
         if block.type == "header" then
            local title = comments.restore(block.content, tokens):gsub("%s+", " ")
            add(block, { type = "heading", level = block.level,
text = title:match("^%s*(.-)%s*$"), })
         elseif block.type == "div_fence" then
            if block.attributes ~= "" then
               local entry = { type = "div", level = depth + #open + 1,
text = #block.attr.classes > 0 and table.concat(block.attr.classes, " ") or block.attributes, }
               add(block, entry)
               open[#open + 1] = entry
            elseif #open > 0 then
               local range = positions.block_range(block, original)
               open[#open].end_line, open[#open].end_column = range.finish.line, range.finish.column
               open[#open] = nil
            end
         elseif block.type == "slide_break" then
            add(block, { type = "slide_break" })
         elseif block.type == "list" then
            for _, item in ipairs(block.content) do walk(item.blocks, depth + #open) end
         elseif block.type == "blockquote" then
            walk(block.blocks, depth + #open)
         end
      end
   end

   walk(parse_blocks.parse(prepared.protected, true, false, prepared.lines), 0)
   return entries
end



function outline.format(entries)
   local result = {}
   local heading_level = 0
   for _, entry in ipairs(entries) do
      local indent
      local text
      if entry.type == "heading" then
         heading_level = entry.level
         indent, text = entry.level - 1, string.rep("#", entry.level) .. " " .. entry.text
      elseif entry.type == "div" then
         local until_line = entry.end_line and (" (to " .. entry.end_line .. ")") or " (unclosed)"
         indent, text = heading_level + entry.level - 1, "::: " .. entry.text .. until_line
      else
         indent, text = heading_level, "---"
      end
      result[#result + 1] = string.format("%5d  %s%s", entry.line or 0, string.rep("  ", indent), text)
   end
   return table.concat(result, "\n") .. (#result > 0 and "\n" or "")
end

return outline
]], "@src/kladde/outline.tl"))(...)
end

package.preload["kladde.parse"] = function(...)
	return assert(load([[
local positions = require("kladde.positions")
local parse_blocks = require("kladde.parse_blocks")
local parse_inlines = require("kladde.parse_inlines")
local diagnostics = require("kladde.diagnostics")
local divs = require("kladde.divs")
local nodes = require("kladde.nodes")


local md5 = require("md5")


































local function normalize_input(str)
   return "\n" .. str
end

local function same_warning(left, right)
   return left.category == right.category and
   left.kind == right.kind and
   left.delimiter == right.delimiter and
   left.environment == right.environment and
   left.identifier == right.identifier and
   left.line == right.line and
   left.column == right.column
end

local function append_warning(warnings, candidate)
   for _, existing in ipairs(warnings) do
      if same_warning(existing, candidate) then
         return
      end
   end
   warnings[#warnings + 1] = candidate
end



local function task_marker(content)
   local paragraph = content[1]
   if not paragraph or not (paragraph.type == "paragraph") then return nil end
   local first = paragraph.content[1]
   if not (first.type == "text") then return nil end
   local space, state, rest = first.content:match("^(%s*)%[([ xX])%][ \t]+(.*)$")
   if not state or (rest == "" and #paragraph.content == 1) then return nil end
   first.content = space .. rest
   return state == " " and "open" or "done"
end

local add_inline_nodes


add_inline_nodes = function(ast, warnings, context, disabled)
   local function parse_content(content, line, allow_display, disable_footnotes, start_column)
      local locate = positions.locator(content, line, context.source, start_column)
      local parsed, content_warnings = parse_inlines(content, {
         locate = locate,
         allow_display = allow_display,
         resolve_footnote = context.resolve,
         resolve_reference = context.resolve_reference,
         disable_footnotes = disabled or disable_footnotes,
      })
      for _, warning in ipairs(content_warnings) do
         append_warning(warnings, warning)
      end
      return parsed, locate
   end

   local result = {}
   for _, element in ipairs(ast) do
      local block
      if element.type == "code" and disabled then

         block = nodes.paragraph({ nodes.text("\n"), nodes.verbatim(element.content) })
      elseif element.type == "blockquote" then
         local parsed = { type = "blockquote", content = add_inline_nodes(element.blocks, warnings, context, disabled) }
         block = parsed
      elseif element.type == "table" then
         local raw = element
         local alignments = {}
         for index, alignment in ipairs(raw.alignments) do
            alignments[index] = alignment
         end
         local expected = #alignments
         local function check_width(cells)
            if #cells ~= expected then
               warnings[#warnings + 1] = {
                  category = "table", kind = "column-count", line = positions.line(cells), column = 1,
                  message = ("expected %d table cells, found %d"):format(expected, #cells),
               }
            end
            for index = #alignments + 1, #cells do
               alignments[index] = "default"
            end
         end
         local function parse_row(row)
            check_width(row)
            local line = positions.line(row)
            local cells = {}
            local column = 1
            for index, cell in ipairs(row) do

               local locate
               cells[index], locate = parse_content(cell, line, false, nil, column)
               if locate and #cell > 0 then
                  line, column = locate(#cell)
                  column = column + 1
               end
            end
            return cells
         end
         local headers = parse_row(raw.headers)
         local rows = {}
         for index, row in ipairs(raw.rows) do rows[index] = parse_row(row) end
         local parsed = { type = "table", headers = headers, alignments = alignments, rows = rows }
         block = parsed
      elseif element.type == "header" then
         local parsed = { type = "header", level = element.level, indented = element.indented, attr = element.attr,
content = parse_content(element.content, positions.line(element), nil, true), }
         block = parsed
      elseif element.type == "list" then
         local items = {}
         for index, item in ipairs(element.content) do
            items[index] = { type = "list_item", content = add_inline_nodes(item.blocks, warnings, context, disabled) }
            items[index].task = task_marker(items[index].content)
            positions.resolve_block(items[index], item, context.source)
         end
         local parsed = { type = "list", kind = element.kind, start = element.start, loose = element.loose, content = items }
         block = parsed
      elseif element.type == "paragraph" then
         block = nodes.paragraph((parse_content(element.content, positions.line(element))))
      elseif element.type == "slide_note" then

         element.content = add_inline_nodes(element.blocks, warnings, context, true)
         element.blocks = nil
         block = element
      elseif element.type == "div" then
         local div = { type = "div", kind = element.kind, name = element.name, overlay = element.overlay,
arguments = element.arguments, title = element.title, count = element.count, width = element.width,
height = element.height, caption = element.caption, closing = element.closing,
content = add_inline_nodes(element.blocks, warnings, context, disabled), }
         if element.title then div.heading = parse_content(element.title, positions.line(element), false, true) end
         positions.resolve_block(div.closing, div.closing, context.source)
         block = div
      elseif element.type == "blank" or element.type == "horizontal_rule" or element.type == "latex" or element.type == "code" or element.type == "display_math" or element.type == "image" or element.type == "slide_break" or element.type == "slide_pause" or element.type == "slide_footer" then


         block = element
      else

         error("unexpected " .. element.type .. " block")
      end
      positions.resolve_block(block, element, context.source)
      if element.type == "code" and block.type == "paragraph" then
         positions.set(block.content[2], positions.ranges[block])
      end
      result[#result + 1] = block
   end
   return result
end



local function collect_definitions(ast, context, warnings, disabled)
   local result = {}
   for _, element in ipairs(ast) do
      if element.type == "link_definition" then

         if not context.references[element.label] then
            local entry = { label = element.label, definition = element,
target = { destination = element.destination, title = element.title }, }
            context.references[element.label] = entry
            context.reference_order[#context.reference_order + 1] = entry
         end
      elseif element.type == "footnote_definition" and not disabled then
         if context.definitions[element.identifier] then
            local duplicate = { category = "footnote", kind = "duplicate", identifier = element.identifier }
            positions.ranges[duplicate] = positions.block_range(element, context.source)
            warnings[#warnings + 1] = duplicate
         else
            context.definitions[element.identifier] = element
         end
      else
         if element.type == "footnote_definition" then
            local paragraph = nodes.raw_paragraph("[^" .. element.identifier .. "]: " .. element.content)
            positions.blocks[paragraph] = positions.blocks[element]
            element = paragraph
         elseif element.type == "blockquote" then

            element.blocks = collect_definitions(element.blocks or parse_blocks.parse(normalize_input(element.content), false, true),
            context, warnings, disabled)
         elseif element.type == "list" then
            for _, item in ipairs(element.content) do
               item.blocks = collect_definitions(item.blocks or parse_blocks.parse(normalize_input(item.content), false, true),
               context, warnings, disabled)
            end
         elseif element.type == "div" then

            element.blocks = collect_definitions(element.blocks, context, warnings, disabled)
         end
         result[#result + 1] = element
      end
   end
   return result
end

local function parse(str, config, source_id)
   local lecture_profile = config and (config.profile == "slides" or config.profile == "handout")


   local prepared = parse_blocks.prepare(str, lecture_profile)
   if prepared.metadata_error then
      error((source_id or "Markdown") .. ":" .. prepared.metadata_line .. ": front matter: " .. prepared.metadata_error, 0)
   end
   local protected, comment_tokens = prepared.protected, prepared.comments
   local warnings = {}
   for _, warning in ipairs(diagnostics.collect(prepared.masked:sub(2))) do
      warnings[#warnings + 1] = warning
   end
   for line, fence in pairs(prepared.fences) do
      if not fence.closed then
         warnings[#warnings + 1] = {
            category = "code-fence", kind = "unclosed", line = line - 1, column = 1,
            message = "unclosed code fence",
         }
      end
   end
   local block_ast = divs.select(parse_blocks.parse(protected, lecture_profile, false, prepared.lines), protected,
   config, source_id, warnings)
   local fingerprint
   if config and config.document_id then
      fingerprint = md5.sumhexa(config.document_id)
   else
      fingerprint = md5.sumhexa(source_id and (source_id .. "\0" .. str) or str)
   end
   local context = {
      definitions = {}, seen = {}, count = 0, references = {}, reference_order = {},
      source = prepared.original,
   }
   block_ast = collect_definitions(block_ast, context, warnings)
   context.resolve_reference = function(label)
      local entry = context.references[label]
      if not entry then return nil end
      entry.used = true
      return entry.target
   end
   context.resolve = function(identifier)
      local definition = context.definitions[identifier]
      if definition == nil then return nil end
      if context.seen[identifier] then return nodes.footnote(nil, context.seen[identifier], true) end
      context.count = context.count + 1
      local label = "kladde:footnote:" .. fingerprint .. ":" .. context.count
      context.seen[identifier] = label
      local definition_source = normalize_input(definition.content)
      local line_map = {}
      local line = positions.line(definition) + (definition.content_line_offset or 0) - 1
      for _ in (definition_source .. "\n"):gmatch("[^\n]*\n") do
         line_map[#line_map + 1] = line
         line = line + 1
      end


      local raw = divs.select(parse_blocks.parse(definition_source, false, true, line_map), definition_source,
      config, source_id, warnings, true)
      local blocks = collect_definitions(raw, context, warnings, true)
      return nodes.footnote_blocks(add_inline_nodes(blocks, warnings, context, true), label)
   end
   local document = { comments = comment_tokens, warnings = warnings }
   local ok, result = pcall(add_inline_nodes, block_ast, warnings, context)
   if not ok then
      if type(result) ~= "table" then error(result, 0) end
      local failure = result
      local location = failure.line and (":" .. failure.line) or ""
      error((source_id or "Markdown") .. location .. ": " .. failure.message, 0)
   end
   for index, block in ipairs(result) do document[index] = block end

   for _, entry in ipairs(context.reference_order) do
      if not entry.used then
         local unused = { category = "link", kind = "unused",
message = "unused link definition [" .. entry.label .. "]; omitted", }
         positions.ranges[unused] = positions.block_range(entry.definition, context.source)
         warnings[#warnings + 1] = unused
      end
   end
   return document
end

return parse
]], "@src/kladde/parse.tl"))(...)
end

package.preload["kladde.parse_blocks"] = function(...)
	return assert(load([=[
local positions = require("kladde.positions")
local lpeg = require("lpeg")
local nodes = require("kladde.nodes")
local links = require("kladde.links")
local spans = require("kladde.spans")
local comments = require("kladde.comments")
local front_matter = require("kladde.front_matter")
local attribute_lists = require("kladde.attributes")





local P, S, R, C, Ct, V = lpeg.P, lpeg.S, lpeg.R, lpeg.C, lpeg.Ct, lpeg.V

local space = P(" ") ^ 1
local hash = P("#")
local newline = P("\n")
local rest_of_line = (P(1) - newline) ^ 1
local horizontal_space = S(" \t") ^ 0
local line_end = #newline + -P(1)

local Cp, Cmt, Carg = lpeg.Cp, lpeg.Cmt, lpeg.Carg
local colons = P(":") ^ 3
local div_name = (R("az", "AZ", "09") + S("_-")) ^ 1
local attributes = C(P("{") * (P(1) - S("}\n")) ^ 1 * P("}") + div_name)


local fence_body = horizontal_space * Cp() * C(colons) * horizontal_space *
(attributes * horizontal_space * C((P(1) - newline) ^ 0) + C(P("")) * C(P(""))) *
line_end
local fence = newline * fence_body

local grammar = {}


local footnote_indent = P("    ") + P("\t")
local footnote_continuation = newline * (horizontal_space * newline) ^ 0 *
-fence_body * footnote_indent * (P(1) - newline) ^ 0
grammar.footnote_definition = newline * P(" ") ^ (-3) * P("[^") *
C((P(1) - S("[] \t\r\n")) ^ 1) * P("]:") *
C((P(1) - newline) ^ 0 * footnote_continuation ^ 0) /
function(identifier, content)
   content = content:gsub("\n    ", "\n"):gsub("\n\t", "\n")
   local definition = nodes.footnote_definition(identifier, content:match("^%s*(.-)%s*$"))
   local _, leading_lines = content:match("^%s*"):gsub("\n", "")
   definition.content_line_offset = leading_lines
   return definition
end






local function atx_content(content)
   content = content:gsub("[ \t]+$", "")
   if content:match("^#+$") then return "" end
   return (content:gsub("[ \t]+#+$", ""))
end


grammar.header = newline *
space ^ 0 *
Ct(C(hash * hash ^ (-5)) * (S(" \t") ^ 1 * C((P(1) - newline) ^ 0) + #(newline + P(-1)) * lpeg.Cc(""))) /
function(t)
   return nodes.header(#t[1], atx_content(t[2]))
end








local function rule_run(character)
   return P(character) * (S(" \t") ^ 0 * P(character)) ^ 2
end
local thematic_break = rule_run("-") + rule_run("*") + rule_run("_")

grammar.horizontal_rule = newline *
horizontal_space *
thematic_break *
horizontal_space *
line_end /
nodes.horizontal_rule





local begin_env = P("\\begin{") *
(P(1) - P("}")) ^ 1 *
P("}")

local end_env = P("\\end{") *
(P(1) - P("}")) ^ 1 *
P("}")

grammar.begin_end = begin_env * (V("begin_end_inner") + (1 - begin_env - end_env)) ^ 0 * end_env
grammar.begin_end_inner = V("begin_end") + (1 - (begin_env + end_env)) ^ 1

grammar.latex_env = newline *
space ^ 0 *
V("begin_end") /
function(t)
   return nodes.latex(t)
end





local standalone_display_environments = {
   align = true,
   ["align*"] = true,
   alignat = true,
   ["alignat*"] = true,
   displaymath = true,
   equation = true,
   ["equation*"] = true,
   eqnarray = true,
   ["eqnarray*"] = true,
   flalign = true,
   ["flalign*"] = true,
   gather = true,
   ["gather*"] = true,
   multline = true,
   ["multline*"] = true,
}

local function display_node(content)
   local environment, closing = content:match("^%s*\\begin{([^}]+)}.*\\end{([^}]+)}%s*$")
   if environment == closing and standalone_display_environments[environment] then
      return nodes.latex(content:match("^%s*(.-)%s*$"))
   end
   return nodes.display_math(content)
end

grammar.display_math_dollar = P("$$") *
C((P(1) - P("$$")) ^ 1) *
P("$$") /
display_node

grammar.display_math_bracket = P("\\[") *
C((P(1) - P("\\]")) ^ 1) *
P("\\]") /
display_node

grammar.display_math = newline *
space ^ 0 *
(V("display_math_dollar") + V("display_math_bracket"))










local function indentation(line, initial)
   local columns, index = initial or 0, 1
   while true do
      local character = line:sub(index, index)
      if character == " " then
         columns = columns + 1
      elseif character == "\t" then
         columns = columns + 4 - columns % 4
      else
         break
      end
      index = index + 1
   end
   return columns - (initial or 0), line:sub(index)
end


local function strip_columns(line, count)
   local columns, rest = indentation(line)
   if columns <= count then return rest end
   return (" "):rep(columns - count) .. rest
end














local function list_marker(line)
   local indent, rest = indentation(line)
   if indent > 3 then return nil end
   local kind, marker, tail
   local start = 1
   local bullet, after_bullet = rest:match("^([-*+])(.*)$")
   if bullet then
      kind, marker, tail = "bullet", bullet, after_bullet
   else
      local digits, delimiter, after_digits = rest:match("^(%d+)([.)])(.*)$")
      if digits then
         if #digits > 9 then return nil end
         kind, marker, tail = "decimal", digits .. delimiter, after_digits
         start = tonumber(digits)
      else
         local letter, after_letter = rest:match("^(%l)%)(.*)$")
         if not letter then return nil end
         kind, marker, tail = "alpha", letter .. ")", after_letter
         start = letter:byte() - string.byte("a") + 1
      end
   end
   if tail ~= "" and not tail:match("^[ \t]") then return nil end
   local width = indent + #marker
   local spaces, content = indentation(tail, width)
   if content == "" then
      return { kind = kind, start = start, delimiter = marker:sub(-1), column = width + 1, first = "" }
   elseif spaces >= 5 then

      return { kind = kind, start = start, delimiter = marker:sub(-1), column = width + 1,
first = (" "):rep(spaces - 1) .. content, }
   end
   return { kind = kind, start = start, delimiter = marker:sub(-1), column = width + spaces, first = content }
end

local rule_line = horizontal_space * thematic_break * horizontal_space * -1

local function is_rule(line)
   return lpeg.match(rule_line, line) ~= nil
end



local function line_from(subject, start)
   local stop = subject:find("\n", start, true) or #subject + 1
   return subject:sub(start, stop - 1), stop
end

local function blank(line)
   return not line:find("%S")
end

local function count_lines(text)
   local _, count = text:gsub("\n", "")
   return count
end



















local block_parser = {}























local PROBE = { probing = true }




local function content_lines(map, first, count)
   if not map then return nil end
   local slice = { (map[first] or 1) - 1 }
   for offset = 0, count - 1 do slice[#slice + 1] = map[first + offset] end
   return slice
end



local parse_content
local starts_block




local function ends_in_paragraph(text)
   if blank(text:match("([^\n]*)$")) then return false end
   local blocks = parse_content("\n" .. text, nil, PROBE)
   local last = blocks and blocks[#blocks]
   if last.type == "paragraph" then
      return true
   elseif last.type == "list" then
      local item = last.content[#last.content]
      return item ~= nil and ends_in_paragraph(item.content)
   elseif last.type == "blockquote" then
      return ends_in_paragraph(last.content)
   end
   return false
end



















local function keep_open(state, line)
   if state.open and line:match("^[ \t]*[%a\128-\255]") and not starts_block("\n" .. line, 1) then return end
   state.open = nil
end

local function lazy_continuation(subject, line_start, lines, state)
   local text = line_from(subject, line_start)
   if blank(text) or comments.starts_line(text) or starts_block(subject, line_start - 1) then return false end
   if state.open == nil then state.open = ends_in_paragraph(table.concat(lines, "\n")) end
   return state.open
end




local function scan_list(subject, line_start, scan)
   local line, stop = line_from(subject, line_start)
   if is_rule(line) then return false end
   local marker = list_marker(line)
   if not marker then return false end
   if scan.interrupting and (marker.first == "" or (marker.kind == "decimal" and marker.start ~= 1)) then
      return false
   end
   local delimiter = marker.delimiter
   local list = nodes.raw_list(marker.kind, marker.start, delimiter)
   local finish = stop

   local map, item_line, item_start = scan.lines, scan.first_line, line_start
   while marker do
      local lines = { marker.first }
      local column = marker.column
      local pending = 0
      local lazy = {}
      local next_start = stop + 1
      while next_start <= #subject do
         local text, text_stop = line_from(subject, next_start)
         local indent, rest = indentation(text)
         if rest == "" then

            if #lines == 1 and lines[1] == "" then break end
            pending = pending + 1
         elseif indent >= column then
            for _ = 1, pending do lines[#lines + 1] = "" end
            lines[#lines + 1] = strip_columns(text, column)
            pending = 0
            keep_open(lazy, lines[#lines])
            finish = text_stop

         elseif pending == 0 and not list_marker(text) and
            lazy_continuation(subject, next_start, lines, lazy) then
            lines[#lines + 1] = indent > 3 and text or rest
            finish = text_stop
         else
            break
         end
         next_start = text_stop + 1
      end
      local item = nodes.raw_list_item(table.concat(lines, "\n"))
      if not scan.probing then
         local item_lines = content_lines(map, item_line, #lines)
         if item_lines then positions.block(item, item_lines[2], subject:sub(item_start, finish - 1):match("^%s*(.*)")) end
         item.blocks = parse_content("\n" .. item.content, item_lines, scan)


         local seen = false
         for _, block in ipairs(item.blocks) do
            local source = positions.blocks[block]
            if source then
               local previous = source.line - (item_lines and item_lines[2] or 1)
               if seen and lines[previous] == "" then list.loose = true end
               seen = true
            end
         end
      end
      list.content[#list.content + 1] = item


      marker = nil
      while next_start <= #subject do
         local text, text_stop = line_from(subject, next_start)
         if not blank(text) then
            local sibling = not is_rule(text) and list_marker(text)
            if sibling and sibling.kind == list.kind and sibling.delimiter == delimiter then
               if pending > 0 or next_start > finish + 1 then list.loose = true end
               marker, stop, finish = sibling, text_stop, text_stop
               item_line = item_line and item_line + count_lines(subject:sub(item_start, next_start - 1))
               item_start = next_start
            end
            break
         end
         next_start = text_stop + 1
      end
   end
   return finish, list
end


grammar.list = #(newline * horizontal_space * (S("-*+") + R("09") + R("az") * P(")"))) *
Cmt(newline * Carg(1), scan_list)





grammar.code = Cmt(newline * Carg(1), function(subject, line_start, scan)
   local finish, indent, content_start, closing, info = spans.line_fence(subject, line_start)
   if not finish then return false end
   if scan.fences and not scan.probing then
      local first = scan.first_line
      local last = first + count_lines(subject:sub(line_start, finish - 1))
      scan.fences[scan.lines[first]] = { last_line = scan.lines[last], closed = closing ~= nil }
   end
   local content = subject:sub(content_start, (closing or finish) - 1)
   if indent > 0 then
      content = ("\n" .. content):gsub("\n" .. (" ?"):rep(indent), "\n"):sub(2)
   end
   if closing and info == "tex" then
      return finish, nodes.latex(content)
   end
   if content ~= "" and content:sub(-1) ~= "\n" then
      content = content .. "\n"
   end
   return finish, nodes.code(info, content)
end)







local quote_marker = P(" ") ^ (-3) * P(">") * P(" ") ^ (-1) * Cp()


local function scan_quote(subject, line_start, scan)
   local lines = {}
   local lazy = {}
   local finish
   local next_start = line_start
   local map, first_line = scan.lines, scan.first_line
   while next_start <= #subject do
      local text, text_stop = line_from(subject, next_start)
      local content_start = lpeg.match(quote_marker, text)
      if content_start then
         lines[#lines + 1] = text:sub(content_start)
         keep_open(lazy, lines[#lines])
      elseif #lines > 0 and lazy_continuation(subject, next_start, lines, lazy) then
         local indent, rest = indentation(text)


         if rest:match("^=+[ \t]*$") then rest = "    " .. rest end
         lines[#lines + 1] = indent > 3 and text or rest
      else
         break
      end
      finish = text_stop
      next_start = text_stop + 1
   end
   if #lines == 0 then return false end
   local quote = nodes.blockquote(table.concat(lines, "\n"))
   if not scan.probing then
      quote.blocks = parse_content("\n" .. quote.content, content_lines(map, first_line, #lines), scan)
   end
   return finish, quote
end

grammar.blockquote = #(newline * P(" ") ^ (-3) * P(">")) * Cmt(newline * Carg(1), scan_quote)





local function trim(value)
   return value:match("^%s*(.-)%s*$")
end

local function split_table_row(line)
   line = trim(line)
   local has_pipe = false
   if line:sub(1, 1) == "|" then
      has_pipe = true
      line = line:sub(2)
   end
   if line:sub(-1) == "|" and not spans.is_escaped(line, #line) then
      has_pipe = true
      line = line:sub(1, -2)
   end

   local cells = {}
   local cell_start = 1
   local scanned = links.mask_destinations(line)
   local index = 1

   while index <= #line do
      local character = scanned:sub(index, index)
      local opening, closing = spans.math_span(scanned, index)
      if character == "`" and not spans.is_escaped(scanned, index) then
         index = spans.code_or_run_end(scanned, index)
      elseif closing then
         index = closing + #spans.math_closer(opening) - 1
      elseif opening then
         index = index + #opening - 1
      elseif character == "\\" then
         index = spans.command_end(scanned, index) or index
      elseif character == "|" and not spans.is_escaped(scanned, index) then
         has_pipe = true
         table.insert(cells, trim(line:sub(cell_start, index - 1)))
         cell_start = index + 1
      end
      index = index + 1
   end

   table.insert(cells, trim(line:sub(cell_start)))
   return cells, has_pipe
end

local function table_alignment(separator)
   if separator:match("^:.*:$") then
      return "center"
   elseif separator:match(":$") then
      return "right"
   elseif separator:match("^:") then
      return "left"
   end
   return "default"
end

local raw_table_line = #((P(1) - newline - P("|")) ^ 0 * P("|")) * (P(1) - newline) ^ 1
local table_line = Cmt(C(raw_table_line),
function(_, finish, text)
   local cells, has_pipe = split_table_row(text)
   if not has_pipe then return false end
   return finish, cells
end)
local separator_cell = horizontal_space * P(":") ^ (-1) * P("-") ^ 1 * P(":") ^ (-1) * horizontal_space
local separator_line = C(horizontal_space * P("|") ^ (-1) * separator_cell * (P("|") * separator_cell) ^ 1 * P("|") ^ (-1) * horizontal_space)

grammar.table = newline *
#(raw_table_line * newline * separator_line) *
table_line *
newline *
separator_line *
(newline * table_line) ^ 0 /
function(headers, separator, ...)
   local alignments = {}
   for _, cell in ipairs((split_table_row(separator))) do
      table.insert(alignments, table_alignment(cell))
   end
   return nodes.table(headers, alignments, { ... })
end









local DEFINITION_LINES = 32
grammar.link_definition = Cmt(Cp() * newline * #(P(" ") ^ (-3) * P("[") * -P("^")) * Carg(1),
function(subject, _, start, scan)
   if scan.interrupting then return false end
   local line_ends = {}
   local line_start = start + 1
   repeat
      local newline_at = subject:find("\n", line_start, true)
      line_ends[#line_ends + 1] = (newline_at or #subject + 1) - 1
      line_start = newline_at and newline_at + 1

   until not line_start or #line_ends == DEFINITION_LINES or subject:find("^[ \t]*\n", line_start) or
      subject:find("^[ \t]*$", line_start); for count = #line_ends, 1, -1 do
      local label, target = links.definition(subject:sub(start + 1, line_ends[count]))
      if label then
         return line_ends[count] + 1, { type = "link_definition", label = label,
destination = target.destination, title = target.title, }
      end
   end
   return false
end)





grammar.div_fence = (fence * Cp()) / function(position, delimiter, attributes_text,
   arguments, ending)
   return { type = "div_fence", position = position, ending = ending,
length = #delimiter, attributes = attributes_text, attr = attribute_lists.fence(attributes_text),
arguments = (arguments:gsub("%s+$", "")), }
end






grammar.image = Cmt(newline * horizontal_space * Cp() * P("!["),
function(subject, _, start)
   local match = links.match(subject, start + 1)
   if not match or match.kind ~= "inline" or not links.image_path(match.destination) or
      subject:sub(start, match.finish):find("\n") then
      return nil
   end
   local braces = subject:match("^{([^}\n]*)}", match.finish + 1)
   local finish = match.finish + (braces and #braces + 2 or 0)
   local after = lpeg.match(horizontal_space * line_end * Cp(), subject, finish + 1)
   if not after then return nil end
   local size = {}
   if braces then
      size = attribute_lists.image_size(braces)
      if not size then return nil end
   end
   return after, { type = "image", path = match.destination, width = size.width, height = size.height,
alt = links.image_alt(match.label), }
end)

local lecture = {}
for key, pattern in pairs(grammar) do
   lecture[key] = pattern
end

local end_of_paragraph = #(newline * horizontal_space * (newline + -P(1)) + fence + -P(1))
local function standalone(pattern)
   return Cmt(Cp() * newline * pattern * horizontal_space * end_of_paragraph,
   function(subject, ending, start, node)
      local previous = start - 1
      while previous > 0 and subject:sub(previous, previous):match("[ \t\r]") do
         previous = previous - 1
      end
      local before = subject:sub(1, start - 1):match("([^\n]*)$")
      if previous == 0 or subject:sub(previous, previous) == "\n" or
         lpeg.match(fence, "\n" .. before) then
         return ending, node
      end
   end)
end

lecture.header = newline * C(P(" ") ^ 0) * C(hash ^ 1) * S(" \t") ^ 1 * C(rest_of_line) /
function(indent, hashes, content)
   local heading = nodes.header(#hashes, atx_content(content))
   heading.indented = indent ~= ""
   return heading
end
lecture.slide_break = standalone(thematic_break / function() return { type = "slide_break" } end)
lecture.slide_pause = standalone(P(". . .") / function() return { type = "slide_pause" } end)













local ORDER = { "image", "footnote_definition", "link_definition", "table", "horizontal_rule",
"header", "code", "display_math", "latex_env", "blockquote", "list", }


local function rule(rules, name)
   local single = {}
   for key, pattern in pairs(rules) do single[key] = pattern end
   single[1] = V(name) * Cp()
   return P(single)
end

local function rule_list(rules, first)
   local list = {}
   for _, name in ipairs(first) do list[#list + 1] = rule(rules, name) end
   for _, name in ipairs(ORDER) do list[#list + 1] = rule(rules, name) end
   return list
end

local BLOCK_RULES = rule_list(grammar, { "div_fence" })
local LECTURE_RULES = rule_list(lecture, { "slide_break", "slide_pause", "div_fence" })


local function block_at(rules, subject, position, scan)
   for _, block_rule in ipairs(rules) do
      local node, finish = block_rule:match(subject, position, scan)
      if node and finish > position then return node, finish end
   end
   return nil
end











local setext_headings


local function piece(text)
   if text:find("%S") then return nodes.raw_paragraph(text) end
   return nodes.blank(text)
end

local function add_paragraphs(blocks, text)
   local piece_start, previous_blank = 1, true
   local segment = 1
   while segment <= #text do

      local next_segment = text:find("\n", segment + 1, true) or #text + 1
      local is_blank = not text:sub(segment, next_segment - 1):find("%S")



      if is_blank and not previous_blank then
         blocks[#blocks + 1] = piece(text:sub(piece_start, segment))
         piece_start = segment + 1
      end
      previous_blank = is_blank
      segment = next_segment
   end
   if piece_start <= #text then blocks[#blocks + 1] = piece(text:sub(piece_start)) end
end


local function add_text(blocks, text)
   local parts = {}
   setext_headings(nodes.raw_paragraph(text), parts)
   for _, part in ipairs(parts) do
      if part.type == "paragraph" then add_paragraphs(blocks, part.content) else blocks[#blocks + 1] = part end
   end
end



local function read_blocks(rules, subject, lines, parent)
   local scan = { lines = lines, probing = parent.probing, fences = parent.fences }
   local blocks = {}
   local paragraph_start, paragraph_line
   local open_paragraph = false
   local position = 1
   local line = 1

   local function source_line(subject_line)
      if lines then return lines[subject_line] end
      return subject_line - 1
   end


   local function add_located_text(text, first_line)
      local first = #blocks + 1
      add_text(blocks, text)
      local cursor = 1
      local line_cursor, visible_line = 1, first_line
      for index = first, #blocks do
         local block = blocks[index]
         local at
         if block.type == "paragraph" or block.type == "blank" then
            at = text:find(block.content, cursor, true)
            if at then cursor = at + #block.content end
         elseif block.type == "header" then
            local first_text = block.content:match("[^\n]+")
            at = first_text and text:find(first_text, cursor, true)
            if at then cursor = at + #first_text end
         end
         if at and not (block.type == "blank") then
            local visible = text:find("%S", at) or at

            visible_line = visible_line + count_lines(text:sub(line_cursor, visible - 1))
            line_cursor = visible
            local first_visible = source_line(visible_line)
            if block.type == "paragraph" then
               positions.block(block, first_visible, block.content:match("^%s*(.*)"))
            elseif block.type == "header" then
               local ending = visible
               for _ = 1, count_lines(block.content) + 2 do
                  ending = (text:find("\n", ending, true) or #text + 1) + 1
               end
               positions.block(block, first_visible, text:sub(visible, ending - 2))
               cursor = ending - 1
            end
         end
      end
   end
   while position <= #subject do
      local node, finish
      if subject:byte(position) == 10 then
         scan.first_line, scan.interrupting = line + 1, open_paragraph
         node, finish = block_at(rules, subject, position, scan)
      end
      if node then
         open_paragraph = false
         if paragraph_start then
            add_located_text(subject:sub(paragraph_start, position - 1), paragraph_line)
            paragraph_start = nil
         end
         positions.block(node, source_line(line + 1), subject:sub(position + 1, finish - 1):match("^%s*(.*)"))
         if node.type == "div_fence" then
            node.line = lines and lines[line + 1] or line
            node.column = node.position - position
         end
         if node.type == "table" then
            positions.block(node.headers, source_line(line + 1), "")
            for index, row in ipairs(node.rows) do
               positions.block(row, source_line(line + 2 + index), "")
            end
         end
         blocks[#blocks + 1] = node
      else
         if not paragraph_start then paragraph_start, paragraph_line = position, line end
         finish = subject:find("\n", position + 1, true) or #subject + 1
         open_paragraph = not blank(subject:sub(position, finish - 1))
      end
      line = line + count_lines(subject:sub(position, finish - 1))
      position = finish
   end
   if paragraph_start then add_located_text(subject:sub(paragraph_start), paragraph_line) end
   return blocks
end




setext_headings = function(block, result)
   local content = block.content
   local paragraph_start
   local consumed = 1
   local position = 1
   while position <= #content do
      local line_end_index = content:find("\n", position, true) or #content + 1
      local line = content:sub(position, line_end_index - 1)
      local indent = line:match("^( *)=+[ \t]*$")
      if indent and #indent <= 3 and paragraph_start then




         local before = paragraph_start > consumed and content:sub(consumed, paragraph_start - 2) or ""
         if before:find("%S") then result[#result + 1] = nodes.raw_paragraph(before) end
         local lines = {}
         for text in content:sub(paragraph_start, position - 2):gmatch("[^\n]+") do
            lines[#lines + 1] = text:match("^%s*(.-)%s*$")
         end
         result[#result + 1] = nodes.header(1, table.concat(lines, "\n"))
         consumed, paragraph_start = line_end_index, nil
      elseif line:find("%S") then
         paragraph_start = paragraph_start or position
      else
         paragraph_start = nil
      end
      position = line_end_index + 1
   end
   if consumed == 1 then
      result[#result + 1] = block
   elseif consumed <= #content then
      result[#result + 1] = nodes.raw_paragraph(content:sub(consumed))
   end
end

parse_content = function(text, lines, parent)
   return read_blocks(BLOCK_RULES, text, lines, parent)
end
starts_block = function(subject, newline_position)
   return block_at(BLOCK_RULES, subject, newline_position, { probing = true, interrupting = true }) ~= nil
end




function block_parser.parse(str, lecture_profile, nested, lines,
   fences)
   local root = { probing = false, fences = fences }
   if nested then return parse_content(str, lines, root) end
   return read_blocks(lecture_profile and LECTURE_RULES or BLOCK_RULES, str, lines, root)
end

function block_parser.fence_lines(str, lecture_profile, nested)
   local lines = {}
   for index = 1, count_lines(str) + 1 do lines[index] = index end
   local fences = {}
   block_parser.parse(str, lecture_profile, nested, lines, fences)
   return fences
end




function block_parser.prepare(source, lecture_profile)
   local _, body, metadata_error, metadata_line = front_matter.split((source:gsub("\r\n", "\n")))
   local text = "\n" .. body
   local protected, tokens, masked, fences = comments.protect(text, function(input)
      return block_parser.fence_lines(input, lecture_profile)
   end)
   return { body = body, protected = protected, comments = tokens, masked = masked, fences = fences,
lines = comments.line_numbers(text, protected, tokens), original = positions.source(body, tokens),
metadata_error = metadata_error, metadata_line = metadata_line, }
end

return block_parser
]=], "@src/kladde/parse_blocks.tl"))(...)
end

package.preload["kladde.parse_inlines"] = function(...)
	return assert(load([[
local inline_tokens = require("kladde.inline_tokens")
local emphasis = require("kladde.emphasis")
local positions = require("kladde.positions")
local lpeg = require("lpeg")
local nodes = require("kladde.nodes")
local math_parser = require("kladde.math")
local links = require("kladde.links")
local footnotes = require("kladde.footnotes")
local placeholders = require("kladde.tokens")
local spans = require("kladde.spans")
local character_references = require("kladde.character_references")

















local P, R, S, C, Ct, V, Cp, Cmt = lpeg.P, lpeg.R, lpeg.S, lpeg.C, lpeg.Ct, lpeg.V, lpeg.Cp, lpeg.Cmt

local newline = P("\n")

local marker = S(placeholders.markers)



local function follows_text(subject, index)
   while subject:byte(index) == 32 do index = index - 1 end
   return index > 0 and subject:byte(index) ~= 10
end
local continues = #(S(" \t") ^ 0 * (P(1) - newline))
local trailing_spaces = Cmt(P(" ") ^ 2 * newline * continues, function(subject, after)
   return follows_text(subject, after - 2)
end)
local backslash_break = Cmt(P("\\") * newline * continues, function(subject, after)
   return follows_text(subject, after - 3)
end)
local escape = S("@$`*\\&[") + P("_") + P("~~") + trailing_spaces

local grammar = {}









local comment_token = P("KLADDECOMMENT") * P("X") ^ 0 * R("09") ^ 1 * P("END")
local key_character = (R("az", "AZ", "09") + P("_") + R("\128\255")) - comment_token
grammar.cite_key = C(key_character ^ 1 * (S(":.-+?<>/") ^ 1 * key_character ^ 1) ^ 0)





local group_text = P(1) - S("@;[]`") - marker
grammar.citation_item = Ct(C(P(";") ^ (-1)) * C(group_text ^ 0) * P("@") * V("cite_key") * C(group_text ^ 0))

local function citation_item(prefix, key, suffix)
   local suppress_author = prefix:sub(-1) == "-"
   if suppress_author then prefix = prefix:sub(1, -2) end

   if prefix:find("%S$") then return nil end
   local function clean(text)
      text = text:gsub("%s+", " "):gsub("^[ ,]+", ""):gsub("[ ,;]+$", "")
      return text ~= "" and text or nil
   end
   return { key = key, prefix = clean(prefix), locator = clean(suffix), suppress_author = suppress_author }
end

grammar.paren_citation = Cmt(P("[") * Ct(V("citation_item") * (V("citation_item")) ^ 0) *
(P(";") * S(" \n,") ^ 0) ^ 0 * P("]"),
function(_, after, parts)
   local items = {}
   for index, part in ipairs(parts) do


      local next_part = parts[index + 1]
      if next_part and next_part[1] == "" then
         if part[4]:sub(-1) == "-" then part[4], next_part[2] = part[4]:sub(1, -2), "-" end
         if part[4]:find("[^%s,]") then return false end
      end
      local item = citation_item(part[2], part[3], part[4])
      if not item then return false end
      items[index] = item
   end
   return after, nodes.paren_citation(items)
end)



grammar.citation_at = Cmt(P("@"), function(subject, after)
   local previous = subject:byte(after - 2)
   return not previous or not (previous >= 128 or string.char(previous):match("%w") ~= nil)
end)

grammar.citation = V("citation_at") * V("cite_key") / function(t)
   return nodes.citation(t)
end






local command_only = {}
command_only.command = P("\\") * (1 - S("{[ `") - marker) ^ 1 * (V("brace") + V("bracket")) ^ 0 * -1
command_only.brace = P("{") * (V("brace") + V("bracket") + (P(1) - S("{}[]"))) ^ 0 * P("}")
command_only.bracket = P("[") * (V("brace") + V("bracket") + (P(1) - S("{}[]"))) ^ 0 * P("]")
command_only[1] = V("command")
local raw_command = P(command_only)



grammar.code_span = Cmt(Cp() * P("`"), function(subject, _, start)
   local finish = spans.code_end(subject, start)
   if not finish then return false end
   local run = spans.run_length(subject, start)
   return finish + 1, subject:sub(start + run, finish - run), run
end) / function(content, run)
   if run == 1 and raw_command:match(content) then
      return nodes.latex_cmd(content)
   end


   content = content:gsub("\n", " ")
   if content:match("^ .* $") and content:find("[^ ]") then
      content = content:sub(2, -2)
   end
   return nodes.verbatim(content)
end









local markdown_escapes = {
   ["*"] = true, ["+"] = true, ["<"] = true, [">"] = true, ["|"] = true, ["?"] = true,
}



grammar.latex_cmd = Cmt(Cp() * P("\\"), function(subject, _, start)
   local finish = spans.command_end(subject, start)
   if finish then return finish + 1, nodes.latex_cmd(subject:sub(start, finish)) end
   local symbol = subject:sub(start + 1, start + 1)


   if symbol == "" or placeholders.markers:find(symbol, 1, true) then
      return start + 1, nodes.literal("\\")
   end

   if markdown_escapes[symbol] or (symbol == "`" and subject:sub(start + 2, start + 2) ~= "{") then
      return start + 2, nodes.literal(symbol)
   end
   return start + 2, nodes.latex_cmd(subject:sub(start, start + 1))
end)



grammar.line_break = (backslash_break + trailing_spaces) / function()
   return nodes.line_break()
end



grammar.entity = Cmt(Cp() * P("&"), function(subject, _, start)
   local characters, after = character_references.at(subject, start)
   if characters then return after, nodes.literal(characters) end
   return false
end)






grammar.run = C(P("*") ^ 1 + P("_") ^ 1 + P("~") ^ 2) / function(t)
   return nodes.text(t)
end





grammar.text = C((P(1) - escape) ^ 1) / function(t)
   return nodes.text(t)
end





grammar.final_elements = V("paren_citation") + V("citation") + V("code_span") + V("line_break") + V("latex_cmd") + V("entity")
grammar.elements = V("final_elements") + V("run")



grammar.stray = C(P("`") ^ 1 + S("@$*\\_[~&")) / function(t)
   return nodes.text(t)
end


for _, rule in ipairs({ "elements", "text", "stray" }) do
   grammar[rule] = Cp() * grammar[rule] * Cp() / function(first, node, after)
      positions.offsets[node] = { first = first, last = after - 1 }
      return node
   end
end

grammar[1] = Ct((V("elements") + V("text") + V("stray")) ^ 0)
local inline_pattern = P(grammar) * -1


local function merge_text(list)
   local merged = {}
   for _, node in ipairs(list) do
      local previous = merged[#merged]
      if node.type == "text" and previous and previous.type == "text" then
         local combined = nodes.text(previous.content .. node.content)
         local left, right = positions.ranges[previous], positions.ranges[node]
         if left and right then
            positions.set(combined, { start = left.start, finish = right.finish })
         else
            positions.set(combined, left or right)
         end
         merged[#merged] = combined
      else
         merged[#merged + 1] = node
      end
   end
   return merged
end

local function parse_inlines(str, options)
   options = options or {}
   local function offset_locator(start, locate)
      if not locate then return nil end
      return function(position)
         return locate(start + position - 1)
      end
   end
   local footnote_protected, footnote_tokens, footnote_warnings = footnotes.protect(str, options.resolve_footnote,
   function(content, position)
      return parse_inlines(content, { disable_footnotes = true, resolve_reference = options.resolve_reference,
locate = offset_locator(position, options.locate), })
   end, options.disable_footnotes)
   local locate_after_footnotes = inline_tokens.locator(footnote_protected, footnote_tokens, options.locate)
   local link_protected, link_tokens, link_warnings = links.protect(footnote_protected,
   function(label, position)
      return parse_inlines(label, { allow_display = false, disable_links = true, link_label = true,
disable_footnotes = true, locate = offset_locator(position, locate_after_footnotes), })
   end, { disable_links = options.disable_links, link_label = options.link_label,
   resolve_reference = options.resolve_reference,
   line_at = function(position)
      local line = locate_after_footnotes and locate_after_footnotes(position)
      return line
   end, })
   local locate_after_links = inline_tokens.locator(link_protected, link_tokens, locate_after_footnotes)
   local protected, math_tokens, math_warnings = math_parser.protect_inlines(link_protected, { allow_display = options.allow_display })
   local locate = inline_tokens.locator(protected, math_tokens, locate_after_links)
   local warnings = {}
   for _, warning in ipairs(math_warnings) do
      if locate_after_links then warning.line, warning.column = locate_after_links(warning.position) end
      warnings[#warnings + 1] = warning
   end
   for _, warning in ipairs(link_warnings) do warnings[#warnings + 1] = warning end
   for _, warning in ipairs(footnote_warnings) do
      if not warning.line and warning.position and options.locate then
         warning.line, warning.column = options.locate(warning.position)
         for _, token in ipairs(footnote_tokens) do
            if token.source_start == warning.position then
               positions.ranges[warning] = positions.ranges[token.node]
               break
            end
         end
      end
      warnings[#warnings + 1] = warning
   end


   local parsed = assert(inline_pattern:match(protected), "inline grammar did not match")
   local unmatched
   parsed, unmatched = emphasis.resolve(protected, parsed)
   local expanded = inline_tokens.expand(inline_tokens.expand(
   inline_tokens.expand(parsed, math_tokens, true), link_tokens), footnote_tokens)
   if locate then

      local first = protected:find("[^\n]") or 1
      local last = #(protected:gsub("\n+$", ""))
      nodes.walk(expanded, function(node)
         local span = positions.offsets[node]
         if not span then return false end
         positions.offsets[node] = nil
         local start = math.max(first, span.first)
         local finish = math.min(last, span.last)
         if start <= finish then positions.locate(node, start, finish, locate) end


         if options.link_label and node.type == "text" and node.content:find(placeholders.pattern) then
            span.locate = locate
            positions.offsets[node] = span
         end
         return true
      end)
   end
   for _, node in ipairs(unmatched) do
      local delimiter = (node).content
      local warning = { category = "emphasis", kind = "unclosed", delimiter = delimiter,
message = "unmatched delimiter " .. delimiter .. " kept literal; check the spaces around it", }
      local range = positions.ranges[node]
      if range then
         positions.ranges[warning] = range
         warning.line, warning.column = range.start.line, range.start.column
      end
      warnings[#warnings + 1] = warning
   end
   return merge_text(expanded), warnings
end

return parse_inlines
]], "@src/kladde/parse_inlines.tl"))(...)
end

package.preload["kladde.positions"] = function(...)
	return assert(load([[
































local comment_pattern = "KLADDECOMMENTX*%d+END"

local positions = {}








positions.blocks = setmetatable({}, { __mode = "k" })
positions.ranges = setmetatable({}, { __mode = "k" })
positions.offsets = setmetatable({}, { __mode = "k" })


local located = {
   __index = function(node, key)
      if key == "position" then return positions.ranges[node] end
      return nil
   end,
}

function positions.set(node, range)
   if range then
      positions.ranges[node] = range
      setmetatable(node, located)
   end
end


local function preceding(boundaries, index)
   local low, high = 1, #boundaries
   while low <= high do
      local mid = (low + high) // 2
      if boundaries[mid] <= index then low = mid + 1 else high = mid - 1 end
   end
   return high
end



function positions.remap(text, pattern, widths, locate)
   if not next(widths) then return locate end
   local ends, shifts = {}, {}
   local shift = 0
   for token, after in text:gmatch("(" .. pattern .. ")()") do
      if widths[token] then
         shift = shift + widths[token] - #token
         ends[#ends + 1], shifts[#shifts + 1] = (after) - 1, shift
      end
   end
   if #ends == 0 then return locate end
   return function(index)
      return locate(index + (shifts[preceding(ends, index)] or 0))
   end
end



local function column_of(source, part, column)
   if not column and #part > 0 and source:sub(-#part) == part then return #source - #part + 1 end
   local start = source:find(part, column or 1, true)
   if start then return start end
   local indent = part:match("^[ \t]*")
   local visible = source:find(part:sub(#indent + 1), column or 1, true)
   return visible and visible - #indent or 1
end



function positions.locator(content, line, source, column)
   if not line then return nil end
   local expanded = content:gsub(comment_pattern, source.comments)
   local starts, columns = {}, {}
   local leading = expanded:match("^%s*")
   local _, skips = leading:gsub("\n", "")
   local first = line - skips
   local cursor = 1
   for part in (expanded .. "\n"):gmatch("([^\n]*)\n") do
      local start = column_of(source.lines[first + #starts] or "", part, column)
      starts[#starts + 1], columns[#columns + 1] = cursor, start
      cursor = cursor + #part + 1
      column = nil
   end
   local function locate(index)
      local row = preceding(starts, index)
      return first + row - 1, math.max(1, columns[row] + index - starts[row])
   end
   return positions.remap(content, comment_pattern, source.widths, locate)
end

function positions.locate(node, first, last, locate)
   local line, column = locate(first)
   local ending, final = locate(last)
   if line and ending and line > 0 then
      positions.set(node, { start = { line = line, column = column }, finish = { line = ending, column = final } })
   end
end


function positions.slice(parent, child, first, last)
   local span = positions.offsets[parent]
   if span and span.locate then
      positions.locate(child, span.first + first - 1, span.first + last - 1, span.locate)
   elseif span then
      positions.offsets[child] = { first = span.first + first - 1, last = span.first + last - 1 }
   end
end


function positions.source(body, tokens)
   local lines = {}
   local originals = {}
   local widths = {}
   for text in (body .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = text end
   for _, token in ipairs(tokens) do
      originals[token.token] = token.original
      widths[token.token] = #originals[token.token]
   end
   return { lines = lines, comments = originals, widths = widths }
end

function positions.line(node)
   local raw = positions.blocks[node]
   return raw and raw.line
end



function positions.block(node, line, text)
   if line then positions.blocks[node] = { line = line, text = text } end
end

function positions.block_range(raw, source)
   local block = positions.blocks[raw]
   if not block then return nil end
   local text = block.text:gsub(comment_pattern, source.comments):gsub("%s+$", "")
   local first = text:match("^[^\n]*")
   local last = text:match("^.*\n(.*)$") or text
   local _, breaks = text:gsub("\n", "")
   local line = block.line
   local ending = line + breaks
   local start = column_of(source.lines[line] or "", first)


   local finish = column_of(source.lines[ending] or "", last, breaks > 0 and 1 or nil) + #last - 1
   return {
      start = { line = line, column = start },
      finish = { line = ending, column = finish },
   }
end

function positions.resolve_block(node, raw, source)
   positions.set(node, positions.block_range(raw, source))
   positions.blocks[raw] = nil
end

return positions
]], "@src/kladde/positions.tl"))(...)
end

package.preload["kladde.punctuation"] = function(...)
	return assert(load([[

local boundaries = {
   33, 48, 58, 65, 91, 97, 123, 127, 161, 170, 171, 173,
   174, 178, 180, 181, 182, 185, 187, 188, 191, 192, 215, 216,
   247, 248, 706, 710, 722, 736, 741, 748, 749, 750, 751, 768,
   885, 886, 894, 895, 900, 902, 903, 904, 1014, 1015, 1154, 1155,
   1370, 1376, 1417, 1419, 1421, 1424, 1470, 1471, 1472, 1473, 1475, 1476,
   1478, 1479, 1523, 1525, 1542, 1552, 1563, 1564, 1565, 1568, 1642, 1646,
   1748, 1749, 1758, 1759, 1769, 1770, 1789, 1791, 1792, 1806, 2038, 2042,
   2046, 2048, 2096, 2111, 2142, 2143, 2184, 2185, 2404, 2406, 2416, 2417,
   2546, 2548, 2554, 2556, 2557, 2558, 2678, 2679, 2800, 2802, 2928, 2929,
   3059, 3067, 3191, 3192, 3199, 3200, 3204, 3205, 3407, 3408, 3449, 3450,
   3572, 3573, 3647, 3648, 3663, 3664, 3674, 3676, 3841, 3864, 3866, 3872,
   3892, 3893, 3894, 3895, 3896, 3897, 3898, 3902, 3973, 3974, 4030, 4038,
   4039, 4045, 4046, 4059, 4170, 4176, 4254, 4256, 4347, 4348, 4960, 4969,
   5008, 5018, 5120, 5121, 5741, 5743, 5787, 5789, 5867, 5870, 5941, 5943,
   6100, 6103, 6104, 6108, 6144, 6155, 6464, 6465, 6468, 6470, 6622, 6656,
   6686, 6688, 6816, 6823, 6824, 6830, 6990, 6992, 7002, 7019, 7028, 7040,
   7164, 7168, 7227, 7232, 7294, 7296, 7360, 7368, 7379, 7380, 8125, 8126,
   8127, 8130, 8141, 8144, 8157, 8160, 8173, 8176, 8189, 8191, 8208, 8232,
   8240, 8287, 8314, 8319, 8330, 8335, 8352, 8386, 8448, 8450, 8451, 8455,
   8456, 8458, 8468, 8469, 8470, 8473, 8478, 8484, 8485, 8486, 8487, 8488,
   8489, 8490, 8494, 8495, 8506, 8508, 8512, 8517, 8522, 8526, 8527, 8528,
   8586, 8588, 8592, 9258, 9280, 9291, 9372, 9450, 9472, 10102, 10132, 11124,
   11126, 11264, 11493, 11499, 11513, 11517, 11518, 11520, 11632, 11633, 11776, 11823,
   11824, 11870, 11904, 11930, 11931, 12020, 12032, 12246, 12272, 12288, 12289, 12293,
   12296, 12321, 12336, 12337, 12342, 12344, 12349, 12352, 12443, 12445, 12448, 12449,
   12539, 12540, 12688, 12690, 12694, 12704, 12736, 12774, 12783, 12784, 12800, 12831,
   12842, 12872, 12880, 12881, 12896, 12928, 12938, 12977, 12992, 13312, 19904, 19968,
   42128, 42183, 42238, 42240, 42509, 42512, 42611, 42612, 42622, 42623, 42738, 42744,
   42752, 42775, 42784, 42786, 42889, 42891, 43048, 43052, 43062, 43066, 43124, 43128,
   43214, 43216, 43256, 43259, 43260, 43261, 43310, 43312, 43359, 43360, 43457, 43470,
   43486, 43488, 43612, 43616, 43639, 43642, 43742, 43744, 43760, 43762, 43867, 43868,
   43882, 43884, 44011, 44012, 64297, 64298, 64434, 64467, 64830, 64848, 64912, 64914,
   64968, 64976, 65020, 65024, 65040, 65050, 65072, 65107, 65108, 65127, 65128, 65132,
   65281, 65296, 65306, 65313, 65339, 65345, 65371, 65382, 65504, 65511, 65512, 65519,
   65532, 65534, 65792, 65795, 65847, 65856, 65913, 65930, 65932, 65935, 65936, 65949,
   65952, 65953, 66000, 66045, 66463, 66464, 66512, 66513, 66927, 66928, 67671, 67672,
   67703, 67705, 67871, 67872, 67903, 67904, 68176, 68185, 68223, 68224, 68296, 68297,
   68336, 68343, 68409, 68416, 68505, 68509, 68974, 68975, 69006, 69008, 69293, 69294,
   69328, 69337, 69461, 69466, 69510, 69514, 69703, 69710, 69819, 69821, 69822, 69826,
   69952, 69956, 70004, 70006, 70085, 70089, 70093, 70094, 70107, 70108, 70109, 70112,
   70200, 70206, 70313, 70314, 70612, 70614, 70615, 70617, 70731, 70736, 70746, 70748,
   70749, 70750, 70854, 70855, 71105, 71128, 71233, 71236, 71264, 71277, 71353, 71354,
   71484, 71488, 71739, 71740, 72004, 72007, 72162, 72163, 72255, 72263, 72346, 72349,
   72350, 72355, 72448, 72458, 72673, 72674, 72769, 72774, 72816, 72818, 73463, 73465,
   73539, 73552, 73685, 73714, 73727, 73728, 74864, 74869, 77809, 77811, 92782, 92784,
   92917, 92918, 92983, 92992, 92996, 92998, 93549, 93552, 93847, 93851, 94178, 94179,
   113820, 113821, 113823, 113824, 117760, 118000, 118010, 118013, 118016, 118452, 118458, 118481,
   118496, 118513, 118608, 118724, 118784, 119030, 119040, 119079, 119081, 119141, 119146, 119149,
   119171, 119173, 119180, 119210, 119214, 119275, 119296, 119362, 119365, 119366, 119552, 119639,
   120513, 120514, 120539, 120540, 120571, 120572, 120597, 120598, 120629, 120630, 120655, 120656,
   120687, 120688, 120713, 120714, 120745, 120746, 120771, 120772, 120832, 121344, 121399, 121403,
   121453, 121461, 121462, 121476, 121477, 121484, 123215, 123216, 123647, 123648, 124415, 124416,
   125278, 125280, 126124, 126125, 126128, 126129, 126254, 126255, 126704, 126706, 126976, 127020,
   127024, 127124, 127136, 127151, 127153, 127168, 127169, 127184, 127185, 127222, 127245, 127406,
   127462, 127491, 127504, 127548, 127552, 127561, 127568, 127570, 127584, 127590, 127744, 128729,
   128732, 128749, 128752, 128765, 128768, 128986, 128992, 129004, 129008, 129009, 129024, 129036,
   129040, 129096, 129104, 129114, 129120, 129160, 129168, 129198, 129200, 129212, 129216, 129218,
   129232, 129241, 129280, 129624, 129632, 129646, 129648, 129661, 129664, 129675, 129678, 129735,
   129736, 129737, 129741, 129757, 129759, 129771, 129775, 129785, 129792, 129939, 129940, 130032,
   130042, 130043,
}
return boundaries
]], "@src/kladde/punctuation.tl"))(...)
end

package.preload["kladde.settings"] = function(...)
	return assert(load([[


















































local settings = {}






local FORMATS = { "text", "handout", "slides" }
local SLIDE_LEVELS = { "1", "2", "3", "4", "5", "6" }
local H1 = { "section", "frame", "hide", "outline" }
local AUDIENCES = { "student", "instructor" }

settings.options = {
   { field = "output", kind = "text", flags = { "-o", "--output" } },
   { field = "formats", kind = "list", flags = { "--format" }, key = "format", values = FORMATS, marks = true },
   { field = "audiences", kind = "list", flags = { "--audience" }, key = "audience", values = AUDIENCES, marks = true },
   { field = "variant", kind = "text", flags = { "--variant" } },
   { field = "title", kind = "text", flags = { "--title" }, key = "title" },
   { field = "author", kind = "text", flags = { "--author" }, key = "author" },
   { field = "date", kind = "text", flags = { "--date" }, key = "date" },
   { field = "paper", kind = "text", flags = { "--paper" }, key = "paper", values = { "a4", "letter" } },
   { field = "language", kind = "text", flags = { "--language" }, key = "language",
pattern = "^%a[%w-]*$", expects = "one Babel language name", },
   { field = "font_size", kind = "text", flags = { "--font-size" }, key = "font-size", values = { "10", "11", "12" } },
   { field = "template", kind = "path", flags = { "--template" }, key = "template", marks = true },
   { field = "title_image", kind = "path", flags = { "--title-image" }, key = "title-image" },
   { field = "slide_level", kind = "text", flags = { "--slide-level" }, key = "slide-level", values = SLIDE_LEVELS, marks = true },
   { field = "h1", kind = "text", flags = { "--h1" }, key = "h1", values = H1, marks = true },
   { field = "citation_style", kind = "text", flags = { "--citation-style" }, key = "citation-style",
pattern = "^%a[%w-]*$", expects = "one biblatex style name", },
   { field = "log_file", kind = "text", flags = { "--log-file" } },
   { field = "png", kind = "text", flags = { "--png" } },
   { field = "bibliography", kind = "paths", flags = { "--bibliography" } },
   { field = "document_bibliography", kind = "paths", key = "bibliography" },
   { field = "instructor", kind = "flag", flags = { "--instructor" } },
   { field = "watch", kind = "flag", flags = { "--watch" } },
   { field = "verbose", kind = "flag", flags = { "-v", "--verbose" } },
   { field = "clean", kind = "flag", flags = { "--clean" } },
   { field = "clean_all", kind = "flag", flags = { "--clean-all" } },
   { field = "toc", kind = "flag", flags = { "--toc" }, key = "toc" },
   { field = "numbered", kind = "flag", flags = { "--numbered" }, key = "numbered" },
   { field = "writing_margin", kind = "flag", flags = { "--writing-margin" }, key = "writing-margin", marks = true },
   { field = "no_footer", kind = "flag", flags = { "--no-footer" }, key = "no-footer" },
   { field = "speaker_notes", kind = "flag", flags = { "--speaker-notes" } },
   { field = "no_bibliography", kind = "flag", flags = { "--no-bibliography" }, key = "no-bibliography" },
   { field = "json", kind = "flag", flags = { "--json" } },
}

settings.converter = {
   { field = "profile", key = "profile", values = { "handout", "slides" } },
   { field = "slide_level", key = "slide-level", values = SLIDE_LEVELS },
   { field = "h1", key = "h1", values = H1 },
   { field = "code", key = "code", values = { "verbatim", "listings" } },
   { field = "subtitles", key = "subtitles", values = { "true", "false" } },
   { field = "audience", key = "audience", values = AUDIENCES },
   { field = "citation", key = "citation" },
   { field = "paren_citation", key = "paren-citation" },

   { field = "header", key = "header" },
   { field = "save_dir", key = "save-dir" },

   { field = "document_id" },
}

local by_key = {}
local by_field = {}
for _, option in ipairs(settings.options) do
   if option.key then by_key[option.key] = option end
   by_field[option.field] = option
end
local converter_by_field = {}
for _, option in ipairs(settings.converter) do converter_by_field[option.field] = option end


function settings.entry(key)
   return by_key[(key:gsub("_", "-"))]
end


function settings.marking_keys()
   local keys = {}
   for _, option in ipairs(settings.options) do
      if option.marks then keys[#keys + 1] = option.key end
   end
   return keys
end

function settings.keys(metadata)
   local keys = {}
   for key in pairs(metadata) do keys[#keys + 1] = key end
   table.sort(keys)
   return keys
end


local function option_error(option, value)
   if option.pattern then
      if not value:match(option.pattern) then return option.expects end
   elseif option.values then
      for _, allowed in ipairs(option.values) do
         if value == allowed then return nil end
      end
      return "one of " .. table.concat(option.values, ", ")
   end
   return nil
end



function settings.value_error(field, value)
   local option = by_field[field]
   return option and option_error(option, value)
end



function settings.converter_error(field, value)
   local option = converter_by_field[field]
   local values = option.values
   for _, allowed in ipairs(values) do
      if value == allowed then return nil end
   end
   return ("%s must be %s or %s"):format(option.key, table.concat(values, ", ", 1, #values - 1), values[#values])
end

function settings.list(value)
   if type(value) == "string" then return { value } end
   if type(value) == "table" then return value end
   return {}
end




function settings.converter_config(format, slide_level, h1)
   local config = {}
   if format ~= "text" then
      config.profile = format
      config.slide_level = slide_level
      if format == "slides" then config.h1 = h1 end
   end
   return config
end



function settings.problem(key, value)
   local option = settings.entry(key)
   if not option then return nil end
   local kind = option.kind
   local expected
   if kind == "flag" then
      if not (type(value) == "boolean") then expected = "true or false" end
   elseif kind == "list" or kind == "paths" then
      if type(value) == "boolean" then
         expected = kind == "list" and "a value or a list of values" or "a file or a list of files"
      elseif kind == "list" then
         for _, item in ipairs(settings.list(value)) do
            expected = option_error(option, item)
            if expected then break end
         end
      end
   elseif type(value) == "table" then
      expected = "a single value"
   else
      expected = option_error(option, tostring(value))
   end
   if expected then return ("key %s expects %s"):format(key, expected) end
   return nil
end

return settings
]], "@src/kladde/settings.tl"))(...)
end

package.preload["kladde.spans"] = function(...)
	return assert(load([[





local placeholders = require("kladde.tokens")

local spans = {}


function spans.is_escaped(input, position)
   local index = position - 1
   while index >= 1 and input:byte(index) == 92 do index = index - 1 end
   return (position - 1 - index) % 2 == 1
end


function spans.find_unescaped(input, delimiter, start)
   local index = input:find(delimiter, start, true)
   while index and spans.is_escaped(input, index) do
      index = input:find(delimiter, index + #delimiter, true)
   end
   return index
end



local function paragraph_end(source, position)
   return (source:find("\n[ \t]*\n", position))
end


function spans.run_length(source, position)
   local run = source:match("^`+", position)
   return run and #run or 0
end





function spans.code_end(source, position)
   if source:sub(position, position) ~= "`" or spans.is_escaped(source, position) then
      return nil
   end
   local length = spans.run_length(source, position)
   local limit = paragraph_end(source, position + length) or #source + 1
   local index = position + length
   while true do
      local first, last = source:find("`+", index)
      if not first or first >= limit then return nil end
      if last - first + 1 == length then return last end
      index = last + 1
   end
end



function spans.code_or_run_end(source, position)
   return spans.code_end(source, position) or position + spans.run_length(source, position) - 1
end


function spans.find_closing(source, delimiter, start)
   local limit = paragraph_end(source, start) or #source + 1
   local found = spans.find_unescaped(source, delimiter, start)
   if found and found < limit then return found end
   return nil
end




function spans.math_span(source, position)
   local character = source:sub(position, position)
   local pair = source:sub(position, position + 1)
   if (pair == "\\(" or pair == "\\[") and not spans.is_escaped(source, position) then
      return pair, spans.find_closing(source, pair == "\\(" and "\\)" or "\\]", position + 2)
   end
   if character ~= "$" or spans.is_escaped(source, position) then return nil end
   if pair == "$$" then
      return "$$", spans.find_closing(source, "$$", position + 2)
   end
   local closing = spans.find_closing(source, "$", position + 1)
   while closing and source:sub(closing, closing + 1) == "$$" do
      closing = spans.find_closing(source, "$", closing + 2)
   end
   return "$", closing
end


function spans.math_closer(opening)
   if opening == "\\(" then return "\\)" end
   if opening == "\\[" then return "\\]" end
   return opening
end








local function argument_end(source, index)
   local optional = source:sub(index, index) == "["
   local braces, brackets = optional and 0 or 1, optional and 1 or 0
   local group = index + 1
   while group <= #source do
      local character = source:sub(group, group)
      if placeholders.markers:find(character, 1, true) then return nil, "placeholder" end
      if character == "\\" then
         local escaped = source:sub(group + 1, group + 1)
         if escaped ~= "" and placeholders.markers:find(escaped, 1, true) then return nil, "placeholder" end
         group = group + 1
      elseif character == "{" then
         braces = braces + 1
      elseif character == "%" and optional then
         return nil, "invalid"
      elseif character == "}" then
         if braces == 0 then return nil, "invalid" end
         braces = braces - 1
         if not optional and braces == 0 then return group end
      elseif optional and braces == 0 then
         if character == "[" then brackets = brackets + 1 end
         if character == "]" then
            brackets = brackets - 1
            if brackets == 0 then return group end
         end
      end
      group = group + 1
   end
   return nil, "unclosed"
end




function spans.command_end(source, position)
   local command = source:match("^\\[%a@]+%*?", position)
   if not command then return nil end
   local index = position + #command
   while source:sub(index, index) == "{" or source:sub(index, index) == "[" do
      local optional = source:sub(index, index) == "["
      local last, problem = argument_end(source, index)


      if problem == "unclosed" and not optional then return #source end
      if not last then break end




      if optional and (source:sub(last + 1, last + 1) == "(" or placeholders.is_paren(source, last + 1)) then break end
      index = last + 1
   end
   return index - 1
end




function spans.line_fence(source, position)
   local indent = #source:match("^ ? ? ?", position)
   local opening = position + indent
   local character = source:sub(opening, opening)
   if character ~= "`" and character ~= "~" then return nil end
   local run, info = source:match("^(" .. character .. "+)([^\n]*)", opening)
   if #run < 3 or (character == "`" and info:find("`", 1, true)) then return nil end
   local newline = source:find("\n", opening, true) or #source + 1
   local content = math.min(newline + 1, #source + 1)
   local line = content
   local closing = "^ ? ? ?(" .. character .. "+)[ \t]*$"
   while line <= #source do
      local stop = source:find("\n", line, true) or #source + 1
      local candidate = source:sub(line, stop - 1):match(closing)
      if candidate and #candidate >= #run then return stop, indent, content, line, info end
      line = stop + 1
   end
   return #source + 1, indent, content, nil, info
end

return spans
]], "@src/kladde/spans.tl"))(...)
end

package.preload["kladde.tokens"] = function(...)
	return assert(load([[





local START = string.char(30)
local FINISH = string.char(31)

local tokens = {}








tokens.PAREN = "P"

tokens.markers = START .. FINISH
tokens.pattern = START .. "%a+%d+" .. FINISH




function tokens.prefix(source, kind)
   local prefix = START .. kind
   while source:find(prefix, 1, true) do
      prefix = prefix .. "x"
   end
   return prefix
end




function tokens.is_paren(source, position)
   return source:match("^" .. START .. tokens.PAREN .. "x*%d", position) ~= nil
end


function tokens.make(prefix, index)
   return prefix .. tostring(index) .. FINISH
end

return tokens
]], "@src/kladde/tokens.tl"))(...)
end

package.preload["kladde.write"] = function(...)
	return assert(load([[
local attributes = require("kladde.attributes")
local comments = require("kladde.comments")
local links = require("kladde.links")
local nodes = require("kladde.nodes")
local positions = require("kladde.positions")





















local function inner(out)
   return { parts = {}, marks = out.marks, notes = out.notes }
end

local function emit(out, ...)
   for index = 1, select("#", ...) do
      out.parts[#out.parts + 1] = select(index, ...)
   end
end



local function mark(out, node, kind)
   local range = out.marks and positions.ranges[node]
   if range then
      out.marks[#out.marks + 1] = range
      emit(out, "\1" .. tostring(#out.marks) .. kind .. "\2")
   end
end

local MARKER = "\1(%d+)([pf]?)\2"
local KINDS = { [""] = 0, p = 1, f = 2 }
local find_marker = string.find


local function split_trailing_markers(text)
   local cut = #text + 1
   while true do
      local start = text:sub(1, cut - 1):find("\1%d+[pf]?\2$")
      if not start then break end
      cut = start
   end
   return text:sub(1, cut - 1), text:sub(cut)
end





local function remove_trailing_indent(out)
   local parts = out.parts
   local first = #parts + 1
   local body, markers
   repeat
      first = first - 1
      body, markers = split_trailing_markers(table.concat(parts, "", math.max(first, 1)))
   until first <= 1 or body:find("[^ \t]")
   first = math.max(first, 1)
   local trimmed, removed = body:gsub("\n[ \t]+$", "\n")
   if removed == 0 then return false end
   for index = #parts, first + 1, -1 do parts[index] = nil end
   parts[first] = trimmed .. markers
   return true
end


local function drop_first_newline(text)
   local prefix = 0
   while true do
      local _, finish = text:find("^\1%d+[pf]?\2", prefix + 1)
      if not finish then break end
      prefix = finish
   end
   return text:sub(1, prefix) .. text:sub(prefix + 2)
end





local function source_map(text, ranges)
   local parts = {}
   local map = {}
   local line, position = 1, 1
   while true do
      local start, finish, number, kind = find_marker(text, MARKER, position)
      if not start then break end
      local before = text:sub(position, start - 1)
      parts[#parts + 1] = before
      local _, newlines = before:gsub("\n", "")
      line = line + newlines

      local cursor, skipped = finish + 1, 0
      while true do
         local space = text:match("^%s*", cursor)
         local _, count = space:gsub("\n", "")
         skipped, cursor = skipped + count, cursor + #space
         local _, marker_end = text:find("^\1%d+[pf]?\2", cursor)
         if not marker_end then break end
         cursor = marker_end + 1
      end
      local range = ranges[math.tointeger(tonumber(number))]
      map[#map + 1] = { line + skipped, range.start.line, KINDS[kind],
range.start.column, range.finish.line, range.finish.column, }
      position = finish + 1
   end
   parts[#parts + 1] = text:sub(position)
   return table.concat(parts), map
end





local function text_length(text)
   local _, count = comments.strip(text):gsub("[^\128-\191]", "")
   return count
end




local TEXT_NODES = { text = true, verbatim = true, latex_cmd = true, citation = true,
inline_math = true, display_math = true, literal = true, blank = true, latex = true, }

local function cell_length(list)
   local length = 0
   nodes.walk(list, function(node)
      if TEXT_NODES[node.type] then
         length = length + text_length((node).content)
      elseif node.type == "paren_citation" then
         for _, key in ipairs(node.content) do length = length + text_length(key) end
      end
      return not (node.type == "table")
   end)
   return length
end

local COLUMN_LETTERS = { left = "l", default = "l", center = "c", right = "r" }






local function table_columns(ast)
   local count = #ast.alignments
   local compact = {}
   local text_columns = 0
   for index = 1, count do
      local maximum = cell_length(ast.headers[index] or {})
      local total = maximum
      for _, row in ipairs(ast.rows) do
         local length = cell_length(row[index] or {})
         maximum = math.max(maximum, length)
         total = total + length
      end
      compact[index] = maximum <= 18 and total / (#ast.rows + 1) <= 10
      if not compact[index] then text_columns = text_columns + 1 end
   end

   local columns = {}
   for index, align in ipairs(ast.alignments) do
      local letter = COLUMN_LETTERS[align] or "l"
      columns[index] = (compact[index] and text_columns > 0) and letter or letter:upper()
   end
   return "@{}" .. table.concat(columns) .. "@{}"
end


local write_blocks






local function write_text(text)
   return (text:gsub("[&%%_#]", "\\%0"))
end



local INLINE_CODE_ESCAPES = {
   ["\\"] = "\\textbackslash{}",
   ["^"] = "\\textasciicircum{}",
   ["~"] = "\\textasciitilde{}",

   ["`"] = "\\textasciigrave{}",

   ['"'] = "\\textquotedbl{}",
}

local function write_inline_code(text)
   return (text:gsub("[\\%%{}#&_$^~`\"]", function(character)
      return INLINE_CODE_ESCAPES[character] or "\\" .. character
   end))
end


local function write_annotation(text)
   return write_inline_code((text:gsub("%s+", " ")))
end

local function has_verbatim(blocks)
   return nodes.any(blocks, function(node)
      return node.type == "code" or (node.type == "latex" and node.content:find("\\begin{verbatim", 1, true) ~= nil)
   end)
end





local write_inline
local write_block

local function walk_nodes(list, out, config)
   for _, node in ipairs(list) do
      write_inline(node, out, config)
   end
end


local function wrap(command, content, out, config)
   emit(out, command, "{")
   walk_nodes(content, out, config)
   emit(out, "}")
end

local function write_header(ast, out, config)

   local level = math.min(ast.level, #config.header)
   emit(out, "\n\\", config.header[level], "{")
   walk_nodes(ast.content, out, config)
   emit(out, "}")
   if ast.attr and ast.attr.id then emit(out, "\\label{", ast.attr.id, "}") end
end


local ALIGNMENTS = { t = true, c = true, b = true }


local function write_note(blocks, config)
   local text = write_blocks(blocks, config, { parts = {} }, true)
   return (text:match("^%s*(.-)%s*$"))
end



local function frame_options(attr)
   local options = {}
   for _, class in ipairs(attr and attr.classes or {}) do
      if not attributes.visibility[class] then options[#options + 1] = class end
   end
   for _, pair in ipairs(attr and attr.pairs or {}) do options[#options + 1] = pair[1] .. "=" .. pair[2] end
   return options
end

local function write_slide_frame(ast, out, config)
   local given = frame_options(ast.attr)
   local options = {}
   local aligned, fragile = false, false
   for _, option in ipairs(given) do
      if ALIGNMENTS[option] then aligned = true end
      if option == "fragile" then fragile = true end
   end
   if not aligned then options[1] = "t" end
   for _, option in ipairs(given) do options[#options + 1] = option end
   if not fragile and has_verbatim(ast.content) then options[#options + 1] = "fragile" end
   local id = ast.attr and ast.attr.id
   if id then options[#options + 1] = "label=" .. id end
   emit(out, "\n\\begin{frame}", attributes.overlay(ast.attr and ast.attr.overlay), "[", table.concat(options, ","), "]\n")
   if ast.title then
      emit(out, "\\frametitle{")
      walk_nodes(ast.title, out, config)
      emit(out, "}\n")
   end
   if ast.subtitle then
      emit(out, "\\framesubtitle{")
      walk_nodes(ast.subtitle, out, config)
      emit(out, "}\n")
      if ast.subtitle_id then emit(out, "\\phantomsection\\label{", ast.subtitle_id, "}\n") end
   end
   if ast.footer then
      emit(out, "\\SlideFooter{", write_annotation(ast.footer), "}\n")
   end
   if ast.notes and #ast.notes > 0 then
      local notes = {}
      for _, note in ipairs(ast.notes) do
         notes[#notes + 1] = write_note(note, config)
      end
      emit(out, "\\note{", table.concat(notes, "\\par\n"), "}\n")
   end
   emit(out, write_blocks(ast.content, config, inner(out), true))


   mark(out, ast, "f")
   emit(out, "\n\\end{frame}\n")
end

local function write_slide_subheading(ast, out, config)
   emit(out, "\n\\KladdeSubtitle{")
   walk_nodes(ast.content, out, config)
   emit(out, "}")
   if ast.id then emit(out, "\\phantomsection\\label{", ast.id, "}") end
   emit(out, "\\par\n")
end


local function write_span(ast, out, config)
   local overlay = config.profile == "slides" and attributes.overlay(ast.overlay) or ""
   for _, class in ipairs(ast.classes) do emit(out, "\\", class, overlay, "{") end
   walk_nodes(ast.content, out, config)
   emit(out, string.rep("}", #ast.classes))
end

local function write_code(ast, out, config)
   if config.code == "listings" then
      local language = ast.code_type and ast.code_type:match("^[%w+#_-]+") or nil
      emit(out, "\n\\begin{lstlisting}", language and ("[language=" .. language .. "]") or "", "\n",
      ast.content, "\\end{lstlisting}")
   else
      emit(out, "\n\\begin{verbatim}\n", ast.content, "\\end{verbatim}")
   end
end

local function write_lecture_annotations(ast, out, config)
   if ast.footer then
      emit(out, "\n\\KladdeHandoutFooter{", write_annotation(ast.footer), "}\n")
   end
   for _, note in ipairs(ast.notes) do
      emit(out, "\n\\begin{KladdeHandoutNote}", write_note(note, config), "\\end{KladdeHandoutNote}\n")
   end
end




local function size_keys(size)
   local function dimension(value, relative_to)
      local percent = value:match("^(%d*%.?%d+)%%$")
      if not percent then return value end
      return (string.format("%.4f", tonumber(percent) / 100):gsub("0+$", ""):gsub("%.$", "")) .. relative_to
   end
   local keys = ""
   if size.width then keys = keys .. "width=" .. dimension(size.width, "\\linewidth") .. "," end
   if size.height then keys = keys .. "height=" .. dimension(size.height, "\\textheight") .. "," end
   if size.width and size.height then keys = keys .. "keepaspectratio," end
   return keys
end



local ALT_ESCAPES = {
   ["\\"] = "\\textbackslash{}", ["{"] = "\\{", ["}"] = "\\}", ["~"] = "\\textasciitilde{}",
   ["^"] = "\\textasciicircum{}",
}

local function alt_key(alt)
   if not alt then return "" end
   return "[alt={" .. alt:gsub("[\\{}$&#%%_~^]", function(character)
      return ALT_ESCAPES[character] or "\\" .. character
   end) .. "}]"
end


local function write_image(ast, out)
   emit(out, ast.type == "image" and "\n" or "", "\\adjustbox{", size_keys({ width = ast.width, height = ast.height }),
   "max width=\\linewidth}{\\includegraphics", alt_key(ast.alt), "{", ast.path, "}}")
end




local function write_div(div, out, config)
   local slides = config.profile == "slides"
   local kind = div.kind
   if kind == "environment" then
      emit(out, "\n\\begin{", div.name, "}", attributes.overlay(div.overlay), div.arguments)
      if div.heading then
         emit(out, "{")
         walk_nodes(div.heading, out, config)
         emit(out, "}")
      end
   elseif kind == "columns" then

      if slides then emit(out, "\n\\begin{KladdeColumns}", div.arguments) end
   elseif kind == "column" then
      if slides and div.arguments ~= "" then
         emit(out, "\n\\begin{column}", div.arguments)
      elseif slides and div.count then
         emit(out, "\n\\begin{column}{\\KladdeColumnWidth{", tostring(div.count), "}}")
      else
         emit(out, "\n\\par")
      end
   elseif kind == "figure" then
      emit(out, "\n\\begin{KladdeFigure}\n\\begin{adjustbox}{",
      size_keys({ width = div.width, height = div.height }), "max width=\\linewidth}")
   elseif kind == "caption" then
      emit(out, "\n\\end{adjustbox}\\par")
   end
   for _, child in ipairs(div.content) do write_block(child, out, config) end
   mark(out, div.closing, "")
   if kind == "environment" then
      emit(out, "\n\\end{", div.name, "}")
   elseif kind == "columns" then
      if slides then emit(out, "\n\\end{KladdeColumns}") end
   elseif kind == "column" then
      emit(out, slides and "\n\\end{column}" or "\n\\par")
   elseif kind == "figure" then
      if not div.caption then emit(out, "\n\\end{adjustbox}") end
      emit(out, "\n\\end{KladdeFigure}")
   end
end

local function write_list(ast, out, config)
   local environment = ast.kind == "bullet" and "itemize" or "enumerate"
   emit(out, "\n\\begin{", environment, "}")
   if ast.kind ~= "bullet" then
      local counter = "\\csname @enumctr\\endcsname"
      if ast.kind == "alpha" then emit(out, "\n\\KladdeAlphaItems") end
      if ast.start and ast.start ~= 1 then
         emit(out, "\n\\setcounter{", counter, "}{", tostring(ast.start - 1), "}")
      end
   end
   for _, item in ipairs(ast.content) do

      local text = write_blocks(item.content, config, inner(out), true):gsub("%s+$", "")

      local label = item.task and (item.task == "open" and "[\\KladdeTaskOpen]" or "[\\KladdeTaskDone]") or
      (text:gsub("\1%d+[pf]?\2", ""):match("^%s*%[") and "\\relax" or "")
      emit(out, "\n\\item", label, " ", text)
   end
   emit(out, "\n\\end{", environment, "}")
end

local function write_blockquote(ast, out, config)
   emit(out, "\n\\begin{quote}\n", write_blocks(ast.content, config, inner(out), true), "\n\\end{quote}")
end

local write_footnote_text




local function write_table(ast, out, config)
   local notes = {}
   local cells = { parts = out.parts, marks = out.marks, notes = notes }

   emit(out, "\n\\begin{KladdeTable}\n\\begin{tabulary}{\\linewidth}{", table_columns(ast), "}\n\\toprule\n")
   for index = 1, #ast.alignments do
      if index > 1 then emit(out, " & ") end
      if ast.headers[index] then walk_nodes(ast.headers[index], cells, config) end
   end
   emit(out, " \\\\\n\\midrule")

   for _, row in ipairs(ast.rows) do
      emit(out, "\n")
      for index = 1, #ast.alignments do
         if index > 1 then emit(out, " & ") end
         if row[index] then walk_nodes(row[index], cells, config) end
      end
      emit(out, " \\\\")
   end

   emit(out, "\n\\bottomrule\n\\end{tabulary}\n\\par")

   if #notes > 0 then emit(out, "\n\\addtocounter{footnote}{-", tostring(#notes), "}") end
   for _, note in ipairs(notes) do
      emit(out, "\n\\stepcounter{footnote}\\footnotetext{")
      write_footnote_text(note, out, config)
      emit(out, "}")
   end
   emit(out, "\n\\end{KladdeTable}")
end





local function write_paren_citation(ast, out, config)
   local plain = true
   for _, item in ipairs(ast.items) do
      if item.prefix or item.locator or item.suppress_author then plain = false end
   end
   if plain then
      emit(out, "\\", config.paren_citation, "{", table.concat(ast.content, ", "), "}")
      return
   end
   local single = #ast.items == 1
   emit(out, "\\", config.paren_citation, single and (ast.items[1].suppress_author and "*" or "") or "s")
   for _, item in ipairs(ast.items) do
      local prefix, locator = item.prefix and write_text(item.prefix), item.locator and write_text(item.locator)
      if prefix then emit(out, "[", prefix, "][", locator or "", "]")
      elseif locator then emit(out, "[", locator, "]") end
      emit(out, "{", item.key, "}")
   end
end

local function write_link(ast, out, config)
   local destination = ast.destination
   if destination:match("^[%a][%w+.-]*:") then
      destination = destination:gsub(" ", "%%20")
   end
   if ast.kind == "autolink" then
      emit(out, "\\url{", links.tex_destination(destination), "}")
      return
   end
   if destination:sub(1, 1) == "#" and #destination > 1 then
      emit(out, "\\hyperref[", links.tex_destination(destination:sub(2)), "]{")
   else
      emit(out, "\\href{", links.tex_destination(destination), "}{")
   end
   if ast.kind == "email" then
      emit(out, "\\nolinkurl{", links.tex_destination(ast.destination:sub(8)), "}")
   else
      walk_nodes(ast.content, out, config)
   end
   emit(out, "}")
end

write_footnote_text = function(ast, out, config)
   if ast.label then emit(out, "\\label{", ast.label, "}") end
   if ast.inline then
      walk_nodes(ast.content, out, config)
   else
      emit(out, write_blocks(ast.blocks, config, { parts = {} }, true))
   end
end

local function write_footnote(ast, out, config)
   if ast.repeated then
      emit(out, "\\footref{", ast.label, "}")
   elseif out.notes then
      out.notes[#out.notes + 1] = ast
      emit(out, "\\footnotemark{}")
   else
      emit(out, "\\footnote{")
      write_footnote_text(ast, out, config)
      emit(out, "}")
   end
end

local LITERAL_ESCAPES = {
   ["\\"] = "\\textbackslash{}", ["^"] = "\\textasciicircum{}", ["~"] = "\\textasciitilde{}",

   ["`"] = "\\textasciigrave{}",

   ["\u{A0}"] = "~",
}

local function write_literal(ast, out)
   emit(out, LITERAL_ESCAPES[ast.content] or (ast.content:gsub("[%%{}#&_$]", "\\%0")))
end

local function write_display_math(ast, out)

   if not remove_trailing_indent(out) then emit(out, "\n") end
   emit(out, "\\[", ast.content, "\\]")
end

write_inline = function(node, out, config)
   if node.type == "text" then emit(out, write_text(node.content))
   elseif node.type == "bold" then wrap("\\textbf", node.content, out, config)
   elseif node.type == "italic" then wrap("\\emph", node.content, out, config)
   elseif node.type == "strikethrough" then wrap("\\sout", node.content, out, config)
   elseif node.type == "verbatim" then emit(out, "\\texttt{", write_inline_code(node.content), "}")
   elseif node.type == "latex_cmd" then emit(out, node.content)
   elseif node.type == "inline_math" then emit(out, node.content)
   elseif node.type == "citation" then emit(out, "\\", config.citation, "{", node.content, "}")
   elseif node.type == "paren_citation" then write_paren_citation(node, out, config)
   elseif node.type == "display_math" then write_display_math(node, out)
   elseif node.type == "link" then write_link(node, out, config)
   elseif node.type == "footnote" then write_footnote(node, out, config)
   elseif node.type == "literal" then write_literal(node, out)
   elseif node.type == "other" then walk_nodes(node.content, out, config)
   elseif node.type == "line_break" then emit(out, "\\\\\n")
   elseif node.type == "inline_image" then write_image(node, out)
   elseif node.type == "span" then write_span(node, out, config)
   end
end



write_block = function(node, out, config)
   mark(out, node, node.type == "paragraph" and "p" or "")
   if node.type == "paragraph" then walk_nodes(node.content, out, config)
   elseif node.type == "blank" then emit(out, node.content)
   elseif node.type == "header" then write_header(node, out, config)
   elseif node.type == "list" then write_list(node, out, config)
   elseif node.type == "blockquote" then write_blockquote(node, out, config)
   elseif node.type == "table" then write_table(node, out, config)
   elseif node.type == "latex" then emit(out, "\n", node.content)
   elseif node.type == "code" then write_code(node, out, config)
   elseif node.type == "div" then write_div(node, out, config)
   elseif node.type == "display_math" then write_display_math(node, out)
   elseif node.type == "image" then write_image(node, out)
   elseif node.type == "horizontal_rule" then
      emit(out, "\n\\KladdeRule")
   elseif node.type == "slide_frame" then write_slide_frame(node, out, config)
   elseif node.type == "slide_pause" then emit(out, "\n\\par\\pause\n")
   elseif node.type == "slide_paragraph" then emit(out, "\n\\par\n")
   elseif node.type == "slide_subheading" then write_slide_subheading(node, out, config)
   elseif node.type == "lecture_annotations" then write_lecture_annotations(node, out, config)
   else
      error("Unknown type: " .. node.type)
   end
end

local function is_link(node)
   return node.type == "link"
end

write_blocks = function(ast, config, out, nested, comment_tokens)
   for _, node in ipairs(ast) do
      write_block(node, out, config)
   end


   local result = comments.restore(drop_first_newline(table.concat(out.parts)), comment_tokens)
   if not nested and nodes.any(ast, is_link) then
      result = "\\ifcsname hyper@normalise\\endcsname\\else\\PackageError{kladde}{Markdown links require hyperref}{Load \\string\\usepackage{hyperref} in the document preamble.}\\fi\n" .. result
   end
   return result
end



local function write(ast, config, nested)
   local ranges = {}
   local result = write_blocks(ast, config, { parts = {}, marks = not nested and ranges or nil }, nested, ast.comments)
   return source_map(result, ranges)
end

return write
]], "@src/kladde/write.tl"))(...)
end

package.preload["kladde.build"] = function()
	return { version = "0.6.0", fingerprint = "379940604a4f7407" }
end

return require("kladde.core")
