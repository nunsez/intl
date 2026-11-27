module testfix

import intl
import time

fn fixture_bundle() &intl.Bundle {
	return intl.load_files(test_resources(), default_locale: 'qaa', locale_data: [test_locale()]) or {
		panic('load_files: unexpected error "${err.msg()}"')
	}
}

fn fixture_localizer() &intl.Localizer {
	b := fixture_bundle()
	return b.localizer('qaa') or {
		panic('localizer: unexpected error "${err.msg()}"')
	}
}

// The synthetic rule must reach every category, so a numeric select can test
// each branch with a plain count.
fn test_plural_rule_reaches_every_category() {
	l := fixture_localizer()
	cases := {
		0: 'none'
		1: 'one'
		2: 'two'
		3: 'few'
		4: 'many'
		5: 'other'
		6: 'none'
		7: 'one'
	}
	for count, expected in cases {
		got := l.tr('items', {
			'count': count
		})
		assert got == expected, 'items(${count}): expected "${expected}", got "${got}"'
	}
}

fn test_string_select_and_placeables() {
	l := fixture_localizer()
	assert l.tr('str-select', {
		'kind': 'a'
	}) == 'A', 'str-select(a)'
	assert l.tr('str-select', {
		'kind': 'b'
	}) == 'Other', 'str-select(b)'
	assert l.tr('greeting', {
		'name': 'Ann'
	}) == 'Hello, Ann!', 'greeting'
	assert l.tr('num', {
		'n': 1234.5
	}) == '1_234,5', 'num'
}

fn test_attributes_terms_and_references() {
	l := fixture_localizer()
	assert l.tr('attrs', {}) == 'Value', 'attrs'
	assert l.tr_attr('attrs', 'title', {}) == 'Title', 'attrs.title'
	assert l.tr_attr('attrs', 'aria', {}) == 'Aria', 'attrs.aria'
	assert l.tr('term', {}) == 'Test brand', 'term'
	assert l.tr('ref', {}) == 'Plain', 'ref'
}

fn test_number_paths() {
	l := fixture_localizer()
	assert l.number(123) == '123', 'number(123)'
	assert l.number(1234.5) == '1_234,5', 'number(1234.5)'
	assert l.number(12345) == '12_345', 'number(12345)'
	assert l.percent(0.5) == '50%', 'percent(0.5)'
	assert l.currency(intl.Money{
		amount: 1234.5
		code:   'XTS'
	}) == 'XTS 1_234,50', 'currency XTS'
	assert l.currency(intl.Money{
		amount: 7
		code:   'XFU'
	}) == 'XFU7', 'currency XFU'
}

fn test_compact_paths() {
	l := fixture_localizer()
	assert l.compact(1500, .short) == '1,5K', 'compact short'
	assert l.compact(1500, .long) == '1,5 thousand', 'compact long'
	assert l.compact(2000000, .short) == '2M', 'compact millions'
}

fn test_date_paths() {
	l := fixture_localizer()
	at := time.Time{
		year:   2024
		month:  3
		day:    5
		hour:   13
		minute: 7
		second: 9
	}
	assert l.date(at, .short) == '5/3/2024', 'date short'
	assert l.date(at, .medium) == '5 Mon3 2024', 'date medium'
	assert l.date(at, .long) == '5 Month3 2024', 'date long'
	assert l.date(at, .full) == 'Weekday2, 5 Month3 2024', 'date full'
	assert l.datetime(at, .short) == '5/3/2024 13:07', 'datetime short'
}

fn test_relative_paths() {
	l := fixture_localizer()
	assert l.relative(0, .day) == 'now day', 'relative now'
	assert l.relative(1, .day) == 'in one day', 'relative one'
	assert l.relative(-3, .day) == 'few day ago', 'relative few'
	assert l.relative(-4, .week) == 'many week ago', 'relative many'
}

fn test_list_paths() {
	l := fixture_localizer()
	assert l.list(['a', 'b'], .and) == 'a & b', 'list and'
	assert l.list(['a', 'b', 'c'], .and) == 'a, b & c', 'list and many'
	assert l.list(['a', 'b'], .or) == 'a | b', 'list or'
	assert l.list(['a', 'b', 'c'], .or) == 'a, b | c', 'list or many'
}

fn test_ordinal_paths() {
	l := fixture_localizer()
	assert l.ordinal(1) == '1st', 'ordinal one'
	assert l.ordinal(2) == '2nd', 'ordinal two'
	assert l.ordinal(3) == '3rd', 'ordinal few'
	assert l.ordinal(4) == '4th', 'ordinal other'
	assert l.ordinal(1, gender: .feminine) == 'F1a', 'ordinal feminine one'
	assert l.ordinal(2, gender: .feminine) == 'F2as', 'ordinal feminine other'
}

fn test_spellout_paths() {
	l := fixture_localizer()
	assert l.spellout(21) == 'twenty-one', 'spellout 21'
	assert l.spellout(1000) == 'one thousand', 'spellout 1000'
	assert l.spellout(2000) == 'two thousands', 'spellout 2000'
	assert l.spellout(-23) == 'minus twenty-three', 'spellout -23'
}

// A locale with resources but no data would pluralize by *[other], so the
// loader rejects it instead of printing a silently wrong translation.
fn test_load_rejects_resources_without_data() {
	intl.load_files({
		'xx.ftl': 'items = { $n ->\n    [one] one\n   *[other] other\n}'
	}, default_locale: 'xx') or {
		assert err.msg().contains('has a plural select but no locale data'), 'expected the missing-data error, got "${err.msg()}"'
		return
	}
	assert false, 'load_files: expected an error'
}

// A string select uses *[other] as its default variant too, so it must not be
// mistaken for a plural select: without data it loads and renders the default.
fn test_load_accepts_a_string_select_without_data() {
	b := intl.load_files({
		'xx.ftl': 'gender = { $g ->\n    [male] he\n   *[other] they\n}'
	}, default_locale: 'xx') or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	l := b.localizer('xx') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	assert l.tr('gender', {
		'g': 'male'
	}) == 'he', 'string select: expected the male variant'
	assert l.tr('gender', {
		'g': 'female'
	}) == 'they', 'string select: expected the default variant'
}
