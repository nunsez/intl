module intlgen

import json2
import os

// ordinal_rule_locales are the generated locales CLDR ships an ordinal rules
// file for. de and pl have none, so they fall back to the root ruleset.
const ordinal_rule_locales = ['ar', 'en', 'es', 'fr', 'hi', 'ja', 'ko', 'pt', 'ru', 'zh']

// BadOrdinalRules is one RBNF input with the error it must produce.
struct BadOrdinalRules {
	input    string
	expected string
}

const bad_ordinal_rules = [
	BadOrdinalRules{'%other:\n0: =#,##0=;', 'missing ruleset "%digits-ordinal"'},
	BadOrdinalRules{'%digits-ordinal:\n-x: −>>;', 'has no "0" rule'},
	BadOrdinalRules{'%digits-ordinal:\n0: =%a=;\n%a:\n0: =%b=;\n%b:\n0: =#,##0=;', 'redirects more than once'},
	BadOrdinalRules{'%digits-ordinal:\n0: =#,##0.0=;', 'unsupported digit pattern'},
	BadOrdinalRules{'%digits-ordinal:\n0: $(foo,other{x})$=#,##0=;', 'unsupported expression in the ordinal prefix'},
	BadOrdinalRules{'%digits-ordinal:\n0: =#,##0=x$(ordinal,other{th})$;', 'unsupported text around the ordinal suffix expression'},
	BadOrdinalRules{'%digits-ordinal:\n0: =#,##0=$(foo,other{th})$;', 'expected an ordinal expression'},
	BadOrdinalRules{'%digits-ordinal:\n0: =#,##0=$(ordinal,oner{st}other{th})$;', 'unknown plural category "oner"'},
	BadOrdinalRules{'%digits-ordinal:\n0: =#,##0=$(ordinal,one{st})$;', 'no "other" suffix'},
	BadOrdinalRules{'%digits-ordinal:\n0: =#,##0=$(ordinal,one{st}one{nd}other{th})$;', 'duplicate plural category "one"'},
	BadOrdinalRules{'%digits-ordinal\n0: =#,##0=;', 'malformed ruleset header'},
	BadOrdinalRules{'0: =#,##0=;', 'rule outside a ruleset'},
	BadOrdinalRules{'%digits-ordinal:\n0: =#,##0=', 'does not end with ";"'},
	BadOrdinalRules{'%digits-ordinal:\n0: =#,##0=$(ordinal,one{st)$;', 'unterminated suffix for category "one"'},
]

fn test_parse_ordinal_rules_plural_suffix() ! {
	text := '%digits-ordinal:\n-x: −>>;\n0: =#,##0=$(ordinal,one{st}two{nd}few{rd}other{th})$;\n'
	got := parse_ordinal_rules('en', text)!
	assert got.tag == 'en', 'en: expected tag "en", got "${got.tag}"'
	assert got.prefix == '', 'en: expected no prefix, got "${got.prefix}"'
	assert got.suffix == '', 'en: expected no literal suffix, got "${got.suffix}"'
	expected := [OrdinalSuffix{'one', 'st'}, OrdinalSuffix{'two', 'nd'}, OrdinalSuffix{'few', 'rd'},
		OrdinalSuffix{'other', 'th'}]
	assert got.suffixes == expected, 'en: expected ${expected}, got ${got.suffixes}'
}

fn test_parse_ordinal_rules_literal_suffix() ! {
	got := parse_ordinal_rules('es', '%digits-ordinal:\n0: =#,##0=.º;\n')!
	assert got.suffix == '.º', 'es: expected the literal suffix ".º", got "${got.suffix}"'
	assert got.suffixes.len == 0, 'es: expected no category suffixes, got ${got.suffixes}'
}

fn test_parse_ordinal_rules_prefix() ! {
	got := parse_ordinal_rules('ja', '%digits-ordinal:\n0: 第=#,##0=;\n')!
	assert got.prefix == '第', 'ja: expected the prefix "第", got "${got.prefix}"'
	assert got.suffix == '', 'ja: expected no suffix, got "${got.suffix}"'
}

fn test_parse_ordinal_rules_follows_one_redirect() ! {
	text := '%digits-ordinal-masculine:\n-x: −>>;\n0: =#,##0=.º;\n' +
		'%digits-ordinal:\n0: =%digits-ordinal-masculine=;\n'
	got := parse_ordinal_rules('es', text)!
	assert got.suffix == '.º', 'es redirect: expected the redirected suffix ".º", got "${got.suffix}"'
}

fn test_parse_ordinal_rules_without_affixes() ! {
	got := parse_ordinal_rules('ru', '%digits-ordinal:\n-x: −>>;\n0: =#,##0=;\n')!
	assert got.prefix == '' && got.suffix == '' && got.suffixes.len == 0, 'ru: expected the root format, got ${got}'
}

@[assert_continues]
fn test_parse_ordinal_rules_rejects_bad_input() {
	for c in bad_ordinal_rules {
		parse_ordinal_rules('xx', c.input) or {
			assert err.msg().contains(c.expected), "'${c.input}': expected an error containing '${c.expected}', got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error, got a format"
	}
}

fn test_ordinal_rule_files_are_pinned() {
	for tag in generated_locales {
		path := os.join_path(@VMODROOT, vendor_dir, rbnf_dir, 'rbnf', '${tag}${ordinal_rules_suffix}')
		assert os.exists(path) == (tag in ordinal_rule_locales), '${tag}: expected the rules file to exist only for ${ordinal_rule_locales}, got ${os.exists(path)}'
	}
}

fn test_read_ordinal_data_is_pinned() ! {
	all := read_ordinal_data(@VMODROOT, generated_locales)!
	assert all.len == generated_locales.len, 'read_ordinal_data: expected ${generated_locales.len} entries, got ${all.len}'
	mut by_tag := map[string]OrdinalData{}
	for data in all {
		by_tag[data.tag] = data
	}
	en := by_tag['en']
	expected_en := [OrdinalSuffix{'one', 'st'}, OrdinalSuffix{'two', 'nd'}, OrdinalSuffix{'few', 'rd'},
		OrdinalSuffix{'other', 'th'}]
	assert en.suffixes == expected_en, 'en: expected ${expected_en}, got ${en.suffixes}'
	assert by_tag['es'].suffix == '.º', 'es: expected ".º", got "${by_tag['es'].suffix}"'
	assert by_tag['fr'].suffixes == [OrdinalSuffix{'one', 'er'}, OrdinalSuffix{'other', 'e'}], 'fr: got ${by_tag['fr'].suffixes}'
	assert by_tag['hi'].suffixes.len == 5, 'hi: expected 5 suffixes, got ${by_tag['hi'].suffixes.len}'
	assert by_tag['ja'].prefix == '第', 'ja: expected "第", got "${by_tag['ja'].prefix}"'
	assert by_tag['ko'].suffix == '번째', 'ko: expected "번째", got "${by_tag['ko'].suffix}"'
	assert by_tag['pt'].suffix == 'º', 'pt: expected "º", got "${by_tag['pt'].suffix}"'
	assert by_tag['zh'].prefix == '第', 'zh: expected "第", got "${by_tag['zh'].prefix}"'
	for tag in ['ar', 'de', 'pl', 'ru'] {
		data := by_tag[tag]
		assert data.prefix == '' && data.suffix == '' && data.suffixes.len == 0, '${tag}: expected the root format, got ${data}'
	}
}

fn test_vendored_rbnf_version_is_pinned() ! {
	version := read_cldr_version(@VMODROOT)!
	path := os.join_path(@VMODROOT, vendor_dir, rbnf_dir, 'package.json')
	pkg := json2.decode[CldrPackage](os.read_file(path)!)!
	assert pkg.version == version, '${path}: expected version ${version}, got ${pkg.version}'
	assert pkg.cldr_version == version.all_before('.'), '${path}: expected CLDR ${version.all_before('.')}, got ${pkg.cldr_version}'
}

fn test_render_ordinal() {
	assert render_ordinal(OrdinalData{
		tag: 'de'
	}) == 'intl.OrdinalFormat{}', 'empty: expected the zero value, got ${render_ordinal(OrdinalData{ tag: 'de' })}'
	literal := render_ordinal(OrdinalData{
		tag:    'ja'
		prefix: '第'
	})
	expected_literal := "intl.OrdinalFormat{\n\t\t\tprefix: '第'\n\t\t}"
	assert literal == expected_literal, 'literal: expected ${expected_literal}, got ${literal}'
	plural := render_ordinal(OrdinalData{
		tag:      'en'
		suffixes: [OrdinalSuffix{'one', 'st'}, OrdinalSuffix{'other', 'th'}]
	})
	expected_plural := "intl.OrdinalFormat{\n\t\t\tsuffixes: {\n\t\t\t\t'one':   'st'\n\t\t\t\t'other': 'th'\n\t\t\t}\n\t\t}"
	assert plural == expected_plural, 'plural: expected ${expected_plural}, got ${plural}'
}
