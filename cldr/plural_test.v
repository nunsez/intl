module cldr

import intl
import number

// PluralCase is one cardinal rule case: a decimal literal and the category it
// must produce.
struct PluralCase {
	input    string
	expected intl.PluralCategory
}

// The literals keep their visible fraction digits, so '1.0' (v = 1) is 'other'
// while '1' (v = 0) is 'one'.
const ar_plural_cases = [
	PluralCase{'0', .zero},
	PluralCase{'0.0', .zero},
	PluralCase{'1', .one},
	PluralCase{'1.0', .one},
	PluralCase{'2', .two},
	PluralCase{'3', .few},
	PluralCase{'10', .few},
	PluralCase{'103', .few},
	PluralCase{'11', .many},
	PluralCase{'99', .many},
	PluralCase{'100', .other},
	PluralCase{'101', .other},
]

const de_plural_cases = [
	PluralCase{'1', .one},
	PluralCase{'-1', .one},
	PluralCase{'0', .other},
	PluralCase{'2', .other},
	PluralCase{'11', .other},
	PluralCase{'1.0', .other},
]

const en_plural_cases = [
	PluralCase{'1', .one},
	PluralCase{'-1', .one},
	PluralCase{'0', .other},
	PluralCase{'2', .other},
	PluralCase{'11', .other},
	PluralCase{'1.0', .other},
	PluralCase{'1.9', .other},
]

const es_plural_cases = [
	PluralCase{'1', .one},
	PluralCase{'1.0', .one},
	PluralCase{'2', .other},
	PluralCase{'1.5', .other},
	PluralCase{'1000000', .many},
	PluralCase{'1000000.0', .other},
]

const fr_plural_cases = [
	PluralCase{'0', .one},
	PluralCase{'1', .one},
	PluralCase{'0.0', .one},
	PluralCase{'1.5', .one},
	PluralCase{'2', .other},
	PluralCase{'1000000', .many},
]

const hi_plural_cases = [
	PluralCase{'0', .one},
	PluralCase{'1', .one},
	PluralCase{'1.0', .one},
	PluralCase{'0.5', .one},
	PluralCase{'2', .other},
]

const ja_plural_cases = [
	PluralCase{'0', .other},
	PluralCase{'1', .other},
	PluralCase{'2', .other},
	PluralCase{'1.0', .other},
]

const ko_plural_cases = [
	PluralCase{'0', .other},
	PluralCase{'1', .other},
	PluralCase{'2', .other},
	PluralCase{'1.0', .other},
]

const pl_plural_cases = [
	PluralCase{'1', .one},
	PluralCase{'21', .many},
	PluralCase{'101', .many},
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
]

const pt_plural_cases = [
	PluralCase{'0', .one},
	PluralCase{'1', .one},
	PluralCase{'1.5', .one},
	PluralCase{'2', .other},
	PluralCase{'1000000', .many},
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

const zh_plural_cases = [
	PluralCase{'0', .other},
	PluralCase{'1', .other},
	PluralCase{'2', .other},
	PluralCase{'1.0', .other},
]

@[assert_continues]
fn test_generated_plural_rules() {
	cases := {
		'ar': ar_plural_cases
		'de': de_plural_cases
		'en': en_plural_cases
		'es': es_plural_cases
		'fr': fr_plural_cases
		'hi': hi_plural_cases
		'ja': ja_plural_cases
		'ko': ko_plural_cases
		'pl': pl_plural_cases
		'pt': pt_plural_cases
		'ru': ru_plural_cases
		'zh': zh_plural_cases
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
	expected := ['ar', 'de', 'en', 'es', 'fr', 'hi', 'ja', 'ko', 'pl', 'pt', 'ru', 'zh']
	assert tags == expected, 'all(): expected ${expected}, got ${tags}'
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
	de := locale_de()
	assert de.tag == 'de', 'locale_de: expected tag de, got ${de.tag}'
	assert de.plural_rule(intl.num(1), .cardinal) == .one, 'locale_de: expected one for 1'
	pl := locale_pl()
	assert pl.tag == 'pl', 'locale_pl: expected tag pl, got ${pl.tag}'
	assert pl.plural_rule(intl.num(2), .cardinal) == .few, 'locale_pl: expected few for 2'
	ar := locale_ar()
	assert ar.tag == 'ar', 'locale_ar: expected tag ar, got ${ar.tag}'
	assert ar.plural_rule(intl.num(2), .cardinal) == .two, 'locale_ar: expected two for 2'
	es := locale_es()
	assert es.tag == 'es', 'locale_es: expected tag es, got ${es.tag}'
	assert es.plural_rule(intl.num(1), .cardinal) == .one, 'locale_es: expected one for 1'
	ja := locale_ja()
	assert ja.tag == 'ja', 'locale_ja: expected tag ja, got ${ja.tag}'
	assert ja.plural_rule(intl.num(1), .cardinal) == .other, 'locale_ja: expected other for 1'
}

fn test_compact_exponent_selects_many_for_es_fr_pt() {
	// In compact notation the scaled value carries the magnitude exponent as the
	// CLDR operand e, so 2 printed as "2 M" is `many` while 2 printed as "2 mil"
	// (e = 3) is not. The compact patterns of these locales have no `many` form,
	// so only the rule itself shows the difference.
	for data in [locale_es(), locale_fr(), locale_pt()] {
		millions := number.num_scaled(2, 0, exponent: 6) or {
			assert false, '${data.tag}: expected a valid number, got "${err.msg()}"'
			continue
		}
		got_millions := data.plural_rule(millions, .cardinal)
		assert got_millions == .many, '${data.tag} 2e6: expected many, got ${got_millions.str()}'
		thousands := number.num_scaled(2, 0, exponent: 3) or {
			assert false, '${data.tag}: expected a valid number, got "${err.msg()}"'
			continue
		}
		got_thousands := data.plural_rule(thousands, .cardinal)
		assert got_thousands == .other, '${data.tag} 2e3: expected other, got ${got_thousands.str()}'
	}
}
