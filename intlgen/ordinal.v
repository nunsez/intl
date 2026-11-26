module intlgen

import os

// rbnf_dir is the vendored CLDR RBNF data, laid out as in the upstream
// repository.
const rbnf_dir = 'cldr-rbnf'

// ordinal_ruleset is the RBNF ruleset the generated ordinal affixes come from.
const ordinal_ruleset = '%digits-ordinal'

// ordinal_rules_suffix is the file name suffix of one locale's ordinal rules.
const ordinal_rules_suffix = '-OrdinalRules.txt'

// ordinal_gendered_forms are the CLDR `%digits-ordinal-*` variants the runtime
// can ask for, in the order the generated file lists them. Other CLDR variants
// (plural, oblique, the grammatical cases) have no consumer in the public API.
const ordinal_gendered_forms = ['masculine', 'feminine', 'neuter']

// ordinal_default_form is the key of the `%digits-ordinal` ruleset itself.
const ordinal_default_form = 'default'

// OrdinalSuffix is one plural-category suffix of a locale's ordinal format.
struct OrdinalSuffix {
	category string
	suffix   string
}

// OrdinalFormData is one parsed ruleset: its runtime key and its affixes.
struct OrdinalFormData {
	name     string
	prefix   string
	suffix   string
	suffixes []OrdinalSuffix // in CLDR category order; empty means use suffix
}

// OrdinalData is the generated ordinal forms of one locale. A locale with no
// RBNF file has no forms, so it prints the plain number like the root locale.
struct OrdinalData {
	tag   string
	forms []OrdinalFormData // the default form first
}

// read_ordinal_data parses the ordinal rulesets of every requested locale. CLDR
// omits the file for locales whose ordinal is the bare number, so a missing file
// is an empty format rather than an error.
fn read_ordinal_data(root string, locales []string) ![]OrdinalData {
	mut all := []OrdinalData{cap: locales.len}
	for tag in locales {
		path := os.join_path(root, vendor_dir, rbnf_dir, 'rbnf', '${tag}${ordinal_rules_suffix}')
		if !os.exists(path) {
			all << OrdinalData{
				tag: tag
			}
			continue
		}
		text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
		all << parse_ordinal_rules(tag, text)!
	}
	return all
}

// parse_ordinal_rules parses the ordinal rulesets of one RBNF file: the
// `%digits-ordinal` default plus every gendered variant the runtime can ask for.
fn parse_ordinal_rules(tag string, text string) !OrdinalData {
	rulesets := parse_rbnf_rulesets(tag, text)!
	mut forms := []OrdinalFormData{cap: ordinal_gendered_forms.len + 1}
	forms << parse_ordinal_form(tag, rulesets, ordinal_ruleset, ordinal_default_form)!
	for name in ordinal_gendered_forms {
		ruleset := '${ordinal_ruleset}-${name}'
		if ruleset !in rulesets {
			continue
		}
		forms << parse_ordinal_form(tag, rulesets, ruleset, name)!
	}
	return OrdinalData{
		tag:   tag
		forms: forms
	}
}

// parse_ordinal_form parses one ruleset, following at most one redirect. name is
// the key the runtime asks for, which is not always the ruleset name.
fn parse_ordinal_form(tag string, rulesets map[string]map[string]string, ruleset string, name string) !OrdinalFormData {
	mut body := ordinal_rule_body(tag, rulesets, ruleset)!
	if redirect := redirect_target(body) {
		body = ordinal_rule_body(tag, rulesets, redirect)!
		if _ := redirect_target(body) {
			return error('ordinal rules for "${tag}": ${ruleset} redirects more than once')
		}
	}
	return parse_ordinal_rule(tag, name, body)!
}

// parse_rbnf_rulesets splits an RBNF file into ruleset name to rule key to rule
// body. Comments and blank lines are skipped; every other line must belong to a
// ruleset and end with the rule terminator.
fn parse_rbnf_rulesets(tag string, text string) !map[string]map[string]string {
	where := 'ordinal rules for "${tag}"'
	mut rulesets := map[string]map[string]string{}
	mut current := ''
	mut line_number := 0
	for raw in text.split_into_lines() {
		line_number++
		line := raw.trim_space()
		if line == '' || line.starts_with('#') {
			continue
		}
		if line.starts_with('%') {
			if !line.ends_with(':') {
				return error('${where}: line ${line_number}: malformed ruleset header "${line}"')
			}
			current = line.all_before(':').trim_space()
			if current in rulesets {
				return error('${where}: line ${line_number}: duplicate ruleset "${current}"')
			}
			rulesets[current] = map[string]string{}
			continue
		}
		if current == '' {
			return error('${where}: line ${line_number}: rule outside a ruleset')
		}
		key := line.all_before(':').trim_space()
		body := line.all_after(':').trim_space()
		if !body.ends_with(';') {
			return error('${where}: line ${line_number}: rule "${line}" does not end with ";"')
		}
		rulesets[current][key] = body[..body.len - 1].trim_space()
	}
	return rulesets
}

// ordinal_rule_body returns the `0` rule of one ruleset.
fn ordinal_rule_body(tag string, rulesets map[string]map[string]string, name string) !string {
	rules := (rulesets[name] or {
		return error('ordinal rules for "${tag}": missing ruleset "${name}"')
	}).clone()
	return rules['0'] or {
		return error('ordinal rules for "${tag}": ruleset "${name}" has no "0" rule')
	}
}

// redirect_target returns the ruleset a rule body redirects to, if it is a
// redirect such as `=%digits-ordinal-masculine=`.
fn redirect_target(body string) ?string {
	if body.len < 3 || !body.starts_with('=') || !body.ends_with('=') {
		return none
	}
	inner := body[1..body.len - 1]
	if !inner.starts_with('%') {
		return none
	}
	return inner
}

// parse_ordinal_rule parses the `0` rule of a digits-ordinal ruleset: a digit
// pattern between a literal prefix and a literal or plural-category suffix.
fn parse_ordinal_rule(tag string, name string, body string) !OrdinalFormData {
	where := 'ordinal rules for "${tag}"'
	open := body.index('=') or {
		return error('${where}: expected a digit pattern in "${body}"')
	}
	close := body.index_after('=', open + 1) or {
		return error('${where}: unterminated digit pattern in "${body}"')
	}
	digits := body[open + 1..close]
	if !is_digit_pattern(digits) {
		return error('${where}: unsupported digit pattern "${digits}"')
	}
	prefix := body[..open]
	suffix := body[close + 1..]
	if prefix.contains('$(') {
		return error('${where}: unsupported expression in the ordinal prefix "${prefix}"')
	}
	start := suffix.index('$(') or {
		return OrdinalFormData{
			name:   name
			prefix: prefix
			suffix: suffix
		}
	}
	if start != 0 || !suffix.ends_with(')$') {
		return error('${where}: unsupported text around the ordinal suffix expression "${suffix}"')
	}
	suffixes := parse_ordinal_suffixes(tag, suffix['$('.len..suffix.len - 2])!
	return OrdinalFormData{
		name:     name
		prefix:   prefix
		suffixes: suffixes
	}
}

// is_digit_pattern reports whether s is the `#,##0` family of digit patterns
// the runtime's decimal formatter understands.
fn is_digit_pattern(s string) bool {
	if s.len < 2 || s[0] != `#` || s[s.len - 1] != `0` {
		return false
	}
	for i in 1 .. s.len - 1 {
		if s[i] != `#` && s[i] != `,` && s[i] != `0` {
			return false
		}
	}
	return true
}

// parse_ordinal_suffixes parses the inside of `$(ordinal,one{st}other{th})$`
// into the per-category suffixes in CLDR category order.
fn parse_ordinal_suffixes(tag string, inner string) ![]OrdinalSuffix {
	where := 'ordinal rules for "${tag}"'
	if !inner.starts_with('ordinal,') {
		return error('${where}: expected an ordinal expression, got "$(${inner})$"')
	}
	mut body := inner['ordinal,'.len..]
	mut found := map[string]string{}
	for body != '' {
		open := body.index('{') or {
			return error('${where}: malformed ordinal expression near "${body}"')
		}
		category := body[..open].trim_space()
		if category !in plural_categories {
			return error('${where}: unknown plural category "${category}"')
		}
		if category in found {
			return error('${where}: duplicate plural category "${category}"')
		}
		close := body.index('}') or {
			return error('${where}: unterminated suffix for category "${category}"')
		}
		found[category] = body[open + 1..close]
		body = body[close + 1..]
	}
	if 'other' !in found {
		return error('${where}: the ordinal expression has no "other" suffix')
	}
	mut suffixes := []OrdinalSuffix{cap: found.len}
	for category in plural_categories {
		if value := found[category] {
			suffixes << OrdinalSuffix{
				category: category
				suffix:   value
			}
		}
	}
	return suffixes
}
