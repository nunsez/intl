module intlgen

import json2
import os

// vendor_dir is the vendored CLDR JSON, laid out as in the upstream repository.
const vendor_dir = 'vendor/cldr-json'

// CldrPackage is the part of a vendored `package.json` the generator reads.
struct CldrPackage {
	version string
}

// PluralRuleTexts is the raw CLDR rule text of one locale, one field per
// category; a category the locale does not use stays empty.
struct PluralRuleTexts {
	zero  string @[json: 'pluralRule-count-zero']
	one   string @[json: 'pluralRule-count-one']
	two   string @[json: 'pluralRule-count-two']
	few   string @[json: 'pluralRule-count-few']
	many  string @[json: 'pluralRule-count-many']
	other string @[json: 'pluralRule-count-other']
}

// by_category returns the rule text of one category.
fn (t PluralRuleTexts) by_category(category string) string {
	return match category {
		'zero' { t.zero }
		'one' { t.one }
		'two' { t.two }
		'few' { t.few }
		'many' { t.many }
		'other' { t.other }
		else { '' }
	}
}

// PluralsSupplemental is the part of `plurals.json` the generator reads.
struct PluralsSupplemental {
	cardinal map[string]PluralRuleTexts @[json: 'plurals-type-cardinal']
}

// PluralsFile is the root of a vendored `plurals.json`.
struct PluralsFile {
	supplemental PluralsSupplemental
}

// LocaleRules is the parsed cardinal rules of one locale, in CLDR category order.
struct LocaleRules {
	tag   string
	rules []PluralRule
}

// read_cldr_version returns the CLDR data version of the vendored JSON, such
// as `49.0.0`.
fn read_cldr_version(root string) !string {
	path := os.join_path(root, vendor_dir, 'cldr-core', 'package.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	pkg := json2.decode[CldrPackage](text) or { return error('cannot decode ${path}: ${err}') }
	if !is_data_version(pkg.version) {
		return error('${path}: unexpected CLDR version "${pkg.version}"')
	}
	return pkg.version
}

// read_plural_rules parses the cardinal rules of every requested locale from
// the vendored `plurals.json`. A locale missing from the data is an error, not
// an empty rule set: a silent fallback would ship a locale that never selects
// a category.
fn read_plural_rules(root string, locales []string) ![]LocaleRules {
	path := os.join_path(root, vendor_dir, 'cldr-core', 'supplemental', 'plurals.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	data := json2.decode[PluralsFile](text) or { return error('cannot decode ${path}: ${err}') }
	mut all := []LocaleRules{cap: locales.len}
	for tag in locales {
		texts := data.supplemental.cardinal[tag] or {
			return error('${path}: no cardinal plural rules for "${tag}"')
		}
		all << LocaleRules{
			tag:   tag
			rules: parse_locale_rules(tag, texts)!
		}
	}
	return all
}

// is_data_version reports whether `s` looks like a CLDR data version, which is
// three dot-separated numbers, such as `49.0.0`.
fn is_data_version(s string) bool {
	parts := s.split('.')
	if parts.len != 3 {
		return false
	}
	return parts.all(is_digits(it))
}

// is_digits reports whether `s` is one or more ASCII digits.
fn is_digits(s string) bool {
	if s == '' {
		return false
	}
	for i in 0 .. s.len {
		if s[i] < `0` || s[i] > `9` {
			return false
		}
	}
	return true
}
