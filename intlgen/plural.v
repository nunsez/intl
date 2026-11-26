module intlgen

import strconv

// Operand is a CLDR plural operand. `n` is the numeric value and is emitted as
// an f64 comparison; the rest are integer operands.
enum Operand {
	i
	v
	w
	f
	t
	e
	n
}

// ValueRange is one entry of a CLDR value list: a single value when from == to,
// an inclusive range otherwise.
struct ValueRange {
	from i64
	to   i64
}

// Condition is one relation of a plural rule: `operand [% mod] (=|!=) values`.
struct Condition {
	operand Operand
	mod     i64  // 0 means no modulo
	negated bool // true for `!=`
	values  []ValueRange
}

// RuleGroup is an and-chain; the groups of a rule are or-ed together.
struct RuleGroup {
	conditions []Condition
}

// PluralRule is one CLDR category rule: the category name and its or-ed groups.
struct PluralRule {
	category string
	groups   []RuleGroup
}

// plural_categories is the CLDR category order, which the generated file keeps.
const plural_categories = ['zero', 'one', 'two', 'few', 'many', 'other']

// parse_locale_rules parses every non-empty category rule of one locale. The
// `other` category is the fallback and must be empty, so it is not returned.
fn parse_locale_rules(tag string, texts PluralRuleTexts) ![]PluralRule {
	mut rules := []PluralRule{}
	for category in plural_categories {
		text := texts.by_category(category)
		if category == 'other' {
			body := text.all_before('@').trim_space()
			if body != '' {
				return error('plural rule for "${tag}": the "other" category must be empty, got "${body}"')
			}
			continue
		}
		if text.trim_space() == '' {
			continue
		}
		rules << parse_plural_rule(tag, category, text)!
	}
	return rules
}

// parse_plural_rule parses one category's rule text, samples excluded.
fn parse_plural_rule(tag string, category string, text string) !PluralRule {
	where := 'plural rule for "${tag}" (${category})'
	body := text.all_before('@').trim_space()
	if body == '' {
		return error('${where}: the rule is empty')
	}
	tokens := body.fields()
	mut groups := []RuleGroup{}
	mut conditions := []Condition{}
	mut i := 0
	for i < tokens.len {
		operand := parse_operand(tokens[i], where)!
		i++
		mut modulus := i64(0)
		if i < tokens.len && tokens[i] == '%' {
			if i + 1 >= tokens.len {
				return error('${where}: expected a modulus after "%"')
			}
			modulus = parse_count(tokens[i + 1], where)!
			if modulus == 0 {
				return error('${where}: the modulus must be positive, got "${tokens[i + 1]}"')
			}
			i += 2
		}
		if i >= tokens.len {
			return error('${where}: expected "=" or "!=" after "${tokens[i - 1]}"')
		}
		negated := match tokens[i] {
			'=' { false }
			'!=' { true }
			else {
				return error('${where}: expected "=" or "!=", got "${tokens[i]}"')
			}
		}
		i++
		mut values := []ValueRange{}
		for i < tokens.len && tokens[i] != 'and' && tokens[i] != 'or' {
			// CLDR writes value lists with or without a space after the comma,
			// so one token may hold several entries.
			for piece in tokens[i].split(',') {
				if piece != '' {
					values << parse_range(piece, where)!
				}
			}
			i++
		}
		if values.len == 0 {
			return error('${where}: expected a value list after "${tokens[i - 1]}"')
		}
		conditions << Condition{
			operand: operand
			mod:     modulus
			negated: negated
			values:  values
		}
		if i < tokens.len {
			connector := tokens[i]
			if connector == 'or' {
				groups << RuleGroup{
					conditions: conditions
				}
				conditions = []Condition{}
			}
			i++
			if i >= tokens.len {
				return error('${where}: expected a condition after "${connector}"')
			}
		}
	}
	if conditions.len > 0 {
		groups << RuleGroup{
			conditions: conditions
		}
	}
	return PluralRule{
		category: category
		groups:   groups
	}
}

// parse_operand reads one operand name.
fn parse_operand(token string, where string) !Operand {
	match token {
		'i' { return Operand.i }
		'v' { return Operand.v }
		'w' { return Operand.w }
		'f' { return Operand.f }
		't' { return Operand.t }
		'e' { return Operand.e }
		'n' { return Operand.n }
		else {
			return error('${where}: unsupported operand "${token}"; only i, v, w, f, t, e and n are supported')
		}
	}
}

// parse_range reads one value list entry, such as `1`, `2..4` or `4`.
fn parse_range(token string, where string) !ValueRange {
	text := token.trim_space()
	parts := text.split('..')
	if parts.len > 2 {
		return error('${where}: malformed range "${text}"')
	}
	from := parse_count(parts[0], where)!
	if parts.len == 1 {
		return ValueRange{
			from: from
			to:   from
		}
	}
	to := parse_count(parts[1], where)!
	if to < from {
		return error('${where}: empty range "${text}"')
	}
	return ValueRange{
		from: from
		to:   to
	}
}

// parse_count reads a non-negative integer.
fn parse_count(text string, where string) !i64 {
	if !is_digits(text) {
		return error('${where}: expected a non-negative integer, got "${text}"')
	}
	return strconv.atoi64(text) or {
		return error('${where}: "${text}" does not fit in i64')
	}
}
