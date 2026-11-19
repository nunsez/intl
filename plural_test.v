module intl

// PluralEnCase is one English cardinal rule case: a decimal literal and the
// category it must produce.
struct PluralEnCase {
	input    string
	expected PluralCategory
}

// The literals keep their visible fraction digits, so the v operand differs
// between '1' and '1.0' while the numeric value does not.
const plural_en_cases = [
	PluralEnCase{'1', .one},
	PluralEnCase{'-1', .one},
	PluralEnCase{'0', .other},
	PluralEnCase{'2', .other},
	PluralEnCase{'11', .other},
	PluralEnCase{'1.0', .other},
	PluralEnCase{'1.00', .other},
	PluralEnCase{'1.9', .other},
	PluralEnCase{'0.999', .other},
]

@[assert_continues]
fn test_plural_en() {
	for c in plural_en_cases {
		n := num_str(c.input) or {
			assert false, "'${c.input}': expected a valid literal, got error '${err.msg()}'"
			continue
		}
		got := plural_en(n, .cardinal)
		assert got == c.expected, "'${c.input}': expected ${c.expected.str()}, got ${got.str()}"
	}
}

fn test_plural_en_fits_plural_rule_fn() {
	d := LocaleData{
		tag:         'en'
		plural_rule: plural_en
	}
	got := d.plural_rule(num(1), .cardinal)
	assert got == .one, 'cardinal 1: expected one, got ${got.str()}'
	got_ordinal := d.plural_rule(num(1), .ordinal)
	assert got_ordinal == .one, 'ordinal 1: expected one, got ${got_ordinal.str()}'
	got_other := d.plural_rule(num(2), .cardinal)
	assert got_other == .other, 'cardinal 2: expected other, got ${got_other.str()}'
}
