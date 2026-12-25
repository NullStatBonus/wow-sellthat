package guardrails.g6_10

test_reviewed_package if {
    count(deny) == 0 with input as {"g6_10": expected}
}

test_invalid_observations if {
    every bad in [null, {}, {"g6_10": null}, {"g6_10": 1}] {
        count(deny) == 1 with input as bad
    }
    every key in ["package", "generated", "runtime", "presentation"] {
        count(deny) == 1 with input as {"g6_10": object.remove(expected, [key])}
        every value in [null, 4] {
            count(deny) == 1 with input as {"g6_10": object.union(expected, {key: value})}
        }
    }
}

test_direct_renderer if {
    count(deny) == 1 with input as {"g6_10": object.union(expected, {"presentation":["UI/Report.lua"]})}
}

test_wrong_pin_missing_field_and_copied_minor if {
    every replacement in ["unreviewed", false] {
        count(deny) == 1 with input as {"g6_10": object.union(expected, {"package": replacement})}
    }
    every bad in [row("4", "newer"), row("4", "matching"), array.slice(expected.runtime[0], 0, 5),
                  array.concat(array.slice(expected.runtime[0], 0, 4), ["wrong", "wrong"])] {
        rows := array.concat([bad], array.slice(expected.runtime, 1, 5))
        count(deny) == 1 with input as {"g6_10": object.union(expected, {"runtime": rows})}
    }
}
