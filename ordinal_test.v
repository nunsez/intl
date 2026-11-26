module intl

// ordinal_test_bundle loads an en/ru bundle whose locales share the given
// ordinal data, so a case only describes the affixes it exercises.
fn ordinal_test_bundle(format OrdinalFormat, plural_rule PluralRuleFn, number NumberFormat) &Bundle {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: plural_rule
			number:      number
			ordinal:     format
		},
		LocaleData{
			tag:         'ru'
			plural_rule: plural_rule
			number:      number
			ordinal:     format
		},
	]
	return load_files({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
	}, default_locale: 'en', locale_data: data) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return &Bundle{}
	}
}

// ordinal_test_rule maps the last digit to a category, so every suffix of the
// table is reachable with a small number.
fn ordinal_test_rule(n Number, _ PluralKind) PluralCategory {
	return match n.i() {
		1 { .one }
		2 { .two }
		3 { .few }
		else { .other }
	}
}

// ordinal_test_kind_rule answers differently per plural family, which proves
// that the ordinal formatter asks for .ordinal and not .cardinal.
fn ordinal_test_kind_rule(_ Number, kind PluralKind) PluralCategory {
	if kind == .ordinal {
		return .one
	}
	return .other
}

struct OrdinalCase {
	name     string
	tag      string
	format   OrdinalFormat
	rule     PluralRuleFn @[required]
	number   NumberFormat
	value    int
	expected string
}

const ordinal_cases = [
	OrdinalCase{
		name:     'category suffixes'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'one':   'st'
				'two':   'nd'
				'few':   'rd'
				'other': 'th'
			}
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1
		expected: '1st'
	},
	OrdinalCase{
		name:     'two'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'one':   'st'
				'two':   'nd'
				'few':   'rd'
				'other': 'th'
			}
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    2
		expected: '2nd'
	},
	OrdinalCase{
		name:     'few'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'one':   'st'
				'two':   'nd'
				'few':   'rd'
				'other': 'th'
			}
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    3
		expected: '3rd'
	},
	OrdinalCase{
		name:     'other'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'one':   'st'
				'two':   'nd'
				'few':   'rd'
				'other': 'th'
			}
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    4
		expected: '4th'
	},
	OrdinalCase{
		name:     'missing category falls back to other'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'one':   'st'
				'other': 'th'
			}
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    2
		expected: '2th'
	},
	OrdinalCase{
		name:     'missing category without other prints no suffix'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'one': 'st'
			}
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    2
		expected: '2'
	},
	OrdinalCase{
		name:     'literal suffix'
		tag:      'ru'
		format:   OrdinalFormat{
			suffix: '-й'
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   '\u00a0'
			decimal_sep: ','
			decimal:     '#,##0.###'
		}
		value:    5
		expected: '5-й'
	},
	OrdinalCase{
		name:     'prefix'
		tag:      'en'
		format:   OrdinalFormat{
			prefix: '第'
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1
		expected: '第1'
	},
	OrdinalCase{
		name:     'decimal formatter groups the number'
		tag:      'en'
		format:   OrdinalFormat{
			suffix: 'th'
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1000
		expected: '1,000th'
	},
	OrdinalCase{
		name:     'decimal formatter uses the locale separators'
		tag:      'ru'
		format:   OrdinalFormat{
			suffix: '-й'
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   '\u00a0'
			decimal_sep: ','
			decimal:     '#,##0.###'
		}
		value:    1000
		expected: '1\u00a0000-й'
	},
	OrdinalCase{
		name:     'zero'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'other': 'th'
			}
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    0
		expected: '0th'
	},
	OrdinalCase{
		name:     'negative number prints the bare number'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'one':   'st'
				'other': 'th'
			}
		}
		rule:     ordinal_test_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    -1
		expected: '-1'
	},
	OrdinalCase{
		name:     'asks the ordinal rule, not the cardinal one'
		tag:      'en'
		format:   OrdinalFormat{
			suffixes: {
				'one':   'o'
				'other': 'c'
			}
		}
		rule:     ordinal_test_kind_rule
		number:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    5
		expected: '5o'
	},
]

fn test_ordinal_formats_with_the_locale_affixes() {
	for c in ordinal_cases {
		b := ordinal_test_bundle(c.format, c.rule, c.number)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := l.ordinal(c.value)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_ordinal_falls_back_to_the_plain_number() {
	// No locale data at all: the call still formats the number with the root
	// pattern instead of returning an empty string.
	b := load_files({
		'en.ftl': 'a = A'
	}, default_locale: 'en') or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	got := l.ordinal(1000)
	assert got == '1,000', 'no data: expected "1,000", got "${got}"'
}
