-- The CLI's options record, shared by its modules (types only, no code).

local record Options
	source: string
	output: string
	-- The formats and audiences to build; one PDF per combination. A build
	-- of several runs one child per combination with --variant FORMAT:AUDIENCE.
	formats: {string}
	audiences: {string}
	variant: string
	variants: {string}
	-- The single build's format and audience.
	format: string
	title: string
	author: string
	date: string
	instructor: boolean
	watch: boolean
	verbose: boolean
	-- Diagnostics and results as JSON Lines on standard output (see json_line).
	json: boolean
	clean: boolean
	clean_all: boolean
	-- Layout
	paper: string
	language: string
	font_size: string
	template: string
	title_image: string
	toc: boolean
	numbered: boolean
	writing_margin: boolean
	no_footer: boolean
	-- Slides
	slide_level: string
	h1: string
	speaker_notes: boolean
	-- Bibliography: $KLADDE_BIBLIOGRAPHY, the front matter, then --bibliography.
	bibliography: {string}
	document_bibliography: {string}
	no_bibliography: boolean
	citation_style: string
	log_file: string
	-- Pages to render as PNG after the build: all, N, N-M or line:N (the
	-- pages showing Markdown line N).
	png: string
	-- A standard template (see apply_template): its name and directory, its
	-- LaTeX file for each format, and its TeX and font search directories.
	template_name: string
	template_dir: string
	template_files: {string: string}
	template_paths: {string}
	template_fonts: {string}
	-- Resolved by validate().
	custom_template: string
	bibliography_files: {string}
end

local record types
	type Options = Options
end

return types
