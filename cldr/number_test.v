module cldr

import intl

// CurrencyCase is one generated currency entry formatted for a locale.
struct CurrencyCase {
	tag      string
	code     string
	amount   f64
	expected string
}

// The expected texts follow CLDR: the symbol position comes from the pattern,
// the digit count from currencyData, and a symbol that starts with a letter
// gets a space before the number.
const currency_cases = [
	CurrencyCase{'en', 'USD', 1234.5, '$1,234.50'},
	CurrencyCase{'en', 'CAD', 1234.5, 'CA$1,234.50'},
	CurrencyCase{'en', 'RUB', 1234.5, 'RUB 1,234.50'},
	CurrencyCase{'en', 'JPY', 1234.5, '¥1,235'},
	CurrencyCase{'en', 'KWD', 1.5, 'KWD 1.500'},
	CurrencyCase{'ru', 'USD', 1234.5, '1\u00a0234,50\u00a0$'},
	CurrencyCase{'ru', 'RUB', 1234.5, '1\u00a0234,50\u00a0₽'},
	CurrencyCase{'ru', 'KWD', 1234.5, '1\u00a0234,500\u00a0KWD'},
]

// NumberCase is one generated number format applied to a value.
struct NumberCase {
	tag      string
	input    f64
	expected string
}

const number_cases = [
	NumberCase{'en', 1234567.891, '1,234,567.891'},
	NumberCase{'ru', 1234567.891, '1\u00a0234\u00a0567,891'},
]

const percent_cases = [
	NumberCase{'en', 0.123, '12%'},
	NumberCase{'ru', 0.123, '12\u00a0%'},
]

@[assert_continues]
fn test_generated_number_formats() {
	b := number_bundle()!
	for c in number_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.number(c.input)
		assert got == c.expected, '${c.tag} ${c.input}: expected "${c.expected}", got "${got}"'
	}
	for c in percent_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.percent(c.input)
		assert got == c.expected, '${c.tag} ${c.input}: expected "${c.expected}", got "${got}"'
	}
}

@[assert_continues]
fn test_generated_currency_formats() {
	b := number_bundle()!
	for c in currency_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.currency(intl.money(c.amount, c.code))
		assert got == c.expected, '${c.tag} ${c.code}: expected "${c.expected}", got "${got}"'
	}
}

fn test_generated_number_data() {
	en := locale_en()
	assert en.number.group_sep == ',', "en group: expected ',', got '${en.number.group_sep}'"
	assert en.number.decimal_sep == '.', "en decimal: expected '.', got '${en.number.decimal_sep}'"
	assert en.number.decimal == '#,##0.###', 'en decimal pattern: got ${en.number.decimal}'
	assert en.number.percent == '#,##0%', 'en percent pattern: got ${en.number.percent}'
	assert en.number.currency == '¤#,##0.00', 'en currency pattern: got ${en.number.currency}'
	ru := locale_ru()
	assert ru.number.group_sep == '\u00a0', 'ru group: expected a non-breaking space'
	assert ru.number.decimal_sep == ',', "ru decimal: expected ',', got '${ru.number.decimal_sep}'"
	assert ru.number.currency == '#,##0.00\u00a0¤', 'ru currency pattern: got ${ru.number.currency}'
}

fn test_generated_currency_entries() {
	en := locale_en()
	rub := en.currencies['RUB'] or {
		assert false, 'en: expected a RUB entry'
		return
	}
	assert rub.symbol == 'RUB', 'en RUB symbol: got ${rub.symbol}'
	assert rub.fraction_digits == 2, 'en RUB digits: got ${rub.fraction_digits}'
	assert rub.spacing, 'en RUB: expected spacing for a letter symbol'
	cad := en.currencies['CAD'] or {
		assert false, 'en: expected a CAD entry'
		return
	}
	assert !cad.spacing, 'en CAD: expected no spacing after a currency sign'
	jpy := en.currencies['JPY'] or {
		assert false, 'en: expected a JPY entry'
		return
	}
	assert jpy.fraction_digits == 0, 'en JPY digits: got ${jpy.fraction_digits}'
	ru := locale_ru()
	kwd := ru.currencies['KWD'] or {
		assert false, 'ru: expected a KWD entry'
		return
	}
	assert kwd.symbol == 'KWD', 'ru KWD symbol: expected the code fallback, got ${kwd.symbol}'
	assert kwd.fraction_digits == 3, 'ru KWD digits: got ${kwd.fraction_digits}'
	ru_rub := ru.currencies['RUB'] or {
		assert false, 'ru: expected a RUB entry'
		return
	}
	assert ru_rub.symbol == '₽', 'ru RUB symbol: got ${ru_rub.symbol}'
}

// number_bundle loads one message per locale with the generated data, so the
// formatters run through the public loader path.
fn number_bundle() !&intl.Bundle {
	return intl.load_files({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
	}, default_locale: 'en', locale_data: all())
}
