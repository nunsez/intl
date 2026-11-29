module intlgen

import os

// BadSpelloutRules is one RBNF input with the error it must produce.
struct BadSpelloutRules {
	input    string
	expected string
}

const bad_spellout_rules = [
	BadSpelloutRules{'%other:\n0: zero;', 'no "%spellout-numbering" ruleset'},
	BadSpelloutRules{'%spellout-numbering:\n0: =%gone=;', 'unknown ruleset "%gone"'},
	BadSpelloutRules{'%spellout-numbering:\n: zero;', 'rule without a descriptor'},
	BadSpelloutRules{'%spellout-numbering:\n0>100: zero;', 'unsupported divisor modifier'},
	BadSpelloutRules{'%spellout-numbering:\n0: << [zero;', 'unmatched "["'},
	BadSpelloutRules{'%spellout-numbering:\n0: >>>;', 'unsupported substitution ">>>"'},
	BadSpelloutRules{'%spellout-numbering:\n0: <zero;', 'unexpected "<zero"'},
	BadSpelloutRules{'%spellout-numbering:\n0: =x=;', 'unexpected "=x="'},
	BadSpelloutRules{'%spellout-numbering:\n0: $(ordinal,other{th})$;', 'unsupported plural kind "ordinal"'},
	BadSpelloutRules{'%spellout-numbering:\n0: $(cardinal,one{x})$;', 'no "other" text'},
	BadSpelloutRules{'%spellout-numbering:\n0: $(cardinal,oner{x}other{y})$;', 'unknown plural category "oner"'},
]

fn test_parse_spellout_descriptor() ! {
	mut desc := parse_spellout_descriptor('t', '0')!
	assert desc.kind == .normal && desc.base == 0 && desc.divisor == 1, '0: got ${desc}'
	desc = parse_spellout_descriptor('t', '100')!
	assert desc.base == 100 && desc.divisor == 100, '100: got ${desc}'
	desc = parse_spellout_descriptor('t', '11000/1000')!
	assert desc.base == 11000 && desc.divisor == 1000, '11000/1000: got ${desc}'
	desc = parse_spellout_descriptor('t', '80/20')!
	assert desc.base == 80 && desc.divisor == 20, '80/20: got ${desc}'
	desc = parse_spellout_descriptor('t', '-x')!
	assert desc.kind == .negative, '-x: got ${desc}'
	desc = parse_spellout_descriptor('t', 'x.x')!
	assert desc.kind == .fraction, 'x.x: got ${desc}'
	desc = parse_spellout_descriptor('t', '0.0')!
	assert desc.kind == .fraction, '0.0: got ${desc}'
	desc = parse_spellout_descriptor('t', 'NaN')!
	assert desc.kind == .special, 'NaN: got ${desc}'
}

fn test_descriptor_divisor() {
	cases := [
		[i64(0), i64(10), i64(1)],
		[i64(1), i64(10), i64(1)],
		[i64(9), i64(10), i64(1)],
		[i64(10), i64(10), i64(10)],
		[i64(99), i64(10), i64(10)],
		[i64(100), i64(10), i64(100)],
		[i64(11000), i64(1000), i64(1000)],
		[i64(80), i64(20), i64(20)],
	]
	for c in cases {
		got := descriptor_divisor(c[0], c[1])
		assert got == c[2], '${c[0]}/${c[1]}: expected divisor ${c[2]}, got ${got}'
	}
}

fn test_expand_spellout_rule_splits_an_even_multiple() ! {
	desc := SpelloutDescriptor{
		kind:    .normal
		base:    100
		divisor: 100
	}
	rules := expand_spellout_rule('t', desc, '<< hundred[ >>]')!
	assert rules.len == 2, 'expected two rules, got ${rules.len}'
	assert rules[0].base == 100 && rules[0].body == '<< hundred', 'without the tail: got ${rules[0]}'
	assert rules[1].base == 101 && rules[1].body == '<< hundred >>', 'with the tail: got ${rules[1]}'
}

fn test_expand_spellout_rule_keeps_an_odd_base() ! {
	desc := SpelloutDescriptor{
		kind:    .normal
		base:    101
		divisor: 100
	}
	rules := expand_spellout_rule('t', desc, '<< hundred[ >>]')!
	assert rules.len == 1, 'expected one rule, got ${rules.len}'
	assert rules[0].base == 101 && rules[0].body == '<< hundred >>', 'got ${rules[0]}'
}

fn test_expand_spellout_rule_uses_the_or_else_text() ! {
	desc := SpelloutDescriptor{
		kind:    .normal
		base:    100
		divisor: 100
	}
	rules := expand_spellout_rule('t', desc, "a[ ' and| ]b")!
	assert rules.len == 2, 'expected two rules, got ${rules.len}'
	assert rules[0].body == 'a b', 'without the tail: got "${rules[0].body}"'
	assert rules[1].body == "a ' andb", 'with the tail: got "${rules[1].body}"'
}

fn test_expand_spellout_rule_keeps_the_negative_body() ! {
	desc := SpelloutDescriptor{
		kind: .negative
	}
	rules := expand_spellout_rule('t', desc, 'minus >>')!
	assert rules.len == 1 && rules[0].base < 0, 'negative: got ${rules}'
	assert rules[0].body == 'minus >>', 'negative: got "${rules[0].body}"'
}

fn test_tokenize_spellout_body() ! {
	mut tokens := tokenize_spellout_body('t', 'one hundred [and ]twenty-one')!
	assert tokens.len == 1, 'text only: got ${tokens}'
	assert tokens[0].kind == .text && tokens[0].text == 'one hundred [and ]twenty-one', 'text only: got ${tokens[0]}'

	tokens = tokenize_spellout_body('t', '<%cardinal< hundred[ >>]')!
	assert tokens.len == 4, 'mixed: got ${tokens}'
	assert tokens[0].kind == .substitution && tokens[0].value == .quotient, 'mixed: got ${tokens[0]}'
	assert tokens[0].ruleset == '%cardinal', 'mixed: got ruleset "${tokens[0].ruleset}"'
	assert tokens[1].text == ' hundred[ ', 'mixed: got text "${tokens[1].text}"'
	assert tokens[2].value == .remainder && tokens[2].ruleset == '', 'mixed: got ${tokens[2]}'
	assert tokens[3].text == ']', 'mixed: got text "${tokens[3].text}"'

	tokens = tokenize_spellout_body('t', '=#,##0= and >> and <<')!
	assert tokens.len == 5, 'patterns: got ${tokens}'
	assert tokens[0].kind == .decimal, 'patterns: got ${tokens[0]}'
	assert tokens[2].value == .remainder, 'patterns: got ${tokens[2]}'
	assert tokens[4].value == .quotient, 'patterns: got ${tokens[4]}'
}

fn test_tokenize_spellout_body_plural() ! {
	tokens := tokenize_spellout_body('t', '$(cardinal,one{тысяча}few{тысячи}other{тысяч})$')!
	assert tokens.len == 1, 'plural: got ${tokens}'
	token := tokens[0]
	assert token.kind == .plural, 'plural: got ${token.kind}'
	expected := [CategoryText{'one', 'тысяча'}, CategoryText{'few', 'тысячи'},
		CategoryText{'other', 'тысяч'}]
	assert token.categories == expected, 'plural: expected ${expected}, got ${token.categories}'
}

fn test_parse_spellout_rules_keeps_the_reachable_rulesets() ! {
	text := '%spellout-numbering:
0: =%cardinal=;
%cardinal:
-x: minus >>;
0: zero;
100: << hundred[ >>];
x.x: punkt >>;
%unused:
0: nope;
'
	got := parse_spellout_rules('en', text)!
	assert got.tag == 'en', 'expected tag "en", got "${got.tag}"'
	assert got.rulesets.len == 2, 'expected two reachable rulesets, got ${got.rulesets}'
	assert got.rulesets[0].name == '%spellout-numbering', 'expected the entry first, got ${got.rulesets[0].name}'
	assert got.rulesets[1].name == '%cardinal', 'expected the redirect second, got ${got.rulesets[1].name}'
	cardinal := got.rulesets[1]
	assert cardinal.negative.len == 2, 'expected a negative rule, got ${cardinal.negative}'
	assert cardinal.rules.len == 3, 'expected the zero rule and the split hundred rules, got ${cardinal.rules.len}'
	assert cardinal.rules[1].base == 100 && cardinal.rules[2].base == 101, 'expected the split rules, got ${cardinal.rules}'
}

fn test_parse_spellout_rules_rejects_bad_input() {
	for c in bad_spellout_rules {
		if c.expected == '' {
			continue
		}
		parse_spellout_rules('en', c.input) or {
			assert err.msg().contains(c.expected), "'${c.input}': expected an error containing '${c.expected}', got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error, got rules"
	}
}

// cldr_fixture is the pinned CLDR input this test file reads. It is repeated in
// every file because `v test` compiles each _test.v as its own program.
fn cldr_fixture() string {
	return os.join_path(@VMODROOT, 'intlgen', 'testdata', 'cldr')
}

fn test_read_spellout_data() ! {
	tags := read_locale_tags(cldr_fixture())!
	all := read_spellout_data(cldr_fixture(), tags)!
	assert all.len == tags.len, 'expected ${tags.len} locales, got ${all.len}'
	mut ruleset_counts := map[string]int{}
	mut rule_counts := map[string]int{}
	for data in all {
		mut rules := 0
		for ruleset in data.rulesets {
			rules += ruleset.rules.len
			if ruleset.negative.len > 0 {
				rules++
			}
		}
		ruleset_counts[data.tag] = data.rulesets.len
		rule_counts[data.tag] = rules
	}
	expected_rulesets := {
		'en': 2
	}
	expected_rules := {
		'en': 52
	}
	assert ruleset_counts == expected_rulesets, 'expected the ruleset counts ${expected_rulesets}, got ${ruleset_counts}'
	assert rule_counts == expected_rules, 'expected the rule counts ${expected_rules}, got ${rule_counts}'
}

fn test_read_spellout_data_without_a_file() ! {
	all := read_spellout_data(os.join_path(os.temp_dir(), 'intlgen_spellout_missing'), ['en'])!
	assert all.len == 1, 'expected one locale, got ${all.len}'
	assert all[0].tag == 'en', 'expected tag "en", got "${all[0].tag}"'
	assert all[0].rulesets.len == 0, 'expected no rulesets, got ${all[0].rulesets}'
}

fn test_render_spellout() {
	assert render_spellout(SpelloutData{
		tag: 'de'
	}) == 'intl.SpelloutRules{}', 'empty: expected the zero value, got ${render_spellout(SpelloutData{
		tag: 'de'
	})}'
	literal := render_spellout(SpelloutData{
		tag:      'en'
		rulesets: [SpelloutRulesetData{
			name:     '%spellout-numbering'
			negative: [SpelloutTokenData{
				kind: .text
				text: 'minus '
			}]
			rules:    [SpelloutRuleData{
				base:    0
				divisor: 1
				tokens:  [SpelloutTokenData{
					kind: .text
					text: 'zero'
				}]
			}]
		}]
	})
	expected := "intl.SpelloutRules{\n\t\t\tentry:    '%spellout-numbering'\n\t\t\trulesets: {\n\t\t\t\t'%spellout-numbering': intl.SpelloutRuleset{\n\t\t\t\t\tnegative: [\n\t\t\t\t\t\tintl.SpelloutToken{ kind: .text, text: 'minus ' },\n\t\t\t\t\t]\n\t\t\t\t\trules:    [\n\t\t\t\t\t\tintl.SpelloutRule{\n\t\t\t\t\t\t\tbase:    0\n\t\t\t\t\t\t\tdivisor: 1\n\t\t\t\t\t\t\ttokens:  [\n\t\t\t\t\t\t\t\tintl.SpelloutToken{ kind: .text, text: 'zero' },\n\t\t\t\t\t\t\t]\n\t\t\t\t\t\t},\n\t\t\t\t\t]\n\t\t\t\t}\n\t\t\t}\n\t\t}"
	assert literal == expected, 'literal: expected ${expected}, got ${literal}'
}
