module intl

import intl.internal.testfix

// spellout_test_text returns a literal-text token.
fn spellout_test_text(text string) SpelloutToken {
	return SpelloutToken{
		kind: .text
		text: text
	}
}

// spellout_test_sub returns a substitution token; an empty ruleset means the
// ruleset that contains the rule.
fn spellout_test_sub(value SpelloutValueKind, ruleset string) SpelloutToken {
	return SpelloutToken{
		kind:    .substitution
		value:   value
		ruleset: ruleset
	}
}

// spellout_test_rule returns one base-value rule.
fn spellout_test_rule(base i64, divisor i64, tokens []SpelloutToken) SpelloutRule {
	return SpelloutRule{
		base:    base
		divisor: divisor
		tokens:  tokens
	}
}

// spellout_test_english is a small English-shaped ruleset: a word per digit, a
// -teen rule per value, a tens rule with an optional tail and the hundred rules
// that exercise the rollback.
fn spellout_test_english() SpelloutRules {
	words := ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine']
	mut rules := []SpelloutRule{}
	for i, word in words {
		rules << spellout_test_rule(i64(i), 1, [spellout_test_text(word)])
	}
	for i, teen in ['ten', 'eleven', 'twelve', 'thirteen'] {
		rules << spellout_test_rule(i64(10 + i), 10, [spellout_test_text(teen)])
	}
	rules << spellout_test_rule(20, 10, [spellout_test_text('twenty')])
	rules << spellout_test_rule(21, 10, [spellout_test_text('twenty-'), spellout_test_sub(.remainder,
		'')])
	rules << spellout_test_rule(100, 100, [spellout_test_sub(.quotient, ''),
		spellout_test_text(' hundred')])
	rules << spellout_test_rule(101, 100, [spellout_test_sub(.quotient, ''),
		spellout_test_text(' hundred '), spellout_test_sub(.remainder, '')])
	return SpelloutRules{
		entry:    '%numbering'
		rulesets: {
			'%numbering': SpelloutRuleset{
				negative: [spellout_test_text('minus '), spellout_test_sub(.remainder, '')]
				rules:    rules
			}
		}
	}
}

// spellout_test_bundle loads one en localizer with the given rules and plural
// rule, so a case only describes what it exercises.
fn spellout_test_bundle(rules SpelloutRules, plural_rule PluralRuleFn) &Bundle {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: plural_rule
			number:      NumberFormat{
				group_sep:   ','
				decimal_sep: '.'
				decimal:     '#,##0.###'
			}
			spellout:    rules
		},
	]
	return testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: data) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return &Bundle{}
	}
}

// spellout_test_other_rule always answers .other, which keeps the plural cases
// independent of the category a number would really select.
fn spellout_test_other_rule(_ Number, _ PluralKind) PluralCategory {
	return .other
}

// spellout_test_slavic_rule is the Russian-style cardinal selection, so the
// plural cases can ask for .one, .few and .other with plain numbers.
fn spellout_test_slavic_rule(n Number, _ PluralKind) PluralCategory {
	i := n.i()
	mod10 := i % 10
	mod100 := i % 100
	if mod10 == 1 && mod100 != 11 {
		return .one
	}
	if mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14) {
		return .few
	}
	return .other
}

struct SpelloutCase {
	value    int
	expected string
}

const spellout_english_cases = [
	SpelloutCase{0, 'zero'},
	SpelloutCase{7, 'seven'},
	SpelloutCase{13, 'thirteen'},
	SpelloutCase{20, 'twenty'},
	SpelloutCase{21, 'twenty-one'},
	SpelloutCase{23, 'twenty-three'},
	SpelloutCase{100, 'one hundred'},
	SpelloutCase{101, 'one hundred one'},
	SpelloutCase{200, 'two hundred'},
	SpelloutCase{999, 'nine hundred twenty-nine'},
	SpelloutCase{-23, 'minus twenty-three'},
]

fn test_spellout_formats_the_rule_bases() {
	b := spellout_test_bundle(spellout_test_english(), spellout_test_other_rule)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	for c in spellout_english_cases {
		got := l.spellout(c.value)
		assert got == c.expected, '${c.value}: expected "${c.expected}", got "${got}"'
	}
}

fn test_spellout_rolls_back_the_optional_tail() {
	// 200 is an even multiple of the hundred divisor, so it must use the rule
	// without the tail even though the base + 1 rule also matches.
	b := spellout_test_bundle(spellout_test_english(), spellout_test_other_rule)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	assert l.spellout(200) == 'two hundred', '200: expected no tail, got "${l.spellout(200)}"'
	assert l.spellout(201) == 'two hundred one', '201: expected the tail, got "${l.spellout(201)}"'
	assert l.spellout(220) == 'two hundred twenty', '220: expected no zero tail, got "${l.spellout(220)}"'
}

fn test_spellout_plural_expression_uses_the_quotient() {
	thousands := SpelloutToken{
		kind:       .plural
		categories: {
			'few':   'тысячи'
			'other': 'тысяч'
		}
	}
	rules := SpelloutRules{
		entry:    '%n'
		rulesets: {
			'%n': SpelloutRuleset{
				rules: [
					spellout_test_rule(0, 1, [spellout_test_text('ноль')]),
					spellout_test_rule(1000, 1000, [thousands]),
				]
			}
		}
	}
	b := spellout_test_bundle(rules, spellout_test_slavic_rule)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	assert l.spellout(2000) == 'тысячи', '2000: expected the few category, got "${l.spellout(2000)}"'
	assert l.spellout(5000) == 'тысяч', '5000: expected the other category, got "${l.spellout(5000)}"'
	// The one category has no text, so the other text is the fallback.
	assert l.spellout(1000) == 'тысяч', '1000: expected the other fallback, got "${l.spellout(1000)}"'
}

fn test_spellout_redirect_keeps_the_sign() {
	// The entry ruleset has no negative rule of its own, which is the French
	// shape: it passes the signed number on to the ruleset that has one.
	rules := SpelloutRules{
		entry:    '%numbering'
		rulesets: {
			'%numbering': SpelloutRuleset{
				rules: [spellout_test_rule(0, 1, [spellout_test_sub(.number, '%cardinal')])]
			}
			'%cardinal':  SpelloutRuleset{
				negative: [spellout_test_text('moins '), spellout_test_sub(.remainder, '')]
				rules:    [
					spellout_test_rule(0, 1, [spellout_test_text('zéro')]),
					spellout_test_rule(5, 1, [spellout_test_text('cinq')]),
				]
			}
		}
	}
	b := spellout_test_bundle(rules, spellout_test_other_rule)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	assert l.spellout(5) == 'cinq', '5: expected "cinq", got "${l.spellout(5)}"'
	assert l.spellout(-5) == 'moins cinq', '-5: expected "moins cinq", got "${l.spellout(-5)}"'
}

fn test_spellout_decimal_token_keeps_every_digit() {
	rules := SpelloutRules{
		entry:    '%n'
		rulesets: {
			'%n': SpelloutRuleset{
				rules: [spellout_test_rule(0, 1, [SpelloutToken{
					kind: .decimal
				}])]
			}
		}
	}
	b := spellout_test_bundle(rules, spellout_test_other_rule)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	// Above 2^53 an f64 round trip would lose the last digits.
	got := l.spellout(1000000000000000001)
	assert got == '1,000,000,000,000,000,001', 'expected every digit, got "${got}"'
}

fn test_spellout_falls_back_to_the_plain_number() {
	// Data with only the plural rule: the call still formats the number with the root
	// pattern instead of returning an empty string.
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
	got := l.spellout(1000)
	assert got == '1,000', 'empty fields: expected "1,000", got "${got}"'
	got_large := l.spellout(9007199254740993)
	assert got_large == '9,007,199,254,740,993', 'above 2^53: expected the exact digits, got "${got_large}"'
	got_min := l.spellout(int(spellout_min_int))
	assert got_min == '-9,223,372,036,854,775,808', 'i64 min: expected the grouped plain number, got "${got_min}"'
}

fn test_spellout_falls_back_on_a_broken_ruleset() {
	// A ruleset that redirects to itself never consumes a digit; the depth limit
	// turns that into the plain number instead of a hang.
	looping := SpelloutRules{
		entry:    '%loop'
		rulesets: {
			'%loop': SpelloutRuleset{
				rules: [spellout_test_rule(0, 1, [spellout_test_sub(.number, '%loop')])]
			}
		}
	}
	b := spellout_test_bundle(looping, spellout_test_other_rule)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	assert l.spellout(7) == '7', 'loop: expected the plain number, got "${l.spellout(7)}"'
}

fn test_spellout_rejects_an_unknown_entry_ruleset() {
	// A locale whose entry ruleset is missing cannot spell out anything, so the
	// loader reports the data error instead of printing plain numbers forever.
	missing := SpelloutRules{
		entry:    '%gone'
		rulesets: {
			'%other': SpelloutRuleset{
				rules: [spellout_test_rule(0, 1, [spellout_test_text('x')])]
			}
		}
	}
	data := [LocaleData{
		tag:         'en'
		plural_rule: spellout_test_other_rule
		spellout:    missing
	}]
	testfix.load_files({
		'en.ftl': 'a = A'
	}, locale_data: data) or {
		assert err is IntlError, 'unknown entry: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('%gone'), 'unknown entry: expected the message to name the ruleset, got "${err.msg()}"'
		return
	}
	assert false, 'unknown entry: expected a load error'
}

fn test_spellout_falls_back_on_a_zero_divisor() {
	// LocaleData is public, so a hand-written rule can carry divisor 0. Every
	// token kind that divides must degrade to the plain number instead of
	// panicking.
	plural := SpelloutToken{
		kind:       .plural
		categories: {
			'other': 'many'
		}
	}
	for tokens in [
		[spellout_test_sub(.quotient, '')],
		[spellout_test_sub(.remainder, '')],
		[plural],
	] {
		rules := SpelloutRules{
			entry:    '%n'
			rulesets: {
				'%n': SpelloutRuleset{
					rules: [spellout_test_rule(0, 0, tokens)]
				}
			}
		}
		b := spellout_test_bundle(rules, spellout_test_other_rule)
		l := b.localizer('en') or {
			assert false, 'localizer: ${err.msg()}'
			return
		}
		got := l.spellout(7)
		assert got == '7', 'zero divisor: expected the plain number, got "${got}"'
	}
}
