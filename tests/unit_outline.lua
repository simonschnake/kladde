-- kladde.outline: headings, divs and slide breaks with their lines.

local outline = require("kladde.outline")

return function(luaunit)
	function test_outline_lists_headings_divs_and_breaks()
		local source = "---\nformat: slides\n---\n# Part\n\n## Slide {.tocframe}\n\n::: {.columns}\n:::: column\nA\n::::\n:::\n\n"
			.. "---\n\n<!-- # not a heading -->\n- item\n\n  ::: instructor\n  Hint\n  :::\n\n> ::: tip\n> open\n"
		local entries = outline.read(source)
		luaunit.assertEquals(entries, {
			{ type = "heading", line = 4, column = 1, end_line = 4, end_column = 6, level = 1, text = "Part" },
			{ type = "heading", line = 6, column = 1, end_line = 6, end_column = 20, level = 2, text = "Slide" },
			{ type = "div", line = 8, column = 1, end_line = 12, end_column = 3, level = 1, text = "columns" },
			{ type = "div", line = 9, column = 1, end_line = 11, end_column = 4, level = 2, text = "column" },
			{ type = "slide_break", line = 14, column = 1, end_line = 14, end_column = 3 },
			{ type = "div", line = 19, column = 3, end_line = 21, end_column = 5, level = 1, text = "instructor" },
			{ type = "div", line = 23, column = 3, level = 1, text = "tip" },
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

	-- Divs belong to their container: one left open in a quote ends with the
	-- quote, the closing fence after it is the document's own, and a div in a
	-- list inside an open div is one level deeper.
	function test_outline_binds_divs_to_their_container()
		local source = "> ::: tip\n> open\n\n::: note\nText\n:::\n\n::: outer\n- item\n\n  ::: inner\n  x\n  :::\n:::\n"
		luaunit.assertEquals(outline.read(source), {
			{ type = "div", line = 1, column = 3, level = 1, text = "tip" },
			{ type = "div", line = 4, column = 1, end_line = 6, end_column = 3, level = 1, text = "note" },
			{ type = "div", line = 8, column = 1, end_line = 14, end_column = 3, level = 1, text = "outer" },
			{ type = "div", line = 11, column = 3, end_line = 13, end_column = 5, level = 2, text = "inner" },
		})
		-- A closing fence in a quote does not close the document's div.
		luaunit.assertEquals(outline.read("::: a\n> :::\n:::\n"), {
			{ type = "div", line = 1, column = 1, end_line = 3, end_column = 3, level = 1, text = "a" },
		})
		-- Fences in code are text.
		luaunit.assertEquals(outline.read("```\n::: hidden\n```\n::: shown\n:::\n"), {
			{ type = "div", line = 4, column = 1, end_line = 5, end_column = 3, level = 1, text = "shown" },
		})
	end

	function test_outline_keeps_attributes_without_classes()
		local entries = outline.read("::: {#id key=value}\nText\n:::\n:::\n")
		luaunit.assertEquals(entries, { { type = "div", line = 1, column = 1, end_line = 3, end_column = 3, level = 1, text = "{#id key=value}" } })
	end

	-- The outline names the classes divs.select reads, quoted values aside.
	function test_outline_reads_classes_as_divs_do()
		local entries = outline.read('::: {.theorem title=".x" .proof}\nA\n:::\n\n::: {.a.b}\nB\n:::\n')
		luaunit.assertEquals(entries[1].text, "theorem proof")
		luaunit.assertEquals(entries[2].text, "{.a.b}")
	end
end
