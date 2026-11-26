module cldr

import intl

// PluralCase is one cardinal rule case: a decimal literal and the category it
// must produce.
struct PluralCase {
	input    string
	expected intl.PluralCategory
}

// The literals keep their visible fraction digits, so '1.0' (v = 1) is 'other'
// while '1' (v = 0) is 'one'.
const en_plural_cases = [
	PluralCase{'1', .one},
	PluralCase{'-1', .one},
	PluralCase{'0', .other},
	PluralCase{'2', .other},
	PluralCase{'11', .other},
	PluralCase{'1.0', .other},
	PluralCase{'1.9', .other},
]

const ru_plural_cases = [
	PluralCase{'1', .one},
	PluralCase{'21', .one},
	PluralCase{'101', .one},
	PluralCase{'-1', .one},
	PluralCase{'2', .few},
	PluralCase{'3', .few},
	PluralCase{'4', .few},
	PluralCase{'22', .few},
	PluralCase{'0', .many},
	PluralCase{'5', .many},
	PluralCase{'11', .many},
	PluralCase{'12', .many},
	PluralCase{'14', .many},
	PluralCase{'100', .many},
	PluralCase{'-11', .many},
	PluralCase{'1.0', .other},
	PluralCase{'1.5', .other},
	PluralCase{'0.0', .other},
]

@[assert_continues]
fn test_generated_plural_rules() {
	cases := {
		'en': en_plural_cases
		'ru': ru_plural_cases
	}
	for data in all() {
		for c in cases[data.tag] {
			n := intl.num_str(c.input) or {
				assert false, '${data.tag} ${c.input}: expected a valid literal, got "${err.msg()}"'
				continue
			}
			got := data.plural_rule(n, .cardinal)
			assert got == c.expected, '${data.tag} ${c.input}: expected ${c.expected.str()}, got ${got.str()}'
		}
	}
}

fn test_all_covers_the_generated_locales() {
	tags := all().map(it.tag)
	assert tags == ['en', 'ru'], 'all(): expected ["en", "ru"], got ${tags}'
}

fn test_locale_data_carries_its_own_rule() {
	en := locale_en()
	assert en.tag == 'en', 'locale_en: expected tag en, got ${en.tag}'
	assert en.plural_rule(intl.num(1), .cardinal) == .one, 'locale_en: expected one for 1'
	assert en.plural_rule(intl.num(2), .cardinal) == .other, 'locale_en: expected other for 2'
	ru := locale_ru()
	assert ru.tag == 'ru', 'locale_ru: expected tag ru, got ${ru.tag}'
	assert ru.plural_rule(intl.num(3), .cardinal) == .few, 'locale_ru: expected few for 3'
	assert ru.plural_rule(intl.num(5), .cardinal) == .many, 'locale_ru: expected many for 5'
}
