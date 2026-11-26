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

struct NumberScaledCase {
	name     string
	tag      string
	format   NumberFormat
	value    f64
	min_fd   int
	max_fd   int
	expected string
}

const number_scaled_cases = [
	NumberScaledCase{
		name:     'pads to the minimum fraction digits'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.5
		min_fd:   2
		max_fd:   2
		expected: '1.50'
	},
	NumberScaledCase{
		name:     'trims trailing zeros down to the minimum'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.0
		min_fd:   1
		max_fd:   3
		expected: '1.0'
	},
	NumberScaledCase{
		name:     'keeps every digit up to the maximum'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.23456
		min_fd:   2
		max_fd:   4
		expected: '1.2346'
	},
	NumberScaledCase{
		name:     'rounds half away from zero'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.25
		min_fd:   1
		max_fd:   1
		expected: '1.3'
	},
	NumberScaledCase{
		name:     'rounds a negative half away from zero'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    -1.25
		min_fd:   1
		max_fd:   1
		expected: '-1.3'
	},
	NumberScaledCase{
		name:     'rounds to an integer without a separator'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.5
		min_fd:   0
		max_fd:   0
		expected: '2'
	},
	NumberScaledCase{
		name:     'carries a rounded fraction into the grouped integer part'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    999.999
		min_fd:   2
		max_fd:   2
		expected: '1,000.00'
	},
	NumberScaledCase{
		name:     'a value that rounds to zero has no sign'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    -0.0001
		min_fd:   2
		max_fd:   2
		expected: '0.00'
	},
	NumberScaledCase{
		name:     'negative zero is unsigned with padded zeros'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    -0.0
		min_fd:   2
		max_fd:   2
		expected: '0.00'
	},
	NumberScaledCase{
		name:     'a negative minimum is clamped to zero'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.5
		min_fd:   -1
		max_fd:   2
		expected: '1.5'
	},
	NumberScaledCase{
		name:     'a minimum above the maximum stops at the maximum'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.5
		min_fd:   3
		max_fd:   2
		expected: '1.50'
	},
	NumberScaledCase{
		name:     'a maximum above 15 is clamped to 15'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1234.5
		min_fd:   0
		max_fd:   99
		expected: '1,234.5'
	},
	NumberScaledCase{
		name:     'uses the locale separators'
		tag:      'ru'
		format:   NumberFormat{
			group_sep:   '\u00a0'
			decimal_sep: ','
			decimal:     '#,##0.###'
		}
		value:    1234.5
		min_fd:   1
		max_fd:   1
		expected: '1\u00a0234,5'
	},
	NumberScaledCase{
		name:     'a value above the int range keeps its own notation'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1e20
		min_fd:   2
		max_fd:   2
		expected: '1e+20'
	},
]

@[assert_continues]
fn test_number_scaled_formats_with_the_requested_digits() {
	for c in number_scaled_cases {
		b := number_test_bundle(c.format)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := l.number_scaled(c.value, c.min_fd, c.max_fd)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_number_scaled_passes_non_finite_values_through() {
	b := number_test_bundle(NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		decimal:     '#,##0.###'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.number_scaled(math.nan(), 2, 2) == 'nan', 'nan: got "${l.number_scaled(math.nan(), 2, 2)}"'
	assert l.number_scaled(math.inf(1), 2, 2) == '+inf', '+inf: got "${l.number_scaled(math.inf(1), 2, 2)}"'
	assert l.number_scaled(math.inf(-1), 2, 2) == '-inf', '-inf: got "${l.number_scaled(math.inf(-1), 2, 2)}"'
}

fn test_number_matches_number_scaled_with_the_pattern_digits() {
	// number is the pattern's fraction range, so both must agree on every case
	// the pattern already covers.
	for c in number_cases {
		b := number_test_bundle(c.format)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		pattern := parse_decimal_pattern(if c.format.decimal == '' {
			default_decimal_pattern
		} else {
			c.format.decimal
		}) or {
			assert false, '${c.name}: parse_decimal_pattern failed'
			continue
		}
		got := l.number_scaled(c.value, pattern.min_fd, pattern.max_fd)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}
