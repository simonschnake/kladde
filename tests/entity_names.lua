-- Outside TeX, Kladde finds HTML's entity names (LuaXML's table, shipped
-- with TeX Live) on package.path; inside TeX, kpse finds them.
local found = io.popen("kpsewhich luaxml-namedentities.lua 2>/dev/null")
local path = found and found:read("l")
if found then found:close() end
if path then package.path = package.path .. ";" .. path:gsub("[^/]*$", "?.lua") end
