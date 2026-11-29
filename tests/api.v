module tests

import intl
import intl.cldr
import intl.intlcli
import os
import time

// This package is the module's external consumer: it is compiled as its own
// package, so only public names may appear here.
//
// The checks live in this regular file and not in smoke_test.v, because V
// exempts `_test.v` files from the private-declaration check
// (`is_regular_v_test_file` in the checker). A private name compiles inside a
// test file, so a check written there would prove nothing; a regular file of
// this package is compiled with the real visibility rules.
//
// Every API is covered by its own tests inside the module, so one
// representative value per area is enough here.

fn check_locale() {
	l := intl.parse_locale('RU-ru') or {
		assert false, "parse_locale('RU-ru'): ${err.msg()}"
	}
	assert l.language == 'ru', "language: expected 'ru', got '${l.language}'"
	assert l.region == 'RU', "region: expected 'RU', got '${l.region}'"
	assert l.str() == 'ru-RU', "str: expected 'ru-RU', got '${l.str()}'"
	tags := l.fallbacks().map(it.str())
	assert tags == ['ru-RU', 'ru'], 'fallbacks: expected ["ru-RU", "ru"], got ${tags}'

	// Locale exposes its fields and requires a language, so the literal is part
	// of the public surface.
	en := intl.Locale{ language: 'en' }
	assert en.str() == 'en', "str: expected 'en', got '${en.str()}'"
}

fn check_negotiate() {
	// Accept-Language negotiation is pure: it ranks available tags and needs no
	// bundle, so an application can pick a tag before it loads one.
	ranked := intl.negotiate('ru-RU, en;q=0.8', ['en', 'ru'])
	assert ranked == ['ru', 'en'], 'negotiate: expected ["ru", "en"], got ${ranked}'
	no_match := intl.negotiate('de', ['en', 'ru'])
	assert no_match.len == 0, 'negotiate: expected no match, got ${no_match}'
}

fn check_number() {
	assert intl.num(5).i() == 5, 'num(5).i(): expected 5, got ${intl.num(5).i()}'
	// num is unchecked: the documented outcome above 2^63 is saturation.
	assert intl.num(1e20).i() == int(9223372036854775807), 'num(1e20).i(): expected saturation'

	// Number is @[noinit], so only the constructors are usable from here.
	n := intl.num_str('1.50') or { assert false, "num_str('1.50'): ${err.msg()}" }
	assert n.v() == 2, 'v: expected 2, got ${n.v()}'
	assert n.f() == 50, 'f: expected 50, got ${n.f()}'

	// Operands and NumConfig are nameable through intl, so a consumer does not
	// need the leaf intl.number package for them.
	operands := intl.Operands(n.operands())
	assert operands.v == 2, 'Operands: expected v 2, got ${operands.v}'
	config := intl.NumConfig{
		exponent: 6
	}
	configured := intl.num_scaled(2, 0, config) or {
		assert false, 'num_scaled with NumConfig: ${err.msg()}'
		return
	}
	assert configured.e() == 6, 'NumConfig: expected e 6, got ${configured.e()}'

	// num_scaled is the checked constructor with an explicit scale; its config
	// is optional.
	scaled := intl.num_scaled(1.5, 2) or { assert false, 'num_scaled(1.5, 2): ${err.msg()}' }
	assert scaled.v() == 2, 'num_scaled v: expected 2, got ${scaled.v()}'
	compact := intl.num_scaled(2, 0, exponent: 6) or {
		assert false, 'num_scaled(2, 0, exponent: 6): ${err.msg()}'
	}
	assert compact.e() == 6, 'num_scaled e: expected 6, got ${compact.e()}'
	intl.num_scaled(1e20, 0) or {
		assert err is intl.IntlError, 'num_scaled(1e20): expected IntlError, got ${err.type_name()}'
		return
	}
	assert false, 'num_scaled(1e20): expected an error, got a Number'

	// The checked constructor rejects a value whose integer part cannot fit an int.
	intl.num_str('9223372036854775808') or {
		assert err is intl.IntlError, 'num_str(2^63): expected IntlError, got ${err.type_name()}'
		return
	}
	assert false, 'num_str(2^63): expected an error, got a Number'

	// A number constructor error is classified, so a caller can branch on it.
	intl.num_str('1e3') or {
		if err is intl.IntlError {
			assert err.kind == intl.IntlErrorKind.invalid_number, 'num_str(1e3): expected kind invalid_number, got ${err.kind}'
			return
		}
		assert false, 'num_str(1e3): expected IntlError, got "${err.msg()}"'
		return
	}
	assert false, 'num_str(1e3): expected an error'
}

fn check_number_options() {
	b := intl.load_files({
		'en.ftl': 'a = A'
	}, default_locale: 'en', locale_data: [cldr.en()]) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	// number_with is the general formatter; the enums and the struct are public.
	padded := l.number_with(1234.5, min_fd: 2, max_fd: 2)
	assert padded == '1,234.50', "number_with min/max: expected '1,234.50', got '${padded}'"
	plus := l.number_with(1234.5, sign_display: intl.SignDisplay.always)
	assert plus == '+1,234.5', "number_with sign: expected '+1,234.5', got '${plus}'"
	code := l.number_with(1234.5,
		style:            intl.NumberStyle.currency
		currency:         'USD'
		currency_display: intl.CurrencyDisplay.code
	)
	assert code == 'USD 1,234.50', "number_with currency code: expected 'USD 1,234.50', got '${code}'"
	compact := l.number_with(1234567,
		notation:      intl.Notation.compact
		compact_style: intl.CompactStyle.long
	)
	assert compact == '1.2 million', "number_with compact: expected '1.2 million', got '${compact}'"
	ungrouped := l.number_with(1234.5, grouping: false)
	assert ungrouped == '1234.5', "number_with grouping: expected '1234.5', got '${ungrouped}'"
}

fn check_datetime_options() {
	b := intl.load_files({
		'en.ftl': 'a = A'
	}, default_locale: 'en', locale_data: [cldr.en()]) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	when := time.new(time.Time{
		year:   2024
		month:  3
		day:    5
		hour:   14
		minute: 7
	})
	// datetime_fields selects the parts; the CLDR skeleton supplies the order.
	date := l.datetime_fields(when,
		year:  intl.NumericWidth.numeric
		month: intl.MonthWidth.long
		day:   intl.NumericWidth.numeric
	)
	assert date == 'March 5, 2024', "datetime_fields date: expected 'March 5, 2024', got '${date}'"
	clock := l.datetime_fields(when,
		hour:   intl.NumericWidth.numeric
		minute: intl.NumericWidth.two_digit
	)
	assert clock == '2:07\u202fPM', "datetime_fields time: expected '2:07\\u202fPM', got '${clock}'"
	// time is the time-only shorthand; it uses the same locale pattern.
	time_short := l.time(when, .short)
	assert time_short == '2:07\u202fPM', "time: expected '2:07\\u202fPM', got '${time_short}'"
	weekday := l.datetime_fields(when,
		weekday: intl.WeekdayWidth.long
		month:   intl.MonthWidth.short
		day:     intl.NumericWidth.numeric
	)
	assert weekday == 'Tuesday, Mar 5', "datetime_fields weekday: expected 'Tuesday, Mar 5', got '${weekday}'"
}

fn check_value_arguments() {
	exact := intl.num_str('1.50') or { assert false, "num_str('1.50'): ${err.msg()}" }
	args := map[string]intl.Value{
		'count': 5
		'name':  'Анна'
		'exact': exact
		'price': intl.money(1234.5, 'RUB')
	}

	count := args['count'] or { assert false, "args: missing key 'count'" }
	assert count is int, "args['count']: expected int, got ${count.type_name()}"
	price := args['price'] or { assert false, "args: missing key 'price'" }
	assert price is intl.Money, "args['price']: expected Money, got ${price.type_name()}"

	// FormatArgs is what a custom formatting function receives.
	format_args := intl.FormatArgs{
		positional: [intl.Value('x')]
		named:      map[string]intl.Value{}
	}
	assert format_args.positional.len == 1, 'positional: expected 1, got ${format_args.positional.len}'
}

fn check_functions() {
	// A custom function is part of the load; a placeable then calls it by name.
	// FormatFunction is the public function type, so an application writes its
	// own formatter without a wrapper.
	upper := fn (args intl.FormatArgs) !string {
		if args.positional.len != 1 {
			return intl.IntlError{ message: 'UPPER: expected one argument' }
		}
		value := args.positional[0]
		if value is string {
			return value.to_upper()
		}
		return intl.IntlError{ message: 'UPPER: expected a string' }
	}
	b := intl.load_files({
		'en.ftl': 'upper = { UPPER($name) }\nnumber = { NUMBER($n) }\ndate = { DATETIME($d, dateStyle: "short") }'
	},
		default_locale: 'en'
		functions:      {
			'UPPER': upper
		}
	) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	// The built-in names are reserved, so NUMBER cannot be replaced by mistake.
	intl.load_files({
		'en.ftl': 'm = M'
	},
		default_locale: 'en'
		functions:      {
			'NUMBER': upper
		}
	) or {
		assert err is intl.IntlError, 'NUMBER: expected IntlError, got "${err.msg()}"'
		assert err.msg() != '', 'NUMBER: expected a message'
		return
	}
	assert false, 'NUMBER: expected an error'

	l := b.localizer('en', bidi_isolation: .off) or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	shouted := l.tr('upper', {
		'name': 'anna'
	})
	assert shouted == 'ANNA', "tr('upper'): expected 'ANNA', got '${shouted}'"
	// NUMBER and DATETIME use the same formatters as the Localizer methods, so
	// without locale data they fall back to the root patterns.
	formatted := l.tr('number', {
		'n': 1234.5
	})
	assert formatted == '1,234.5', "tr('number'): expected '1,234.5', got '${formatted}'"
	when := time.new(time.Time{
		year:  2024
		month: 3
		day:   5
	})
	stamp := l.tr('date', {
		'd': time.Time(when)
	})
	assert stamp == '2024-03-05', "tr('date'): expected '2024-03-05', got '${stamp}'"
}

fn check_error_type() {
	intl.parse_locale('ru-RU-x') or {
		assert err is intl.IntlError, 'parse_locale: expected IntlError, got "${err.msg()}"'
		assert err.msg() != '', 'parse_locale: expected a message, got an empty string'
		return
	}
	assert false, 'parse_locale: expected an error for an unsupported private-use tag'
}

fn check_duplicate_id_error_kind() {
	// A duplicate id is a load error with its own kind, so a caller can branch
	// on it without matching the message text.
	intl.load_files({
		'en.ftl': 'a = A\na = B'
	}, default_locale: 'en') or {
		if err is intl.IntlError {
			assert err.kind == intl.IntlErrorKind.duplicate_id, 'load_files: expected kind duplicate_id, got ${err.kind}'
			return
		}
		assert false, 'load_files: expected IntlError, got "${err.msg()}"'
		return
	}
	assert false, 'load_files: expected a duplicate-id error'
}

fn check_parse_error_type() {
	// A parse error is a compiler-style diagnostic: file, line and rune column.
	e := intl.ParseError{
		file:    'locales/ru.ftl'
		line:    3
		column:  5
		message: 'unbalanced `}`'
	}
	assert e.msg() == 'locales/ru.ftl:3:5: unbalanced `}`', 'msg: got `${e.msg()}`'
}

fn check_config_structs() {
	load_config := intl.LoaderConfig{
		default_locale: 'en'
		locale_data:    []intl.LocaleData{}
		on_diagnostics: .ignore
	}
	got_default := load_config.default_locale
	assert got_default == 'en', "default_locale: expected 'en', got '${got_default}'"
	assert load_config.on_diagnostics == .ignore, 'on_diagnostics: expected .ignore, got ${load_config.on_diagnostics}'
	localizer_config := intl.LocalizerConfig{
		bidi_isolation: .on
	}
	assert localizer_config.bidi_isolation == .on, 'bidi_isolation: expected .on'
}

fn check_localizer() {
	b := intl.load_files({
		'en.ftl': 'hello = Hello\n    .title = Hello there'
	}, default_locale: 'en') or {
		assert false, 'load_files: ${err.msg()}'
	}
	assert b.diagnostics().len == 0, 'diagnostics: expected none, got ${b.diagnostics().len}'
	// An unknown locale is negotiated down to the loaded default.
	l := b.localizer('ru-RU') or { assert false, "localizer('ru-RU'): ${err.msg()}" }
	assert l.locale() == 'en', "locale: expected 'en', got '${l.locale()}'"

	assert l.has('hello'), "has('hello'): expected true"
	assert !l.has('nope'), "has('nope'): expected false"
	assert l.has_local('hello'), "has_local('hello'): expected true"
	assert l.message_locale('hello') or { '' } == 'en', "message_locale('hello'): expected 'en'"
	hello := l.tr('hello', {})
	assert hello == 'Hello', "tr('hello'): got '${hello}'"
	missing := l.tr('nope', {})
	assert missing == 'nope', "tr('nope'): expected the ID, got '${missing}'"
	text := l.tr_opt('hello', {}) or { assert false, "tr_opt('hello'): ${err.msg()}" }
	assert text == 'Hello', "tr_opt('hello'): expected 'Hello', got '${text}'"
	// tr_attr takes the attribute name without the leading dot.
	title := l.tr_attr('hello', 'title', {})
	assert title == 'Hello there', "tr_attr('hello', 'title'): got '${title}'"
	no_attr := l.tr_attr('hello', 'nope', {})
	assert no_attr == 'hello', "tr_attr('hello', 'nope'): expected the ID, got '${no_attr}'"
	// tr_attr_opt is the reporting variant: a missing attribute and a render
	// error are both errors.
	title_opt := l.tr_attr_opt('hello', 'title', {}) or {
		assert false, "tr_attr_opt('hello', 'title'): ${err.msg()}"
		return
	}
	assert title_opt == 'Hello there', "tr_attr_opt('hello', 'title'): expected 'Hello there', got '${title_opt}'"
	assert l.has_attr('hello', 'title'), "has_attr('hello', 'title'): expected true"
	assert !l.has_attr('hello', 'nope'), "has_attr('hello', 'nope'): expected false"
	assert !l.has_attr('nope', 'title'), "has_attr('nope', 'title'): expected false"

	// Formatting needs no locale data: without it a number uses the root
	// pattern, so an application can format before CLDR data is wired in.
	count := l.number(1234.5)
	assert count == '1,234.5', "number(1234.5): expected '1,234.5', got '${count}'"
	scaled := l.number_with(1.25, min_fd: 1, max_fd: 1)
	assert scaled == '1.3', "number_with(1.25, min_fd: 1, max_fd: 1): expected '1.3', got '${scaled}'"
	// Without currency data the code stands in for the symbol, a word takes the
	// space it needs, and the root pattern supplies grouping and two digits.
	price := l.currency(intl.money(1234.5, 'RUB'))
	assert price == 'RUB 1,234.50', "currency(money(1234.5, 'RUB')): expected 'RUB 1,234.50', got '${price}'"
	// percent scales the fraction by 100; without percent data the root pattern
	// marks it with % and no fraction digits.
	share := l.percent(0.123)
	assert share == '12%', "percent(0.123): expected '12%', got '${share}'"

	// date and datetime format the wall clock with the locale's patterns; without
	// date data they fall back to the root patterns and names.
	when := time.new(time.Time{
		year:   2024
		month:  3
		day:    5
		hour:   14
		minute: 7
		second: 9
	})
	day := l.date(when, .medium)
	assert day == '2024 Mar 5', "date(2024-03-05, .medium): expected '2024 Mar 5', got '${day}'"
	stamp := l.datetime(when, .short)
	assert stamp == '2024-03-05, 14:07', "datetime(2024-03-05 14:07, .short): expected '2024-03-05, 14:07', got '${stamp}'"

	// relative picks the past or future form by the sign and the plural form by
	// the number; without relative data it uses the root patterns.
	ago := l.relative(-2, intl.RelativeUnit.day)
	assert ago == '2 days ago', "relative(-2, .day): expected '2 days ago', got '${ago}'"
	today := l.relative(0, .day)
	assert today == 'today', "relative(0, .day): expected 'today', got '${today}'"

	// list joins items with the locale's conjunction; without list data it uses
	// the root patterns.
	joined := l.list(['A', 'B', 'C'], intl.ListStyle.and)
	assert joined == 'A, B, and C', "list(['A', 'B', 'C'], .and): expected 'A, B, and C', got '${joined}'"

	// tr_opt is the reporting variant, so a missing ID is an error with its own
	// kind.
	l.tr_opt('nope', {}) or {
		assert err is intl.IntlError, 'tr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == intl.IntlErrorKind.missing_key, 'tr_opt: expected kind missing_key, got ${err.kind}'
		return
	}
	assert false, "tr_opt('nope'): expected an error for a missing ID"

	l.tr_attr_opt('hello', 'nope', {}) or {
		if err is intl.IntlError {
			assert err.kind == intl.IntlErrorKind.missing_key, 'tr_attr_opt: expected kind missing_key, got ${err.kind}'
			return
		}
		assert false, 'tr_attr_opt: expected IntlError, got "${err.msg()}"'
		return
	}
	assert false, "tr_attr_opt('hello', 'nope'): expected an error for a missing attribute"

	// BidiIsolation is public and its zero value is .off, so a config without the
	// field keeps isolation off.
	config := intl.LocalizerConfig{
		bidi_isolation: intl.BidiIsolation.on
	}
	assert config.bidi_isolation == .on, 'bidi_isolation: expected .on'
}

fn check_loaders_reject_empty_source() {
	// An empty source can never hold the default locale, so both loaders report
	// an IntlError instead of a bundle. That holds for the stubs and for the real
	// loaders, whose invariant is that default_locale is loaded.
	intl.load_files({}, default_locale: 'en') or {
		assert err is intl.IntlError, 'load_files: expected IntlError, got "${err.msg()}"'
		return
	}
	assert false, 'load_files: expected an error for an empty source'
}

fn check_load_dir_rejects_empty_source() {
	intl.load_dir('', default_locale: 'en') or {
		assert err is intl.IntlError, 'load_dir: expected IntlError, got "${err.msg()}"'
		return
	}
	assert false, 'load_dir: expected an error for an empty source'
}

// embedded_en is the fixture must_embedded reads: the list is written by hand,
// because V has no compile-time glob.
const embedded_en = $embed_file('../testdata/embedded/en.ftl')

fn check_must_embedded() {
	b := intl.must_embedded('../testdata/embedded', [embedded_en],
		default_locale: 'en'
		locale_data:    [cldr.en()]
	)
	assert b.default_locale == 'en', "default_locale: expected 'en', got '${b.default_locale}'"
	assert b.has_locale('en'), "has_locale('en'): expected true"
	l := b.localizer('en') or { assert false, 'localizer: ${err.msg()}' }
	hello := l.tr('hello', {})
	assert hello == 'Hello', "tr('hello'): got '${hello}'"
}

fn check_cldr_data() {
	assert cldr.cldr_version != '', 'cldr_version: expected a version, got ""'

	// The module ships one locale: English, the fallback every bundle resolves
	// to. Its data is a plain intl.LocaleData, so this is the cross-package type
	// check from a consumer's side.
	en := cldr.en()
	assert en.tag == 'en', "en: expected tag 'en', got '${en.tag}'"
	assert cldr.tags() == ['en'], "tags(): expected ['en'], got ${cldr.tags()}"

	// The generated rule answers both families: ordinal rules must not fall back
	// to cardinal.
	got := en.plural_rule(intl.num(1), .cardinal)
	assert got == .one, 'en: expected one for 1, got ${got.str()}'
	assert en.plural_rule(intl.num(2), .cardinal) == .other, 'en: expected other for 2'
	ordinal_one := en.plural_rule(intl.num(1), .ordinal)
	assert ordinal_one == .one, 'en ordinal: expected one for 1, got ${ordinal_one.str()}'
	ordinal_two := en.plural_rule(intl.num(2), .ordinal)
	assert ordinal_two == .two, 'en ordinal: expected two for 2, got ${ordinal_two.str()}'
	ordinal_eleven := en.plural_rule(intl.num(11), .ordinal)
	assert ordinal_eleven == .other, 'en ordinal: expected other for 11, got ${ordinal_eleven.str()}'
}

fn check_spellout() {
	// The generated rules spell a number out with the locale's own words; a
	// locale without rules prints the plain number.
	b := intl.load_files({
		'en.ftl': 'a = A'
	}, default_locale: 'en', locale_data: [cldr.en()]) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	english := l.spellout(1234)
	assert english == 'one thousand two hundred thirty-four', "spellout(1234): expected the English words, got '${english}'"
	negative := l.spellout(-21)
	assert negative == 'minus twenty-one', "spellout(-21): expected 'minus twenty-one', got '${negative}'"
	// Above 2^53 the digits must stay exact, so the overflow rule cannot go
	// through the f64 model.
	huge := l.spellout(1000000000000000001)
	assert huge == '1,000,000,000,000,000,001', "spellout(10^18+1): expected every digit, got '${huge}'"
}

fn check_ordinal() {
	// Ordinals reuse the generated affixes: the decimal formatter prints the
	// number and the ordinal plural rule picks the suffix.
	b := intl.load_files({
		'en.ftl': 'a = A'
	}, default_locale: 'en', locale_data: [cldr.en()]) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	first := l.ordinal(1)
	assert first == '1st', "ordinal(1): expected '1st', got '${first}'"
	second := l.ordinal(2)
	assert second == '2nd', "ordinal(2): expected '2nd', got '${second}'"
	third := l.ordinal(3)
	assert third == '3rd', "ordinal(3): expected '3rd', got '${third}'"
	eleventh := l.ordinal(11)
	assert eleventh == '11th', "ordinal(11): expected '11th', got '${eleventh}'"
	twenty_first := l.ordinal(21)
	assert twenty_first == '21st', "ordinal(21): expected '21st', got '${twenty_first}'"
	// A locale without the gendered variant answers with its default form.
	no_variant := l.ordinal(1, gender: .feminine)
	assert no_variant == '1st', "en ordinal(1, feminine): expected '1st', got '${no_variant}'"
}

fn check_compact() {
	// Compact numbers are part of the formatting surface: the style enum and the
	// data it reads are both public, and a locale without data degrades to the
	// decimal pattern instead of failing.
	b := intl.load_files({
		'en.ftl': 'a = A'
	}, default_locale: 'en', locale_data: [cldr.en()]) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	short := l.compact(1234, .short)
	assert short == '1.2K', "compact short: expected '1.2K', got '${short}'"
	long := l.compact(1234, intl.CompactStyle.long)
	assert long == '1.2 thousand', "compact long: expected '1.2 thousand', got '${long}'"
}

// hand_rule is the PluralRuleFn of a caller's own LocaleData: the data-only
// contract means the rule arrives as a plain function, like the generated ones.
fn hand_rule(n intl.Number, _ intl.PluralKind) intl.PluralCategory {
	if n.i() == 1 && n.v() == 0 {
		return .one
	}
	return .other
}

fn check_locale_data_literal() {
	// A caller ships locale data without importing cldr: the struct and every
	// field the runtime reads are public, so the literal below is the whole
	// contract between the data and the runtime.
	own := intl.LocaleData{
		tag:         'xx'
		plural_rule: hand_rule
		number:      intl.NumberFormat{
			group_sep:   ' '
			decimal_sep: ','
			decimal:     '#,##0.###'
		}
	}
	b := intl.load_files({
		'xx.ftl': 'items = { $n ->\n    [one] one item\n   *[other] { NUMBER($n) }\n}'
	}, default_locale: 'xx', locale_data: [own]) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	l := b.localizer('xx', bidi_isolation: .off) or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	// The rule picks the branch and the number patterns format the value, so
	// both the plural rule and the number data come from the caller's literal.
	one := l.tr('items', {
		'n': intl.num(1)
	})
	assert one == 'one item', "own locale data: expected 'one item', got '${one}'"
	other := l.tr('items', {
		'n': intl.num(1234)
	})
	assert other == '1 234', "own locale data: expected '1 234', got '${other}'"
}

// The CLI package is a public surface too: a project can run the checker in
// process, pass its own locale data and read the report. The fixture belongs to
// the CLI package, so the path is relative to this file.
fn check_intlcli() {
	root := os.join_path(@DIR, '..', 'intlcli', 'testdata', 'coverage')
	report := intlcli.check_dir(root,
		locale_data:       [cldr.en()]
		plural_categories: {
			'ru': [intl.PluralCategory.one, .few, .many, .other]
		}
	) or {
		assert false, 'check_dir: ${err.msg()}'
		return
	}
	assert report.files == 2, 'check_dir: expected 2 files, got ${report.files}'
	assert report.findings.len == 3, 'check_dir: expected 3 findings, got ${report.findings}'
	assert report.error_count() == 0, 'check_dir: expected no errors, got ${report.error_count()}'
	assert report.warning_count() == 3, 'check_dir: expected 3 warnings, got ${report.warning_count()}'
	assert report.exit_code() == 0, 'check_dir: expected exit code 0, got ${report.exit_code()}'
	finding := report.findings[0]
	assert finding.severity == .warning, 'finding: expected a warning, got ${finding.severity}'
	assert finding.code == intlcli.FindingCode.coverage, 'finding: expected code coverage, got ${finding.code}'
	assert finding.line == 2, 'finding: expected line 2, got ${finding.line}'
	assert finding.column == 0, 'finding: expected no column, got ${finding.column}'
	assert finding.message == 'message "unused" of "en" is not translated in "ru"', 'finding: got "${finding.message}"'
	assert finding.str() == '${finding.file}:2: warning: ${finding.message}', 'finding str: got "${finding.str()}"'
	assert report.stats.len == 1, 'stats: expected 1 locale, got ${report.stats}'
	stats := report.stats[0]
	assert stats.locale == 'ru', 'stats: expected ru, got "${stats.locale}"'
	assert stats.total == 3, 'stats: expected 3 entries, got ${stats.total}'
	assert stats.translated() == 1, 'stats: expected 1 translated, got ${stats.translated()}'
}

// The usage scan is part of the public checker too: a project passes the tree of
// its own sources and learns which entries nothing uses.
fn check_intlcli_usage() {
	root := os.join_path(@DIR, '..', 'intlcli', 'testdata', 'usage', 'locales')
	sources := os.join_path(@DIR, '..', 'intlcli', 'testdata', 'usage', 'clean')
	report := intlcli.check_dir(root,
		locale_data: [cldr.en()]
		usage_dir:   sources
	) or {
		assert false, 'check_dir with usage_dir: ${err.msg()}'
		return
	}
	assert report.error_count() == 1, 'usage_dir: expected 1 error, got ${report.error_count()}'
	assert report.warning_count() == 2, 'usage_dir: expected 2 warnings, got ${report.warning_count()}'
	messages := report.findings.map(it.message)
	assert 'message "unused" is not used by the sources' in messages, 'usage_dir: got ${messages}'
}

// The command line is the third entry point: one dispatcher, one exit code per
// outcome. `help` needs no arguments and touches no files.
fn run_intlcli() {
	assert intlcli.run(['intl', 'help']) == 0, 'run help: expected exit code 0'
	assert intlcli.run(['intl']) == 2, 'run without arguments: expected exit code 2'
}
