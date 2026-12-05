module intl

import intl.internal.testfix

// PluralEnCase is one English cardinal fixture case: a decimal literal and the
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
		got := testfix.plural_en(n, .cardinal)
		assert got == c.expected, "'${c.input}': expected ${c.expected.str()}, got ${got.str()}"
	}
}

fn test_plural_en_fits_plural_rule_fn() {
	d := LocaleData{
		tag:         'en'
		plural_rule: testfix.plural_en
	}
	got := d.plural_rule(num(1)!, .cardinal)
	assert got == .one, 'cardinal 1: expected one, got ${got.str()}'
	got_ordinal := d.plural_rule(num(1)!, .ordinal)
	assert got_ordinal == .one, 'ordinal 1: expected one, got ${got_ordinal.str()}'
	got_other := d.plural_rule(num(2)!, .cardinal)
	assert got_other == .other, 'cardinal 2: expected other, got ${got_other.str()}'
}

// PluralRuCase is one Russian cardinal fixture case: a decimal literal and the
// category it must produce.
struct PluralRuCase {
	input    string
	expected PluralCategory
}

// The literals keep their visible fraction digits, so '1.0' (v = 1) is 'other'
// while '1' (v = 0) is 'one'.
const plural_ru_cases = [
	// one: i % 10 = 1, except i % 100 = 11
	PluralRuCase{'1', .one},
	PluralRuCase{'21', .one},
	PluralRuCase{'31', .one},
	PluralRuCase{'101', .one},
	PluralRuCase{'1001', .one},
	PluralRuCase{'-1', .one},
	PluralRuCase{'-21', .one},
	// few: i % 10 = 2..4, except i % 100 = 12..14
	PluralRuCase{'2', .few},
	PluralRuCase{'3', .few},
	PluralRuCase{'4', .few},
	PluralRuCase{'22', .few},
	PluralRuCase{'103', .few},
	PluralRuCase{'1004', .few},
	PluralRuCase{'-2', .few},
	PluralRuCase{'-24', .few},
	// many: i % 10 = 0 or 5..9, plus i % 100 = 11..14
	PluralRuCase{'0', .many},
	PluralRuCase{'5', .many},
	PluralRuCase{'9', .many},
	PluralRuCase{'10', .many},
	PluralRuCase{'11', .many},
	PluralRuCase{'12', .many},
	PluralRuCase{'13', .many},
	PluralRuCase{'14', .many},
	PluralRuCase{'20', .many},
	PluralRuCase{'25', .many},
	PluralRuCase{'100', .many},
	PluralRuCase{'111', .many},
	PluralRuCase{'112', .many},
	PluralRuCase{'1000000', .many},
	PluralRuCase{'-11', .many},
	PluralRuCase{'-20', .many},
	// other: any visible fraction digit, even when the digits say one/few/many
	PluralRuCase{'1.0', .other},
	PluralRuCase{'1.5', .other},
	PluralRuCase{'2.0', .other},
	PluralRuCase{'5.0', .other},
	PluralRuCase{'11.0', .other},
	PluralRuCase{'0.0', .other},
	PluralRuCase{'-1.5', .other},
]

@[assert_continues]
fn test_plural_ru() {
	for c in plural_ru_cases {
		n := num_str(c.input) or {
			assert false, "'${c.input}': expected a valid literal, got error '${err.msg()}'"
			continue
		}
		got := testfix.plural_ru(n, .cardinal)
		assert got == c.expected, "'${c.input}': expected ${c.expected.str()}, got ${got.str()}"
	}
}

fn test_plural_ru_fits_plural_rule_fn() {
	d := LocaleData{
		tag:         'ru'
		plural_rule: testfix.plural_ru
	}
	for c in [PluralRuCase{'1', .one}, PluralRuCase{'2', .few}, PluralRuCase{'11', .many},
		PluralRuCase{'1.5', .other}] {
		got := d.plural_rule(num_str(c.input)!, .cardinal)
		assert got == c.expected, "'${c.input}': expected ${c.expected.str()}, got ${got.str()}"
	}
	// The fixture is cardinal-only: an ordinal request must not change the answer.
	got_ordinal := d.plural_rule(num(21)!, .ordinal)
	assert got_ordinal == .one, 'ordinal 21: expected one, got ${got_ordinal.str()}'
}

// num() has no visible fraction digits: v = 0 and i() rounds the value, so
// num(1.5) looks like 2 and picks "few" in ru; num_str keeps the digits the
// user sees and picks "other". The two forms must not agree.
fn test_plural_operands_come_from_the_visible_form() {
	unscaled := num(1.5)!
	assert unscaled.v() == 0, 'num(1.5): expected v = 0, got ${unscaled.v()}'
	assert testfix.plural_ru(unscaled, .cardinal) == .few, 'num(1.5): expected few for ru'
	visible := num_str('1.5')!
	assert visible.v() == 1, 'num_str(1.5): expected v = 1, got ${visible.v()}'
	assert testfix.plural_ru(visible, .cardinal) == .other, 'num_str(1.5): expected other for ru'
	padded := num_scaled(1.5, 2)!
	assert testfix.plural_ru(padded, .cardinal) == .other, 'num_scaled(1.5, 2): expected other for ru'
	assert testfix.plural_ru(num(1.0)!, .cardinal) == .one, 'num(1.0)!: expected one for ru'
	assert testfix.plural_ru(num_str('1.0')!, .cardinal) == .other, 'num_str(1.0): expected other for ru'
}
