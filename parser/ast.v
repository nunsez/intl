module parser

import number

// Pattern is a sequence of literal text and placeables: the value of a message,
// a term, an attribute or one select variant.
pub type Pattern = []Part

// Part is one element of a Pattern: either a Placeable or literal text.
pub type Part = Placeable | string

// Placeable is a `{ expression }` inside a Pattern.
pub struct Placeable {
pub:
	expr Expression
}

// Expression is what a placeable holds: an InlineExpression or a select.
pub type Expression = InlineExpression | SelectExpression

// InlineExpression is an expression without `->`: a variable, a reference to a
// message or a term, a numeric or string literal, or a function call. A string
// variant is a string literal, a Number variant a numeric literal.
pub type InlineExpression = FunctionCall
	| MessageReference
	| number.Number
	| TermReference
	| VariableReference
	| string

// VariantKey is a select variant key: a number (`[0]`) or an identifier
// (`[one]`). Both are kept as written; the renderer decides whether the key is
// compared numerically or by plural category.
pub type VariantKey = number.Number | string

// str returns the key as written for a string key, and the numeric value for a
// number key. It is for display; two keys that print the same can still differ
// in type.
pub fn (key VariantKey) str() string {
	return match key {
		string { key }
		number.Number { number_key_str(key) }
	}
}

// number_key_str formats a numeric variant key with its visible fraction digits,
// so `[1]` prints `1` and `[1.50]` prints `1.50`.
fn number_key_str(n number.Number) string {
	if n.scale == 0 {
		return i64(n.value).str()
	}
	text := n.value.str()
	dot := text.index_u8(`.`)
	if dot == -1 {
		return text + '.' + '0'.repeat(n.scale)
	}
	have := text.len - dot - 1
	if have >= n.scale {
		return text[..dot + 1 + n.scale]
	}
	return text + '0'.repeat(n.scale - have)
}

// VariableReference is a `$name` reference to a message argument. The name is
// stored without the `$`.
pub struct VariableReference {
pub:
	name string
}

// MessageReference is a reference to another message: `{ app-title }`. The id
// is stored as written, without braces.
pub struct MessageReference {
pub:
	id string
}

// TermReference is a reference to a term: `{ -brand }`. The id is stored
// without the leading `-`.
pub struct TermReference {
pub:
	id string
}

// FunctionCall is a call to a formatting function, for example
// `{ NUMBER($total, style: "currency") }`. positional holds the arguments
// without names, named the `name: value` ones, in source order.
pub struct FunctionCall {
pub:
	callee     string
	positional []InlineExpression
	named      []NamedArgument
}

// NamedArgument is one `name: value` argument of a FunctionCall.
pub struct NamedArgument {
pub:
	name  string
	value InlineExpression
}

// SelectExpression is `{ $var -> [key] pattern ... *[default] pattern }`. The
// selector is an InlineExpression: a select cannot be a selector itself.
pub struct SelectExpression {
pub:
	selector InlineExpression
	variants []Variant
}

// plural_category_keys are the CLDR category names a plural select uses as
// keys. `other` is the default variant of every select, string or plural, so it
// is not a plural marker on its own.
const plural_category_keys = ['zero', 'one', 'two', 'few', 'many']!

// select_needs_plural_data reports whether a select needs a plural rule to
// render. A string literal selector compares keys as text and never needs one;
// a numeric selector always does, because a numeric key is compared by value. A
// variable selector is conservative: it may hold a number, so a category or
// numeric key requires data. Nested selects are not inspected here; the caller
// walks the variants.
pub fn select_needs_plural_data(sel SelectExpression) bool {
	match sel.selector {
		string {
			return false
		}
		number.Number {
			return true
		}
		else {}
	}
	for variant in sel.variants {
		match variant.key {
			number.Number {
				return true
			}
			string {
				if variant.key in plural_category_keys {
					return true
				}
			}
		}
	}
	return false
}

// select_is_category_only reports whether a select is driven by plural category
// keys alone. A numeric key is an exact match, so it is not a category gap even
// when the default variant is `other`. A string literal selector compares keys
// as text, so its keys are never plural categories.
pub fn select_is_category_only(sel SelectExpression) bool {
	if sel.selector is string {
		return false
	}
	mut has_category := false
	for variant in sel.variants {
		if variant.key is number.Number {
			return false
		}
		if variant.key is string && variant.key in plural_category_keys {
			has_category = true
		}
	}
	return has_category
}

// select_has_category_key reports whether a select uses at least one plural
// category key. Numeric exact keys do not count, so a select that only lists
// exact values is not a category select; a mixed select is still checked for
// the categories its category keys cover.
pub fn select_has_category_key(sel SelectExpression) bool {
	if sel.selector is string {
		return false
	}
	for variant in sel.variants {
		if variant.key is string && variant.key in plural_category_keys {
			return true
		}
	}
	return false
}

// Variant is one `[key] pattern` of a select. default marks the `*[key]`
// variant, which every select must have.
pub struct Variant {
pub:
	key     VariantKey
	value   Pattern
	default bool
}

// Attribute is one `.name = pattern` line of a message or a term.
pub struct Attribute {
pub:
	name  string
	value Pattern
}

// Span is a byte range of the text a resource was parsed from: start is the
// offset of the first byte of the entry, end the offset just past its last
// content byte. Trailing whitespace, the line breaks around the entry and the
// comments after it belong to no span, so `text[span.start..span.end]` is the
// entry as written, minus the trailing spaces of its last line.
//
// The offsets are into one text. A resource merged from several files holds
// entries from different texts, and a resource assembled by hand has a zero
// span, so a span is only meaningful for a resource parsed from a single file.
pub struct Span {
pub:
	start int
	end   int
}

// Message is a parsed message: its id, its value and its attributes. The value
// may be empty when the message has attributes.
pub struct Message {
pub:
	id         string
	value      Pattern
	attributes []Attribute
	span       Span
}

// Term is a parsed term: a reusable pattern that is not visible as a message
// and is reachable only through a TermReference. The id is stored without the
// leading `-`.
pub struct Term {
pub:
	id         string
	value      Pattern
	attributes []Attribute
	span       Span
}
