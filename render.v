module intl

import number
import parser
import strings
import time

// Renderer renders parsed patterns against one argument set. It keeps the
// resource entries as slices, so it does not borrow the resource itself.
struct Renderer {
	messages []parser.Message
	terms    []parser.Term
	args     map[string]Value
}

// render_pattern renders a parsed pattern with the given arguments, resolving
// message and term references in resource. A missing argument or reference is
// returned as an error, so the caller decides how to degrade.
fn render_pattern(pattern parser.Pattern, resource &parser.Resource, args map[string]Value) !string {
	r := Renderer{
		messages: resource.messages
		terms:    resource.terms
		args:     args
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

// render_expression dispatches between an inline expression and a select.
fn (r &Renderer) render_expression(expr parser.Expression) !string {
	match expr {
		parser.InlineExpression {
			return r.render_inline(expr)
		}
		parser.SelectExpression {
			return IntlError{ message: 'render: select expressions are not supported yet' }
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
