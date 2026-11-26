module intl

import math

// number_test_bundle loads an en/ru bundle whose locales share the given
// number format, so a case only describes the format it exercises.
fn number_test_bundle(format NumberFormat) &Bundle {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: plural_en
			number:      format
		},
		LocaleData{
			tag:         'ru'
			plural_rule: plural_ru
			number:      format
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

struct NumberCase {
	name     string
	tag      string
	format   NumberFormat
	value    f64
	expected string
}

const number_cases = [
	NumberCase{
		name:     'groups the integer part'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1234567.5
		expected: '1,234,567.5'
	},
	NumberCase{
		name:     'uses the locale separators'
		tag:      'ru'
		format:   NumberFormat{
			group_sep:   '\u00a0'
			decimal_sep: ','
			decimal:     '#,##0.###'
		}
		value:    1234.5
		expected: '1\u00a0234,5'
	},
	NumberCase{
		name:     'no grouping without a comma in the pattern'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#0.###'
		}
		value:    1234.5
		expected: '1234.5'
	},
	NumberCase{
		name:     'trims trailing zeros down to the minimum'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.5
		expected: '1.5'
	},
	NumberCase{
		name:     'pads to the minimum fraction digits'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.00'
		}
		value:    1.5
		expected: '1.50'
	},
	NumberCase{
		name:     'keeps one required fraction digit'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.0#'
		}
		value:    1.0
		expected: '1.0'
	},
	NumberCase{
		name:     'prints an integer without a decimal separator'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1234
		expected: '1,234'
	},
	NumberCase{
		name:     'negative numbers keep the sign'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    -1234.5
		expected: '-1,234.5'
	},
	NumberCase{
		name:     'negative zero has no sign'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    -0.0
		expected: '0'
	},
	NumberCase{
		name:     'rounds half away from zero'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.0'
		}
		value:    1.25
		expected: '1.3'
	},
	NumberCase{
		name:     'rounds a negative half away from zero'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.0'
		}
		value:    -1.25
		expected: '-1.3'
	},
	NumberCase{
		name:     'carries a rounded fraction into the integer part'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.00'
		}
		value:    999.999
		expected: '1,000.00'
	},
	NumberCase{
		name:     'a tiny negative rounds to zero without a sign'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    -0.0001
		expected: '0'
	},
	NumberCase{
		name:     'reads only the positive subpattern'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.0#;-#,##0.0#'
		}
		value:    1234.5
		expected: '1,234.5'
	},
	NumberCase{
		name:     'a value above the int range keeps its own notation'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1e20
		expected: '1e+20'
	},
]

@[assert_continues]
fn test_number_formats_with_the_locale_pattern() {
	for c in number_cases {
		b := number_test_bundle(c.format)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := l.number(c.value)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_number_passes_non_finite_values_through() {
	b := number_test_bundle(NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		decimal:     '#,##0.###'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.number(math.nan()) == 'nan', 'nan: got "${l.number(math.nan())}"'
	assert l.number(math.inf(1)) == '+inf', '+inf: got "${l.number(math.inf(1))}"'
	assert l.number(math.inf(-1)) == '-inf', '-inf: got "${l.number(math.inf(-1))}"'
}

fn test_number_uses_the_resolved_locale_data() {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: plural_en
			number:      NumberFormat{
				group_sep:   ','
				decimal_sep: '.'
				decimal:     '#,##0.###'
			}
		},
		LocaleData{
			tag:         'ru'
			plural_rule: plural_ru
			number:      NumberFormat{
				group_sep:   '\u00a0'
				decimal_sep: ','
				decimal:     '#,##0.###'
			}
		},
	]
	b := load_files({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
	}, default_locale: 'en', locale_data: data) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	// ru-RU is not loaded, so the localizer resolves to ru and formats by ru.
	l := b.localizer('ru-RU') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.locale() == 'ru', "locale: expected 'ru', got '${l.locale()}'"
	got := l.number(1234.5)
	assert got == '1\u00a0234,5', 'ru-RU: expected "1\u00a0234,5", got "${got}"'
}

fn test_number_falls_back_to_the_root_pattern() {
	// No locale data at all: the locale's resources still render, and numbers
	// use the CLDR root pattern instead of failing.
	b := load_files({
		'en.ftl': 'a = A'
	}, default_locale: 'en') or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.number(1234567.5)
	assert got == '1,234,567.5', 'no data: expected "1,234,567.5", got "${got}"'
}

fn test_number_fills_missing_format_fields() {
	// Data may carry only the pattern; the separators then fall back to the
	// root ones, so a partial record does not glue digits together.
	b := number_test_bundle(NumberFormat{
		decimal: '#,##0.00'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.number(1234.5)
	assert got == '1,234.50', 'partial data: expected "1,234.50", got "${got}"'
}
