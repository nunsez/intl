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
	CurrencyCase{'ar', 'USD', 1234.5, '\u200f1,234.50\u00a0US$'},
	CurrencyCase{'de', 'USD', 1234.5, '1.234,50\u00a0$'},
	CurrencyCase{'en', 'USD', 1234.5, '$1,234.50'},
	CurrencyCase{'en', 'CAD', 1234.5, 'CA$1,234.50'},
	CurrencyCase{'en', 'RUB', 1234.5, 'RUB 1,234.50'},
	CurrencyCase{'en', 'JPY', 1234.5, '¥1,235'},
	CurrencyCase{'en', 'KWD', 1.5, 'KWD 1.500'},
	CurrencyCase{'es', 'USD', 1234.5, '1234,50\u00a0US$'},
	CurrencyCase{'fr', 'USD', 1234.5, '1\u202f234,50\u00a0$US'},
	CurrencyCase{'hi', 'USD', 1234.5, '$1,234.50'},
	CurrencyCase{'ja', 'JPY', 1234.5, '￥1,235'},
	CurrencyCase{'ko', 'USD', 1234.5, 'US$1,234.50'},
	CurrencyCase{'pl', 'USD', 1234.5, '1234,50\u00a0USD'},
	CurrencyCase{'pt', 'USD', 1234.5, 'US$\u00a01.234,50'},
	CurrencyCase{'ru', 'USD', 1234.5, '1\u00a0234,50\u00a0$'},
	CurrencyCase{'ru', 'RUB', 1234.5, '1\u00a0234,50\u00a0₽'},
	CurrencyCase{'ru', 'KWD', 1234.5, '1\u00a0234,500\u00a0KWD'},
	CurrencyCase{'zh', 'USD', 1234.5, 'US$1,234.50'},
]

// NumberCase is one generated number format applied to a value.
struct NumberCase {
	tag      string
	input    f64
	expected string
}

const number_cases = [
	NumberCase{'ar', 1234567.891, '1,234,567.891'},
	NumberCase{'de', 1234567.891, '1.234.567,891'},
	NumberCase{'en', 1234567.891, '1,234,567.891'},
	NumberCase{'en', 1234, '1,234'},
	NumberCase{'es', 1234567.891, '1.234.567,891'},
	NumberCase{'es', 1234, '1234'},
	NumberCase{'es', 12345, '12.345'},
	NumberCase{'fr', 1234567.891, '1\u202f234\u202f567,891'},
	NumberCase{'hi', 1234567.891, '12,34,567.891'},
	NumberCase{'hi', 1234, '1,234'},
	NumberCase{'ja', 1234567.891, '1,234,567.891'},
	NumberCase{'ko', 1234567.891, '1,234,567.891'},
	NumberCase{'pl', 1234567.891, '1\u00a0234\u00a0567,891'},
	NumberCase{'pl', 1234, '1234'},
	NumberCase{'pl', 12345, '12\u00a0345'},
	NumberCase{'pt', 1234567.891, '1.234.567,891'},
	NumberCase{'ru', 1234567.891, '1\u00a0234\u00a0567,891'},
	NumberCase{'zh', 1234567.891, '1,234,567.891'},
]

const percent_cases = [
	NumberCase{'ar', 0.123, '12%'},
	NumberCase{'de', 0.123, '12\u00a0%'},
	NumberCase{'en', 0.123, '12%'},
	NumberCase{'es', 0.123, '12\u00a0%'},
	NumberCase{'fr', 0.123, '12\u00a0%'},
	NumberCase{'hi', 0.123, '12%'},
	NumberCase{'ja', 0.123, '12%'},
	NumberCase{'ko', 0.123, '12%'},
	NumberCase{'pl', 0.123, '12%'},
	NumberCase{'pt', 0.123, '12%'},
	NumberCase{'ru', 0.123, '12\u00a0%'},
	NumberCase{'zh', 0.123, '12%'},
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
	assert en.number.minimum_grouping_digits == 1, 'en minimum grouping digits: got ${en.number.minimum_grouping_digits}'
	ru := locale_ru()
	assert ru.number.group_sep == '\u00a0', 'ru group: expected a non-breaking space'
	assert ru.number.decimal_sep == ',', "ru decimal: expected ',', got '${ru.number.decimal_sep}'"
	assert ru.number.currency == '#,##0.00\u00a0¤', 'ru currency pattern: got ${ru.number.currency}'
	de := locale_de()
	assert de.number.group_sep == '.', "de group: expected '.', got '${de.number.group_sep}'"
	assert de.number.decimal_sep == ',', "de decimal: expected ',', got '${de.number.decimal_sep}'"
	assert de.number.percent == '#,##0\u00a0%', 'de percent pattern: got ${de.number.percent}'
	pl := locale_pl()
	assert pl.number.group_sep == '\u00a0', 'pl group: expected a non-breaking space'
	assert pl.number.minimum_grouping_digits == 2, 'pl minimum grouping digits: got ${pl.number.minimum_grouping_digits}'
	ar := locale_ar()
	assert ar.number.currency.contains('\u200f'), 'ar currency pattern: expected RTL marks, got ${ar.number.currency}'
	es := locale_es()
	assert es.number.group_sep == '.', "es group: expected '.', got '${es.number.group_sep}'"
	assert es.number.decimal_sep == ',', "es decimal: expected ',', got '${es.number.decimal_sep}'"
	assert es.number.minimum_grouping_digits == 2, 'es minimum grouping digits: got ${es.number.minimum_grouping_digits}'
	fr := locale_fr()
	assert fr.number.group_sep == '\u202f', 'fr group: expected a narrow no-break space'
	hi := locale_hi()
	assert hi.number.currency == '¤#,##,##0.00', 'hi currency pattern: got ${hi.number.currency}'
	assert hi.number.minimum_grouping_digits == 1, 'hi minimum grouping digits: got ${hi.number.minimum_grouping_digits}'
	ja := locale_ja()
	assert ja.number.currency == '¤#,##0.00', 'ja currency pattern: got ${ja.number.currency}'
	ko := locale_ko()
	assert ko.number.currency == '¤#,##0.00', 'ko currency pattern: got ${ko.number.currency}'
	pt := locale_pt()
	assert pt.number.currency == '¤\u00a0#,##0.00', 'pt currency pattern: got ${pt.number.currency}'
	zh := locale_zh()
	assert zh.number.currency == '¤#,##0.00', 'zh currency pattern: got ${zh.number.currency}'
	en_other := en.compact.short[1000]['other'] or { '' }
	assert en_other == '0K', 'en compact 1000: got ${en_other}'
	ru_few := ru.compact.short[1000]['few'] or { '' }
	assert ru_few == "0\u00a0тыс'.'", 'ru compact 1000 few: got ${ru_few}'
	fr_one := fr.compact.long[1000]['1'] or { '' }
	assert fr_one == 'mille', 'fr compact count-1: got ${fr_one}'
	mut ja_max := i64(0)
	for key, _ in locale_ja().compact.short {
		if key > ja_max {
			ja_max = key
		}
	}
	assert ja_max == 1000000000000000000, 'ja: expected the 10^18 magnitude to be the largest, got ${ja_max}'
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
	pl := locale_pl()
	pl_usd := pl.currencies['USD'] or {
		assert false, 'pl: expected a USD entry'
		return
	}
	assert pl_usd.symbol == 'USD', 'pl USD symbol: expected the code fallback, got ${pl_usd.symbol}'
	ja := locale_ja()
	ja_jpy := ja.currencies['JPY'] or {
		assert false, 'ja: expected a JPY entry'
		return
	}
	assert ja_jpy.symbol == '￥', 'ja JPY symbol: got ${ja_jpy.symbol}'
	assert ja_jpy.fraction_digits == 0, 'ja JPY digits: got ${ja_jpy.fraction_digits}'
	hi := locale_hi()
	hi_usd := hi.currencies['USD'] or {
		assert false, 'hi: expected a USD entry'
		return
	}
	assert hi_usd.symbol == '$', 'hi USD symbol: got ${hi_usd.symbol}'
	assert hi_usd.fraction_digits == 2, 'hi USD digits: got ${hi_usd.fraction_digits}'
}

// number_bundle loads one message per locale with the generated data, so the
// formatters run through the public loader path.
fn number_bundle() !&intl.Bundle {
	mut files := map[string]string{}
	for data in all() {
		files['${data.tag}.ftl'] = 'a = A'
	}
	return intl.load_files(files, default_locale: 'en', locale_data: all())
}

// CompactCase is one generated compact pattern applied to a value.
struct CompactCase {
	tag      string
	value    f64
	style    intl.CompactStyle
	expected string
}

// The expected texts come from the CLDR compact patterns. A pattern of just "0"
// means the magnitude is not compacted, so it prints through the decimal
// pattern; that is why de, ja and zh group a four-digit value where ICU leaves
// it ungrouped.
const compact_cases = [
	CompactCase{'ar', 1234, .short, '1.2\u00a0ألف'},
	CompactCase{'ar', 1234, .long, '1.2 ألف'},
	CompactCase{'de', 1234, .short, '1.234'},
	CompactCase{'de', 1234, .long, '1,2 Tausend'},
	CompactCase{'en', 1234, .short, '1.2K'},
	CompactCase{'en', 1234, .long, '1.2 thousand'},
	CompactCase{'es', 1234, .short, '1,2\u00a0mil'},
	CompactCase{'es', 1234, .long, '1,2 mil'},
	CompactCase{'fr', 1234, .short, '1,2\u00a0k'},
	CompactCase{'fr', 1234, .long, '1,2 millier'},
	CompactCase{'hi', 1234, .short, '1.2\u00a0हज़ार'},
	CompactCase{'hi', 1234, .long, '1.2 हज़ार'},
	CompactCase{'ja', 1234, .short, '1,234'},
	CompactCase{'ja', 1234, .long, '1,234'},
	CompactCase{'ko', 1234, .short, '1.2천'},
	CompactCase{'ko', 1234, .long, '1.2천'},
	CompactCase{'pl', 1234, .short, '1,2\u00a0tys.'},
	CompactCase{'pl', 1234, .long, '1,2 tysiąca'},
	CompactCase{'pt', 1234, .short, '1,2\u00a0mil'},
	CompactCase{'pt', 1234, .long, '1,2 mil'},
	CompactCase{'ru', 1234, .short, '1,2\u00a0тыс.'},
	CompactCase{'ru', 1234, .long, '1,2 тысячи'},
	CompactCase{'zh', 1234, .short, '1,234'},
	CompactCase{'zh', 1234, .long, '1,234'},
	CompactCase{'en', 999999, .short, '1M'},
	CompactCase{'en', -1234, .short, '-1.2K'},
	CompactCase{'en', 1000000000000000, .short, '1,000,000,000,000,000'},
	CompactCase{'de', 12345, .short, '12.345'},
	CompactCase{'hi', 999999, .long, '10 लाख'},
	CompactCase{'es', 1000000000, .short, '1000\u00a0M'},
	CompactCase{'fr', 1000, .long, 'mille'},
	CompactCase{'ja', 10000, .short, '1万'},
]

@[assert_continues]
fn test_generated_compact_formats() {
	b := number_bundle()!
	for c in compact_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.compact(c.value, c.style)
		assert got == c.expected, '${c.tag} ${c.value} ${c.style}: expected "${c.expected}", got "${got}"'
	}
}
