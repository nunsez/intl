module cldr

import intl

// tags must list exactly the shipped locales, sorted: a caller uses it as the
// available list for negotiate before any data is built.
fn test_tags_lists_the_shipped_locale() {
	assert tags() == ['en']
}

// en must be the generated English data: the one locale the module carries and
// the fallback every bundle resolves to.
fn test_en_is_the_shipped_data() {
	d := en()
	assert d.tag == 'en', 'en(): expected tag en, got ${d.tag}'
	assert d.plural_rule(intl.num(1)!, .cardinal) == .one, 'en(): expected one for 1'
	assert d.plural_rule(intl.num(2)!, .cardinal) == .other, 'en(): expected other for 2'
	assert d.number.decimal != '', 'en(): expected a decimal pattern'
	assert d.number.percent != '', 'en(): expected a percent pattern'
}
