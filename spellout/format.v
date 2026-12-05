module spellout

import intl
import strings

// max_depth bounds the recursion of one lookup. A ruleset that refers to itself
// without consuming a digit would otherwise recurse forever; the deepest CLDR
// chain is a handful of levels.
const max_depth = 32

// min_int is the one int whose negation overflows, so it cannot be spelled out
// with a minus-sign rule.
const min_int = i64(1) << 63

// format spells out n in words, e.g. 1234 -> 'one thousand two hundred
// thirty-four'. A locale without spellout rules prints the plain number.
pub fn format(l &intl.Localizer, rules Rules, n int) string {
	// The integer path keeps the exact digits; an f64 round trip would print the
	// wrong value above 2^53. It is also the fallback for every ruleset error.
	digits := l.int_text(i64(n))
	if i64(n) == min_int {
		// A minus-sign rule would negate this value and overflow, so the plain
		// number is the only safe answer.
		return digits
	}
	if rules.rulesets.len == 0 {
		return digits
	}
	renderer := Renderer{
		l:     l
		rules: &rules
	}
	return renderer.format(rules.entry, i64(n), 0) or { digits }
}

// format spells out n with these rules. It is the method form of the package
// function, so a caller can write `cldr.spellout_en().format(l, n)`.
pub fn (r Rules) format(l &intl.Localizer, n int) string {
	return format(l, r, n)
}

// Renderer walks one ruleset. It carries the localizer the plural expressions
// read and the rules it renders.
struct Renderer {
	l     &intl.Localizer
	rules &Rules
}

// format spells out n with the named ruleset.
fn (r &Renderer) format(ruleset string, n i64, depth int) !string {
	if depth > max_depth {
		return error('spellout: recursion limit in "${ruleset}"')
	}
	rs := r.rules.rulesets[ruleset] or { return error('spellout: unknown ruleset "${ruleset}"') }
	if n < 0 && rs.negative.len > 0 {
		return r.render(ruleset, rs.negative, -n, 1, true, depth)
	}
	// A ruleset without a negative rule still selects by absolute value and
	// passes the signed number on, so a redirect reaches the ruleset that has
	// the minus sign.
	rule := select_rule(rs.rules, if n < 0 { -n } else { n })!
	return r.render(ruleset, rule.tokens, n, rule.divisor, false, depth)
}

// render writes the tokens of one rule. negative marks the minus-sign rule,
// where every substitution formats the absolute value so the rule can place the
// whole number after its sign; otherwise n is the signed value the tokens see.
fn (r &Renderer) render(ruleset string, tokens []Token, n i64, divisor i64, negative bool, depth int) !string {
	// Rules are public, so a hand-written ruleset can carry divisor 0; dividing
	// by it would panic instead of falling back to the plain number.
	if divisor <= 0 {
		return error('spellout: non-positive divisor in "${ruleset}"')
	}
	mut out := strings.Builder{}
	for token in tokens {
		match token.kind {
			.text {
				out.write_string(token.text)
			}
			.decimal {
				out.write_string(r.l.int_text(n))
			}
			.plural {
				number := intl.num(f64(n / divisor)) or {
					return error('spellout: cannot format the plural operand: ${err.msg()}')
				}
				category := r.l.plural_category(number, .cardinal).str()
				out.write_string(token.categories[category] or { token.categories['other'] or { '' } })
			}
			.substitution {
				value := if negative {
					n
				} else {
					match token.value {
						.quotient { n / divisor }
						.remainder { n % divisor }
						.number { n }
					}
				}
				target := if token.ruleset == '' { ruleset } else { token.ruleset }
				out.write_string(r.format(target, value, depth + 1)!)
			}
		}
	}
	return out.str()
}

// select_rule returns the rule for n: the highest base value that does not
// exceed it, rolled back one rule when the rule it lands on would print a zero
// remainder. The rollback is what turns "two hundred zero" into "two hundred":
// the optional tail lives in the base + 1 rule.
fn select_rule(rules []Rule, n i64) !Rule {
	if rules.len == 0 {
		return error('spellout: no rule for ${n}')
	}
	mut lo := 0
	mut hi := rules.len
	for lo < hi {
		mid := (lo + hi) / 2
		if rules[mid].base <= n {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	if lo == 0 {
		return error('spellout: no rule for ${n}')
	}
	mut index := lo - 1
	if rolls_back(rules[index], n) {
		if index == 0 {
			return error('spellout: cannot roll back from the first rule for ${n}')
		}
		index--
	}
	return rules[index]
}

// rolls_back reports whether n must use the rule before rule. That is the case
// when the rule has a remainder substitution, n is an even multiple of the
// divisor, and the rule's own base value is not.
fn rolls_back(rule Rule, n i64) bool {
	if rule.divisor <= 1 || n % rule.divisor != 0 || rule.base % rule.divisor == 0 {
		return false
	}
	for token in rule.tokens {
		if token.kind == .substitution && token.value == .remainder {
			return true
		}
	}
	return false
}
