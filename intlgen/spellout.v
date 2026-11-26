module intlgen

import os

// spellout_rules_suffix is the file name suffix of one locale's spellout rules.
const spellout_rules_suffix = '-SpelloutRules.txt'

// spellout_entry is the public ruleset the runtime starts from. Every other
// ruleset is emitted only because this one can reach it.
const spellout_entry = '%spellout-numbering'

// SpelloutTokenKind is what a piece of a rule body produces.
enum SpelloutTokenKind {
	text
	substitution
	plural
	decimal
}

// SpelloutValueKind is which part of the number a substitution formats.
enum SpelloutValueKind {
	number
	quotient
	remainder
}

// CategoryText is one plural category and the text it selects.
struct CategoryText {
	category string
	text     string
}

// SpelloutTokenData is one piece of a parsed rule body.
struct SpelloutTokenData {
	kind       SpelloutTokenKind
	text       string            // .text
	value      SpelloutValueKind // .substitution
	ruleset    string            // .substitution: '' means the containing ruleset
	categories []CategoryText    // .plural, in CLDR category order
}

// SpelloutRuleData is one selectable rule: the base value and divisor that pick
// it and the tokens it renders.
struct SpelloutRuleData {
	base    i64
	divisor i64
	tokens  []SpelloutTokenData
}

// SpelloutRulesetData is one ruleset: the negative-number rule and the base-value
// rules in the order they are tried.
struct SpelloutRulesetData {
	name     string
	negative []SpelloutTokenData
	rules    []SpelloutRuleData
}

// SpelloutData is the generated spellout data of one locale.
struct SpelloutData {
	tag      string
	rulesets []SpelloutRulesetData // only the entry ruleset and what it reaches
}

// SpelloutRuleKind is the class of a rule descriptor.
enum SpelloutRuleKind {
	normal
	negative
	fraction
	special
}

// SpelloutDescriptor is a parsed rule descriptor.
struct SpelloutDescriptor {
	kind    SpelloutRuleKind
	base    i64
	divisor i64
}

// read_spellout_data parses the spellout rulesets of every requested locale. A
// locale with no file has no rulesets, which the runtime prints as the plain
// number.
fn read_spellout_data(root string, locales []string) ![]SpelloutData {
	mut all := []SpelloutData{cap: locales.len}
	for tag in locales {
		path := os.join_path(root, vendor_dir, rbnf_dir, 'rbnf', '${tag}${spellout_rules_suffix}')
		if !os.exists(path) {
			all << SpelloutData{
				tag: tag
			}
			continue
		}
		text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
		all << parse_spellout_rules(tag, text)!
	}
	return all
}

// parse_spellout_rules parses one RBNF file into the entry ruleset and every
// ruleset it reaches. Fraction, infinity and NaN rules are dropped: the public
// API spells out integers, so nothing can select them.
fn parse_spellout_rules(tag string, text string) !SpelloutData {
	where := 'spellout rules for "${tag}"'
	lines := split_rbnf_rules(where, text)!
	mut names := []string{}
	mut by_name := map[string][]RbnfRule{}
	for line in lines {
		if line.ruleset !in by_name {
			names << line.ruleset
			by_name[line.ruleset] = []RbnfRule{}
		}
		by_name[line.ruleset] << line
	}
	// Only rules the integer path can select are parsed, so a fraction rule
	// cannot introduce a construct the engine does not implement.
	mut parsed := map[string][]SpelloutExpandedRule{}
	for name in names {
		mut rules := []SpelloutExpandedRule{}
		for line in by_name[name] {
			desc := parse_spellout_descriptor(where, line.key)!
			if desc.kind != .normal && desc.kind != .negative {
				continue
			}
			rules << expand_spellout_rule(where, desc, line.body)!
		}
		if rules.len > 0 {
			parsed[name] = rules
		}
	}
	if spellout_entry !in by_name {
		return error('${where}: no "${spellout_entry}" ruleset')
	}
	mut reachable := map[string]bool{}
	mut pending := [spellout_entry]
	for pending.len > 0 {
		name := pending.pop()
		if name in reachable {
			continue
		}
		if name !in by_name {
			return error('${where}: unknown ruleset "${name}"')
		}
		rules := parsed[name] or {
			return error('${where}: ruleset "${name}" has no integer rules')
		}
		reachable[name] = true
		for rule in rules {
			for reference in rbnf_references(rule.body) {
				pending << reference
			}
		}
	}
	mut rulesets := []SpelloutRulesetData{cap: reachable.len}
	for name in names {
		if name !in reachable {
			continue
		}
		mut negative := []SpelloutTokenData{}
		mut rules := []SpelloutRuleData{}
		for rule in parsed[name] {
			tokens := tokenize_spellout_body(where, rule.body)!
			if rule.base < 0 {
				if negative.len > 0 {
					return error('${where}: ruleset "${name}" has more than one "-x" rule')
				}
				negative = tokens.clone()
				continue
			}
			// The runtime selects a rule with a binary search, so the base values
			// must be strictly increasing.
			if rules.len > 0 && rule.base <= rules[rules.len - 1].base {
				return error('${where}: ruleset "${name}" is not sorted by base value at ${rule.base}')
			}
			rules << SpelloutRuleData{
				base:    rule.base
				divisor: rule.divisor
				tokens:  tokens
			}
		}
		if rules.len == 0 {
			return error('${where}: ruleset "${name}" has no base-value rules')
		}
		rulesets << SpelloutRulesetData{
			name:     name
			negative: negative
			rules:    rules
		}
	}
	return SpelloutData{
		tag:      tag
		rulesets: rulesets
	}
}

// SpelloutExpandedRule is one rule after the optional `[...]` block has been
// split into the two rules RBNF stores internally.
struct SpelloutExpandedRule {
	base    i64
	divisor i64
	body    string
}

// expand_spellout_rule turns an optional block into rules, following the ICU
// rule: a rule whose base value is an even multiple of its divisor becomes two
// rules, one without the block at the base value and one with it at base + 1.
// The second one is the "rollback" target the runtime picks for even multiples.
fn expand_spellout_rule(where string, desc SpelloutDescriptor, body string) ![]SpelloutExpandedRule {
	if desc.kind == .negative {
		return [SpelloutExpandedRule{
			base:    -1
			divisor: 1
			body:    body
		}]
	}
	open := body.index('[') or {
		return [SpelloutExpandedRule{
			base:    desc.base
			divisor: desc.divisor
			body:    body
		}]
	}
	close := body.index(']') or { return error('${where}: unmatched "[" in "${body}"') }
	if close < open {
		return error('${where}: unmatched "]" in "${body}"')
	}
	if body[close + 1..].contains('[') {
		return error('${where}: more than one optional block in "${body}"')
	}
	mut or_else := body.index('|') or { -1 }
	if or_else < open || or_else > close {
		or_else = -1
	}
	inner_then := if or_else >= 0 { body[open + 1..or_else] } else { body[open + 1..close] }
	inner_else := if or_else >= 0 { body[or_else + 1..close] } else { '' }
	pre := body[..open]
	post := body[close + 1..]
	if desc.base <= 0 || desc.base % desc.divisor != 0 {
		return [SpelloutExpandedRule{
			base:    desc.base
			divisor: desc.divisor
			body:    pre + inner_then + post
		}]
	}
	return [
		SpelloutExpandedRule{
			base:    desc.base
			divisor: desc.divisor
			body:    pre + inner_else + post
		},
		SpelloutExpandedRule{
			base:    desc.base + 1
			divisor: desc.divisor
			body:    pre + inner_then + post
		},
	]
}

// parse_spellout_descriptor parses a rule descriptor. A `>` divisor modifier is
// rejected: no vendored locale uses it, and silently ignoring it would pick the
// wrong divisor.
fn parse_spellout_descriptor(where string, key string) !SpelloutDescriptor {
	if key == '' {
		return error('${where}: rule without a descriptor')
	}
	if key == '-x' {
		return SpelloutDescriptor{
			kind: .negative
		}
	}
	if key == 'Inf' || key == 'NaN' {
		return SpelloutDescriptor{
			kind: .special
		}
	}
	if key.len == 3 && (key[1] == `.` || key[1] == `,`) && (key[0] == `x` || key[0] == `0`)
		&& (key[2] == `x` || key[2] == `0`) {
		return SpelloutDescriptor{
			kind: .fraction
		}
	}
	if key.contains('>') {
		return error('${where}: unsupported divisor modifier in "${key}"')
	}
	parts := key.split('/')
	if parts.len > 2 {
		return error('${where}: malformed descriptor "${key}"')
	}
	base := descriptor_number(where, parts[0])!
	mut radix := i64(10)
	if parts.len == 2 {
		radix = descriptor_number(where, parts[1])!
		if radix < 2 {
			return error('${where}: descriptor "${key}" has radix ${radix}')
		}
	}
	return SpelloutDescriptor{
		kind:    .normal
		base:    base
		divisor: descriptor_divisor(base, radix)
	}
}

// descriptor_number parses the digits of a descriptor, ignoring the grouping
// punctuation RBNF allows.
fn descriptor_number(where string, text string) !i64 {
	mut digits := ''
	for i, c in text {
		if c >= `0` && c <= `9` {
			digits += text[i..i + 1]
		} else if c != `,` && c != `.` && c != ` ` && c != `\t` {
			return error('${where}: unexpected character "${text[i..i + 1]}" in descriptor "${text}"')
		}
	}
	if digits == '' {
		return error('${where}: empty number in descriptor "${text}"')
	}
	return digits.i64()
}

// descriptor_divisor returns the highest power of radix that is not greater than
// base, and 1 for base 0 or 1.
fn descriptor_divisor(base i64, radix i64) i64 {
	mut divisor := i64(1)
	if base < radix {
		return divisor
	}
	for divisor <= base / radix {
		divisor *= radix
	}
	return divisor
}

// tokenize_spellout_body splits a rule body into literal text and substitutions.
fn tokenize_spellout_body(where string, body string) ![]SpelloutTokenData {
	mut tokens := []SpelloutTokenData{}
	mut text := ''
	mut i := 0
	for i < body.len {
		c := body[i]
		if c != `<` && c != `>` && c != `=` && !(c == `$` && i + 1 < body.len && body[i + 1] == `(`) {
			text += body[i..i + 1]
			i++
			continue
		}
		if text != '' {
			tokens << SpelloutTokenData{
				kind: .text
				text: text
			}
			text = ''
		}
		if c == `$` {
			tokens << parse_spellout_plural(where, body, i)!
			i = body.index_after(')$', i) or { return error('${where}: unterminated plural expression in "${body}"') }
			i += 2
			continue
		}
		// `>>>` is the remainder formatted with the preceding rule; only the
		// fraction rules use it, and those are dropped before this point.
		if body[i..].starts_with('>>>') {
			return error('${where}: unsupported substitution ">>>" in "${body}"')
		}
		token, next := parse_spellout_substitution(where, body, i)!
		tokens << token
		i = next
	}
	if text != '' {
		tokens << SpelloutTokenData{
			kind: .text
			text: text
		}
	}
	return tokens
}

// parse_spellout_substitution parses the substitution starting at i and returns
// it with the index just past it.
fn parse_spellout_substitution(where string, body string, start int) !(SpelloutTokenData, int) {
	c := body[start]
	if c == `>` {
		if body[start..].starts_with('>>') {
			return SpelloutTokenData{
				kind:  .substitution
				value: .remainder
			}, start + 2
		}
		if start + 1 < body.len && body[start + 1] == `%` {
			close := body.index_after('>', start + 2) or {
				return error('${where}: unterminated substitution in "${body}"')
			}
			return SpelloutTokenData{
				kind:    .substitution
				value:   .remainder
				ruleset: body[start + 1..close]
			}, close + 1
		}
	}
	if c == `<` {
		if body[start..].starts_with('<<') {
			return SpelloutTokenData{
				kind:  .substitution
				value: .quotient
			}, start + 2
		}
		if start + 1 < body.len && body[start + 1] == `%` {
			close := body.index_after('<', start + 2) or {
				return error('${where}: unterminated substitution in "${body}"')
			}
			return SpelloutTokenData{
				kind:    .substitution
				value:   .quotient
				ruleset: body[start + 1..close]
			}, close + 1
		}
	}
	if c == `=` {
		close := body.index_after('=', start + 1) or {
			return error('${where}: unterminated substitution in "${body}"')
		}
		inner := body[start + 1..close]
		if inner.starts_with('%') {
			return SpelloutTokenData{
				kind:    .substitution
				value:   .number
				ruleset: inner
			}, close + 1
		}
		if inner.starts_with('#') || inner.starts_with('0') {
			return SpelloutTokenData{
				kind: .decimal
			}, close + 1
		}
	}
	return error('${where}: unexpected "${body[start..]}" in "${body}"')
}

// parse_spellout_plural parses a `$(cardinal,one{...}other{...})$` expression
// starting at i.
fn parse_spellout_plural(where string, body string, start int) !SpelloutTokenData {
	end := body.index_after(')$', start) or {
		return error('${where}: unterminated plural expression in "${body}"')
	}
	inner := body[start + 2..end]
	comma := inner.index(',') or {
		return error('${where}: malformed plural expression "$(${inner})$"')
	}
	if inner[..comma] != 'cardinal' {
		return error('${where}: unsupported plural kind "${inner[..comma]}"')
	}
	mut rest := inner[comma + 1..]
	mut found := map[string]string{}
	for rest != '' {
		open := rest.index('{') or {
			return error('${where}: malformed plural expression near "${rest}"')
		}
		category := rest[..open].trim_space()
		if category !in plural_categories {
			return error('${where}: unknown plural category "${category}"')
		}
		if category in found {
			return error('${where}: duplicate plural category "${category}"')
		}
		close := rest.index('}') or {
			return error('${where}: unterminated text for category "${category}"')
		}
		found[category] = rest[open + 1..close]
		rest = rest[close + 1..]
	}
	if 'other' !in found {
		return error('${where}: the plural expression has no "other" text')
	}
	mut categories := []CategoryText{cap: found.len}
	for category in plural_categories {
		if text := found[category] {
			categories << CategoryText{
				category: category
				text:     text
			}
		}
	}
	return SpelloutTokenData{
		kind:       .plural
		categories: categories
	}
}
