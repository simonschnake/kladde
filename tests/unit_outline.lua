-- kladde.outline: headings, divs and slide breaks with their lines.

local outline = require("kladde.outline")

return function(luaunit)
	function test_outline_lists_headings_divs_and_breaks()
		local source = "---\nformat: slides\n---\n# Part\n\n## Slide {.tocframe}\n\n::: {.columns}\n:::: column\nA\n::::\n:::\n\n"
			.. "---\n\n<!-- # not a heading -->\n- item\n\n  ::: instructor\n  Hint\n  :::\n\n> ::: tip\n> open\n"
		local entries = outline.read(source)
		luaunit.assertEquals(entries, {
			{ type = "heading", line = 4, level = 1, text = "Part" },
			{ type = "heading", line = 6, level = 2, text = "Slide" },
			{ type = "div", line = 8, end_line = 12, level = 1, text = "columns" },
			{ type = "div", line = 9, end_line = 11, level = 2, text = "column" },
			{ type = "slide_break", line = 14 },
			{ type = "div", line = 19, end_line = 21, level = 1, text = "instructor" },
			{ type = "div", line = 23, level = 1, text = "tip" },
		})
		luaunit.assertEquals(outline.format(entries),
			"    4  # Part\n"
			.. "    6    ## Slide\n"
			.. "    8      ::: columns (to 12)\n"
			.. "    9        ::: column (to 11)\n"
			.. "   14      ---\n"
			.. "   19      ::: instructor (to 21)\n"
			.. "   23      ::: tip (unclosed)\n")
		luaunit.assertEquals(outline.format({}), "")
	end

	function test_outline_keeps_attributes_without_classes()
		local entries = outline.read("::: {#id key=value}\nText\n:::\n:::\n")
		luaunit.assertEquals(entries, { { type = "div", line = 1, end_line = 3, level = 1, text = "{#id key=value}" } })
	end
end
