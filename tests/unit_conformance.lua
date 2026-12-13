-- The CommonMark spec examples recorded in tests/commonmark/passing.txt must
-- keep passing, and the deliberate deviations must still fail (see
-- tests/commonmark/conformance.lua).
local conformance = require("tests.commonmark.conformance")

return function(unit)
	function test_commonmark_conformance_has_no_regressions()
		local regressions = conformance.compare(conformance.results(), conformance.read_passing())
		-- Inspect one with: lua tests/commonmark/conformance.lua --show N
		unit.assertEquals(table.concat(regressions, ", "), "")
	end

	-- A deliberate deviation that passes no longer deviates: drop it from
	-- conformance.EXAMPLE_DEVIATIONS.
	function test_commonmark_deviations_still_deviate()
		unit.assertEquals(table.concat(conformance.stale_deviations(conformance.results()), ", "), "")
	end
end
