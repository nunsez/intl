module testfix

import intl

// test_plural is a synthetic rule that reaches every CLDR category: cardinal
// values map to zero..other by n % 6 and ordinal values to one/two/few/other by
// n % 4. A visible fraction digit is always "other", as in CLDR.
pub fn test_plural(n intl.Number, kind intl.PluralKind) intl.PluralCategory {
	if kind == .ordinal {
		return match n.i() % 4 {
			1 { .one }
			2 { .two }
			3 { .few }
			else { .other }
		}
	}
	if n.v() > 0 {
		return .other
	}
	return match n.i() % 6 {
		0 { .zero }
		1 { .one }
		2 { .two }
		3 { .few }
		4 { .many }
		else { .other }
	}
}

// test_relative builds one unit's past and future forms for every category, so
// a test can assert each plural branch.
fn test_relative(unit string) intl.RelativePatterns {
	mut past := map[string]string{}
	mut future := map[string]string{}
	for category in ['zero', 'one', 'two', 'few', 'many', 'other'] {
		past[category] = '${category} ${unit} ago'
		future[category] = 'in ${category} ${unit}'
	}
	return intl.RelativePatterns{
		past:   past
		future: future
		now:    'now ${unit}'
	}
}

fn test_text(text string) intl.SpelloutToken {
	return intl.SpelloutToken{
		kind: .text
		text: text
	}
}

fn test_sub(value intl.SpelloutValueKind, ruleset string) intl.SpelloutToken {
	return intl.SpelloutToken{
		kind:    .substitution
		value:   value
		ruleset: ruleset
	}
}

fn test_rule(base i64, divisor i64, tokens []intl.SpelloutToken) intl.SpelloutRule {
	return intl.SpelloutRule{
		base:    base
		divisor: divisor
		tokens:  tokens
	}
}

// test_spellout is a small English-shaped ruleset that uses every token kind:
// literal text, a whole-number redirect, quotient and remainder substitutions,
// and a plural-category word.
fn test_spellout() intl.SpelloutRules {
	words := ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine']
	mut rules := []intl.SpelloutRule{}
	for i, word in words {
		rules << test_rule(i64(i), 1, [test_text(word)])
	}
	rules << test_rule(10, 10, [test_text('ten')])
	rules << test_rule(11, 10, [test_text('eleven')])
	rules << test_rule(12, 10, [test_text('twelve')])
	rules << test_rule(13, 10, [test_text('thirteen')])
	rules << test_rule(20, 10, [test_text('twenty')])
	rules << test_rule(21, 10, [test_text('twenty-'), test_sub(.remainder, '')])
	rules << test_rule(100, 100, [test_sub(.quotient, ''), test_text(' hundred')])
	rules << test_rule(101, 100, [test_sub(.quotient, ''), test_text(' hundred '), test_sub(.remainder,
		'')])
	thousands := intl.SpelloutToken{
		kind:       .plural
		categories: {
			'one':   'thousand'
			'other': 'thousands'
		}
	}
	rules << test_rule(1000, 1000, [test_sub(.quotient, ''), test_text(' '), thousands])
	rules << test_rule(1001, 1000, [test_sub(.quotient, ''), test_text(' '), thousands, test_text(' '),
		test_sub(.remainder, '')])
	return intl.SpelloutRules{
		entry:    '%numbering'
		rulesets: {
			'%numbering': intl.SpelloutRuleset{
				rules: [test_rule(0, 1, [test_sub(.number, '%cardinal')])]
			}
			'%cardinal':  intl.SpelloutRuleset{
				negative: [test_text('minus '), test_sub(.remainder, '')]
				rules:    rules
			}
		}
	}
}

// test_locale is a synthetic locale that fills every LocaleData field, so the
// formatter paths can be exercised without shipping a real language. Its tag is
// qaa, the ISO 639 private-use range.
pub fn test_locale() intl.LocaleData {
	mut month_wide := []string{cap: 12}
	mut month_abbreviated := []string{cap: 12}
	mut month_narrow := []string{cap: 12}
	for i in 1 .. 13 {
		month_wide << 'Month${i}'
		month_abbreviated << 'Mon${i}'
		month_narrow << '${i}'
	}
	mut weekday_wide := []string{cap: 7}
	mut weekday_abbreviated := []string{cap: 7}
	mut weekday_narrow := []string{cap: 7}
	for i in 1 .. 8 {
		weekday_wide << 'Weekday${i}'
		weekday_abbreviated << 'Wd${i}'
		weekday_narrow << '${i}'
	}
	return intl.LocaleData{
		tag:               'qaa'
		plural_rule:       test_plural
		plural_categories: [.zero, .one, .two, .few, .many, .other]
		number:            intl.NumberFormat{
			group_sep:               '_'
			decimal_sep:             ','
			decimal:                 '#,##0.###'
			percent:                 '#,##0%'
			currency:                '¤#,##0.00'
			minimum_grouping_digits: 1
		}
		currencies:        {
			'XTS': intl.CurrencyInfo{
				symbol:          'XTS'
				fraction_digits: 2
				spacing:         true
			}
			'XFU': intl.CurrencyInfo{
				symbol:          'XFU'
				fraction_digits: 0
				spacing:         false
			}
			'XBA': intl.CurrencyInfo{
				symbol:          'XBA'
				fraction_digits: 3
				spacing:         true
			}
		}
		months:            intl.MonthNames{
			wide:        month_wide
			abbreviated: month_abbreviated
			narrow:      month_narrow
		}
		weekdays:          intl.WeekdayNames{
			wide:        weekday_wide
			abbreviated: weekday_abbreviated
			narrow:      weekday_narrow
		}
		day_periods:       intl.DayPeriods{
			am: 'am-test'
			pm: 'pm-test'
		}
		date_patterns:     {
			'short':  'd/M/y'
			'medium': 'd MMM y'
			'long':   'd MMMM y'
			'full':   'EEEE, d MMMM y'
		}
		time_patterns:     {
			'short':  'H:mm'
			'medium': 'H:mm:ss'
			'long':   'H:mm:ss'
			'full':   'H:mm:ss'
		}
		datetime_patterns: {
			'short':  '{1} {0}'
			'medium': '{1} {0}'
			'long':   '{1} {0}'
			'full':   '{1} {0}'
		}
		relative:          {
			'second':  test_relative('second')
			'minute':  test_relative('minute')
			'hour':    test_relative('hour')
			'day':     test_relative('day')
			'week':    test_relative('week')
			'month':   test_relative('month')
			'quarter': test_relative('quarter')
			'year':    test_relative('year')
		}
		list:              intl.ListPatterns{
			and:      '{0} & {1}'
			and_many: '{0}, {1} & {2}'
			or:       '{0} | {1}'
			or_many:  '{0}, {1} | {2}'
		}
		compact:           intl.CompactPatterns{
			short: {
				1000:    {
					'one':   '0K'
					'other': '0K'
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
		ordinal:           intl.OrdinalFormat{
			forms: {
				'default':  intl.OrdinalForm{
					suffixes: {
						'one':   'st'
						'two':   'nd'
						'few':   'rd'
						'other': 'th'
					}
				}
				'feminine': intl.OrdinalForm{
					prefix:   'F'
					suffixes: {
						'one':   'a'
						'other': 'as'
					}
				}
			}
		}
		spellout:          test_spellout()
	}
}

// test_resources is the Fluent source of the synthetic locale: every form a
// test needs, including attributes, terms, references and both select kinds.
pub fn test_resources() map[string]string {
	lines := [
		'greeting = Hello, { \$name }!',
		'items = { \$count ->',
		'    [zero] none',
		'    [one] one',
		'    [two] two',
		'    [few] few',
		'    [many] many',
		'   *[other] other',
		'}',
		'attrs = Value',
		'    .title = Title',
		'    .aria = Aria',
		'-brand = Test brand',
		'term = { -brand }',
		'plain = Plain',
		'ref = { plain }',
		'str-select = { \$kind ->',
		'    [a] A',
		'   *[other] Other',
		'}',
		'num = { NUMBER(\$n) }',
		'exact = { \$n ->',
		'    [1] one',
		'   *[other] other',
		'}',
		'nested = { \$a ->',
		'    [x] { \$b ->',
		'        [y] Y',
		'       *[other] O',
		'    }',
		'   *[other] N',
		'}',
		'when = { \$when }',
		'money = { \$amount }',
		'flag = { \$flag }',
	]
	return {
		'qaa.ftl': lines.join('\n')
	}
}
