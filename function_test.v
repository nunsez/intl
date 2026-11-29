module intl

import intl.internal.testfix
import time

// function_test_data is the locale data the function tests format with: en and
// ru number formats, one currency and the date and time patterns of the shared
// test clock.
fn function_test_data() []LocaleData {
	return [
		LocaleData{
			tag:           'en'
			plural_rule:   testfix.plural_en
			number:        NumberFormat{
				group_sep:   ','
				decimal_sep: '.'
				decimal:     '#,##0.###'
				percent:     '#,##0%'
				currency:    '¤#,##0.00'
			}
			currencies:    {
				'RUB': CurrencyInfo{
					symbol:          '₽'
					fraction_digits: 2
					spacing:         true
				}
			}
			months:        MonthNames{
				abbreviated: ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
					'Nov', 'Dec']
			}
			date_patterns: {
				'short':  'y-MM-dd'
				'medium': 'y MMM d'
			}
			time_patterns: {
				'short':  'h:mm a'
				'medium': 'h:mm:ss a'
			}
			skeletons:     {
				'y':      'y'
				'M':      'L'
				'MMM':    'LLL'
				'd':      'd'
				'E':      'ccc'
				'yMd':    'M/d/y'
				'yMMMd':  'MMM d, y'
				'MMMd':   'MMM d'
				'MMMEd':  'E, MMM d'
				'yMMMEd': 'E, MMM d, y'
				'hm':     'h:mm a'
				'h':      'h a'
				'hms':    'h:mm:ss a'
				'ms':     'mm:ss'
				'Hm':     'HH:mm'
				'Hms':    'HH:mm:ss'
			}
			compact:       CompactPatterns{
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
		},
		LocaleData{
			tag:           'ru'
			plural_rule:   testfix.plural_ru
			number:        NumberFormat{
				group_sep:   '\u00a0'
				decimal_sep: ','
				decimal:     '#,##0.###'
				percent:     '#,##0%'
				currency:    '#,##0.00 ¤'
			}
			currencies:    {
				'RUB': CurrencyInfo{
					symbol:          '₽'
					fraction_digits: 2
				}
			}
			date_patterns: {
				'short':  'dd.MM.y'
				'medium': 'd MMM y'
			}
			time_patterns: {
				'short':  'HH:mm'
				'medium': 'HH:mm:ss'
			}
		},
	]
}

// function_test_time is 2024-03-05 14:07:09 UTC, a Tuesday.
fn function_test_time() time.Time {
	return time.new(time.Time{
		year:   2024
		month:  3
		day:    5
		hour:   14
		minute: 7
		second: 9
	})
}

// function_test_bundle loads the given sources for en and ru with the shared
// function test data, so a case only describes the message it renders.
fn function_test_bundle(files map[string]string) &Bundle {
	return function_test_bundle_with(files, {})
}

// function_test_bundle_with also registers the given custom functions, which is
// how an application makes them available to a placeable.
fn function_test_bundle_with(files map[string]string, functions map[string]FormatFunction) &Bundle {
	return load_files(files,
		default_locale: 'en'
		locale_data:    function_test_data()
		functions:      functions
	) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return &Bundle{}
	}
}

// FunctionCase is one rendering case: the source, the message to render, the
// locale, the arguments and the expected text.
struct FunctionCase {
	name     string
	input    string
	message  string
	tag      string
	args     map[string]Value
	expected string
}

fn function_cases() []FunctionCase {
	return [
		FunctionCase{
			name:     'NUMBER uses the decimal pattern'
			input:    'm = { NUMBER($n) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '1,234.5'
		},
		FunctionCase{
			name:     'NUMBER uses the locale separators'
			input:    'm = { NUMBER($n) }'
			message:  'm'
			tag:      'ru'
			args:     {
				'n': 1234.5
			}
			expected: '1\u00a0234,5'
		},
		FunctionCase{
			name:     'NUMBER keeps the scale of a Number'
			input:    'm = { NUMBER($n) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': Value(num_str('1.50') or { num(0) })
			}
			expected: '1.50'
		},
		FunctionCase{
			name:     'NUMBER raises the pattern maximum to the scale'
			input:    'm = { NUMBER($n) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': Value(num_str('1.2345') or { num(0) })
			}
			expected: '1.2345'
		},
		FunctionCase{
			name:     'NUMBER pads to the minimum fraction digits'
			input:    'm = { NUMBER($n, minimumFractionDigits: 2) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1.5
			}
			expected: '1.50'
		},
		FunctionCase{
			name:     'NUMBER rounds to the maximum fraction digits'
			input:    'm = { NUMBER($n, maximumFractionDigits: 1) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1.25
			}
			expected: '1.3'
		},
		FunctionCase{
			name:     'NUMBER raises the maximum when the minimum is above it'
			input:    'm = { NUMBER($n, minimumFractionDigits: 3, maximumFractionDigits: 1) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1.25
			}
			expected: '1.250'
		},
		FunctionCase{
			name:     'NUMBER formats a percent'
			input:    'm = { NUMBER($n, style: "percent") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 0.123
			}
			expected: '12%'
		},
		FunctionCase{
			name:     'NUMBER drops the scale percent absorbs'
			input:    'm = { NUMBER($n, style: "percent") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': Value(num_str('0.15') or { num(0) })
			}
			expected: '15%'
		},
		FunctionCase{
			name:     'NUMBER keeps the scale beyond the two percent absorbs'
			input:    'm = { NUMBER($n, style: "percent") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': Value(num_str('0.155') or { num(0) })
			}
			expected: '15.5%'
		},
		FunctionCase{
			name:     'NUMBER drops a scale that percent fully absorbs'
			input:    'm = { NUMBER($n, style: "percent") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': Value(num_str('1.50') or { num(0) })
			}
			expected: '150%'
		},
		FunctionCase{
			name:     'NUMBER lets an explicit bound win over the percent scale'
			input:    'm = { NUMBER($n, style: "percent", maximumFractionDigits: 1) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': Value(num_str('0.1555') or { num(0) })
			}
			expected: '15.6%'
		},
		FunctionCase{
			name:     'NUMBER formats a currency with the locale pattern'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '₽ 1,234.50'
		},
		FunctionCase{
			name:     'NUMBER puts the currency after the number in ru'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB") }'
			message:  'm'
			tag:      'ru'
			args:     {
				'n': 1234.5
			}
			expected: '1\u00a0234,50 ₽'
		},
		FunctionCase{
			name:     'NUMBER prints an unknown currency as its code'
			input:    'm = { NUMBER($n, style: "currency", currency: "XYZ") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: 'XYZ 1,234.50'
		},
		FunctionCase{
			name:     'NUMBER always shows a plus'
			input:    'm = { NUMBER($n, signDisplay: "always") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '+1,234.5'
		},
		FunctionCase{
			name:     'NUMBER always keeps the minus'
			input:    'm = { NUMBER($n, signDisplay: "always") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': -1234.5
			}
			expected: '-1,234.5'
		},
		FunctionCase{
			name:     'NUMBER always signs a zero'
			input:    'm = { NUMBER($n, signDisplay: "always") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 0
			}
			expected: '+0'
		},
		FunctionCase{
			name:     'NUMBER exceptZero leaves a zero unsigned'
			input:    'm = { NUMBER($n, signDisplay: "exceptZero") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 0
			}
			expected: '0'
		},
		FunctionCase{
			name:     'NUMBER exceptZero signs a non-zero'
			input:    'm = { NUMBER($n, signDisplay: "exceptZero") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '+1,234.5'
		},
		FunctionCase{
			name:     'NUMBER never hides the sign'
			input:    'm = { NUMBER($n, signDisplay: "never") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': -1234.5
			}
			expected: '1,234.5'
		},
		FunctionCase{
			name:     'NUMBER negative does not add a plus'
			input:    'm = { NUMBER($n, signDisplay: "negative") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '1,234.5'
		},
		FunctionCase{
			name:     'NUMBER signs a percent'
			input:    'm = { NUMBER($n, style: "percent", signDisplay: "always") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 0.123
			}
			expected: '+12%'
		},
		FunctionCase{
			name:     'NUMBER signs a currency'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB", signDisplay: "always") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '+₽ 1,234.50'
		},
		FunctionCase{
			name:     'NUMBER prints a currency code'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB", currencyDisplay: "code") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: 'RUB 1,234.50'
		},
		FunctionCase{
			name:     'NUMBER puts a currency code after the number in ru'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB", currencyDisplay: "code") }'
			message:  'm'
			tag:      'ru'
			args:     {
				'n': 1234.5
			}
			expected: '1\u00a0234,50 RUB'
		},
		FunctionCase{
			name:     'NUMBER prints an unknown currency code'
			input:    'm = { NUMBER($n, style: "currency", currency: "XYZ", currencyDisplay: "code") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: 'XYZ 1,234.50'
		},
		FunctionCase{
			name:     'NUMBER accepts an explicit currency symbol'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB", currencyDisplay: "symbol") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '₽ 1,234.50'
		},
		FunctionCase{
			name:     'NUMBER formats compact notation'
			input:    'm = { NUMBER($n, notation: "compact") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '1.2M'
		},
		FunctionCase{
			name:     'NUMBER formats long compact notation'
			input:    'm = { NUMBER($n, notation: "compact", compactDisplay: "long") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '1.2 million'
		},
		FunctionCase{
			name:     'NUMBER compacts below the first magnitude'
			input:    'm = { NUMBER($n, notation: "compact") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 123.456
			}
			expected: '123'
		},
		FunctionCase{
			name:     'NUMBER promotes a compact value into the first magnitude'
			input:    'm = { NUMBER($n, notation: "compact") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 999.9
			}
			expected: '1K'
		},
		FunctionCase{
			name:     'NUMBER compacts a currency'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB", notation: "compact") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '₽ 1.2M'
		},
		FunctionCase{
			name:     'NUMBER compacts a currency code'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB", currencyDisplay: "code", notation: "compact") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: 'RUB 1.2M'
		},
		FunctionCase{
			name:     'NUMBER compacts a percent'
			input:    'm = { NUMBER($n, style: "percent", notation: "compact") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '123K%'
		},
		FunctionCase{
			name:     'NUMBER lets compact fraction digits win'
			input:    'm = { NUMBER($n, notation: "compact", maximumFractionDigits: 3) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '1.235M'
		},
		FunctionCase{
			name:     'NUMBER lets compact significant digits win'
			input:    'm = { NUMBER($n, notation: "compact", maximumSignificantDigits: 3) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '1.23M'
		},
		FunctionCase{
			name:     'NUMBER pads compact fraction digits'
			input:    'm = { NUMBER($n, notation: "compact", minimumFractionDigits: 2) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '1.235M'
		},
		FunctionCase{
			name:     'NUMBER signs compact notation'
			input:    'm = { NUMBER($n, notation: "compact", signDisplay: "always") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '+1.2M'
		},
		FunctionCase{
			name:     'NUMBER ignores compactDisplay without compact notation'
			input:    'm = { NUMBER($n, compactDisplay: "long") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '1,234,567'
		},
		FunctionCase{
			name:     'NUMBER applies significant digits below a compact magnitude'
			input:    'm = { NUMBER($n, notation: "compact", maximumSignificantDigits: 1) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 123.456
			}
			expected: '100'
		},
		FunctionCase{
			name:     'NUMBER applies fraction digits below a compact magnitude'
			input:    'm = { NUMBER($n, notation: "compact", maximumFractionDigits: 0) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 0.123456
			}
			expected: '0'
		},
		FunctionCase{
			name:     'NUMBER hides a compact sign'
			input:    'm = { NUMBER($n, notation: "compact", signDisplay: "never") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': -1234567
			}
			expected: '1.2M'
		},
		FunctionCase{
			name:     'NUMBER keeps the largest compact magnitude beyond it'
			input:    'm = { NUMBER($n, notation: "compact") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1000000000
			}
			expected: '1000M'
		},
		FunctionCase{
			name:     'NUMBER accepts explicit standard notation'
			input:    'm = { NUMBER($n, notation: "standard") }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567
			}
			expected: '1,234,567'
		},
		FunctionCase{
			name:     'NUMBER accepts a numeric literal'
			input:    'm = { NUMBER(42) }'
			message:  'm'
			tag:      'en'
			expected: '42'
		},
		FunctionCase{
			name:     'NUMBER can turn grouping off'
			input:    'm = { NUMBER($n, useGrouping: 0) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234567.5
			}
			expected: '1234567.5'
		},
		FunctionCase{
			name:     'NUMBER rounds to the maximum significant digits'
			input:    'm = { NUMBER($n, maximumSignificantDigits: 3) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1234.5
			}
			expected: '1,230'
		},
		FunctionCase{
			name:     'NUMBER keeps the sign with significant digits'
			input:    'm = { NUMBER($n, maximumSignificantDigits: 3) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': -1234.5
			}
			expected: '-1,230'
		},
		FunctionCase{
			name:     'NUMBER keeps leading zeros for significant digits'
			input:    'm = { NUMBER($n, maximumSignificantDigits: 3) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 0.012345
			}
			expected: '0.0123'
		},
		FunctionCase{
			name:     'NUMBER pads to the minimum significant digits'
			input:    'm = { NUMBER($n, minimumSignificantDigits: 3) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1.2
			}
			expected: '1.20'
		},
		FunctionCase{
			name:     'NUMBER pads zero to the minimum significant digits'
			input:    'm = { NUMBER($n, minimumSignificantDigits: 3) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 0
			}
			expected: '0.00'
		},
		FunctionCase{
			name:     'NUMBER uses both significant digit bounds'
			input:    'm = { NUMBER($n, minimumSignificantDigits: 2, maximumSignificantDigits: 4) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 12345
			}
			expected: '12,350'
		},
		FunctionCase{
			name:     'NUMBER lets significant digits win over fraction digits'
			input:    'm = { NUMBER($n, minimumFractionDigits: 4, maximumSignificantDigits: 2) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 1.2345
			}
			expected: '1.2'
		},
		FunctionCase{
			name:     'NUMBER applies significant digits after percent scaling'
			input:    'm = { NUMBER($n, style: "percent", maximumSignificantDigits: 2) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 0.1234
			}
			expected: '12%'
		},
		FunctionCase{
			name:     'NUMBER applies significant digits to a currency'
			input:    'm = { NUMBER($n, style: "currency", currency: "RUB", maximumSignificantDigits: 2) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 12.34
			}
			expected: '₽ 12'
		},
		FunctionCase{
			name:     'NUMBER carries a rounded integer into a new magnitude'
			input:    'm = { NUMBER($n, maximumSignificantDigits: 1) }'
			message:  'm'
			tag:      'en'
			args:     {
				'n': 999
			}
			expected: '1,000'
		},
		FunctionCase{
			name:     'DATETIME with both styles prints the date and the time'
			input:    'm = { DATETIME($t, dateStyle: "short", timeStyle: "short") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '2024-03-05, 2:07 PM'
		},
		FunctionCase{
			name:     'DATETIME with dateStyle only prints the date'
			input:    'm = { DATETIME($t, dateStyle: "medium") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '2024 Mar 5'
		},
		FunctionCase{
			name:     'DATETIME with timeStyle only prints the time'
			input:    'm = { DATETIME($t, timeStyle: "medium") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '2:07:09 PM'
		},
		FunctionCase{
			name:     'DATETIME without options prints the medium date and time'
			input:    'm = { DATETIME($t) }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '2024 Mar 5, 2:07:09 PM'
		},
		FunctionCase{
			name:     'DATETIME uses the locale patterns'
			input:    'm = { DATETIME($t, dateStyle: "short", timeStyle: "short") }'
			message:  'm'
			tag:      'ru'
			args:     {
				't': Value(function_test_time())
			}
			expected: '05.03.2024, 14:07'
		},
		FunctionCase{
			name:     'DATETIME formats explicit date fields'
			input:    'm = { DATETIME($t, year: "numeric", month: "long", day: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: 'March 5, 2024'
		},
		FunctionCase{
			name:     'DATETIME formats a month and a day'
			input:    'm = { DATETIME($t, month: "long", day: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: 'March 5'
		},
		FunctionCase{
			name:     'DATETIME puts the weekday first'
			input:    'm = { DATETIME($t, weekday: "long", year: "numeric", month: "long", day: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: 'Tuesday, March 5, 2024'
		},
		FunctionCase{
			name:     'DATETIME pads 2-digit date fields'
			input:    'm = { DATETIME($t, year: "2-digit", month: "2-digit", day: "2-digit") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '03/05/24'
		},
		FunctionCase{
			name:     'DATETIME uses a short month name'
			input:    'm = { DATETIME($t, year: "numeric", month: "short", day: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: 'Mar 5, 2024'
		},
		FunctionCase{
			name:     'DATETIME uses a short weekday name'
			input:    'm = { DATETIME($t, weekday: "short", month: "short", day: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: 'Tue, Mar 5'
		},
		FunctionCase{
			name:     'DATETIME formats a 12-hour clock'
			input:    'm = { DATETIME($t, hour: "numeric", minute: "2-digit") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '2:07 PM'
		},
		FunctionCase{
			name:     'DATETIME pads a 12-hour clock'
			input:    'm = { DATETIME($t, hour: "2-digit", minute: "2-digit") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '02:07 PM'
		},
		FunctionCase{
			name:     'DATETIME formats an hour alone'
			input:    'm = { DATETIME($t, hour: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '2 PM'
		},
		FunctionCase{
			name:     'DATETIME formats a minute alone'
			input:    'm = { DATETIME($t, minute: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '7'
		},
		FunctionCase{
			name:     'DATETIME formats a second alone'
			input:    'm = { DATETIME($t, second: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '9'
		},
		FunctionCase{
			name:     'DATETIME formats a minute and a second'
			input:    'm = { DATETIME($t, minute: "numeric", second: "2-digit") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '7:09'
		},
		FunctionCase{
			name:     'DATETIME pads a full time'
			input:    'm = { DATETIME($t, hour: "2-digit", minute: "2-digit", second: "2-digit") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '02:07:09 PM'
		},
		FunctionCase{
			name:     'DATETIME formats a year alone'
			input:    'm = { DATETIME($t, year: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '2024'
		},
		FunctionCase{
			name:     'DATETIME formats a 2-digit year alone'
			input:    'm = { DATETIME($t, year: "2-digit") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '24'
		},
		FunctionCase{
			name:     'DATETIME formats a month alone'
			input:    'm = { DATETIME($t, month: "long") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: 'March'
		},
		FunctionCase{
			name:     'DATETIME formats a day alone'
			input:    'm = { DATETIME($t, day: "numeric") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: '5'
		},
		FunctionCase{
			name:     'DATETIME formats a weekday alone'
			input:    'm = { DATETIME($t, weekday: "long") }'
			message:  'm'
			tag:      'en'
			args:     {
				't': Value(function_test_time())
			}
			expected: 'Tuesday'
		},
		FunctionCase{
			name:     'DATETIME falls back to the root time order without skeletons'
			input:    'm = { DATETIME($t, hour: "2-digit", minute: "2-digit") }'
			message:  'm'
			tag:      'ru'
			args:     {
				't': Value(function_test_time())
			}
			expected: '14:07'
		},
	]
}

@[assert_continues]
fn test_function_calls_render_through_the_localizer() {
	for c in function_cases() {
		b := function_test_bundle({
			'en.ftl': c.input
			'ru.ftl': c.input
		})
		l := b.localizer(c.tag, bidi_isolation: .off) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		got := l.tr_opt(c.message, c.args) or {
			assert false, '${c.name}: expected "${c.expected}", got error "${err.msg()}"'
			continue
		}
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

// FunctionErrorCase is one failing function call: the source, the arguments and
// the exact error the renderer must report.
struct FunctionErrorCase {
	name    string
	input   string
	args    map[string]Value
	message string
}

fn function_error_cases() []FunctionErrorCase {
	return [
		FunctionErrorCase{
			name:    'NUMBER without an argument'
			input:   'm = { NUMBER() }'
			message: 'render: NUMBER takes exactly one positional argument'
		},
		FunctionErrorCase{
			name:    'NUMBER with two arguments'
			input:   'm = { NUMBER($a, $b) }'
			args:    {
				'a': 1
				'b': 2
			}
			message: 'render: NUMBER takes exactly one positional argument'
		},
		FunctionErrorCase{
			name:    'NUMBER of a string'
			input:   'm = { NUMBER($s) }'
			args:    {
				's': 'x'
			}
			message: 'render: NUMBER expects a number, got string'
		},
		FunctionErrorCase{
			name:    'NUMBER with an unknown style'
			input:   'm = { NUMBER($n, style: "scientific") }'
			args:    {
				'n': 1
			}
			message: 'render: unknown NUMBER style "scientific"'
		},
		FunctionErrorCase{
			name:    'NUMBER with a non-string style'
			input:   'm = { NUMBER($n, style: 1) }'
			args:    {
				'n': 1
			}
			message: 'render: option "style" must be a string literal'
		},
		FunctionErrorCase{
			name:    'NUMBER currency without a code'
			input:   'm = { NUMBER($n, style: "currency") }'
			args:    {
				'n': 1
			}
			message: 'render: NUMBER(style: "currency") needs a "currency" option'
		},
		FunctionErrorCase{
			name:    'NUMBER with a fractional minimum'
			input:   'm = { NUMBER($n, minimumFractionDigits: 1.5) }'
			args:    {
				'n': 1
			}
			message: 'render: option "minimumFractionDigits" must be a non-negative integer'
		},
		FunctionErrorCase{
			name:    'NUMBER with a negative maximum'
			input:   'm = { NUMBER($n, maximumFractionDigits: -1) }'
			args:    {
				'n': 1
			}
			message: 'render: option "maximumFractionDigits" must be a non-negative integer'
		},
		FunctionErrorCase{
			name:    'NUMBER with an unknown sign display'
			input:   'm = { NUMBER($n, signDisplay: "sometimes") }'
			args:    {
				'n': 1
			}
			message: 'render: unknown signDisplay "sometimes"'
		},
		FunctionErrorCase{
			name:    'NUMBER with an unknown currency display'
			input:   'm = { NUMBER($n, style: "currency", currency: "RUB", currencyDisplay: "name") }'
			args:    {
				'n': 1
			}
			message: 'render: unknown currencyDisplay "name"'
		},
		FunctionErrorCase{
			name:    'NUMBER with a non-string sign display'
			input:   'm = { NUMBER($n, signDisplay: 1) }'
			args:    {
				'n': 1
			}
			message: 'render: option "signDisplay" must be a string literal'
		},
		FunctionErrorCase{
			name:    'NUMBER with a non-string currency display'
			input:   'm = { NUMBER($n, style: "currency", currency: "RUB", currencyDisplay: 1) }'
			args:    {
				'n': 1
			}
			message: 'render: option "currencyDisplay" must be a string literal'
		},
		FunctionErrorCase{
			name:    'NUMBER with an unknown notation'
			input:   'm = { NUMBER($n, notation: "scientific") }'
			args:    {
				'n': 1
			}
			message: 'render: unknown notation "scientific"'
		},
		FunctionErrorCase{
			name:    'NUMBER with an unknown compact display'
			input:   'm = { NUMBER($n, notation: "compact", compactDisplay: "medium") }'
			args:    {
				'n': 1
			}
			message: 'render: unknown compactDisplay "medium"'
		},
		FunctionErrorCase{
			name:    'NUMBER with a non-string notation'
			input:   'm = { NUMBER($n, notation: 1) }'
			args:    {
				'n': 1
			}
			message: 'render: option "notation" must be a string literal'
		},
		FunctionErrorCase{
			name:    'NUMBER with a non-string compact display'
			input:   'm = { NUMBER($n, notation: "compact", compactDisplay: 1) }'
			args:    {
				'n': 1
			}
			message: 'render: option "compactDisplay" must be a string literal'
		},
		FunctionErrorCase{
			name:    'NUMBER with an unknown option'
			input:   'm = { NUMBER($n, unit: "kilometer") }'
			args:    {
				'n': 1
			}
			message: 'render: unknown NUMBER option "unit"'
		},
		FunctionErrorCase{
			name:    'NUMBER with a non-boolean useGrouping'
			input:   'm = { NUMBER($n, useGrouping: 2) }'
			args:    {
				'n': 1
			}
			message: 'render: option "useGrouping" must be 0 or 1'
		},
		FunctionErrorCase{
			name:    'DATETIME of a string'
			input:   'm = { DATETIME($s) }'
			args:    {
				's': 'x'
			}
			message: 'render: DATETIME expects a time, got string'
		},
		FunctionErrorCase{
			name:    'DATETIME with an unknown style'
			input:   'm = { DATETIME($t, dateStyle: "tiny") }'
			args:    {
				't': Value(function_test_time())
			}
			message: 'render: unknown dateStyle "tiny"'
		},
		FunctionErrorCase{
			name:    'DATETIME with an unknown option'
			input:   'm = { DATETIME($t, era: "short") }'
			args:    {
				't': Value(function_test_time())
			}
			message: 'render: unknown DATETIME option "era"'
		},
		FunctionErrorCase{
			name:    'DATETIME with an unknown field width'
			input:   'm = { DATETIME($t, hour: "tiny") }'
			args:    {
				't': Value(function_test_time())
			}
			message: 'render: unknown hour "tiny"'
		},
		FunctionErrorCase{
			name:    'DATETIME with a non-string field'
			input:   'm = { DATETIME($t, minute: 1) }'
			args:    {
				't': Value(function_test_time())
			}
			message: 'render: option "minute" must be a string literal'
		},
		FunctionErrorCase{
			name:    'unknown function'
			input:   'm = { NOPE($n) }'
			args:    {
				'n': 1
			}
			message: 'render: unknown function "NOPE"'
		},
	]
}

@[assert_continues]
fn test_function_call_errors() {
	for c in function_error_cases() {
		b := function_test_bundle({
			'en.ftl': c.input
		})
		l := b.localizer('en', bidi_isolation: .off) or {
			assert false, '${c.name}: localizer: ${err.msg()}'
			continue
		}
		l.tr_opt('m', c.args) or {
			assert err.msg() == c.message, '${c.name}: expected "${c.message}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected error "${c.message}", got a result'
	}
}

// upper_function is a custom function that upper-cases its first argument.
fn upper_function(args FormatArgs) !string {
	if args.positional.len != 1 {
		return IntlError{ message: 'UPPER: expected one argument' }
	}
	value := args.positional[0]
	match value {
		string {
			return value.to_upper()
		}
		else {
			return IntlError{ message: 'UPPER: expected a string' }
		}
	}
}

// repeat_function joins the first argument as many times as its named `times`
// says, so the test proves that a custom function receives typed arguments. A
// numeric literal arrives as a Number, not as an int.
fn repeat_function(args FormatArgs) !string {
	if args.positional.len != 1 {
		return IntlError{ message: 'REPEAT: expected one argument' }
	}
	value := args.positional[0]
	match value {
		string {
			times := args.named['times'] or {
				return IntlError{ message: 'REPEAT: missing times' }
			}
			match times {
				Number {
					return value.repeat(int(times.value))
				}
				else {
					return IntlError{ message: 'REPEAT: times must be a number' }
				}
			}
		}
		else {
			return IntlError{ message: 'REPEAT: expected a string' }
		}
	}
}

// lower_function is a custom function that lower-cases its first argument, so a
// test can nest one call inside another.
fn lower_function(args FormatArgs) !string {
	if args.positional.len != 1 {
		return IntlError{ message: 'LOWER: expected one argument' }
	}
	value := args.positional[0]
	match value {
		string {
			return value.to_lower()
		}
		else {
			return IntlError{ message: 'LOWER: expected a string' }
		}
	}
}

// increment_function proves that a variable argument keeps its dynamic type.
fn increment_function(args FormatArgs) !string {
	if args.positional.len != 1 {
		return IntlError{ message: 'INCREMENT: expected one argument' }
	}
	value := args.positional[0]
	match value {
		int {
			return (value + 1).str()
		}
		else {
			return IntlError{ message: 'INCREMENT: expected an int' }
		}
	}
}

// failing_function is a custom function that always reports an error.
fn failing_function(_ FormatArgs) !string {
	return IntlError{ message: 'BOOM: failed on purpose' }
}

// custom_function_bundle loads the given source as en with the custom test
// functions, so every call case starts from a fresh registry.
fn custom_function_bundle(source string) &Localizer {
	b := function_test_bundle_with({
		'en.ftl': source
	}, {
		'UPPER':     FormatFunction(upper_function)
		'LOWER':     lower_function
		'REPEAT':    repeat_function
		'INCREMENT': increment_function
		'BOOM':      failing_function
	})
	return b.localizer('en', bidi_isolation: .off) or {
		assert false, 'localizer: ${err.msg()}'
		return &Localizer{ bundle: &Bundle{} }
	}
}

const custom_function_cases = [
	FunctionCase{
		name:     'a custom function receives a string argument'
		input:    'm = { UPPER($name) }'
		message:  'm'
		args:     {
			'name': 'анна'
		}
		expected: 'АННА'
	},
	FunctionCase{
		name:     'a custom function receives named arguments'
		input:    'm = { REPEAT($s, times: 2) }'
		message:  'm'
		args:     {
			's': 'ab'
		}
		expected: 'abab'
	},
	FunctionCase{
		name:     'a custom function receives an int argument as an int'
		input:    'm = { INCREMENT($n) }'
		message:  'm'
		args:     {
			'n': 41
		}
		expected: '42'
	},
	FunctionCase{
		name:     'a message reference becomes a text argument'
		input:    'm = { UPPER(greeting) }\ngreeting = hi'
		message:  'm'
		expected: 'HI'
	},
	FunctionCase{
		name:     'a nested call becomes a text argument'
		input:    'm = { UPPER(LOWER($name)) }'
		message:  'm'
		args:     {
			'name': 'AnNa'
		}
		expected: 'ANNA'
	},
]

@[assert_continues]
fn test_custom_functions() {
	for c in custom_function_cases {
		l := custom_function_bundle(c.input)
		got := l.tr_opt(c.message, c.args) or {
			assert false, '${c.name}: expected "${c.expected}", got error "${err.msg()}"'
			continue
		}
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

const custom_function_error_cases = [
	FunctionErrorCase{
		name:    'a custom function reports its own error'
		input:   'm = { BOOM() }'
		message: 'BOOM: failed on purpose'
	},
	FunctionErrorCase{
		name:    'a custom function receives an unknown variable as an error'
		input:   'm = { UPPER($nope) }'
		message: 'render: unknown variable "$nope"'
	},
	FunctionErrorCase{
		name:    'a custom function rejects a wrong argument type'
		input:   'm = { INCREMENT($s) }'
		args:    {
			's': 'x'
		}
		message: 'INCREMENT: expected an int'
	},
]

@[assert_continues]
fn test_custom_function_errors() {
	for c in custom_function_error_cases {
		l := custom_function_bundle(c.input)
		l.tr_opt('m', c.args) or {
			assert err.msg() == c.message, '${c.name}: expected "${c.message}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected error "${c.message}", got a result'
	}
}

fn test_a_failing_function_degrades_tr_to_the_id() {
	// A custom function error is a render error, so tr returns the ID instead of
	// aborting the page; tr_opt is the diagnostic channel.
	l := custom_function_bundle('m = { BOOM() }')
	got := l.tr('m', {})
	assert got == 'm', 'tr: expected the ID, got "${got}"'
}

fn test_load_rejects_an_empty_function_name() {
	load_files({
		'en.ftl': 'm = M'
	},
		default_locale: 'en'
		functions:      {
			'': upper_function
		}
	) or {
		assert err is IntlError, 'empty name: expected IntlError, got "${err.msg()}"'
		assert err.msg() == 'functions: the name must not be empty', 'empty name: got "${err.msg()}"'
		return
	}
	assert false, 'empty name: expected an error'
}

fn test_load_rejects_a_lowercase_function_name() {
	load_files({
		'en.ftl': 'm = M'
	},
		default_locale: 'en'
		functions:      {
			'upper': upper_function
		}
	) or {
		assert err is IntlError, 'lowercase name: expected IntlError, got "${err.msg()}"'
		assert err.msg() == 'functions: "upper" must start with an uppercase letter', 'lowercase name: got "${err.msg()}"'
		return
	}
	assert false, 'lowercase name: expected an error'
}

fn test_load_rejects_a_builtin_function_name() {
	for name in ['NUMBER', 'DATETIME'] {
		load_files({
			'en.ftl': 'm = M'
		},
			default_locale: 'en'
			functions:      {
				name: upper_function
			}
		) or {
			assert err.msg() == 'functions: "${name}" is a built-in function', '${name}: got "${err.msg()}"'
			continue
		}
		assert false, '${name}: expected an error'
	}
}

fn test_number_and_datetime_are_isolated_when_enabled() {
	b := function_test_bundle({
		'en.ftl': 'n = { NUMBER($n) }\nd = { DATETIME($t, dateStyle: "short") }'
	})
	l := b.localizer('en', bidi_isolation: .on) or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	number := l.tr('n', {
		'n': 1234.5
	})
	assert number == '${fsi}1,234.5${pdi}', 'NUMBER isolation: got "${number}"'
	date := l.tr('d', {
		't': Value(function_test_time())
	})
	assert date == '${fsi}2024-03-05${pdi}', 'DATETIME isolation: got "${date}"'
}

fn test_function_calls_are_isolated_off_when_disabled() {
	b := function_test_bundle({
		'en.ftl': 'n = { NUMBER($n) }'
	})
	l := b.localizer('en', bidi_isolation: .off) or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	got := l.tr('n', {
		'n': 1234.5
	})
	assert got == '1,234.5', 'isolation off: expected "1,234.5", got "${got}"'
}

fn test_function_calls_use_the_locale_of_the_message() {
	// A message found in the fallback locale formats with that locale's data,
	// so a fallback never borrows the separators of the requested one.
	b := function_test_bundle({
		'en.ftl': 'n = { NUMBER($n) }'
		'ru.ftl': 'other = Другое'
	})
	l := b.localizer('ru', bidi_isolation: .off) or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	assert l.locale() == 'ru', "locale: expected 'ru', got '${l.locale()}'"
	got := l.tr('n', {
		'n': 1234.5
	})
	assert got == '1,234.5', 'fallback data: expected the en format, got "${got}"'
}
