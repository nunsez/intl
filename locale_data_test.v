module intl

// PluralCategoryCase is one enum value with the name V must generate for it.
struct PluralCategoryCase {
	input    PluralCategory
	expected string
}

// The list follows the enum order; other is the fallback category.
const plural_category_cases = [
	PluralCategoryCase{.zero, 'zero'},
	PluralCategoryCase{.one, 'one'},
	PluralCategoryCase{.two, 'two'},
	PluralCategoryCase{.few, 'few'},
	PluralCategoryCase{.many, 'many'},
	PluralCategoryCase{.other, 'other'},
]

// rule_stub stands in for a generated plural rule: it uses both arguments, so a
// test fails if the field is not callable or the kind is not passed through.
fn rule_stub(n Number, kind PluralKind) PluralCategory {
	if kind == .ordinal {
		return .two
	}
	return if n.i() == 1 { .one } else { .other }
}

@[assert_continues]
fn test_plural_category_str() {
	for c in plural_category_cases {
		assert c.input.str() == c.expected, '${c.input.str()}: expected ${c.expected}, got ${c.input.str()}'
	}
}

fn test_plural_rule_field_is_callable() {
	d := LocaleData{
		tag:         'xx'
		plural_rule: rule_stub
	}
	assert d.plural_rule(num(1), .cardinal) == .one, 'cardinal 1: expected one, got ${d.plural_rule(num(1), .cardinal)}'
	assert d.plural_rule(num(5), .cardinal) == .other, 'cardinal 5: expected other, got ${d.plural_rule(num(5), .cardinal)}'
	assert d.plural_rule(num(1), .ordinal) == .two, 'ordinal 1: expected two, got ${d.plural_rule(num(1), .ordinal)}'
}

fn test_zero_value_maps_and_slices_are_usable() {
	// A locale may have no currency, date or relative data at all: the generated
	// literal then leaves those fields at their zero value.
	d := LocaleData{
		tag:         'xx'
		plural_rule: rule_stub
	}
	_ := d.currencies['RUB'] or {
		assert d.months.wide.len == 0, 'months: expected no names, got ${d.months.wide.len}'
		return
	}
	assert false, 'currencies: expected no data in a zero-value map, got a CurrencyInfo'
}

// LocaleDataTagCase is one tag as a caller may put it into LocaleData and the
// normalized key the lookup must use.
struct LocaleDataTagCase {
	input    string
	expected string
}

const locale_data_tag_cases = [
	LocaleDataTagCase{'en', 'en'},
	LocaleDataTagCase{'EN', 'en'},
	LocaleDataTagCase{'ru', 'ru'},
	LocaleDataTagCase{'ru-RU', 'ru-RU'},
	LocaleDataTagCase{'RU-ru', 'ru-RU'},
	LocaleDataTagCase{'sr-Latn-RS', 'sr-Latn-RS'},
	LocaleDataTagCase{'sr-latn-rs', 'sr-Latn-RS'},
]

@[assert_continues]
fn test_locale_data_map_normalizes_tags() {
	for c in locale_data_tag_cases {
		config := LoaderConfig{
			default_locale: 'en'
			locale_data:    [LocaleData{ tag: c.input, plural_rule: rule_stub }]
		}
		data := locale_data_map(config.locale_data) or {
			assert false, "'${c.input}': expected a map, got error '${err.msg()}'"
			continue
		}
		assert data.len == 1, "'${c.input}': expected 1 entry, got ${data.len}"
		got := locale_data_get(data, c.expected) or {
			assert false, "'${c.input}': expected the key '${c.expected}', got none"
			continue
		}
		assert got.tag == c.expected, "'${c.input}': expected tag '${c.expected}', got '${got.tag}'"
		// The copy keeps the rule callable.
		got_plural := got.plural_rule(num(1), .cardinal)
		assert got_plural == .one, "'${c.input}': expected one for 1, got ${got_plural.str()}"
		if c.input != c.expected {
			if d := locale_data_get(data, c.input) {
				assert false, "'${c.input}': expected an exact lookup, got '${d.tag}'"
			}
		}
	}
}

// LocaleDataDuplicateCase is a set of tags that must be rejected as duplicates
// and the normalized tag the error must name.
struct LocaleDataDuplicateCase {
	input    []string
	expected string
}

const locale_data_duplicate_cases = [
	LocaleDataDuplicateCase{['en', 'en'], 'en'},
	LocaleDataDuplicateCase{['en', 'EN'], 'en'},
	LocaleDataDuplicateCase{['ru-RU', 'RU-ru'], 'ru-RU'},
	LocaleDataDuplicateCase{['sr-Latn-RS', 'sr-latn-rs'], 'sr-Latn-RS'},
]

@[assert_continues]
fn test_locale_data_map_rejects_duplicate_tags() {
	for c in locale_data_duplicate_cases {
		mut all := []LocaleData{cap: c.input.len}
		for tag in c.input {
			all << LocaleData{ tag: tag, plural_rule: rule_stub }
		}
		locale_data_map(all) or {
			assert err is IntlError, "'${c.input}': expected IntlError, got '${err.msg()}'"
			named := err.msg().contains('"${c.expected}"')
			assert named, "'${c.input}': expected the message to name '${c.expected}', got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error for a duplicate tag"
	}
}

// LocaleDataInvalidTagCase is one tag that parse_locale must reject.
struct LocaleDataInvalidTagCase {
	input string
}

const locale_data_invalid_tag_cases = [
	LocaleDataInvalidTagCase{''},
	LocaleDataInvalidTagCase{'e'},
	LocaleDataInvalidTagCase{'en_US'},
	LocaleDataInvalidTagCase{'en-US-x'},
]

@[assert_continues]
fn test_locale_data_map_rejects_invalid_tags() {
	for c in locale_data_invalid_tag_cases {
		locale_data_map([LocaleData{ tag: c.input, plural_rule: rule_stub }]) or {
			assert err is IntlError, "'${c.input}': expected IntlError, got '${err.msg()}'"
			named := err.msg().contains('locale data tag')
			assert named, "'${c.input}': expected the message to name the tag, got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error for an invalid tag"
	}
}

fn test_locale_data_map_empty() {
	data := locale_data_map([]LocaleData{})!
	assert data.len == 0, 'empty input: expected an empty map, got ${data.len} entries'
}

fn test_locale_data_get_missing_tag() {
	data := map[string]&LocaleData{}
	if d := locale_data_get(data, 'en') {
		assert false, "empty map: expected none for 'en', got '${d.tag}'"
	}

	config := LoaderConfig{
		default_locale: 'en'
		locale_data:    [LocaleData{ tag: 'en', plural_rule: rule_stub }]
	}
	loaded := locale_data_map(config.locale_data)!
	if d := locale_data_get(loaded, 'ru') {
		assert false, "expected none for 'ru', got '${d.tag}'"
	}
	// Lookup is exact: normalization happens once, when the map is built.
	if d := locale_data_get(loaded, 'EN') {
		assert false, "expected none for 'EN', got '${d.tag}'"
	}
}

fn test_locale_data_map_copies_entries() {
	mut all := [
		LocaleData{ tag: 'en', plural_rule: rule_stub },
		LocaleData{ tag: 'ru', plural_rule: rule_stub },
	]
	data := locale_data_map(all)!
	all[0] = LocaleData{ tag: 'zz', plural_rule: rule_stub }
	en := data['en'] or {
		assert false, "expected an 'en' entry, got none"
		return
	}
	assert en.tag == 'en', "expected 'en' after the source changed, got '${en.tag}'"
	assert 'zz' !in data, "expected no 'zz' key after the source changed, got one"
}
