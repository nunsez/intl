module spellout

// TokenKind is what a piece of a spellout rule body produces: literal text, a
// formatted part of the number, a plural-category word or the plain decimal
// form of the number.
pub enum TokenKind {
	text
	substitution
	plural
	decimal
}

// ValueKind is which part of the number a spellout substitution formats: the
// number itself, the quotient of the rule's divisor, or the remainder.
pub enum ValueKind {
	number
	quotient
	remainder
}

// Token is one piece of a spellout rule body. text belongs to .text, value and
// ruleset to .substitution, and categories to .plural. An empty ruleset means
// the ruleset that contains the rule.
pub struct Token {
pub:
	kind       TokenKind
	text       string
	value      ValueKind
	ruleset    string
	categories map[string]string
}

// Rule is one selectable spellout rule. divisor is the highest power of the
// rule's radix that is not greater than base, and base plus one is the rule
// that carries an optional tail.
pub struct Rule {
pub:
	base    i64
	divisor i64
	tokens  []Token
}

// Ruleset is one named ruleset: the negative-number rule and the base-value
// rules in the order they are tried.
pub struct Ruleset {
pub:
	negative []Token
	rules    []Rule
}

// Rules holds the rulesets a locale's spellout needs, keyed by their CLDR name.
// entry names the ruleset a lookup starts from; a locale without rulesets
// prints the plain number.
pub struct Rules {
pub:
	entry    string
	rulesets map[string]Ruleset
}
