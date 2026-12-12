local positions = require("kladde.positions")
local nodes = require("kladde.nodes")
local comments = require("kladde.comments")
local type attributes = require("kladde.attributes")
local type Config = require("kladde.default_config")

local type Inline = nodes.Inline
local type Block = nodes.Block
local type Document = nodes.Document

local lecture = {}

local function slide_paragraph(): nodes.SlideParagraph
	return { type = "slide_paragraph" }
end

local function slide_pause(): nodes.SlidePause
	return { type = "slide_pause" }
end

-- Blank lines, and paragraphs of nothing but spaces and comments, make no
-- slide of their own.
local function is_whitespace(node: Block): boolean
	if node is nodes.Blank then return true end
	if node is nodes.Paragraph then
		for _, inline in ipairs(node.content) do
			if not (inline is nodes.Text) or not comments.blank(inline.content) then return false end
		end
		return true
	end
	return false
end

-- A command whose name ends in "frame" (\tocframe, \finalframe[...]) builds a
-- slide of its own.
local function frame_command(content: string): boolean
	local name = content:match("^\\([%a@]+)%*?")
	return name ~= nil and name:sub(-5) == "frame" and name ~= "frame"
end

-- Raw TeX that makes slides itself stands between the slides, not in one: a
-- paragraph of nothing but frame commands, or a raw frame environment.
local function builds_frames(node: Block): boolean
	if node is nodes.Latex then
		return node.content:match("^%s*\\begin%s*{frame}") ~= nil
	end
	if not (node is nodes.Paragraph) then return false end
	local found = false
	for _, inline in ipairs(node.content) do
		if inline is nodes.LatexCmd and frame_command(inline.content) then
			found = true
		elseif not (inline is nodes.Text and comments.blank(inline.content)) then
			return false
		end
	end
	return found
end

function lecture.structure(ast: Document, config: Config): Document
	local output: Document = { comments = ast.comments }
	local body: {Block} = {}
	local title: {Inline} = nil
	local subtitle: {Inline} = nil
	local subtitle_id: string = nil
	-- The frame's attributes: the heading's, or only its id for a heading
	-- above the slide level, whose classes and pairs make no frame options.
	local frame_attr: attributes.Attributes = nil
	local has_content, pending_pause = false, false

	local footer: string = nil
	local frame_range: positions.Range
	local function include(node: Block)
		local range = positions.ranges[node]
		if range then
			frame_range = { start = frame_range and frame_range.start or range.start, finish = range.finish }
		end
	end
	local notes: {{Block}} = {}
	local section_only = false
	local handout = config.profile == "handout"
	local function finish()
		if handout then
			if (title or has_content) and (footer or #notes > 0) then
				local annotations: nodes.LectureAnnotations = { type = "lecture_annotations", footer = footer, notes = notes }
				output[#output + 1] = annotations
			end
		elseif title or has_content then
			local frame: nodes.SlideFrame = { type = "slide_frame", content = body, title = title, attr = frame_attr,
				subtitle = subtitle, subtitle_id = subtitle_id, footer = footer, notes = notes }
			positions.set(frame, frame_range)
			output[#output + 1] = frame
		end
		frame_range = nil
		body, title, frame_attr, footer, notes = {}, nil, nil, nil, {}
		subtitle, subtitle_id = nil, nil
		has_content, pending_pause, section_only = false, false, false
	end

	-- Content of the current slide, or for a handout of the output, also
	-- inside divs: notes and footers go to the slide, pauses wait for the
	-- next content, headings below the slide level become subheadings.
	local add_content: function(node: Block, target: {Block})
	local function div_content(div: nodes.Div)
		local children = div.content
		div.content = {}
		for _, child in ipairs(children) do
			-- divs.select reported a slide break here (kladde --check goes on).
			if not (child is nodes.SlideBreak) then add_content(child, div.content) end
		end
		-- A pause before the end of the div comes before LaTeX ends it, as
		-- before content (a caption ends nothing: its figure does).
		if not handout and pending_pause and div.kind ~= "caption" then
			div.content[#div.content + 1] = slide_pause()
			pending_pause = false
		end
		include(div.closing as Block)
	end
	add_content = function(node: Block, target: {Block})
		if node is nodes.SlideFooter then
			include(node)
			footer = footer or node.title
		elseif node is nodes.SlideNote then
			include(node)
			notes[#notes + 1] = node.content
		elseif node is nodes.SlidePause then
			if handout then
				target[#target + 1] = slide_paragraph()
			else
				pending_pause = has_content
			end
		elseif handout then
			if node is nodes.Div then div_content(node) end
			target[#target + 1] = node
			has_content = has_content or not is_whitespace(node)
		else
			if not is_whitespace(node) then
				if pending_pause then target[#target + 1] = slide_pause() end
				pending_pause, has_content = false, true
			end
			local block: Block = node
			if node is nodes.Header then
				local subheading: nodes.SlideSubheading = { type = "slide_subheading", id = node.attr and node.attr.id, content = node.content }
				positions.set(subheading, positions.ranges[node])
				block = subheading
			end
			include(node)
			if node is nodes.Div then div_content(node) end
			target[#target + 1] = block
		end
	end

	for _, node in ipairs(ast) do
		local h1 = false
		if not handout and node is nodes.Header then
			h1 = not node.indented and node.level == 1
		end
		if h1 and config.h1 == "hide" then goto continue end
		-- outline: the heading only enters the outline (\section), no slide.
		if h1 and config.h1 == "outline" then
			finish()
			output[#output + 1] = node
			goto continue
		end
		if section_only and node.type ~= "slide_footer" and node.type ~= "slide_note"
			and not is_whitespace(node) then finish() end
		if node is nodes.Header and not node.indented and node.level <= config.slide_level then
			finish()
			include(node)
			title = node.content
			if handout then output[#output + 1] = node end
			section_only = node.level < config.slide_level and not (h1 and config.h1 == "frame")
			frame_attr = node.attr
			if section_only and node.attr then frame_attr = { id = node.attr.id, classes = {}, pairs = {} } end
		elseif config.subtitles and not handout and node is nodes.Header and not node.indented and node.level == config.slide_level + 1
			and title and not section_only and not subtitle and not has_content then
			-- The first heading one level below the slide, before any content.
			include(node)
			subtitle, subtitle_id = node.content, node.attr and node.attr.id
		elseif node is nodes.SlideBreak then
			finish()
			if handout then output[#output + 1] = slide_paragraph() end
		elseif not handout and ((config.standalone_learning_blocks and node is nodes.Latex
			and node.content:match("^%s*\\begin%s*{Lernblock}") ~= nil) or builds_frames(node)) then
			finish()
			output[#output + 1] = node
		else
			add_content(node, handout and output as {Block} or body)
		end
		::continue::
	end

	finish()
	return output
end

return lecture
