module intlgen

import os

// BadRuleCase is one malformed rule text and the error message fragment it must
// produce.
struct BadRuleCase {
	rule    string
	message string
}

const bad_rule_cases = [
	BadRuleCase{'', 'the rule is empty'},
	BadRuleCase{'   @integer 1', 'the rule is empty'},
	BadRuleCase{'c = 1', 'unsupported operand "c"'},
	BadRuleCase{'i in 1', 'expected "=" or "!=", got "in"'},
	BadRuleCase{'i', 'expected "=" or "!=" after "i"'},
	BadRuleCase{'i =', 'expected a value list after "="'},
	BadRuleCase{'i % = 1', 'expected a non-negative integer, got "="'},
	BadRuleCase{'i % 0 = 1', 'the modulus must be positive, got "0"'},
	BadRuleCase{'i % 10', 'expected "=" or "!=" after "10"'},
	BadRuleCase{'i = 4..2', 'empty range "4..2"'},
	BadRuleCase{'i = 1..2..3', 'malformed range "1..2..3"'},
	BadRuleCase{'i = 1 and', 'expected a condition after "and"'},
	BadRuleCase{'i = 1 or', 'expected a condition after "or"'},
	BadRuleCase{'i = x', 'expected a non-negative integer, got "x"'},
]

fn test_parse_plural_rule_en() {
	rule := parse_plural_rule('en', 'one', 'i = 1 and v = 0 @integer 1')!
	assert rule.category == 'one', 'category: expected one, got ${rule.category}'
	assert rule.groups.len == 1, 'groups: expected 1, got ${rule.groups.len}'
	assert group_expr(rule.groups[0]) == 'n.i() == 1 && n.v() == 0', 'expression: got ${group_expr(rule.groups[0])}'
}

fn test_parse_plural_rule_ru_many() {
	text := 'v = 0 and i % 10 = 0 or v = 0 and i % 10 = 5..9 or v = 0 and i % 100 = 11..14 @integer 0, 5~19'
	rule := parse_plural_rule('ru', 'many', text)!
	assert rule.groups.len == 3, 'groups: expected 3, got ${rule.groups.len}'
	expected := [
		'n.v() == 0 && n.i() % 10 == 0',
		'n.v() == 0 && n.i() % 10 in [5, 6, 7, 8, 9]',
		'n.v() == 0 && n.i() % 100 in [11, 12, 13, 14]',
	]
	for i, want in expected {
		got := group_expr(rule.groups[i])
		assert got == want, 'group ${i}: expected "${want}", got "${got}"'
	}
}

fn test_parse_plural_rule_n() {
	rule := parse_plural_rule('ar', 'few', 'n % 100 = 3..10 @integer 3~10')!
	expected := 'math.fmod(n.n(), 100) in [3, 4, 5, 6, 7, 8, 9, 10]'
	got := group_expr(rule.groups[0])
	assert got == expected, 'n rule: expected "${expected}", got "${got}"'
	hi := parse_plural_rule('hi', 'one', 'i = 0 or n = 1 @integer 0, 1')!
	hi_expected := ['n.i() == 0', 'n.n() == 1']
	for i, want in hi_expected {
		got_hi := group_expr(hi.groups[i])
		assert got_hi == want, 'hi group ${i}: expected "${want}", got "${got_hi}"'
	}
}

fn test_value_lists_join_by_relation() {
	plain := parse_plural_rule('x', 'one', 'i = 1, 3')!
	assert group_expr(plain.groups[0]) == '(n.i() == 1 || n.i() == 3)', 'plain list: got ${group_expr(plain.groups[0])}'
	negated := parse_plural_rule('x', 'one', 'i != 1, 3')!
	assert group_expr(negated.groups[0]) == 'n.i() != 1 && n.i() != 3', 'negated list: got ${group_expr(negated.groups[0])}'
}

fn test_wide_ranges_use_bounds() {
	plain := parse_plural_rule('x', 'one', 'i = 1000..20000')!
	assert group_expr(plain.groups[0]) == 'n.i() >= 1000 && n.i() <= 20000', 'plain range: got ${group_expr(plain.groups[0])}'
	negated := parse_plural_rule('x', 'one', 'i != 1000..20000')!
	assert group_expr(negated.groups[0]) == '(n.i() < 1000 || n.i() > 20000)', 'negated range: got ${group_expr(negated.groups[0])}'
}

@[assert_continues]
fn test_parse_plural_rule_rejects_bad_rules() {
	for c in bad_rule_cases {
		parse_plural_rule('xx', 'one', c.rule) or {
			assert err.msg().contains(c.message), 'rule "${c.rule}": expected "${c.message}", got "${err.msg()}"'
			continue
		}
		assert false, 'rule "${c.rule}": expected an error, got none'
	}
}

fn test_parse_locale_rules_keeps_category_order() {
	texts := PluralRuleTexts{
		one:   'i = 1 @integer 1'
		few:   'i = 2..4 @integer 2~4'
		many:  'i = 0 @integer 0'
		other: ' @integer 5~19'
	}
	rules := parse_locale_rules('xx', texts)!
	got := rules.map(it.category)
	assert got == ['one', 'few', 'many'], 'categories: expected ["one", "few", "many"], got ${got}'
}

fn test_parse_locale_rules_rejects_a_non_empty_other() {
	texts := PluralRuleTexts{
		one:   'i = 1 @integer 1'
		other: 'i = 2 @integer 2'
	}
	mut message := ''
	parse_locale_rules('xx', texts) or { message = err.msg() }
	assert message.contains('the "other" category must be empty'), 'other: expected a non-empty-other error, got "${message}"'
}

fn test_read_plural_rules() {
	rules := read_plural_rules(@VMODROOT, generated_locales)!
	assert rules.len == generated_locales.len, 'locales: expected ${generated_locales.len}, got ${rules.len}'
	expected := {
		'ar': ['zero', 'one', 'two', 'few', 'many']
		'de': ['one']
		'en': ['one']
		'es': ['one', 'many']
		'fr': ['one', 'many']
		'hi': ['one']
		'ja': []
		'ko': []
		'pl': ['one', 'few', 'many']
		'pt': ['one', 'many']
		'ru': ['one', 'few', 'many']
		'zh': []
	}
	for i, tag in generated_locales {
		assert rules[i].tag == tag, 'tag ${i}: expected ${tag}, got ${rules[i].tag}'
		got := rules[i].rules.map(it.category)
		assert got == expected[tag], '${tag}: expected ${expected[tag]}, got ${got}'
	}
}

fn test_read_plural_rules_rejects_a_missing_locale() {
	dir := temp_root('no_locale')
	defer {
		os.rmdir_all(dir) or {}
	}
	write_plurals(dir, '{"supplemental":{"plurals-type-cardinal":{"en":{}}}}')!
	mut message := ''
	read_plural_rules(dir, ['en', 'ru']) or { message = err.msg() }
	assert message.contains('no cardinal plural rules for "ru"'), 'missing locale: expected a missing-locale error, got "${message}"'
}

fn test_render_locale_file() {
	rules := parse_locale_rules('en', PluralRuleTexts{
		one:   'i = 1 and v = 0 @integer 1'
		other: ' @integer 0, 2~16'
	})!
	numbers := NumberData{
		tag:         'en'
		group_sep:   ','
		decimal_sep: '.'
		decimal:     '#,##0.###'
		percent:     '#,##0%'
		currency:    '¤#,##0.00'
		currencies:  [
			CurrencyEntry{
				code:            'USD'
				symbol:          '$'
				fraction_digits: 2
			},
		]
	}
	dates := DateData{
		tag:           'en'
		months:        MonthNameData{
			wide:        ['January']
			abbreviated: ['Jan']
			narrow:      ['J']
		}
		weekdays:      WeekdayNameData{
			wide:        ['Monday']
			abbreviated: ['Mon']
			narrow:      ['M']
		}
		day_periods:   DayPeriodData{
			am: 'AM'
			pm: 'PM'
		}
		date_patterns: [
			PatternEntry{
				key:     'short'
				pattern: 'M/d/yy'
			},
		]
		time_patterns: [
			PatternEntry{
				key:     'short'
				pattern: 'HH:mm'
			},
		]
		relative:      [
			RelativeEntry{
				unit:   'second'
				past:   [
					PatternEntry{
						key:     'other'
						pattern: '{0} seconds ago'
					},
				]
				future: [
					PatternEntry{
						key:     'other'
						pattern: 'in {0} seconds'
					},
				]
				now:    'now'
			},
		]
		list:          ListData{
			and:      '{0} and {1}'
			and_many: '{0}, {1}, and {2}'
			or:       '{0} or {1}'
			or_many:  '{0}, {1}, or {2}'
		}
	}
	got := render_locale_file('1.2.3', LocaleRules{
		tag:   'en'
		rules: rules
	}, numbers, dates)
	assert got.starts_with('// Code generated by cmd/intlgen from CLDR 1.2.3. DO NOT EDIT.\nmodule cldr\n'), 'render_locale_file: expected the generated header, got ${got}'
	assert got.contains("\t\ttag:           'en'\n"), 'render_locale_file: expected the tag field, got ${got}'
	assert got.contains('\t\tplural_rule:   plural_en\n'), 'render_locale_file: expected the plural rule field, got ${got}'
	assert got.contains('\t\tnumber:        intl.NumberFormat{\n'), 'render_locale_file: expected the number field, got ${got}'
	assert got.contains("\t\tcurrencies:    {\n\t\t\t'USD': intl.CurrencyInfo{\n"), 'render_locale_file: expected the currencies map, got ${got}'
	assert got.contains('\t\tmonths:        intl.MonthNames{\n'), 'render_locale_file: expected the months field, got ${got}'
	assert got.contains("\t\t\twide:        [\n\t\t\t\t'January',\n\t\t\t]\n"), 'render_locale_file: expected the month names, got ${got}'
	assert got.contains("\t\tday_periods:   intl.DayPeriods{\n\t\t\tam: 'AM'\n\t\t\tpm: 'PM'\n\t\t}\n"), 'render_locale_file: expected the day periods, got ${got}'
	assert got.contains("\t\tdate_patterns: {\n\t\t\t'short': 'M/d/yy'\n\t\t}\n"), 'render_locale_file: expected the date patterns, got ${got}'
	assert got.contains("\t\t\t'second': intl.RelativePatterns{\n"), 'render_locale_file: expected the relative map, got ${got}'
	assert got.contains("\t\tlist:          intl.ListPatterns{\n\t\t\tand:      '{0} and {1}'\n"), 'render_locale_file: expected the list patterns, got ${got}'
}

fn test_generated_rejects_an_overlong_line() {
	mut values := []string{}
	for v in 1 .. 40 {
		values << '${v}'
	}
	rules := parse_locale_rules('en', PluralRuleTexts{
		one:   'i = ${values.join(', ')} @integer 1'
		other: ''
	})!
	mut message := ''
	generated('1.2.3', [LocaleRules{
		tag:   'en'
		rules: rules
	}], [NumberData{
		tag: 'en'
	}], [DateData{
		tag: 'en'
	}]) or { message = err.msg() }
	assert message.contains('generated line is'), 'width: expected a line-width error, got "${message}"'
}

// temp_root returns a clean temporary directory for one test. It is repeated
// from main_test.v because `v test` compiles each _test.v as its own program,
// so helpers do not cross file boundaries.
fn temp_root(name string) string {
	dir := os.join_path(os.temp_dir(), 'intlgen_${name}_${os.getpid()}')
	os.rmdir_all(dir) or {}
	return dir
}

// write_plurals writes `text` as the vendored plurals.json under `dir`.
fn write_plurals(dir string, text string) ! {
	path := os.join_path(dir, vendor_dir, 'cldr-core', 'supplemental', 'plurals.json')
	os.mkdir_all(os.dir(path))!
	os.write_file(path, text)!
}
