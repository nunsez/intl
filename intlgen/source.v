module intlgen

import json2
import os

// CldrPackage is the part of a CLDR `package.json` the generator reads.
struct CldrPackage {
	version      string
	cldr_version string @[json: 'cldrVersion']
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

// PluralsFile is the root of a CLDR `plurals.json`.
struct PluralsFile {
	supplemental PluralsSupplemental
}

// OrdinalsSupplemental is the part of `ordinals.json` the generator reads.
struct OrdinalsSupplemental {
	ordinal map[string]PluralRuleTexts @[json: 'plurals-type-ordinal']
}

// OrdinalsFile is the root of a CLDR `ordinals.json`.
struct OrdinalsFile {
	supplemental OrdinalsSupplemental
}

// LocaleRules is the parsed plural rules of one locale, in CLDR category order:
// the cardinal family and the ordinal one.
struct LocaleRules {
	tag           string
	rules         []PluralRule
	ordinal_rules []PluralRule
}

// read_cldr_version returns the CLDR data version of the input directory, such
// as `49.0.0`.
fn read_cldr_version(data_dir string) !string {
	path := os.join_path(data_dir, 'cldr-core', 'package.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	pkg := json2.decode[CldrPackage](text) or { return error('cannot decode ${path}: ${err}') }
	if !is_data_version(pkg.version) {
		return error('${path}: unexpected CLDR version "${pkg.version}"')
	}
	return pkg.version
}

// read_plural_rules parses the cardinal and ordinal rules of every requested
// locale from the input `plurals.json` and `ordinals.json`. CLDR keys the rules
// by language for most regional locales, so a tag without an exact entry falls
// back to its language (`en-GB` -> `en`, `zh-Hant` -> `zh`). A locale missing
// from the cardinal data even after that fallback is an error, not an empty rule
// set: a silent fallback would ship a locale that never selects a category.
// Ordinal data is optional per locale — CLDR omits the ones whose only category
// is `other` — so a missing ordinal entry means no ordinal rules.
fn read_plural_rules(data_dir string, locales []string) ![]LocaleRules {
	cardinal_path := os.join_path(data_dir, 'cldr-core', 'supplemental', 'plurals.json')
	cardinal_text := os.read_file(cardinal_path) or {
		return error('cannot read ${cardinal_path}: ${err}')
	}
	cardinal := json2.decode[PluralsFile](cardinal_text) or {
		return error('cannot decode ${cardinal_path}: ${err}')
	}
	ordinal_path := os.join_path(data_dir, 'cldr-core', 'supplemental', 'ordinals.json')
	ordinal_text := os.read_file(ordinal_path) or {
		return error('cannot read ${ordinal_path}: ${err}')
	}
	ordinal := json2.decode[OrdinalsFile](ordinal_text) or {
		return error('cannot decode ${ordinal_path}: ${err}')
	}
	mut all := []LocaleRules{cap: locales.len}
	for tag in locales {
		texts := plural_texts_for(cardinal.supplemental.cardinal, tag) or {
			return error('${cardinal_path}: no cardinal plural rules for "${tag}"')
		}
		mut ordinal_rules := []PluralRule{}
		if ordinal_texts := plural_texts_for(ordinal.supplemental.ordinal, tag) {
			ordinal_rules = parse_locale_rules(tag, ordinal_texts)!
		}
		all << LocaleRules{
			tag:           tag
			rules:         parse_locale_rules(tag, texts)!
			ordinal_rules: ordinal_rules
		}
	}
	return all
}

// plural_texts_for returns the rule texts of tag, falling back to the
// progressively less specific tag when CLDR keys the rules by language. The
// lookup tries the exact tag, then drops the last subtag until only the language
// remains.
fn plural_texts_for(rules map[string]PluralRuleTexts, tag string) ?PluralRuleTexts {
	if texts := rules[tag] {
		return texts
	}
	mut key := tag
	for {
		index := key.last_index_u8(`-`)
		if index < 0 {
			break
		}
		key = key[..index]
		if texts := rules[key] {
			return texts
		}
	}
	return none
}

// required_data_dirs are the CLDR packages every generated locale reads, so a
// locale missing from any of them cannot be generated at all.
const required_data_dirs = [numbers_dir, dates_dir, misc_dir]

// read_locale_tags returns the locales the input directory covers, in sorted
// order: the intersection of the packages a generated locale needs. It is the set
// `--locales` validates against, so downloading the data is the only way to add a
// locale, and a tag the CLI accepts always has data to generate.
fn read_locale_tags(data_dir string) ![]string {
	mut common := []string{}
	for i, dir in required_data_dirs {
		path := os.join_path(data_dir, dir, 'main')
		entries := os.ls(path) or { return error('cannot list ${path}: ${err}') }
		if i == 0 {
			common = entries.clone()
			continue
		}
		common = common.filter(it in entries)
	}
	common.sort()
	return common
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
