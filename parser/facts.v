module parser

import number

// ReferenceKind distinguishes a message reference from a term reference.
pub enum ReferenceKind {
	message
	term
}

// Reference is one message or term reference in a pattern.
pub struct Reference {
pub:
	kind ReferenceKind
	id   string
}

// str returns the reference as written in a pattern: a term keeps its leading
// '-'.
pub fn (r Reference) str() string {
	return if r.kind == .term { '-' + r.id } else { r.id }
}

// VariableRole says how a variable is used.
pub enum VariableRole {
	value    // `{ $x }` or a function argument
	selector // the `$x` of a select
}

// VariableUse is one `$name` occurrence. call and positional_index describe a
// function argument, so a consumer can tell `NUMBER($n)` from a plain `$n`.
pub struct VariableUse {
pub:
	name             string
	role             VariableRole
	call             string
	positional_index int
}

// PatternFacts is everything a static analysis of one pattern needs: every
// variable use in source order, the called functions, the references in source
// order and the selects in source order.
pub struct PatternFacts {
pub:
	variables  []VariableUse
	functions  []string
	references []Reference
	selects    []SelectExpression
}

// variable_names returns the unique variable names, sorted.
pub fn (f PatternFacts) variable_names() []string {
	mut seen := map[string]bool{}
	for use in f.variables {
		seen[use.name] = true
	}
	mut names := seen.keys()
	names.sort()
	return names
}

// pattern_facts walks a pattern once and returns its facts. Every walker in the
// module reads this one traversal, so a new AST variant cannot be seen by one
// caller and missed by another.
pub fn pattern_facts(pattern Pattern) PatternFacts {
	mut collector := FactsCollector{}
	walk_pattern(pattern, mut collector)
	return collector.facts()
}

// WalkNode is one node the private walker visits.
type WalkNode = FunctionCall | MessageReference | SelectExpression | TermReference | VariableUse

interface Visitor {
mut:
	visit(node WalkNode)
}

struct FactsCollector {
mut:
	variables  []VariableUse
	functions  map[string]bool
	references []Reference
	selects    []SelectExpression
}

fn (mut c FactsCollector) facts() PatternFacts {
	mut functions := c.functions.keys()
	functions.sort()
	return PatternFacts{
		variables:  c.variables
		functions:  functions
		references: c.references
		selects:    c.selects
	}
}

fn (mut c FactsCollector) visit(node WalkNode) {
	match node {
		VariableUse {
			c.variables << node
		}
		FunctionCall {
			c.functions[node.callee] = true
		}
		MessageReference {
			c.references << Reference{
				kind: .message
				id:   node.id
			}
		}
		TermReference {
			c.references << Reference{
				kind: .term
				id:   node.id
			}
		}
		SelectExpression {
			c.selects << node
		}
	}
}

fn walk_pattern(pattern Pattern, mut v Visitor) {
	for part in pattern {
		match part {
			Placeable {
				walk_expression(part.expr, mut v)
			}
			string {}
		}
	}
}

fn walk_expression(expr Expression, mut v Visitor) {
	match expr {
		InlineExpression {
			walk_inline(expr, mut v)
		}
		SelectExpression {
			v.visit(expr)
			match expr.selector {
				VariableReference {
					v.visit(VariableUse{
						name:             expr.selector.name
						role:             .selector
						positional_index: -1
					})
				}
				else {
					walk_inline(expr.selector, mut v)
				}
			}
			for variant in expr.variants {
				walk_pattern(variant.value, mut v)
			}
		}
	}
}

fn walk_inline(expr InlineExpression, mut v Visitor) {
	match expr {
		FunctionCall {
			v.visit(expr)
			for i, argument in expr.positional {
				walk_argument(argument, expr.callee, i, mut v)
			}
			for named in expr.named {
				walk_argument(named.value, expr.callee, -1, mut v)
			}
		}
		MessageReference {
			v.visit(expr)
		}
		TermReference {
			v.visit(expr)
		}
		VariableReference {
			v.visit(VariableUse{
				name:             expr.name
				role:             .value
				positional_index: -1
			})
		}
		number.Number {}
		string {}
	}
}

// walk_argument keeps the call context of a direct variable argument, so a
// consumer can tell `NUMBER($n)` from `$n`.
fn walk_argument(expr InlineExpression, call string, index int, mut v Visitor) {
	if expr is VariableReference {
		v.visit(VariableUse{
			name:             expr.name
			role:             .value
			call:             call
			positional_index: index
		})
		return
	}
	walk_inline(expr, mut v)
}
