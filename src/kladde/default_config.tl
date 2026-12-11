-- The module is both the Config type and the default values. core.lua copies
-- it with pairs, so it must not contain nested records (enums emit no code).
local record Config
	enum Profile
		"handout"
		"slides"
	end

	enum H1
		"section"
		"frame"
		"hide"
		"outline"
	end

	enum Code
		"verbatim"
		"listings"
	end

	enum Audience
		"instructor"
		"student"
	end

	enum SlideAudience
		"regular"
		"dozent"
	end

	header: {string}
	paren_citation: string
	citation: string
	save_dir: string

	-- Optional settings, as normalized by core.resolve_config.
	profile: Profile
	slide_level: integer
	h1: H1
	code: Code
	-- On slides, the first heading one level below the slide level, before
	-- any content, is the frame subtitle.
	subtitles: boolean
	audience: Audience
	slide_audience: SlideAudience
	standalone_learning_blocks: boolean
	document_id: string
	verbose: boolean
	-- Record div errors as issues of kind "error" and go on (kladde --check).
	collect_errors: boolean
	-- End the fragment with \par (the kladde CLI, whose fragment is the whole
	-- body), so its last paragraph ends, and is reported, in the fragment.
	final_par: boolean
end

Config.header = {
	"section",
	"subsection",
	"subsubsection",
	"paragraph",
	"subparagraph"
}

Config.paren_citation = "parencite"
Config.citation = "cite"

Config.save_dir = "kladde"

return Config
