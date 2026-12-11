local h = require('tests.helpers')
return function(t)
 local function preamble(md)
  return h.transform(md):match('begin{tabulary}{\\linewidth}{([^\n]+)}\n')
 end
 -- Short columns never wrap (l, c, r) next to a column of running text,
 -- which wraps only when the table would not fit (L, C, R).
 function test_table_formatting_and_unicode_do_not_inflate_width()
  local plain = '| Wert | Beschreibung |\n|---:|---|\n| äöüßé | Ein ausreichend langer Text in dieser Zelle |'
  local formatted = plain:gsub('äöüßé', '**äöüßé**')
  t.assertEquals(preamble(plain), '@{}rL@{}')
  t.assertEquals(preamble(formatted), '@{}rL@{}')
 end
 -- A comment shows nothing: a column of comments stays compact.
 function test_table_comments_do_not_count_as_width()
  t.assertEquals(preamble('| Name | Note |\n|---|---|\n| A long running description of the first entry in this table'
   .. ' | <!-- a rather long comment that shows nothing at all --> |\n'), '@{}Ll@{}')
 end
 function test_table_long_header_requires_wrapping()
  t.assertEquals(preamble('| Eine sehr lange Spaltenüberschrift | Kurz |\n|---|---|\n| a | b |'), '@{}Ll@{}')
 end
 function test_table_one_long_cell_prevents_compact_column()
  t.assertEquals(preamble('| A | B |\n|---|---|\n| kurz | kurz |\n| Hier steht ein langer erklärender Satz | kurz |'), '@{}Ll@{}')
 end
 -- Without running text every column is flexible, so that a wide table of
 -- short cells can still wrap to the line width; a narrow one keeps its
 -- natural width either way.
 function test_table_all_short_or_all_long_columns_are_flexible()
  for _, cell in ipairs({'kurz', 'Eine lange Beschreibung mit mehreren Wörtern'}) do
   t.assertEquals(preamble('| A | B |\n|:---:|---:|\n| ' .. cell .. ' | ' .. cell .. ' |'), '@{}CR@{}')
  end
 end
 function test_table_footnote_blocks_count_toward_the_width()
  -- Every kind of block a footnote can hold adds its text to the column.
  local spec = preamble("| A | B |\n| --- | --- |\n| x[^n] | y |\n\n[^n]: Note text\n\n    # Head\n\n    \\begin{center}\n    c\n    \\end{center}\n\n    $$\n    m\n    $$\n\n    > quoted\n\n    - item\n\n    ![i](p.png)\n")
  t.assertEquals(spec, "@{}Ll@{}")
 end
 -- tabulary sets its cells twice, the first time in a box that loses
 -- footnote text: cells get the marks, the texts follow the table.
 function test_table_footnotes_follow_the_table()
  local text = h.transform("| A | B |\n| --- | --- |\n| x[^a] | y^[Inline.] |\n| z[^a] | w |\n\nAfter[^b].\n\n[^a]: Note A.\n[^b]: Note B.\n")
  t.assertNotNil(text:find("x\\footnotemark{} & y\\footnotemark{} \\\\\nz\\footref{", 1, true), text)
  local after = text:match("\\end{tabulary}\n\\par\\endgroup\n(.-)\n\\addvspace")
  t.assertNotNil(after, text)
  t.assertNotNil(after:match("^\\addtocounter{footnote}{%-2}\n\\stepcounter{footnote}\\footnotetext{\\label{kladde:footnote:[^}]+:1}Note A%.}\n"
   .. "\\stepcounter{footnote}\\footnotetext{Inline%.}$"), after)
  -- Outside a table, footnotes are written in place again.
  t.assertNotNil(text:find("After\\footnote{\\label{kladde:footnote:", 1, true), text)
  -- A table without footnotes adjusts no counter.
  t.assertEquals(h.transform("| A |\n| --- |\n| x |\n"):find("addtocounter", 1, true), nil)
 end
end
