-- Written into kladde.lua by scripts/bundle.lua: the release from the
-- Makefile and a fingerprint of the bundled code, which changes with every
-- change to the parser or writer (see core's cache key).
local record build
	version: string
	fingerprint: string
end

return build
