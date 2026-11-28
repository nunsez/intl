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
	assert got.forms.len == 1, 'en: expected only the default form, got ${got.forms}'
	form := got.forms[0]
	assert form.name == ordinal_default_form, 'en: expected the default form, got "${form.name}"'
	assert form.prefix == '', 'en: expected no prefix, got "${form.prefix}"'
	assert form.suffix == '', 'en: expected no literal suffix, got "${form.suffix}"'
	expected := [OrdinalSuffix{'one', 'st'}, OrdinalSuffix{'two', 'nd'}, OrdinalSuffix{'few', 'rd'},
		OrdinalSuffix{'other', 'th'}]
	assert form.suffixes == expected, 'en: expected ${expected}, got ${form.suffixes}'
}

fn test_parse_ordinal_rules_literal_suffix() ! {
	got := parse_ordinal_rules('es', '%digits-ordinal:\n0: =#,##0=.º;\n')!
	form := got.forms[0]
	assert form.suffix == '.º', 'es: expected the literal suffix ".º", got "${form.suffix}"'
	assert form.suffixes.len == 0, 'es: expected no category suffixes, got ${form.suffixes}'
}

fn test_parse_ordinal_rules_prefix() ! {
	got := parse_ordinal_rules('ja', '%digits-ordinal:\n0: 第=#,##0=;\n')!
	form := got.forms[0]
	assert form.prefix == '第', 'ja: expected the prefix "第", got "${form.prefix}"'
	assert form.suffix == '', 'ja: expected no suffix, got "${form.suffix}"'
}

fn test_parse_ordinal_rules_follows_one_redirect() ! {
	text := '%digits-ordinal-masculine:\n-x: −>>;\n0: =#,##0=.º;\n' +
		'%digits-ordinal:\n0: =%digits-ordinal-masculine=;\n'
	got := parse_ordinal_rules('es', text)!
	assert got.forms.len == 2, 'es redirect: expected the default and the masculine form, got ${got.forms}'
	assert got.forms[0].suffix == '.º', 'es redirect: expected the redirected suffix ".º", got "${got.forms[0].suffix}"'
	assert got.forms[1].name == 'masculine', 'es redirect: expected "masculine", got "${got.forms[1].name}"'
}

fn test_parse_ordinal_rules_gendered_forms() ! {
	text := '%digits-ordinal:\n0: =#,##0=;\n' +
		'%digits-ordinal-masculine:\n0: =#,##0=-й;\n' +
		'%digits-ordinal-feminine:\n0: =#,##0=-я;\n' +
		'%digits-ordinal-neuter:\n0: =#,##0=-е;\n' +
		'%digits-ordinal-plural:\n0: =#,##0=-e;\n' +
		'%digits-ordinal-masculine-genitive:\n0: =#,##0=-го;\n'
	got := parse_ordinal_rules('ru', text)!
	names := got.forms.map(it.name)
	expected := ['default', 'masculine', 'feminine', 'neuter']
	assert names == expected, 'ru: expected the forms ${expected}, got ${names}'
	suffixes := got.forms.map(it.suffix)
	assert suffixes == ['', '-й', '-я', '-е'], 'ru: expected the suffixes ["", "-й", "-я", "-е"], got ${suffixes}'
}

fn test_parse_ordinal_rules_without_affixes() ! {
	got := parse_ordinal_rules('ru', '%digits-ordinal:\n-x: −>>;\n0: =#,##0=;\n')!
	assert got.forms.len == 1, 'ru: expected only the default form, got ${got.forms}'
	form := got.forms[0]
	assert form.prefix == '' && form.suffix == '' && form.suffixes.len == 0, 'ru: expected the root format, got ${form}'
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

fn test_ordinal_rule_files_are_pinned() ! {
	tags := read_locale_tags(@VMODROOT)!
	for tag in tags {
		path := os.join_path(@VMODROOT, vendor_dir, rbnf_dir, 'rbnf', '${tag}${ordinal_rules_suffix}')
		assert os.exists(path) == (tag in ordinal_rule_locales), '${tag}: expected the rules file to exist only for ${ordinal_rule_locales}, got ${os.exists(path)}'
	}
}

fn test_read_ordinal_data_is_pinned() ! {
	tags := read_locale_tags(@VMODROOT)!
	all := read_ordinal_data(@VMODROOT, tags)!
	assert all.len == tags.len, 'read_ordinal_data: expected ${tags.len} entries, got ${all.len}'
	mut by_tag := map[string]OrdinalData{}
	for data in all {
		by_tag[data.tag] = data
	}
	en := by_tag['en'].forms[0]
	expected_en := [OrdinalSuffix{'one', 'st'}, OrdinalSuffix{'two', 'nd'}, OrdinalSuffix{'few', 'rd'},
		OrdinalSuffix{'other', 'th'}]
	assert en.suffixes == expected_en, 'en: expected ${expected_en}, got ${en.suffixes}'
	assert by_tag['es'].forms[0].suffix == '.º', 'es: expected ".º", got "${by_tag['es'].forms[0].suffix}"'
	assert by_tag['fr'].forms[0].suffixes == [OrdinalSuffix{'one', 'er'}, OrdinalSuffix{'other', 'e'}], 'fr: got ${by_tag['fr'].forms[0].suffixes}'
	assert by_tag['hi'].forms[0].suffixes.len == 5, 'hi: expected 5 suffixes, got ${by_tag['hi'].forms[0].suffixes.len}'
	assert by_tag['ja'].forms[0].prefix == '第', 'ja: expected "第", got "${by_tag['ja'].forms[0].prefix}"'
	assert by_tag['ko'].forms[0].suffix == '번째', 'ko: expected "번째", got "${by_tag['ko'].forms[0].suffix}"'
	assert by_tag['pt'].forms[0].suffix == 'º', 'pt: expected "º", got "${by_tag['pt'].forms[0].suffix}"'
	assert by_tag['zh'].forms[0].prefix == '第', 'zh: expected "第", got "${by_tag['zh'].forms[0].prefix}"'
	for tag in ['ar'] {
		assert by_tag[tag].forms.len == 1, '${tag}: expected only the default form, got ${by_tag[tag].forms}'
		form := by_tag[tag].forms[0]
		assert form.prefix == '' && form.suffix == '' && form.suffixes.len == 0, '${tag}: expected the root format, got ${form}'
	}
	assert by_tag['ru'].forms[0].suffix == '', 'ru: expected the affix-free default form, got "${by_tag['ru'].forms[0].suffix}"'
	// de and pl ship no RBNF file at all, so they have no form to look up.
	for tag in ['de', 'pl'] {
		assert by_tag[tag].forms.len == 0, '${tag}: expected no forms, got ${by_tag[tag].forms}'
	}
	// Only the locales whose RBNF file carries a gendered ruleset have one.
	mut gendered := map[string][]string{}
	for data in all {
		if data.forms.len > 1 {
			gendered[data.tag] = data.forms[1..].map(it.name)
		}
	}
	expected_gendered := {
		'es': ['masculine', 'feminine']
		'fr': ['masculine', 'feminine']
		'hi': ['masculine', 'feminine']
		'pt': ['masculine', 'feminine']
		'ru': ['masculine', 'feminine', 'neuter']
	}
	assert gendered == expected_gendered, 'expected the gendered forms ${expected_gendered}, got ${gendered}'
	assert by_tag['ru'].forms[3].suffix == '-е', 'ru neuter: expected "-е", got "${by_tag['ru'].forms[3].suffix}"'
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
		tag:   'ja'
		forms: [OrdinalFormData{
			name:   'default'
			prefix: '第'
		}]
	})
	expected_literal := "intl.OrdinalFormat{\n\t\t\tforms: {\n\t\t\t\t'default': intl.OrdinalForm{\n\t\t\t\t\tprefix: '第'\n\t\t\t\t}\n\t\t\t}\n\t\t}"
	assert literal == expected_literal, 'literal: expected ${expected_literal}, got ${literal}'
	plural := render_ordinal(OrdinalData{
		tag:   'en'
		forms: [OrdinalFormData{
			name:     'default'
			suffixes: [OrdinalSuffix{'one', 'st'}, OrdinalSuffix{'other', 'th'}]
		}]
	})
	expected_plural := "intl.OrdinalFormat{\n\t\t\tforms: {\n\t\t\t\t'default': intl.OrdinalForm{\n\t\t\t\t\tsuffixes: {\n\t\t\t\t\t\t'one':   'st'\n\t\t\t\t\t\t'other': 'th'\n\t\t\t\t\t}\n\t\t\t\t}\n\t\t\t}\n\t\t}"
	assert plural == expected_plural, 'plural: expected ${expected_plural}, got ${plural}'
}

fn test_render_ordinal_gendered() {
	got := render_ordinal(OrdinalData{
		tag:   'ru'
		forms: [OrdinalFormData{
			name: 'default'
		}, OrdinalFormData{
			name:   'masculine'
			suffix: '-й'
		}, OrdinalFormData{
			name:   'feminine'
			suffix: '-я'
		}]
	})
	expected := "intl.OrdinalFormat{\n\t\t\tforms: {\n\t\t\t\t'default':   intl.OrdinalForm{}\n\t\t\t\t'masculine': intl.OrdinalForm{\n\t\t\t\t\tsuffix: '-й'\n\t\t\t\t}\n\t\t\t\t'feminine':  intl.OrdinalForm{\n\t\t\t\t\tsuffix: '-я'\n\t\t\t\t}\n\t\t\t}\n\t\t}"
	assert got == expected, 'gendered: expected ${expected}, got ${got}'
}
