module intl

import number
import parser
import strings
import time

// fsi and pdi are the Unicode first-strong isolate and pop directional isolate.
const fsi = '\u2068'
const pdi = '\u2069'

// BidiIsolation decides whether a rendered placeable value is wrapped in
// isolate marks. Isolation is on by default, so an RTL value keeps its
// direction inside a text of the other direction.
pub enum BidiIsolation {
	on
	off
}

// Renderer renders parsed patterns against one argument set. It keeps the
// resource entries as slices, so it does not borrow the resource itself.
struct Renderer {
	messages []parser.Message
	terms    []parser.Term
	args     map[string]Value
	data     ?&LocaleData
	bidi     BidiIsolation
}

// render_pattern renders a parsed pattern with the given arguments, resolving
// message and term references in resource. A missing argument or reference is
// returned as an error, so the caller decides how to degrade. data is the
// rendered locale's data: without it a numeric select has no plural rule. bidi
// decides whether placeable values are wrapped in isolate marks.
fn render_pattern(pattern parser.Pattern, resource &parser.Resource, args map[string]Value, data ?&LocaleData, bidi BidiIsolation) !string {
	r := Renderer{
		messages: resource.messages
		terms:    resource.terms
		args:     args
		data:     data
		bidi:     bidi
	}
	return r.render(pattern)
}

// render appends every part of a pattern to one string.
fn (r &Renderer) render(pattern parser.Pattern) !string {
	mut out := strings.Builder{}
	for part in pattern {
		match part {
			string {
				out.write_string(part)
			}
			parser.Placeable {
				out.write_string(r.render_expression(part.expr)!)
			}
		}
	}
	return out.str()
}

// render_expression dispatches between an inline expression and a select. Only
// an inline expression resolves to a value, so only it is isolated: a select
// renders the pattern of one variant, whose own placeables are isolated one by
// one.
fn (r &Renderer) render_expression(expr parser.Expression) !string {
	match expr {
		parser.InlineExpression {
			return r.isolate(r.render_inline(expr)!)
		}
		parser.SelectExpression {
			return r.render_select(expr)
		}
	}
}

// isolate wraps a rendered value in FSI/PDI when isolation is on.
fn (r &Renderer) isolate(value string) string {
	if r.bidi == .off {
		return value
	}
	return fsi + value + pdi
}

// render_select picks one variant of a select: an exact key wins over the
// plural category, and the default variant catches the rest. A string selector
// has no category, so it only tries exact keys. The locale is only consulted
// for the category step.
fn (r &Renderer) render_select(sel parser.SelectExpression) !string {
	value := r.selector_value(sel.selector)!
	if value is string {
		return r.render_string_select(sel, value)
	}
	n := selector_number(value) or {
		return IntlError{ message: 'render: select selector must be a number or a string' }
	}
	for variant in sel.variants {
		if key := variant_number_key(variant.key) {
			if key.value == n.value {
				return r.render(variant.value)
			}
		}
	}
	if category := r.plural_category(n) {
		name := category.str()
		for variant in sel.variants {
			key := variant.key
			match key {
				string {
					if key == name {
						return r.render(variant.value)
					}
				}
				else {}
			}
		}
	}
	return r.render_default(sel)
}

// render_string_select picks the variant whose key equals the string value.
// Keys are compared as text, so `[1]` never matches the string '1'.
fn (r &Renderer) render_string_select(sel parser.SelectExpression, value string) !string {
	for variant in sel.variants {
		key := variant.key
		match key {
			string {
				if key == value {
					return r.render(variant.value)
				}
			}
			else {}
		}
	}
	return r.render_default(sel)
}

// render_default renders the default variant of a select.
fn (r &Renderer) render_default(sel parser.SelectExpression) !string {
	for variant in sel.variants {
		if variant.default {
			return r.render(variant.value)
		}
	}
	return IntlError{ message: 'render: select has no default variant' }
}

// selector_value resolves a select selector to an argument value. Only a
// variable or a literal is supported: a reference or a call would have to be
// rendered before it could be compared.
fn (r &Renderer) selector_value(expr parser.InlineExpression) !Value {
	match expr {
		number.Number {
			return expr
		}
		string {
			return expr
		}
		parser.VariableReference {
			return r.args[expr.name] or {
				return IntlError{ message: 'render: unknown variable "\$${expr.name}"' }
			}
		}
		else {
			return IntlError{ message: 'render: select selector must be a variable or a literal' }
		}
	}
}

// plural_category returns the cardinal category of n in the rendered locale.
// Without locale data there is no rule, so the category step is skipped and a
// select degrades to exact match plus the default variant.
fn (r &Renderer) plural_category(n Number) ?PluralCategory {
	data := r.data or { return none }
	return data.plural_rule(n, .cardinal)
}

// selector_number converts a numeric argument to the Number the plural rule
// reads. The scale is kept: it decides the operands, so '1.0' stays `other`.
fn selector_number(value Value) ?Number {
	match value {
		int {
			return num(value)
		}
		f64 {
			return num(value)
		}
		Number {
			return value
		}
		else {
			return none
		}
	}
}

// variant_number_key returns the key of a numeric variant. Exact matching
// compares the value only, so `[1]` matches both 1 and 1.0.
fn variant_number_key(key parser.VariantKey) ?Number {
	match key {
		number.Number {
			return key
		}
		string {
			return none
		}
	}
}

// render_inline renders one placeable body: a literal, an argument or a
// reference. A reference is rendered recursively with the same arguments.
fn (r &Renderer) render_inline(expr parser.InlineExpression) !string {
	match expr {
		string {
			return expr
		}
		number.Number {
			return number_literal_str(expr)
		}
		parser.VariableReference {
			value := r.args[expr.name] or {
				return IntlError{ message: 'render: unknown variable "\$${expr.name}"' }
			}
			return render_value(value)
		}
		parser.MessageReference {
			message := r.message(expr.id) or {
				return IntlError{ message: 'render: unknown message "${expr.id}"' }
			}
			return r.render(message.value)
		}
		parser.TermReference {
			term := r.term(expr.id) or {
				return IntlError{ message: 'render: unknown term "-${expr.id}"' }
			}
			return r.render(term.value)
		}
		parser.FunctionCall {
			return IntlError{ message: 'render: function calls are not supported yet' }
		}
	}
}

// render_value renders an argument value without locale formatting: the
// locale-aware formatters replace the number, date and money branches.
fn render_value(value Value) string {
	return match value {
		bool { value.str() }
		f64 { value.str() }
		int { value.str() }
		string { value }
		time.Time { value.str() }
		Number { number_literal_str(value) }
		Money { '${value.amount} ${value.code}' }
	}
}

// message finds a message by id. The scan is linear because a resource is small
// and the loader indexes it once it caches resources.
fn (r &Renderer) message(id string) ?parser.Message {
	for message in r.messages {
		if message.id == id {
			return message
		}
	}
	return none
}

// term finds a term by id.
fn (r &Renderer) term(id string) ?parser.Term {
	for term in r.terms {
		if term.id == id {
			return term
		}
	}
	return none
}

// number_literal_str renders a Number as its decimal digits with the visible
// fraction digits kept, without grouping or a locale decimal separator.
fn number_literal_str(n Number) string {
	i := n.i()
	f := n.f()
	mut out := if n.value < 0 && (i != 0 || f != 0) { '-' } else { '' }
	out += i.str()
	if n.v() > 0 {
		out += '.'
		out += strings.pad_left(f.str(), n.v(), '0')
	}
	return out
}
