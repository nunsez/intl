module intl

import intl.internal.testfix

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
	return testfix.load_files({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
	}, locale_data: data) or {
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

const ordinal_test_number = NumberFormat{
	group_sep:   ','
	decimal_sep: '.'
	decimal:     '#,##0.###'
}

const ordinal_test_number_ru = NumberFormat{
	group_sep:   '\u00a0'
	decimal_sep: ','
	decimal:     '#,##0.###'
}

// ordinal_test_english is a category-suffix form, the shape English uses.
const ordinal_test_english = OrdinalFormat{
	forms: {
		'default': OrdinalForm{
			suffixes: {
				'one':   'st'
				'two':   'nd'
				'few':   'rd'
				'other': 'th'
			}
		}
	}
}

// ordinal_test_russian is a gendered form with an affix-free default, the shape
// Russian uses for dates.
const ordinal_test_russian = OrdinalFormat{
	forms: {
		'default':   OrdinalForm{}
		'masculine': OrdinalForm{
			suffix: '-й'
		}
		'feminine':  OrdinalForm{
			suffix: '-я'
		}
		'neuter':    OrdinalForm{
			suffix: '-е'
		}
	}
}

struct OrdinalCase {
	name     string
	tag      string
	format   OrdinalFormat
	rule     PluralRuleFn @[required]
	number   NumberFormat
	gender   ?OrdinalGender
	value    int
	expected string
}

const ordinal_cases = [
	OrdinalCase{
		name:     'category suffixes'
		tag:      'en'
		format:   ordinal_test_english
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    1
		expected: '1st'
	},
	OrdinalCase{
		name:     'two'
		tag:      'en'
		format:   ordinal_test_english
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    2
		expected: '2nd'
	},
	OrdinalCase{
		name:     'few'
		tag:      'en'
		format:   ordinal_test_english
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    3
		expected: '3rd'
	},
	OrdinalCase{
		name:     'other'
		tag:      'en'
		format:   ordinal_test_english
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    4
		expected: '4th'
	},
	OrdinalCase{
		name:     'missing category falls back to other'
		tag:      'en'
		format:   OrdinalFormat{
			forms: {
				'default': OrdinalForm{
					suffixes: {
						'one':   'st'
						'other': 'th'
					}
				}
			}
		}
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    2
		expected: '2th'
	},
	OrdinalCase{
		name:     'missing category without other prints no suffix'
		tag:      'en'
		format:   OrdinalFormat{
			forms: {
				'default': OrdinalForm{
					suffixes: {
						'one': 'st'
					}
				}
			}
		}
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    2
		expected: '2'
	},
	OrdinalCase{
		name:     'literal suffix'
		tag:      'ru'
		format:   OrdinalFormat{
			forms: {
				'default': OrdinalForm{
					suffix: '-й'
				}
			}
		}
		rule:     ordinal_test_rule
		number:   ordinal_test_number_ru
		value:    5
		expected: '5-й'
	},
	OrdinalCase{
		name:     'prefix'
		tag:      'en'
		format:   OrdinalFormat{
			forms: {
				'default': OrdinalForm{
					prefix: '第'
				}
			}
		}
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    1
		expected: '第1'
	},
	OrdinalCase{
		name:     'decimal formatter groups the number'
		tag:      'en'
		format:   OrdinalFormat{
			forms: {
				'default': OrdinalForm{
					suffix: 'th'
				}
			}
		}
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    1000
		expected: '1,000th'
	},
	OrdinalCase{
		// The literal suffix keeps the plural category, which reads f64, out of
		// the expectation: only the digits are under test.
		name:     'int above 2^53 keeps every digit'
		tag:      'en'
		format:   OrdinalFormat{
			forms: {
				'default': OrdinalForm{
					suffix: 'th'
				}
			}
		}
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    9223372036854775807
		expected: '9,223,372,036,854,775,807th'
	},
	OrdinalCase{
		name:     'decimal formatter uses the locale separators'
		tag:      'ru'
		format:   ordinal_test_russian
		rule:     ordinal_test_rule
		number:   ordinal_test_number_ru
		value:    1000
		expected: '1\u00a0000'
	},
	OrdinalCase{
		name:     'zero'
		tag:      'en'
		format:   ordinal_test_english
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    0
		expected: '0th'
	},
	OrdinalCase{
		name:     'negative number prints the bare number'
		tag:      'en'
		format:   ordinal_test_english
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		value:    -1
		expected: '-1'
	},
	OrdinalCase{
		name:     'negative number ignores the gender'
		tag:      'ru'
		format:   ordinal_test_russian
		rule:     ordinal_test_rule
		number:   ordinal_test_number_ru
		gender:   .feminine
		value:    -1
		expected: '-1'
	},
	OrdinalCase{
		name:     'asks the ordinal rule, not the cardinal one'
		tag:      'en'
		format:   OrdinalFormat{
			forms: {
				'default': OrdinalForm{
					suffixes: {
						'one':   'o'
						'other': 'c'
					}
				}
			}
		}
		rule:     ordinal_test_kind_rule
		number:   ordinal_test_number
		value:    5
		expected: '5o'
	},
	OrdinalCase{
		name:     'masculine affix'
		tag:      'ru'
		format:   ordinal_test_russian
		rule:     ordinal_test_rule
		number:   ordinal_test_number_ru
		gender:   .masculine
		value:    1
		expected: '1-й'
	},
	OrdinalCase{
		name:     'feminine affix'
		tag:      'ru'
		format:   ordinal_test_russian
		rule:     ordinal_test_rule
		number:   ordinal_test_number_ru
		gender:   .feminine
		value:    3
		expected: '3-я'
	},
	OrdinalCase{
		name:     'neuter affix'
		tag:      'ru'
		format:   ordinal_test_russian
		rule:     ordinal_test_rule
		number:   ordinal_test_number_ru
		gender:   .neuter
		value:    2
		expected: '2-е'
	},
	OrdinalCase{
		name:     'no gender keeps the default form'
		tag:      'ru'
		format:   ordinal_test_russian
		rule:     ordinal_test_rule
		number:   ordinal_test_number_ru
		value:    1
		expected: '1'
	},
	OrdinalCase{
		name:     'missing gender falls back to the default form'
		tag:      'en'
		format:   ordinal_test_english
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		gender:   .feminine
		value:    2
		expected: '2nd'
	},
	OrdinalCase{
		name:     'locale without ordinal forms prints the bare number'
		tag:      'en'
		format:   OrdinalFormat{}
		rule:     ordinal_test_rule
		number:   ordinal_test_number
		gender:   .masculine
		value:    1000
		expected: '1,000'
	},
]

fn test_ordinal_formats_with_the_locale_affixes() {
	for c in ordinal_cases {
		b := ordinal_test_bundle(c.format, c.rule, c.number)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := if gender := c.gender {
			l.ordinal(c.value, gender: gender)
		} else {
			l.ordinal(c.value)
		}
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_ordinal_falls_back_to_the_plain_number() {
	// Data with only the plural rule: the call still formats the number with the root
	// pattern instead of returning an empty string.
	b := testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: [testfix.empty_en_data()]) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	got := l.ordinal(1000)
	assert got == '1,000', 'empty fields: expected "1,000", got "${got}"'
	got_feminine := l.ordinal(1000, gender: .feminine)
	assert got_feminine == '1,000', 'empty fields, feminine: expected "1,000", got "${got_feminine}"'
}
