module intlgen

import os

// BadRuleCase is one malformed rule text and the error message fragment it must
// produce.
struct BadRuleCase {
	rule    string
	message string
}

// RoundingCase is one rule text and whether it needs the rounding operands.
struct RoundingCase {
	rule     string
	expected bool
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
	assert group_expr(rule.groups[0], true) == 'o.i == 1 && o.v == 0', 'expression: got ${group_expr(rule.groups[0], true)}'
}

fn test_parse_plural_rule_ru_many() {
	text := 'v = 0 and i % 10 = 0 or v = 0 and i % 10 = 5..9 or v = 0 and i % 100 = 11..14 @integer 0, 5~19'
	rule := parse_plural_rule('ru', 'many', text)!
	assert rule.groups.len == 3, 'groups: expected 3, got ${rule.groups.len}'
	expected := [
		'o.v == 0 && o.i % 10 == 0',
		'o.v == 0 && o.i % 10 in [5, 6, 7, 8, 9]',
		'o.v == 0 && o.i % 100 in [11, 12, 13, 14]',
	]
	for i, want in expected {
		got := group_expr(rule.groups[i], true)
		assert got == want, 'group ${i}: expected "${want}", got "${got}"'
	}
}

fn test_parse_plural_rule_n() {
	rule := parse_plural_rule('ar', 'few', 'n % 100 = 3..10 @integer 3~10')!
	expected := 'math.fmod(o.n, 100) in [3, 4, 5, 6, 7, 8, 9, 10]'
	got := group_expr(rule.groups[0], true)
	assert got == expected, 'n rule: expected "${expected}", got "${got}"'
	hi := parse_plural_rule('hi', 'one', 'i = 0 or n = 1 @integer 0, 1')!
	hi_expected := ['o.i == 0', 'o.n == 1']
	for i, want in hi_expected {
		got_hi := group_expr(hi.groups[i], true)
		assert got_hi == want, 'hi group ${i}: expected "${want}", got "${got_hi}"'
	}
}

fn test_uses_rounding_operands_only_for_i_f_t_w() {
	// i, f, t and w need the rounding, so a family reading them computes the
	// operands once. n, v and e are a cheap field read and stay direct.
	for c in [
		RoundingCase{'i = 1', true},
		RoundingCase{'f = 5', true},
		RoundingCase{'t = 5', true},
		RoundingCase{'w = 1', true},
		RoundingCase{'n = 1', false},
		RoundingCase{'v = 0', false},
		RoundingCase{'e = 0', false},
	] {
		rule := parse_plural_rule('x', 'one', c.rule)!
		assert uses_rounding_operands([rule]) == c.expected, '${c.rule}: expected ${c.expected}'
	}
}

fn test_render_plural_function_skips_operands_for_cheap_rules() {
	rule := parse_locale_rules('xx', PluralRuleTexts{
		one:   'n = 1'
		other: ''
	})!
	got := render_plural_function(LocaleRules{
		tag:   'xx'
		rules: rule
	}).join('\n')
	assert !got.contains('n.operands()'), 'cheap rule: expected no operands() call, got ${got}'
	assert got.contains('\tif n.n() == 1 {'), 'cheap rule: expected a direct accessor, got ${got}'
}

fn test_value_lists_join_by_relation() {
	plain := parse_plural_rule('x', 'one', 'i = 1, 3')!
	assert group_expr(plain.groups[0], true) == 'o.i == 1 || o.i == 3', 'plain list: got ${group_expr(plain.groups[0], true)}'
	negated := parse_plural_rule('x', 'one', 'i != 1, 3')!
	assert group_expr(negated.groups[0], true) == 'o.i != 1 && o.i != 3', 'negated list: got ${group_expr(negated.groups[0], true)}'
}

fn test_value_lists_without_spaces() {
	// The ordinal data writes `n = 1,5,7` without a space after the comma.
	rule := parse_plural_rule('es', 'one', 'n % 10 = 1,3 and n % 100 != 11')!
	expected := '(math.fmod(o.n, 10) == 1 || math.fmod(o.n, 10) == 3) && math.fmod(o.n, 100) != 11'
	got := group_expr(rule.groups[0], true)
	assert got == expected, 'compact list: expected "${expected}", got "${got}"'
}

fn test_wide_ranges_use_bounds() {
	plain := parse_plural_rule('x', 'one', 'i = 1000..20000')!
	assert group_expr(plain.groups[0], true) == 'o.i >= 1000 && o.i <= 20000', 'plain range: got ${group_expr(plain.groups[0], true)}'
	negated := parse_plural_rule('x', 'one', 'i != 1000..20000')!
	assert group_expr(negated.groups[0], true) == 'o.i < 1000 || o.i > 20000', 'negated range: got ${group_expr(negated.groups[0], true)}'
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

fn test_read_plural_rules() ! {
	tags := read_locale_tags(cldr_fixture())!
	rules := read_plural_rules(cldr_fixture(), tags)!
	assert rules.len == tags.len, 'locales: expected ${tags.len}, got ${rules.len}'
	for i, tag in tags {
		assert rules[i].tag == tag, 'tag ${i}: expected ${tag}, got ${rules[i].tag}'
	}
	en := rules[tags.index('en')]
	assert en.rules.map(it.category) == ['one'], 'en: expected one cardinal category, got ${en.rules.map(it.category)}'
	assert en.ordinal_rules.map(it.category) == ['one', 'two', 'few'], 'en ordinal: expected one, two and few, got ${en.ordinal_rules.map(it.category)}'
}

fn test_read_plural_rules_allows_a_locale_without_ordinal_data() {
	dir := temp_root('no_ordinal')
	defer {
		os.rmdir_all(dir) or {}
	}
	write_plurals(dir, '{"supplemental":{"plurals-type-cardinal":{"en":{},"ru":{}}}}')!
	write_ordinals(dir, '{"supplemental":{"plurals-type-ordinal":{"en":{}}}}')!
	rules := read_plural_rules(dir, ['en', 'ru'])!
	assert rules[0].ordinal_rules.len == 0, 'en ordinal: expected 0 rules, got ${rules[0].ordinal_rules.len}'
	assert rules[1].ordinal_rules.len == 0, 'ru ordinal: expected 0 rules, got ${rules[1].ordinal_rules.len}'
}

fn test_read_plural_rules_rejects_a_missing_ordinal_file() {
	dir := temp_root('no_ordinal_file')
	defer {
		os.rmdir_all(dir) or {}
	}
	write_plurals(dir, '{"supplemental":{"plurals-type-cardinal":{"en":{}}}}')!
	mut message := ''
	read_plural_rules(dir, ['en']) or { message = err.msg() }
	assert message.contains('cannot read'), 'missing ordinal file: expected a read error, got "${message}"'
	assert message.contains('ordinals.json'), 'missing ordinal file: expected the path, got "${message}"'
}

fn test_read_plural_rules_rejects_a_missing_locale() {
	dir := temp_root('no_locale')
	defer {
		os.rmdir_all(dir) or {}
	}
	write_plurals(dir, '{"supplemental":{"plurals-type-cardinal":{"en":{}}}}')!
	write_ordinals(dir, '{"supplemental":{"plurals-type-ordinal":{}}}')!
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
	got := render_locale_file('1.2.3', LocaleRules{
		tag:   'en'
		rules: rules
	}, numbers, dates, OrdinalData{
		tag: 'en'
	}, SpelloutData{
		tag: 'en'
	}, 'cldr')
	assert got.starts_with('// Code generated by intl data-gen from CLDR 1.2.3. DO NOT EDIT.\nmodule cldr\n'), 'render_locale_file: expected the generated header, got ${got}'
	assert got.contains("\t\ttag:               'en'\n"), 'render_locale_file: expected the tag field, got ${got}'
	assert got.contains('\t\tplural_rule:       plural_en\n'), 'render_locale_file: expected the plural rule field, got ${got}'
	assert got.contains('\t\tnumber:            intl.NumberFormat{\n'), 'render_locale_file: expected the number field, got ${got}'
	assert got.contains("\t\tcurrencies:        {\n\t\t\t'USD': intl.CurrencyInfo{\n"), 'render_locale_file: expected the currencies map, got ${got}'
	assert got.contains('\t\tordinal:           intl.OrdinalFormat{}\n'), 'render_locale_file: expected the ordinal field, got ${got}'
	assert !got.contains('\t\tspellout:'), 'render_locale_file: spellout must not be a LocaleData field, got ${got}'
	assert got.contains('pub fn spellout_en() spellout.Rules {'), 'render_locale_file: expected the spellout function, got ${got}'
	assert got.contains('\t\tmonths:            intl.MonthNames{\n'), 'render_locale_file: expected the months field, got ${got}'
	assert got.contains("\t\t\twide:        [\n\t\t\t\t'January',\n\t\t\t]\n"), 'render_locale_file: expected the month names, got ${got}'
	assert got.contains("\t\tday_periods:       intl.DayPeriods{\n\t\t\tam: 'AM'\n\t\t\tpm: 'PM'\n\t\t}\n"), 'render_locale_file: expected the day periods, got ${got}'
	assert got.contains("\t\tdate_patterns:     {\n\t\t\t'short': 'M/d/yy'\n\t\t}\n"), 'render_locale_file: expected the date patterns, got ${got}'
	assert got.contains("\t\t\t'second': intl.RelativePatterns{\n"), 'render_locale_file: expected the relative map, got ${got}'
	assert got.contains("\t\tlist:              intl.ListPatterns{\n\t\t\tand:        '{0} and {1}'\n"), 'render_locale_file: expected the list patterns, got ${got}'
}

fn test_render_plural_function_ordinal() {
	ordinal := parse_locale_rules('en', PluralRuleTexts{
		one:   'n % 10 = 1 and n % 100 != 11 @integer 1'
		other: ' @integer 0'
	})!
	locale := LocaleRules{
		tag:           'en'
		ordinal_rules: ordinal
	}
	assert uses_n_modulo(locale), 'uses_n_modulo: expected the ordinal rule to need math.fmod, got false'
	got := render_plural_function(locale).join('\n')
	expected := [
		'// plural_en returns the CLDR cardinal and ordinal plural category for "en".'
		'fn plural_en(n intl.Number, kind intl.PluralKind) intl.PluralCategory {'
		'\tif kind == .ordinal {'
		'\t\tif math.fmod(n.n(), 10) == 1 && math.fmod(n.n(), 100) != 11 {'
		'\t\t\treturn .one'
		'\t\t}'
		'\t\treturn .other'
		'\t}'
		'\treturn .other'
		'}'
	].join('\n')
	assert got == expected, 'ordinal function: expected ${expected}, got ${got}'
}

fn test_render_plural_function_falls_back_to_other_for_ordinals() {
	cardinal := parse_locale_rules('ru', PluralRuleTexts{
		one:   'i = 1 @integer 1'
		other: ''
	})!
	got := render_plural_function(LocaleRules{
		tag:   'ru'
		rules: cardinal
	}).join('\n')
	assert got.contains('fn plural_ru(n intl.Number, kind intl.PluralKind)'), 'fallback: expected a named kind parameter, got ${got}'
	assert got.contains('\tif kind == .ordinal {\n\t\treturn .other\n\t}'), 'fallback: expected the ordinal-other branch, got ${got}'
}

fn test_render_plural_function_without_rules_uses_blank_parameters() {
	got := render_plural_function(LocaleRules{
		tag: 'ja'
	}).join('\n')
	assert got.contains('fn plural_ja(_ intl.Number, _ intl.PluralKind) intl.PluralCategory {'), 'empty: expected blank parameters, got ${got}'
	assert !got.contains('kind == .ordinal'), 'empty: expected no kind branch, got ${got}'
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
	}], [OrdinalData{
		tag: 'en'
	}], [SpelloutData{
		tag: 'en'
	}], 'cldr') or { message = err.msg() }
	assert message.contains('generated line is'), 'width: expected a line-width error, got "${message}"'
}

// cldr_fixture is the pinned CLDR input this test file reads. It is repeated in
// every file because `v test` compiles each _test.v as its own program.
fn cldr_fixture() string {
	return os.join_path(@VMODROOT, 'intlgen', 'testdata', 'cldr')
}

// temp_root returns a clean temporary directory for one test. It is repeated
// from main_test.v because `v test` compiles each _test.v as its own program,
// so helpers do not cross file boundaries.
fn temp_root(name string) string {
	dir := os.join_path(os.temp_dir(), 'intlgen_${name}_${os.getpid()}')
	os.rmdir_all(dir) or {}
	return dir
}

// write_plurals writes `text` as the plurals.json under `dir`.
fn write_plurals(dir string, text string) ! {
	path := os.join_path(dir, 'cldr-core', 'supplemental', 'plurals.json')
	os.mkdir_all(os.dir(path))!
	os.write_file(path, text)!
}

// write_ordinals writes `text` as the ordinals.json under `dir`.
fn write_ordinals(dir string, text string) ! {
	path := os.join_path(dir, 'cldr-core', 'supplemental', 'ordinals.json')
	os.mkdir_all(os.dir(path))!
	os.write_file(path, text)!
}

fn test_plural_texts_for_falls_back_to_the_language() {
	rules := {
		'en':    PluralRuleTexts{
			one: 'i = 1'
		}
		'pt-PT': PluralRuleTexts{
			one: 'i = 1 and v = 0'
		}
	}
	en_gb := plural_texts_for(rules, 'en-GB') or {
		assert false, 'plural_texts_for(en-GB): unexpected error'
		return
	}
	assert en_gb.one == 'i = 1', 'en-GB: expected the en rule, got "${en_gb.one}"'
	pt := plural_texts_for(rules, 'pt-PT') or {
		assert false, 'plural_texts_for(pt-PT): unexpected error'
		return
	}
	assert pt.one == 'i = 1 and v = 0', 'pt-PT: expected its own rule, got "${pt.one}"'
	if _ := plural_texts_for(rules, 'de-AT') {
		assert false, 'plural_texts_for(de-AT): expected none'
	}
}
