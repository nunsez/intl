module intl

import math
import number
import intl.internal.testfix
import time

// format_test_bundle loads an en/ru bundle whose locales share the given
// number format, so a case only describes the format it exercises.
fn format_test_bundle(format NumberFormat) &Bundle {
	return currency_test_bundle(format, map[string]CurrencyInfo{})
}

// currency_test_bundle is format_test_bundle plus the locale's currency data.
fn currency_test_bundle(format NumberFormat, currencies map[string]CurrencyInfo) &Bundle {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: testfix.plural_en
			number:      format
			currencies:  currencies
		},
		LocaleData{
			tag:         'ru'
			plural_rule: testfix.plural_ru
			number:      format
			currencies:  currencies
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
		name:     'uses the negative subpattern affixes'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.0#;(#,##0.0#)'
		}
		value:    -1234.5
		expected: '(1,234.5)'
	},
	NumberCase{
		name:     'a negative subpattern without digits is ignored'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###;'
		}
		value:    -1234.5
		expected: '-1,234.5'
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
		b := format_test_bundle(c.format)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := l.number(c.value)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_format_int_uses_the_negative_subpattern() {
	b := format_test_bundle(NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		decimal:     '#,##0.###;(#,##0.###)'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	f := l.formatter()
	assert f.format_int(1234) == '1,234', 'positive: got "${f.format_int(1234)}"'
	assert f.format_int(-1234) == '(1,234)', 'negative: got "${f.format_int(-1234)}"'
}

// test_number_boundary_matches_the_number_package pins the shared 2^63 bound: a
// value at it is printed with its own notation, one below it is grouped.
fn test_number_boundary_matches_the_number_package() {
	b := format_test_bundle(NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		decimal:     '#,##0.###'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.number(9.0e18) == '9,000,000,000,000,000,000'
	assert l.number(number.max_abs_value) == number.max_abs_value.str()
	assert l.number(-number.max_abs_value) == '-${number.max_abs_value.str()}'
}

fn test_number_passes_non_finite_values_through() {
	b := format_test_bundle(NumberFormat{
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
			plural_rule: testfix.plural_en
			number:      NumberFormat{
				group_sep:   ','
				decimal_sep: '.'
				decimal:     '#,##0.###'
			}
		},
		LocaleData{
			tag:         'ru'
			plural_rule: testfix.plural_ru
			number:      NumberFormat{
				group_sep:   '\u00a0'
				decimal_sep: ','
				decimal:     '#,##0.###'
			}
		},
	]
	b := testfix.load_files({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
	}, locale_data: data) or {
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
	// Data with only the plural rule: the locale's resources still render, and numbers
	// use the CLDR root pattern instead of failing.
	b := testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: [testfix.empty_en_data()]) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.number(1234567.5)
	assert got == '1,234,567.5', 'empty fields: expected "1,234,567.5", got "${got}"'
}

fn test_number_fills_missing_format_fields() {
	// Data may carry only the pattern; the separators then fall back to the
	// root ones, so a partial record does not glue digits together.
	b := format_test_bundle(NumberFormat{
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

const number_with_cases = [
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
		name:     'a negative minimum keeps the pattern minimum'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.00'
		}
		value:    1.5
		min_fd:   -1
		max_fd:   2
		expected: '1.50'
	},
	NumberScaledCase{
		name:     'a negative maximum keeps the pattern maximum'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.00###'
		}
		value:    1.5
		min_fd:   0
		max_fd:   -1
		expected: '1.5'
	},
	NumberScaledCase{
		name:     'a minimum above the maximum raises the maximum'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
		}
		value:    1.5
		min_fd:   3
		max_fd:   2
		expected: '1.500'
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
fn test_number_with_formats_with_the_requested_digits() {
	for c in number_with_cases {
		b := format_test_bundle(c.format)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := l.number_with(c.value, min_fd: c.min_fd, max_fd: c.max_fd)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_number_with_passes_non_finite_values_through() {
	b := format_test_bundle(NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		decimal:     '#,##0.###'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	nan := l.number_with(math.nan(), min_fd: 2, max_fd: 2)
	assert nan == 'nan', 'nan: got "${nan}"'
	pos_inf := l.number_with(math.inf(1), min_fd: 2, max_fd: 2)
	assert pos_inf == '+inf', '+inf: got "${pos_inf}"'
	neg_inf := l.number_with(math.inf(-1), min_fd: 2, max_fd: 2)
	assert neg_inf == '-inf', '-inf: got "${neg_inf}"'
}

fn test_number_matches_number_with_the_pattern_digits() {
	// number is the pattern's fraction range, so both must agree on every case
	// the pattern already covers.
	for c in number_cases {
		b := format_test_bundle(c.format)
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
		got := l.number_with(c.value, min_fd: pattern.min_fd, max_fd: pattern.max_fd)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

struct CurrencyCase {
	name       string
	tag        string
	format     NumberFormat
	currencies map[string]CurrencyInfo
	minor      i64
	code       string
	expected   string
}

const usd = CurrencyInfo{
	symbol:          '$'
	fraction_digits: 2
}

const eur = CurrencyInfo{
	symbol:          '€'
	fraction_digits: 2
}

const rub = CurrencyInfo{
	symbol:          '₽'
	fraction_digits: 2
}

const currency_cases = [
	CurrencyCase{
		name:       'places the symbol before the number'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤#,##0.00'
		}
		currencies: {
			'USD': usd
		}
		minor:      123450
		code:       'USD'
		expected:   '$1,234.50'
	},
	CurrencyCase{
		name:       'places the symbol after the number'
		tag:        'ru'
		format:     NumberFormat{
			group_sep:   '\u00a0'
			decimal_sep: ','
			currency:    '#,##0.00\u00a0¤'
		}
		currencies: {
			'RUB': rub
		}
		minor:      123450
		code:       'RUB'
		expected:   '1\u00a0234,50\u00a0₽'
	},
	CurrencyCase{
		name:       'spacing adds a space after a leading symbol'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤#,##0.00'
		}
		currencies: {
			'RUB': CurrencyInfo{
				symbol:          '₽'
				fraction_digits: 2
				spacing:         true
			}
		}
		minor:      500
		code:       'RUB'
		expected:   '₽ 5.00'
	},
	CurrencyCase{
		name:       'spacing adds a space before a trailing symbol'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '#,##0.00¤'
		}
		currencies: {
			'EUR': CurrencyInfo{
				symbol:          '€'
				fraction_digits: 2
				spacing:         true
			}
		}
		minor:      500
		code:       'EUR'
		expected:   '5.00 €'
	},
	CurrencyCase{
		name:       'spacing does not double a space from the pattern'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '#,##0.00 ¤'
		}
		currencies: {
			'EUR': CurrencyInfo{
				symbol:          '€'
				fraction_digits: 2
				spacing:         true
			}
		}
		minor:      500
		code:       'EUR'
		expected:   '5.00 €'
	},
	CurrencyCase{
		name:       'the currency fraction digits override the pattern'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤#,##0.00'
		}
		currencies: {
			'JPY': CurrencyInfo{
				symbol:          '¥'
				fraction_digits: 0
			}
		}
		minor:      1235
		code:       'JPY'
		expected:   '¥1,235'
	},
	CurrencyCase{
		name:       'a currency with three fraction digits'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤#,##0.00'
		}
		currencies: {
			'KWD': CurrencyInfo{
				symbol:          'KWD'
				fraction_digits: 3
			}
		}
		minor:      1500
		code:       'KWD'
		expected:   'KWD1.500'
	},
	CurrencyCase{
		name:     'an unknown code prints as the code with two digits'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤ #,##0.00'
		}
		minor:    500
		code:     'XYZ'
		expected: 'XYZ 5.00'
	},
	CurrencyCase{
		name:     'an unknown code takes the space a letter symbol needs'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤#,##0.00'
		}
		minor:    500
		code:     'XYZ'
		expected: 'XYZ 5.00'
	},
	CurrencyCase{
		name:       'a lowercase known code is looked up uppercased'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤#,##0.00'
		}
		currencies: {
			'RUB': rub
		}
		minor:      100
		code:       'rub'
		expected:   '₽1.00'
	},
	CurrencyCase{
		name:     'a lowercase unknown code prints uppercased'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤ #,##0.00'
		}
		minor:    500
		code:     'xyz'
		expected: 'XYZ 5.00'
	},
	CurrencyCase{
		name:       'a negative amount puts the sign before a leading symbol'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤#,##0.00'
		}
		currencies: {
			'USD': usd
		}
		minor:      -500
		code:       'USD'
		expected:   '-$5.00'
	},
	CurrencyCase{
		name:       'a negative amount puts the sign before a trailing symbol'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '#,##0.00 ¤'
		}
		currencies: {
			'EUR': eur
		}
		minor:      -500
		code:       'EUR'
		expected:   '-5.00 €'
	},
	CurrencyCase{
		name:       'a negative subpattern decides the sign position'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '#,##0.00¤;(#,##0.00¤)'
		}
		currencies: {
			'EUR': eur
		}
		minor:      -500
		code:       'EUR'
		expected:   '(5.00€)'
	},
	CurrencyCase{
		name:       'a negative subpattern keeps its own direction marks'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '\u200f#,##0.00\u00a0¤;\u200f-#,##0.00\u00a0¤'
		}
		currencies: {
			'USD': usd
		}
		minor:      -500
		code:       'USD'
		expected:   '\u200f-5.00\u00a0$'
	},
	CurrencyCase{
		name:       'a negative subpattern without the placeholder keeps the default minus'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤#,##0.00;-#,##0.00'
		}
		currencies: {
			'USD': usd
		}
		minor:      -500
		code:       'USD'
		expected:   '-$5.00'
	},
	CurrencyCase{
		name:       'a missing currency pattern falls back to the root one'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
		}
		currencies: {
			'USD': usd
		}
		minor:      500
		code:       'USD'
		expected:   '$5.00'
	},
	CurrencyCase{
		name:       'a pattern without a symbol placeholder falls back to the root one'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '#,##0.00'
		}
		currencies: {
			'USD': usd
		}
		minor:      500
		code:       'USD'
		expected:   '$5.00'
	},
	CurrencyCase{
		name:       'an incomplete currency entry falls back to the code'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤ #,##0.00'
		}
		currencies: {
			'USD': CurrencyInfo{
				fraction_digits: 0
			}
		}
		minor:      500
		code:       'USD'
		expected:   'USD 5.00'
	},
	CurrencyCase{
		name:       'the currency pattern decides grouping'
		tag:        'en'
		format:     NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			currency:    '¤0.00'
		}
		currencies: {
			'USD': usd
		}
		minor:      123450
		code:       'USD'
		expected:   '$1234.50'
	},
]

@[assert_continues]
fn test_currency_formats_with_the_locale_pattern() {
	for c in currency_cases {
		b := currency_test_bundle(c.format, c.currencies)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := l.currency(money(c.minor, c.code))
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_currency_falls_back_to_the_root_pattern() {
	// Data with only the plural rule: the amount still gets its currency code as the
	// symbol, a word takes its space, and the root pattern gives grouping and
	// digits.
	b := testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: [testfix.empty_en_data()]) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.currency(money(123450, 'RUB'))
	assert got == 'RUB 1,234.50', 'empty fields: expected "RUB 1,234.50", got "${got}"'
}

fn test_currency_is_exact_in_minor_units() {
	format := NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		currency:    '¤#,##0.00'
	}
	b := currency_test_bundle(format, {
		'USD': usd
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.currency(money(100, 'USD')) == '$1.00', '100 cents: expected "$1.00"'
	assert l.currency(money(113, 'USD')) == '$1.13', '113 cents: expected "$1.13"'
	assert l.currency(money(30, 'USD')) == '$0.30', '30 cents: expected "$0.30"'
	assert l.currency(money(-1, 'USD')) == '-$0.01', '-1 cent: expected "-$0.01"'
}

// A Money carries integer minor units, so a decimal literal cannot round it
// through an f64. The explicit scale is the escape hatch for a currency the
// locale data does not know.
fn test_currency_uses_the_explicit_scale() {
	format := NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		currency:    '¤#,##0.00'
	}
	b := currency_test_bundle(format, {
		'USD': usd
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.currency(money_scaled(123456, 'XYZ', 4)) == 'XYZ 12.3456', 'explicit scale: got "${l.currency(money_scaled(123456, 'XYZ', 4))}"'
	assert l.currency(money_scaled(123456, 'XYZ', 9)) == 'XYZ 12.3456', 'scale is clamped to 4: got "${l.currency(money_scaled(123456, 'XYZ', 9))}"'
}

struct PercentCase {
	name     string
	tag      string
	format   NumberFormat
	value    f64
	expected string
}

const percent_cases = [
	PercentCase{
		name:     'multiplies the fraction by one hundred'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0%'
		}
		value:    0.123
		expected: '12%'
	},
	PercentCase{
		name:     'the pattern supplies the fraction digits'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0.0%'
		}
		value:    0.123
		expected: '12.3%'
	},
	PercentCase{
		name:     'pads to the pattern minimum'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0.00%'
		}
		value:    0.123
		expected: '12.30%'
	},
	PercentCase{
		name:     'groups the integer part with the locale separators'
		tag:      'ru'
		format:   NumberFormat{
			group_sep:   '\u00a0'
			decimal_sep: ','
			percent:     '#,##0\u00a0%'
		}
		value:    12.345
		expected: '1\u00a0235\u00a0%'
	},
	PercentCase{
		name:     'the percent pattern decides grouping'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#0%'
		}
		value:    12.345
		expected: '1235%'
	},
	PercentCase{
		name:     'a negative fraction puts the sign before the affixes'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0%'
		}
		value:    -0.05
		expected: '-5%'
	},
	PercentCase{
		name:     'uses the negative subpattern affixes'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0%;(#,##0%)'
		}
		value:    -0.05
		expected: '(5%)'
	},
	PercentCase{
		name:     'a value that rounds to zero has no sign'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0.0%'
		}
		value:    -0.0001
		expected: '0.0%'
	},
	PercentCase{
		name:     'a negative fraction puts the sign before a prefix'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '%#,##0'
		}
		value:    -0.05
		expected: '-%5'
	},
	PercentCase{
		name:     'a leading placeholder stays in the prefix'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '%#,##0'
		}
		value:    0.05
		expected: '%5'
	},
	PercentCase{
		name:     'a missing percent pattern falls back to the root one'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
		}
		value:    0.123
		expected: '12%'
	},
	PercentCase{
		name:     'a pattern without a placeholder falls back to the root one'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0.00'
		}
		value:    0.123
		expected: '12%'
	},
	PercentCase{
		name:     'a missing separator falls back to the root one'
		tag:      'en'
		format:   NumberFormat{
			percent: '#,##0.0%'
		}
		value:    12.345
		expected: '1,234.5%'
	},
	PercentCase{
		name:     'reads only the positive subpattern'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0.0%;-#,##0.0%'
		}
		value:    0.123
		expected: '12.3%'
	},
	PercentCase{
		name:     'a value above the int range keeps its own notation'
		tag:      'en'
		format:   NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			percent:     '#,##0%'
		}
		value:    1e20
		expected: '1e+22%'
	},
]

@[assert_continues]
fn test_percent_formats_with_the_locale_pattern() {
	for c in percent_cases {
		b := format_test_bundle(c.format)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := l.percent(c.value)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_percent_falls_back_to_the_root_pattern() {
	// Data with only the plural rule: the fraction is still scaled and marked, with the
	// root pattern's grouping and fraction digits.
	b := testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: [testfix.empty_en_data()]) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.percent(0.123)
	assert got == '12%', 'empty fields: expected "12%", got "${got}"'
}

fn test_percent_passes_non_finite_values_through() {
	b := format_test_bundle(NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		percent:     '#,##0%'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	nan := l.percent(math.nan())
	assert nan == 'nan%', 'nan: expected "nan%", got "${nan}"'
	inf := l.percent(math.inf(-1))
	assert inf == '-inf%', '-inf: expected "-inf%", got "${inf}"'
}

// date_test_bundle loads an en bundle whose only locale carries the given date
// data, so a case describes exactly the data it exercises.
fn date_test_bundle(date_patterns map[string]string, time_patterns map[string]string, months MonthNames, weekdays WeekdayNames) &Bundle {
	data := [
		LocaleData{
			tag:           'en'
			plural_rule:   testfix.plural_en
			months:        months
			weekdays:      weekdays
			date_patterns: date_patterns
			time_patterns: time_patterns
		},
	]
	return testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: data) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return &Bundle{}
	}
}

// date_test_localizer is date_test_bundle resolved to its only locale.
fn date_test_localizer(date_patterns map[string]string, time_patterns map[string]string, months MonthNames, weekdays WeekdayNames) &Localizer {
	b := date_test_bundle(date_patterns, time_patterns, months, weekdays)
	return b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return &Localizer{ bundle: &Bundle{} }
	}
}

// date_test_time is 2024-03-05 14:07:09 UTC, a Tuesday.
fn date_test_time() time.Time {
	return time.new(time.Time{
		year:   2024
		month:  3
		day:    5
		hour:   14
		minute: 7
		second: 9
	})
}

fn date_test_ru_months() MonthNames {
	return MonthNames{
		wide:        ['января', 'февраля', 'марта', 'апреля', 'мая',
			'июня', 'июля', 'августа', 'сентября', 'октября',
			'ноября', 'декабря']
		abbreviated: ['янв.', 'февр.', 'мар.', 'апр.', 'мая', 'июн.', 'июл.',
			'авг.', 'сент.', 'окт.', 'нояб.', 'дек.']
		narrow:      ['Я', 'Ф', 'М', 'А', 'М', 'И', 'И', 'А', 'С', 'О', 'Н', 'Д']
	}
}

fn date_test_ru_weekdays() WeekdayNames {
	return WeekdayNames{
		wide:        ['понедельник', 'вторник', 'среда', 'четверг',
			'пятница', 'суббота', 'воскресенье']
		abbreviated: ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс']
		narrow:      ['П', 'В', 'С', 'Ч', 'П', 'С', 'В']
	}
}

struct DateStyleCase {
	style    DateStyle
	expected string
}

fn test_date_falls_back_to_root_patterns() {
	l := date_test_localizer(map[string]string{}, map[string]string{}, MonthNames{},
		WeekdayNames{})
	t := date_test_time()
	cases := [
		DateStyleCase{
			style:    .short
			expected: '2024-03-05'
		},
		DateStyleCase{
			style:    .medium
			expected: '2024 Mar 5'
		},
		DateStyleCase{
			style:    .long
			expected: '2024 March 5'
		},
		DateStyleCase{
			style:    .full
			expected: '2024 March 5, Tuesday'
		},
	]
	for c in cases {
		got := l.date(t, c.style)
		assert got == c.expected, '${c.style.str()}: expected "${c.expected}", got "${got}"'
	}
}

fn test_date_uses_the_locale_names() {
	l := date_test_localizer({
		'full':   'EEEE, d MMMM y'
		'medium': 'd MMM y'
	}, map[string]string{}, date_test_ru_months(), date_test_ru_weekdays())
	t := date_test_time()
	full := l.date(t, .full)
	assert full == 'вторник, 5 марта 2024', 'full: expected "вторник, 5 марта 2024", got "${full}"'
	medium := l.date(t, .medium)
	assert medium == '5 мар. 2024', 'medium: expected "5 мар. 2024", got "${medium}"'
}

fn test_date_name_widths() {
	l := date_test_localizer({
		'short': 'MMMM|MMM|MMMMM|M|MM'
	}, map[string]string{}, date_test_ru_months(), date_test_ru_weekdays())
	got := l.date(date_test_time(), .short)
	assert got == 'марта|мар.|М|3|03', 'months: expected "марта|мар.|М|3|03", got "${got}"'
	weekdays := date_test_localizer({
		'short': 'EEE|EEEE|EEEEE'
	}, map[string]string{}, date_test_ru_months(), date_test_ru_weekdays())
	got_weekdays := weekdays.date(date_test_time(), .short)
	assert got_weekdays == 'вт|вторник|В', 'weekdays: expected "вт|вторник|В", got "${got_weekdays}"'
}

fn test_date_numeric_fields() {
	l := date_test_localizer({
		'short': 'y|yy|d|dd'
	}, map[string]string{}, MonthNames{}, WeekdayNames{})
	got := l.date(date_test_time(), .short)
	assert got == '2024|24|5|05', 'numeric fields: expected "2024|24|5|05", got "${got}"'
}

struct DateYearCase {
	year     int
	expected string
}

fn test_date_year_widths() {
	// y pads to its own width, not to four digits, and yy is the last two
	// digits: a short year must not grow leading zeros it did not ask for.
	l := date_test_localizer({
		'short': 'y|yy|yyy|yyyy|yyyyy'
	}, map[string]string{}, MonthNames{}, WeekdayNames{})
	cases := [
		DateYearCase{999, '999|99|999|0999|00999'},
		DateYearCase{5, '5|05|005|0005|00005'},
	]
	for c in cases {
		t := time.new(time.Time{
			year:  c.year
			month: 3
			day:   5
		})
		got := l.date(t, .short)
		assert got == c.expected, 'year ${c.year}: expected "${c.expected}", got "${got}"'
	}
}

fn test_date_quotes_literals() {
	l := date_test_localizer({
		'short': "d 'de' MMMM 'o''clock'"
	}, map[string]string{}, MonthNames{}, WeekdayNames{})
	got := l.date(date_test_time(), .short)
	assert got == "5 de March o'clock", 'quoted text: expected "5 de March o\'clock", got "${got}"'
}

fn test_load_rejects_an_unsupported_date_field() {
	data := [
		LocaleData{
			tag:           'en'
			plural_rule:   testfix.plural_en
			date_patterns: {
				'short': 'G y'
			}
		},
	]
	testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: data) or {
		assert err is IntlError, 'unsupported date field: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('unsupported field "G"'), 'unsupported date field: got "${err.msg()}"'
		return
	}
	assert false, 'unsupported date field: expected an error'
}

fn test_load_rejects_an_unsupported_time_field() {
	data := [
		LocaleData{
			tag:           'en'
			plural_rule:   testfix.plural_en
			time_patterns: {
				'short': 'HH:mm z'
			}
		},
	]
	testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: data) or {
		assert err is IntlError, 'unsupported time field: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('unsupported field "z"'), 'unsupported time field: got "${err.msg()}"'
		return
	}
	assert false, 'unsupported time field: expected an error'
}

fn test_date_quoted_unsupported_field_stays_literal() {
	l := date_test_localizer({
		'short': "'G' y"
	}, map[string]string{}, MonthNames{}, WeekdayNames{})
	got := l.date(date_test_time(), .short)
	assert got == 'G 2024', 'quoted unsupported field: expected "G 2024", got "${got}"'
}

fn test_date_treats_a_non_ascii_literal_as_text() {
	// U+016D (u-breve) has the low byte of 'm', so byte-wise field detection
	// used to print the minutes instead of the letter.
	l := date_test_localizer({
		'short': "\u016d|'\u016d'"
	}, map[string]string{}, MonthNames{}, WeekdayNames{})
	got := l.date(date_test_time(), .short)
	assert got == '\u016d|\u016d', 'non-ascii literal: expected "\u016d|\u016d", got "${got}"'
}

fn test_date_ignores_an_incomplete_name_list() {
	months := MonthNames{
		wide: ['January', 'February', 'March']
	}
	l := date_test_localizer({
		'short': 'MMMM d, EEEE'
	}, map[string]string{}, months, WeekdayNames{})
	got := l.date(date_test_time(), .short)
	assert got == 'March 5, Tuesday', 'partial names: expected "March 5, Tuesday", got "${got}"'
}

// DateNameCase is one name width and the pattern that prints it.
struct DateNameCase {
	name     string
	pattern  string
	expected string
}

fn test_date_falls_back_on_empty_names() {
	// LocaleData is public, so a hand-written locale can leave the name tables
	// empty. Every width must fall back to the root names instead of indexing
	// an empty list.
	for c in [
		DateNameCase{'wide', 'MMMM d, EEEE', 'March 5, Tuesday'},
		DateNameCase{'abbreviated', 'MMM d, EEE', 'Mar 5, Tue'},
		DateNameCase{'narrow', 'MMMMM d, EEEEE', 'M 5, T'},
	] {
		l := date_test_localizer({
			'short': c.pattern
		}, map[string]string{}, MonthNames{}, WeekdayNames{})
		got := l.date(date_test_time(), .short)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_date_missing_style_keeps_the_locale_names() {
	l := date_test_localizer({
		'full': 'd MMMM'
	}, map[string]string{}, date_test_ru_months(), date_test_ru_weekdays())
	t := date_test_time()
	short := l.date(t, .short)
	assert short == '2024-03-05', 'missing style: expected the root pattern, got "${short}"'
	full := l.date(t, .full)
	assert full == '5 марта', 'present style: expected "5 марта", got "${full}"'
}

fn test_date_empty_pattern_falls_back_to_root() {
	l := date_test_localizer({
		'short': ''
	}, {
		'short': ''
	}, MonthNames{}, WeekdayNames{})
	t := date_test_time()
	date := l.date(t, .short)
	assert date == '2024-03-05', 'empty date pattern: expected the root pattern, got "${date}"'
	got := l.datetime(t, .short)
	assert got == '2024-03-05, 14:07', 'empty time pattern: expected "2024-03-05, 14:07", got "${got}"'
}

fn test_date_style_names_match_the_data_keys() {
	styles := [DateStyle.short, DateStyle.medium, DateStyle.long, DateStyle.full]
	expected := ['short', 'medium', 'long', 'full']
	for i, style in styles {
		assert style.str() == expected[i], 'style ${i}: expected "${expected[i]}", got "${style.str()}"'
	}
}

fn test_datetime_formats_time_fields() {
	l := date_test_localizer({
		'short': 'y-MM-dd'
	}, {
		'short': 'H:m:s|HH:mm:ss|h:mm a|hh:mm a'
	}, MonthNames{}, WeekdayNames{})
	got := l.datetime(date_test_time(), .short)
	assert got == '2024-03-05, 14:7:9|14:07:09|2:07 PM|02:07 PM', 'time fields: got "${got}"'
}

fn test_datetime_localizes_the_day_period() {
	data := [
		LocaleData{
			tag:           'ar'
			plural_rule:   testfix.plural_en
			day_periods:   DayPeriods{
				am: 'ص'
				pm: 'م'
			}
			date_patterns: {
				'short': 'y-MM-dd'
			}
			time_patterns: {
				'short': 'h:mm a'
			}
		},
	]
	b := testfix.load_files({
		'ar.ftl': 'a = A'
	}, locale_data: data) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('ar') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.datetime(date_test_time(), .short)
	assert got == '2024-03-05, 2:07 م', 'localized day period: expected "2024-03-05, 2:07 م", got "${got}"'
}

fn test_datetime_uses_a_12_hour_clock() {
	l := date_test_localizer({
		'short': 'y-MM-dd'
	}, {
		'short': 'h:mm a'
	}, MonthNames{}, WeekdayNames{})
	midnight := time.new(time.Time{ year: 2024, month: 3, day: 5 })
	noon := time.new(time.Time{ year: 2024, month: 3, day: 5, hour: 12 })
	got_midnight := l.datetime(midnight, .short)
	assert got_midnight == '2024-03-05, 12:00 AM', 'midnight: got "${got_midnight}"'
	got_noon := l.datetime(noon, .short)
	assert got_noon == '2024-03-05, 12:00 PM', 'noon: got "${got_noon}"'
}

fn test_datetime_joins_the_locale_patterns() {
	l := date_test_localizer({
		'medium': 'd MMM y'
	}, {
		'medium': 'HH:mm'
	}, MonthNames{}, WeekdayNames{})
	got := l.datetime(date_test_time(), .medium)
	assert got == '5 Mar 2024, 14:07', 'locale patterns: expected "5 Mar 2024, 14:07", got "${got}"'
}

fn test_datetime_falls_back_to_root_patterns() {
	l := date_test_localizer(map[string]string{}, map[string]string{}, MonthNames{},
		WeekdayNames{})
	t := date_test_time()
	medium := l.datetime(t, .medium)
	assert medium == '2024 Mar 5, 14:07:09', 'medium: expected "2024 Mar 5, 14:07:09", got "${medium}"'
	short := l.datetime(t, .short)
	assert short == '2024-03-05, 14:07', 'short: expected "2024-03-05, 14:07", got "${short}"'
}

// relative_test_bundle loads an en/ru bundle with the given relative data, so a
// case only describes the patterns it exercises.
fn relative_test_bundle(en map[string]RelativePatterns, ru map[string]RelativePatterns) &Bundle {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: testfix.plural_en
			number:      NumberFormat{
				group_sep:   ','
				decimal_sep: '.'
				decimal:     '#,##0.###'
			}
			relative:    en
		},
		LocaleData{
			tag:         'ru'
			plural_rule: testfix.plural_ru
			number:      NumberFormat{
				group_sep:   ' '
				decimal_sep: ','
				decimal:     '#,##0.###'
			}
			relative:    ru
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

fn relative_test_localizer(tag string, en map[string]RelativePatterns, ru map[string]RelativePatterns) &Localizer {
	b := relative_test_bundle(en, ru)
	return b.localizer(tag) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return &Localizer{ bundle: &Bundle{} }
	}
}

// relative_test_en is the English data of the units the tables use, written as
// CLDR writes it: one pattern per plural category and a zero form.
fn relative_test_en() map[string]RelativePatterns {
	return {
		'second': RelativePatterns{
			past:   {
				'one':   '{0} second ago'
				'other': '{0} seconds ago'
			}
			future: {
				'one':   'in {0} second'
				'other': 'in {0} seconds'
			}
			now:    'now'
		}
		'minute': RelativePatterns{
			past:   {
				'one':   '{0} minute ago'
				'other': '{0} minutes ago'
			}
			future: {
				'one':   'in {0} minute'
				'other': 'in {0} minutes'
			}
			now:    'now'
		}
		'hour':   RelativePatterns{
			past:   {
				'one':   '{0} hour ago'
				'other': '{0} hours ago'
			}
			future: {
				'one':   'in {0} hour'
				'other': 'in {0} hours'
			}
			now:    'now'
		}
		'day':    RelativePatterns{
			past:   {
				'one':   '{0} day ago'
				'other': '{0} days ago'
			}
			future: {
				'one':   'in {0} day'
				'other': 'in {0} days'
			}
			now:    'today'
		}
	}
}

// relative_test_ru is the Russian data of the units the tables use; it needs
// few and many next to one, which a single past/future pattern cannot express.
fn relative_test_ru() map[string]RelativePatterns {
	return {
		'second': RelativePatterns{
			past:   {
				'one':   '{0} секунду назад'
				'few':   '{0} секунды назад'
				'many':  '{0} секунд назад'
				'other': '{0} секунды назад'
			}
			future: {
				'one':   'через {0} секунду'
				'few':   'через {0} секунды'
				'many':  'через {0} секунд'
				'other': 'через {0} секунды'
			}
			now:    'сейчас'
		}
		'minute': RelativePatterns{
			past:   {
				'one':   '{0} минуту назад'
				'few':   '{0} минуты назад'
				'many':  '{0} минут назад'
				'other': '{0} минуты назад'
			}
			future: {
				'one':   'через {0} минуту'
				'few':   'через {0} минуты'
				'many':  'через {0} минут'
				'other': 'через {0} минуты'
			}
			now:    'сейчас'
		}
		'year':   RelativePatterns{
			past:   {
				'one':   '{0} год назад'
				'few':   '{0} года назад'
				'many':  '{0} лет назад'
				'other': '{0} года назад'
			}
			future: {
				'one':   'через {0} год'
				'few':   'через {0} года'
				'many':  'через {0} лет'
				'other': 'через {0} года'
			}
			now:    'в этом году'
		}
	}
}

struct RelativeCase {
	name     string
	tag      string
	unit     RelativeUnit
	value    f64
	expected string
}

const relative_cases = [
	RelativeCase{
		name:     'past singular'
		tag:      'en'
		unit:     .second
		value:    -1
		expected: '1 second ago'
	},
	RelativeCase{
		name:     'past plural'
		tag:      'en'
		unit:     .second
		value:    -2
		expected: '2 seconds ago'
	},
	RelativeCase{
		name:     'future singular'
		tag:      'en'
		unit:     .minute
		value:    1
		expected: 'in 1 minute'
	},
	RelativeCase{
		name:     'future plural'
		tag:      'en'
		unit:     .hour
		value:    3
		expected: 'in 3 hours'
	},
	RelativeCase{
		name:     'zero uses the now form'
		tag:      'en'
		unit:     .day
		value:    0
		expected: 'today'
	},
	RelativeCase{
		name:     'a whole fraction selects one'
		tag:      'en'
		unit:     .day
		value:    1.0
		expected: 'in 1 day'
	},
	RelativeCase{
		name:     'a visible fraction selects other'
		tag:      'en'
		unit:     .day
		value:    1.5
		expected: 'in 1.5 days'
	},
	RelativeCase{
		name:     'groups a large number'
		tag:      'en'
		unit:     .second
		value:    -1234
		expected: '1,234 seconds ago'
	},
	RelativeCase{
		name:     'russian one'
		tag:      'ru'
		unit:     .second
		value:    -1
		expected: '1 секунду назад'
	},
	RelativeCase{
		name:     'russian few'
		tag:      'ru'
		unit:     .second
		value:    -2
		expected: '2 секунды назад'
	},
	RelativeCase{
		name:     'russian many'
		tag:      'ru'
		unit:     .second
		value:    -5
		expected: '5 секунд назад'
	},
	RelativeCase{
		name:     'russian one with a compound number'
		tag:      'ru'
		unit:     .year
		value:    -21
		expected: '21 год назад'
	},
	RelativeCase{
		name:     'russian future few'
		tag:      'ru'
		unit:     .minute
		value:    3
		expected: 'через 3 минуты'
	},
	RelativeCase{
		name:     'russian fraction is other'
		tag:      'ru'
		unit:     .second
		value:    -1.5
		expected: '1,5 секунды назад'
	},
	RelativeCase{
		name:     'russian zero'
		tag:      'ru'
		unit:     .minute
		value:    0
		expected: 'сейчас'
	},
]

@[assert_continues]
fn test_relative_formats_with_the_locale_patterns() {
	for c in relative_cases {
		l := relative_test_localizer(c.tag, relative_test_en(), relative_test_ru())
		got := l.relative(c.value, c.unit)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_relative_unit_names_match_the_data_keys() {
	units := [RelativeUnit.second, .minute, .hour, .day, .week, .month, .quarter, .year]
	expected := ['second', 'minute', 'hour', 'day', 'week', 'month', 'quarter', 'year']
	for i, unit in units {
		assert unit.str() == expected[i], 'unit ${i}: expected "${expected[i]}", got "${unit.str()}"'
	}
}

fn test_relative_falls_back_to_the_root_patterns() {
	// The data covers second, minute, hour and day; week is not there at all.
	l := relative_test_localizer('en', relative_test_en(), relative_test_ru())
	past := l.relative(-2, .week)
	assert past == '2 weeks ago', 'missing unit: expected "2 weeks ago", got "${past}"'
	now := l.relative(0, .week)
	assert now == 'this week', 'missing unit zero: expected "this week", got "${now}"'
	future := l.relative(1, .week)
	assert future == 'in 1 weeks', 'missing unit future: expected "in 1 weeks", got "${future}"'
}

fn test_relative_falls_back_to_other_within_a_unit() {
	// A unit with only the other form still renders every count.
	en := {
		'month': RelativePatterns{
			past:   {
				'other': '{0} months ago'
			}
			future: {
				'other': 'in {0} months'
			}
			now:    'this month'
		}
	}
	l := relative_test_localizer('en', en, map[string]RelativePatterns{})
	got := l.relative(-1, .month)
	assert got == '1 months ago', 'other fallback: expected "1 months ago", got "${got}"'
}

fn test_relative_without_locale_data() {
	// Data with only the plural rule: the root English patterns still frame the number.
	b := testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: [testfix.empty_en_data()]) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	past := l.relative(-3, .hour)
	assert past == '3 hours ago', 'empty fields: expected "3 hours ago", got "${past}"'
	now := l.relative(0, .month)
	assert now == 'this month', 'empty fields zero: expected "this month", got "${now}"'
}

fn test_relative_passes_non_finite_values_through() {
	l := relative_test_localizer('en', relative_test_en(), relative_test_ru())
	nan := l.relative(math.nan(), .second)
	assert nan == 'in nan seconds', 'nan: expected "in nan seconds", got "${nan}"'
	inf := l.relative(math.inf(-1), .second)
	assert inf == '+inf seconds ago', '-inf: expected "+inf seconds ago", got "${inf}"'
}

// list_test_bundle loads an en/ru bundle with the given list patterns, so a
// case only describes the patterns it exercises.
fn list_test_bundle(en ListPatterns, ru ListPatterns) &Bundle {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: testfix.plural_en
			list:        en
		},
		LocaleData{
			tag:         'ru'
			plural_rule: testfix.plural_ru
			list:        ru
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

fn list_test_localizer(tag string, en ListPatterns, ru ListPatterns) &Localizer {
	b := list_test_bundle(en, ru)
	return b.localizer(tag) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return &Localizer{ bundle: &Bundle{} }
	}
}

// list_test_en is the CLDR English data: the serial conjunction carries the
// Oxford comma.
fn list_test_en() ListPatterns {
	return ListPatterns{
		and:        '{0} and {1}'
		and_many:   '{0}, {1}, and {2}'
		or:         '{0} or {1}'
		or_many:    '{0}, {1}, or {2}'
		and_start:  '{0}, {1}'
		and_middle: '{0}, {1}'
		and_end:    '{0}, and {1}'
		or_start:   '{0}, {1}'
		or_middle:  '{0}, {1}'
		or_end:     '{0}, or {1}'
	}
}

// list_test_ru is the Russian data: no comma before the conjunction.
fn list_test_ru() ListPatterns {
	return ListPatterns{
		and:        '{0} и {1}'
		and_many:   '{0}, {1} и {2}'
		or:         '{0} или {1}'
		or_many:    '{0}, {1} или {2}'
		and_start:  '{0}, {1}'
		and_middle: '{0}, {1}'
		and_end:    '{0} и {1}'
		or_start:   '{0}, {1}'
		or_middle:  '{0}, {1}'
		or_end:     '{0} или {1}'
	}
}

struct ListCase {
	name     string
	tag      string
	style    ListStyle
	items    []string
	expected string
}

const list_cases = [
	ListCase{
		name:     'no items'
		tag:      'en'
		style:    .and
		items:    []string{}
		expected: ''
	},
	ListCase{
		name:     'one item'
		tag:      'en'
		style:    .and
		items:    ['A']
		expected: 'A'
	},
	ListCase{
		name:     'two items with and'
		tag:      'en'
		style:    .and
		items:    ['A', 'B']
		expected: 'A and B'
	},
	ListCase{
		name:     'two items with or'
		tag:      'en'
		style:    .or
		items:    ['A', 'B']
		expected: 'A or B'
	},
	ListCase{
		name:     'three items with the Oxford comma'
		tag:      'en'
		style:    .and
		items:    ['A', 'B', 'C']
		expected: 'A, B, and C'
	},
	ListCase{
		name:     'three items with or'
		tag:      'en'
		style:    .or
		items:    ['A', 'B', 'C']
		expected: 'A, B, or C'
	},
	ListCase{
		name:     'four items keep one separator per item'
		tag:      'en'
		style:    .and
		items:    ['A', 'B', 'C', 'D']
		expected: 'A, B, C, and D'
	},
	ListCase{
		name:     'russian three items'
		tag:      'ru'
		style:    .and
		items:    ['A', 'B', 'C']
		expected: 'A, B и C'
	},
	ListCase{
		name:     'russian four items'
		tag:      'ru'
		style:    .and
		items:    ['A', 'B', 'C', 'D']
		expected: 'A, B, C и D'
	},
	ListCase{
		name:     'russian or'
		tag:      'ru'
		style:    .or
		items:    ['A', 'B', 'C']
		expected: 'A, B или C'
	},
]

@[assert_continues]
fn test_list_formats_with_the_locale_patterns() {
	for c in list_cases {
		l := list_test_localizer(c.tag, list_test_en(), list_test_ru())
		got := l.list(c.items, c.style)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_list_style_names_are_and_or() {
	styles := [ListStyle.and, ListStyle.or]
	expected := ['and', 'or']
	for i, style in styles {
		assert style.str() == expected[i], 'style ${i}: expected "${expected[i]}", got "${style.str()}"'
	}
}

fn test_list_falls_back_to_the_root_patterns() {
	l := list_test_localizer('en', ListPatterns{}, ListPatterns{})
	and_two := l.list(['A', 'B'], .and)
	assert and_two == 'A and B', 'missing and: expected "A and B", got "${and_two}"'
	or_two := l.list(['A', 'B'], .or)
	assert or_two == 'A or B', 'missing or: expected "A or B", got "${or_two}"'
	and_many := l.list(['A', 'B', 'C'], .and)
	assert and_many == 'A, B, and C', 'missing and_many: expected "A, B, and C", got "${and_many}"'
	or_many := l.list(['A', 'B', 'C'], .or)
	assert or_many == 'A, B, or C', 'missing or_many: expected "A, B, or C", got "${or_many}"'
}

fn test_list_fills_a_missing_pattern_from_the_root() {
	en := ListPatterns{
		and: '{0} plus {1}'
	}
	l := list_test_localizer('en', en, ListPatterns{})
	two := l.list(['A', 'B'], .and)
	assert two == 'A plus B', 'present pair: expected "A plus B", got "${two}"'
	many := l.list(['A', 'B', 'C'], .and)
	assert many == 'A, B, and C', 'missing serial: expected "A, B, and C", got "${many}"'
	or_two := l.list(['A', 'B'], .or)
	assert or_two == 'A or B', 'missing or: expected "A or B", got "${or_two}"'
}

fn test_list_without_locale_data() {
	b := testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: [testfix.empty_en_data()]) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.list(['A', 'B', 'C'], .and)
	assert got == 'A, B, and C', 'empty fields: expected "A, B, and C", got "${got}"'
}

fn test_list_does_not_expand_placeholders_inside_items() {
	l := list_test_localizer('en', list_test_en(), list_test_ru())
	first := l.list(['{1}', 'B'], .and)
	assert first == '{1} and B', 'placeholder in the first item: expected "{1} and B", got "${first}"'
	second := l.list(['A', '{0}'], .and)
	assert second == 'A and {0}', 'placeholder in the second item: expected "A and {0}", got "${second}"'
}

fn test_list_takes_the_head_separator_from_the_pattern() {
	en := ListPatterns{
		and_many: '{0}; {1} and {2}'
	}
	l := list_test_localizer('en', en, ListPatterns{})
	got := l.list(['A', 'B', 'C', 'D'], .and)
	assert got == 'A; B; C and D', 'separator: expected "A; B; C and D", got "${got}"'
}

fn test_list_uses_start_middle_and_end_forms() {
	en := ListPatterns{
		and:        '{0} and {1}'
		and_start:  '{0}, {1}'
		and_middle: '{0}; {1}'
		and_end:    '{0}, and {1}'
	}
	l := list_test_localizer('en', en, ListPatterns{})
	got := l.list(['A', 'B', 'C', 'D'], .and)
	assert got == 'A, B; C, and D', 'start/middle/end: expected "A, B; C, and D", got "${got}"'
}

fn test_list_joins_a_long_list() {
	l := list_test_localizer('en', list_test_en(), list_test_ru())
	mut items := []string{cap: 1000}
	for i in 0 .. 1000 {
		items << 'item${i}'
	}
	got := l.list(items, .and)
	assert got.starts_with('item0, item1, '), 'head: got "${got[..32]}"'
	assert got.ends_with(', item998, and item999'), 'tail: got "${got[got.len - 32..]}"'
	assert got.count('item') == items.len, 'items: expected ${items.len}, got ${got.count('item')}'
}

// GroupCase is one digit string, grouping sizes and minimum grouping digits
// with its expected output.
struct GroupCase {
	digits    string
	size      int
	secondary int
	min       int
	expected  string
}

const group_cases = [
	GroupCase{'1234567', 3, 0, 0, '1,234,567'},
	GroupCase{'1234567890', 3, 0, 0, '1,234,567,890'},
	GroupCase{'1234567', 3, 2, 0, '12,34,567'},
	GroupCase{'12345678', 3, 2, 0, '1,23,45,678'},
	GroupCase{'123456', 3, 2, 0, '1,23,456'},
	GroupCase{'12345', 3, 2, 0, '12,345'},
	GroupCase{'1234', 3, 2, 0, '1,234'},
	GroupCase{'123', 3, 0, 0, '123'},
	GroupCase{'123', 0, 0, 0, '123'},
	GroupCase{'1234', 3, 0, 2, '1234'},
	GroupCase{'12345', 3, 0, 2, '12,345'},
	GroupCase{'1234', 3, 0, 1, '1,234'},
]

@[assert_continues]
fn test_group_digits_supports_secondary_grouping() {
	for c in group_cases {
		got := group_digits(c.digits, c.size, c.secondary, ',', c.min)
		assert got == c.expected, '${c.digits} (${c.size}, ${c.secondary}, ${c.min}): expected "${c.expected}", got "${got}"'
	}
}

// format_integer and format_number are two paths on purpose: format_integer
// keeps the i64 digits exact above 2^53, where an f64 round trip prints the
// wrong ones, and format_number owns the fraction digits. Both group through
// group_digits, so in the range where both are exact they must agree.
fn test_integer_and_float_paths_agree() {
	format := decimal_format_of(NumberFormat{
		decimal: '#,##0.###'
	})
	for i in 0 .. 1_000_001 {
		expected := format_integer(i64(i), format)
		got := format_number(f64(i), format, 0, 0)
		assert got == expected, '${i}: format_number "${got}" != format_integer "${expected}"'
	}
}

// These magnitudes are exact in f64, so both paths can represent them; the
// formats cover western, Indian and minimum-grouping rules.
fn test_integer_and_float_paths_agree_at_the_exact_boundaries() {
	formats := [
		decimal_format_of(NumberFormat{
			decimal: '#,##0.###'
		}),
		decimal_format_of(NumberFormat{
			decimal:   '#,##,##0.###'
			group_sep: '.'
		}),
		decimal_format_of(NumberFormat{
			decimal:                 '#,##0.###'
			minimum_grouping_digits: 2
		}),
	]
	values := [
		i64(0),
		i64(1),
		i64(999),
		i64(1000),
		i64(9007199254740991), // 2^53 - 1
		i64(9007199254740992), // 2^53
		i64(4611686018427387904), // 2^62
		i64(1000000000000000000), // 10^18
	]
	for format in formats {
		for value in values {
			for signed in [value, -value] {
				expected := format_integer(signed, format)
				got := format_number(f64(signed), format, 0, 0)
				assert got == expected, '${signed}: format_number "${got}" != format_integer "${expected}"'
			}
		}
	}
}

// The integer path exists because an f64 round trip loses digits at the i64
// edges; format_number is documented to pass such a value through instead.
fn test_format_integer_keeps_i64_digits_exact() {
	format := decimal_format_of(NumberFormat{
		decimal: '#,##0.###'
	})
	assert format_integer(i64(9223372036854775807), format) == '9,223,372,036,854,775,807'
	assert format_integer(i64(-9223372036854775807 - 1), format) == '-9,223,372,036,854,775,808'
}

fn test_parse_decimal_pattern_reads_secondary_grouping() {
	indian := parse_decimal_pattern('#,##,##0.00') or {
		assert false, 'indian pattern: expected a parsed pattern'
		return
	}
	assert indian.group_size == 3, 'indian primary group: expected 3, got ${indian.group_size}'
	assert indian.secondary_group_size == 2, 'indian secondary group: expected 2, got ${indian.secondary_group_size}'
	western := parse_decimal_pattern('#,##0.00') or {
		assert false, 'western pattern: expected a parsed pattern'
		return
	}
	assert western.group_size == 3, 'western primary group: expected 3, got ${western.group_size}'
	assert western.secondary_group_size == 0, 'western secondary group: expected 0, got ${western.secondary_group_size}'
}

// compact_test_bundle loads an en/ru bundle whose locales share the given
// compact patterns, so a case only describes the notation it exercises.
fn compact_test_bundle(compact CompactPatterns, plural_rule PluralRuleFn) &Bundle {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: plural_rule
			number:      NumberFormat{
				group_sep:   ','
				decimal_sep: '.'
				decimal:     '#,##0.###'
			}
			compact:     compact
		},
		LocaleData{
			tag:         'ru'
			plural_rule: plural_rule
			number:      NumberFormat{
				group_sep:   '\u00a0'
				decimal_sep: ','
				decimal:     '#,##0.###'
			}
			compact:     compact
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

// compact_test_one_plural treats any number whose integer part is 1 as `one`,
// so the fraction-digit case of a count-1 pattern can be exercised.
fn compact_test_one_plural(n Number, _ PluralKind) PluralCategory {
	if n.i() == 1 {
		return .one
	}
	return .other
}

struct CompactCase {
	name     string
	tag      string
	value    f64
	style    CompactStyle
	expected string
}

fn test_compact_formats_with_the_short_and_long_patterns() {
	patterns := CompactPatterns{
		short: {
			1000:    {
				'one':   '0K'
				'other': '0K'
			}
			10000:   {
				'one':   '00K'
				'other': '00K'
			}
			100000:  {
				'one':   '000K'
				'other': '000K'
			}
			1000000: {
				'one':   '0M'
				'other': '0M'
			}
		}
		long:  {
			1000:    {
				'one':   '0 thousand'
				'other': '0 thousand'
			}
			1000000: {
				'one':   '0 million'
				'other': '0 million'
			}
		}
	}
	b := compact_test_bundle(patterns, testfix.plural_en)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	cases := [
		CompactCase{'below the first magnitude', 'en', 999, .short, '999'},
		CompactCase{'below magnitude rounds compactly', 'en', 123.456, .short, '123'},
		CompactCase{'below magnitude promotes', 'en', 999.9, .short, '1K'},
		CompactCase{'one significant digit', 'en', 1000, .short, '1K'},
		CompactCase{'two significant digits', 'en', 1234, .short, '1.2K'},
		CompactCase{'three significant digits', 'en', 12345, .short, '12K'},
		CompactCase{'promotes on overflow', 'en', 999999, .short, '1M'},
		CompactCase{'long style', 'en', 1234, .long, '1.2 thousand'},
		CompactCase{'long magnitude', 'en', 1000000, .long, '1 million'},
		CompactCase{'negative value', 'en', -1234, .short, '-1.2K'},
		CompactCase{'zero', 'en', 0, .short, '0'},
		CompactCase{'four digits beyond the largest magnitude', 'en', 1000000000, .short, '1000M'},
		CompactCase{'beyond the largest magnitude', 'en', 1000000000000000, .short, '1,000,000,000M'},
	]
	for c in cases {
		got := l.compact(c.value, c.style)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_compact_uses_the_plural_category() {
	patterns := CompactPatterns{
		long: {
			1000: {
				'one':   '0\u00a0тысяча'
				'few':   '0\u00a0тысячи'
				'many':  '0\u00a0тысяч'
				'other': '0\u00a0тысячи'
			}
		}
	}
	b := compact_test_bundle(patterns, testfix.plural_ru)
	l := b.localizer('ru') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	cases := [
		CompactCase{'one', 'ru', 1000, .long, '1\u00a0тысяча'},
		CompactCase{'few', 'ru', 2000, .long, '2\u00a0тысячи'},
		CompactCase{'many', 'ru', 5000, .long, '5\u00a0тысяч'},
		CompactCase{'decimal falls to other', 'ru', 1100, .long, '1,1\u00a0тысячи'},
	]
	for c in cases {
		got := l.compact(c.value, c.style)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

// compact_test_exponent_plural marks a number compacted to millions as `many`,
// so a compact call shows up in a pattern only that category has.
fn compact_test_exponent_plural(n Number, _ PluralKind) PluralCategory {
	if n.e() == 6 {
		return .many
	}
	return .other
}

fn test_compact_passes_the_magnitude_exponent_to_the_plural_rule() {
	patterns := CompactPatterns{
		short: {
			1000:    {
				'other': '0K'
			}
			1000000: {
				'many':  '0M many'
				'other': '0M'
			}
		}
	}
	b := compact_test_bundle(patterns, compact_test_exponent_plural)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	millions := l.compact(2000000, .short)
	assert millions == '2M many', 'millions: expected "2M many", got "${millions}"'
	exact := l.compact(1000000, .short)
	assert exact == '1M many', 'exact million: expected "1M many", got "${exact}"'
	thousands := l.compact(2000, .short)
	assert thousands == '2K', 'thousands: expected "2K", got "${thousands}"'
}

fn test_compact_uses_the_count_one_form_for_the_exact_magnitude() {
	patterns := CompactPatterns{
		long: {
			1000: {
				'1':     'mille'
				'one':   '0 millier'
				'other': '0 mille'
			}
		}
	}
	b := compact_test_bundle(patterns, compact_test_one_plural)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	exact := l.compact(1000, .long)
	assert exact == 'mille', 'exact: expected "mille", got "${exact}"'
	rounded := l.compact(1234, .long)
	assert rounded == '1.2 millier', 'rounded: expected "1.2 millier", got "${rounded}"'
	negative := l.compact(-1000, .long)
	assert negative == '-mille', 'negative: expected "-mille", got "${negative}"'
	other := l.compact(2000, .long)
	assert other == '2 mille', 'other: expected "2 mille", got "${other}"'
}

fn test_compact_unquotes_literal_text() {
	patterns := CompactPatterns{
		short: {
			1000: {
				'other': "0\u00a0тыс'.'"
			}
		}
	}
	b := compact_test_bundle(patterns, testfix.plural_ru)
	l := b.localizer('ru') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	got := l.compact(1234, .short)
	assert got == '1,2\u00a0тыс.', 'quoted dot: expected "1,2\u00a0тыс.", got "${got}"'
	apostrophe := CompactPatterns{
		short: {
			1000: {
				'other': "0 K''s"
			}
		}
	}
	b2 := compact_test_bundle(apostrophe, testfix.plural_en)
	l2 := b2.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	got2 := l2.compact(1234, .short)
	assert got2 == "1.2 K's", 'doubled apostrophe: expected "1.2 K\'s", got "${got2}"'
}

fn test_compact_falls_back_to_the_decimal_pattern() {
	// Data with only the plural rule: the compact call still formats a number instead of
	// failing, using the root decimal pattern.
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
	got := l.compact(1234, .short)
	assert got == '1,234', 'empty fields: expected "1,234", got "${got}"'
}

fn test_compact_uses_the_largest_pattern_beyond_it() {
	patterns := CompactPatterns{
		short: {
			1000: {
				'other': '0K'
			}
		}
	}
	b := compact_test_bundle(patterns, testfix.plural_en)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	below := l.compact(999, .short)
	assert below == '999', 'below: expected "999", got "${below}"'
	beyond := l.compact(1000000, .short)
	assert beyond == '1000K', 'beyond: expected "1000K", got "${beyond}"'
	missing_style := l.compact(1234, .long)
	assert missing_style == '1,234', 'missing style: expected "1,234", got "${missing_style}"'
}

fn test_compact_passes_non_finite_values_through() {
	b := compact_test_bundle(CompactPatterns{
		short: {
			1000: {
				'other': '0K'
			}
		}
	}, testfix.plural_en)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	nan := l.compact(math.nan(), .short)
	assert nan == 'nan', 'nan: expected "nan", got "${nan}"'
	inf := l.compact(math.inf(-1), .short)
	assert inf == '-inf', '-inf: expected "-inf", got "${inf}"'
}

struct CompactPatternCase {
	pattern  string
	prefix   string
	suffix   string
	zeros    int
	max_fd   int
	literal  bool
	parsable bool
}

fn test_parse_compact_pattern() {
	cases := [
		CompactPatternCase{'0K', '', 'K', 1, 0, false, true},
		CompactPatternCase{'00K', '', 'K', 2, 0, false, true},
		CompactPatternCase{'0.0K', '', 'K', 1, 1, false, true},
		CompactPatternCase{"0\u00a0тыс'.'", '', '\u00a0тыс.', 1, 0, false, true},
		CompactPatternCase{'mille', 'mille', '', 0, 0, true, true},
		CompactPatternCase{"0 K''s", '', " K's", 1, 0, false, true},
		CompactPatternCase{'', '', '', 0, 0, false, false},
	]
	for c in cases {
		parsed := parse_compact_pattern(c.pattern) or {
			assert !c.parsable, '${c.pattern}: expected a parsed pattern'
			continue
		}
		assert c.parsable, '${c.pattern}: expected an unparsable pattern'
		assert parsed.prefix == c.prefix, '${c.pattern} prefix: expected "${c.prefix}", got "${parsed.prefix}"'
		assert parsed.suffix == c.suffix, '${c.pattern} suffix: expected "${c.suffix}", got "${parsed.suffix}"'
		assert parsed.zeros == c.zeros, '${c.pattern} zeros: expected ${c.zeros}, got ${parsed.zeros}'
		assert parsed.max_fd == c.max_fd, '${c.pattern} max_fd: expected ${c.max_fd}, got ${parsed.max_fd}'
		assert parsed.literal_only == c.literal, '${c.pattern} literal: expected ${c.literal}, got ${parsed.literal_only}'
	}
}

fn test_compact_trims_a_decimal_pattern() {
	// A pattern with one required and one optional fraction digit; 1200 rounds
	// to 1.20 and the optional zero is trimmed, so the fraction value must follow
	// the trimmed scale and not the pattern's.
	patterns := CompactPatterns{
		short: {
			1000: {
				'other': '0.0#K'
			}
		}
	}
	b := compact_test_bundle(patterns, testfix.plural_en)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	trimmed := l.compact(1200, .short)
	assert trimmed == '1.2K', 'trimmed: expected "1.2K", got "${trimmed}"'
	kept := l.compact(1234, .short)
	assert kept == '1.23K', 'kept: expected "1.23K", got "${kept}"'
}

fn test_compact_unparsable_pattern_falls_back_to_decimal() {
	// A pattern with no digit placeholder and no literal text cannot be parsed,
	// so a compact call degrades to the decimal format instead of printing a
	// magnitude, whether the broken pattern is the fallback or the chosen one.
	patterns := CompactPatterns{
		short: {
			1000:    {
				'other': '0K'
				'1':     ''
			}
			1000000: {
				'other': ''
			}
		}
	}
	b := compact_test_bundle(patterns, testfix.plural_en)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	chosen := l.compact(1000, .short)
	assert chosen == '1,000', 'broken category: expected "1,000", got "${chosen}"'
	fallback := l.compact(2000000, .short)
	assert fallback == '2,000,000', 'broken other: expected "2,000,000", got "${fallback}"'
}

fn test_parse_compact_pattern_rejects_an_overlong_digit_run() {
	// The divisor of a compact pattern is 10^(zeros-1), so the digit run is
	// bounded before it can overflow i64.
	_ := parse_compact_pattern('0'.repeat(max_compact_zeros)) or {
		assert false, 'longest accepted run: expected a parsed pattern'
		return
	}
	if _ := parse_compact_pattern('0'.repeat(max_compact_zeros + 1)) {
		assert false, 'overlong run: expected an unparsable pattern'
	}
}

fn test_compact_overlong_pattern_falls_back_to_decimal() {
	// A hand-written pattern is untrusted input: a digit run this long used to
	// overflow the divisor and divide by zero. The suffix keeps the pattern from
	// being the identity form, which falls back before any division.
	patterns := CompactPatterns{
		short: {
			1000: {
				'other': '0'.repeat(100000) + 'K'
			}
		}
	}
	b := compact_test_bundle(patterns, testfix.plural_en)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	got := l.compact(1234, .short)
	assert got == '1,234', 'overlong pattern: expected "1,234", got "${got}"'
}

fn test_numeric_literal_uses_the_locale_format() {
	b := testfix.load_files({
		'qaa.ftl': 'int = { 1234567 }\nfrac = { 1.50 }'
	}, locale_data: [testfix.test_locale()]) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('qaa') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('int', {}) == '1_234_567', 'int literal: expected "1_234_567", got "${l.tr('int', {})}"'
	assert l.tr('frac', {}) == '1,50', 'fraction literal: expected "1,50", got "${l.tr('frac', {})}"'
}

fn test_number_of_an_int_keeps_every_digit() {
	b := testfix.load_files({
		'en.ftl': 'placeable = { $n }\nnumber = { NUMBER($n) }'
	}, locale_data: [testfix.empty_en_data()]) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	big := int((u64(1) << 53) + 1)
	placeable := l.tr('placeable', {
		'n': big
	})
	number_text := l.tr('number', {
		'n': big
	})
	assert placeable == '9,007,199,254,740,993', 'placeable: got "${placeable}"'
	assert number_text == placeable, 'NUMBER: expected "${placeable}", got "${number_text}"'
}

fn test_empty_currency_code_prints_xxx() {
	l := currency_test_bundle(NumberFormat{
		group_sep:   ','
		decimal_sep: '.'
		decimal:     '#,##0.###'
		currency:    '¤#,##0.00'
	}, map[string]CurrencyInfo{}).localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	money := l.currency(money(150, ''))
	assert money == 'XXX 1.50', 'currency with an empty code: expected "XXX 1.50", got "${money}"'
	options := l.number_with(1.5, style: .currency)
	assert options == 'XXX 1.50', 'currency style without a code: expected "XXX 1.50", got "${options}"'
	code := l.number_with(1.5, style: .currency, currency_display: .code)
	assert code == 'XXX 1.50', 'currencyDisplay code without a code: expected "XXX 1.50", got "${code}"'
}

fn test_time_uses_the_time_pattern() {
	l := date_test_localizer({}, {
		'short': 'H:mm'
	}, MonthNames{}, WeekdayNames{})
	got := l.time(date_test_time(), .short)
	assert got == '14:07', 'time: expected "14:07", got "${got}"'
}
