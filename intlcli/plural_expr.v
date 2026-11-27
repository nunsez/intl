module intlcli

import intl

// po_max_plural_depth bounds the nesting of parentheses, conditionals and
// negations in a `plural=` expression, which the parser handles recursively.
const po_max_plural_depth = 64

// po_max_plural_length bounds the whole `plural=` expression. A flat chain of
// operators is parsed iteratively but evaluated recursively, so a long
// expression would exhaust the stack at evaluation time.
const po_max_plural_length = 1024

// PluralForm is the gettext form index a CLDR category is rendered from.
struct PluralForm {
	category string
	index    int
}

// PluralCounts is how often one gettext form selected each CLDR category over
// the probe numbers.
struct PluralCounts {
mut:
	categories map[string]int
}

// PluralMapping is the plural model of one PO file: one form per CLDR category
// the locale can produce, in CLDR reporting order.
struct PluralMapping {
mut:
	forms []PluralForm
}

// PoPluralForms is the parsed `Plural-Forms` header.
struct PoPluralForms {
	nplurals   int
	expression string
}

// map_plural_forms maps the gettext plural indices to CLDR categories. The
// mapping is discovered by evaluating the `plural=` expression for a probe of
// integers and asking the locale's rule for the same numbers, because the
// header and CLDR describe the same set of forms in different words.
fn map_plural_forms(header string, data intl.LocaleData, file string, mut report ImportReport) ?PluralMapping {
	forms := po_plural_header(header) or {
		report.warnings << Finding{
			file:     file
			severity: .warning
			message:  'no Plural-Forms header, assuming the gettext default nplurals=2; plural=(n != 1)'
		}
		PoPluralForms{
			nplurals:   2
			expression: 'n != 1'
		}
	}
	if forms.nplurals < 1 || forms.nplurals > po_max_plural_forms {
		report.findings << Finding{
			file:     file
			severity: .error
			message:  'the Plural-Forms header declares nplurals=${forms.nplurals}, which is outside 1..${po_max_plural_forms}'
		}
		return none
	}
	expression := parse_plural_expression(forms.expression) or {
		report.findings << Finding{
			file:     file
			severity: .error
			message:  'invalid Plural-Forms expression "${forms.expression}": ${err.msg()}'
		}
		return none
	}
	mut counts := map[int]PluralCounts{}
	mut out_of_range := false
	for n in plural_probe_values() {
		index := eval_plural(expression, n) or {
			report.findings << Finding{
				file:     file
				severity: .error
				message:  'cannot evaluate the Plural-Forms expression for n=${n}: ${err.msg()}'
			}
			return none
		}
		if index < 0 || index >= forms.nplurals {
			out_of_range = true
			continue
		}
		category := data.plural_rule(intl.num(f64(n)), .cardinal).str()
		mut bucket := counts[index] or { PluralCounts{} }
		bucket.categories[category] = (bucket.categories[category] or { 0 }) + 1
		counts[index] = bucket
	}
	if out_of_range {
		report.warnings << Finding{
			file:     file
			severity: .warning
			message:  'the Plural-Forms expression returns a form index outside 0..${forms.nplurals - 1}'
		}
	}
	mut used := map[string]int{}
	mut chosen := map[int]bool{}
	for index in 0 .. forms.nplurals {
		bucket := counts[index] or {
			report.warnings << Finding{
				file:     file
				severity: .warning
				message:  'plural form ${index} is never selected by the Plural-Forms rule'
			}
			continue
		}
		category := dominant_category(bucket.categories)
		if bucket.categories.len > 1 {
			mut names := []string{}
			for name in plural_category_names {
				if name in bucket.categories {
					names << name
				}
			}
			report.warnings << Finding{
				file:     file
				severity: .warning
				message:  'plural form ${index} covers several CLDR categories (${names.join(', ')}); using "${category}"'
			}
		}
		if first := used[category] {
			report.warnings << Finding{
				file:     file
				severity: .warning
				message:  'CLDR category "${category}" is selected by forms ${first} and ${index}; using form ${first}'
			}
			continue
		}
		used[category] = index
		chosen[index] = true
	}
	produced := produced_categories(data)
	catch_all := forms.nplurals - 1
	mut mapping := PluralMapping{}
	for name in plural_category_names {
		if name in used {
			mapping.forms << PluralForm{
				category: name
				index:    used[name]
			}
			continue
		}
		if name !in produced {
			continue
		}
		// A category only decimals can produce has no gettext form of its own;
		// gettext's last form is the catch-all for exactly those numbers.
		if chosen[catch_all] {
			mapping.forms << PluralForm{
				category: name
				index:    catch_all
			}
			continue
		}
		report.warnings << Finding{
			file:     file
			severity: .warning
			message:  'the locale produces the CLDR category "${name}", but the Plural-Forms rule has no form for it'
		}
	}
	if mapping.forms.len == 0 {
		report.findings << Finding{
			file:     file
			severity: .error
			message:  'the Plural-Forms expression does not map any gettext form to a CLDR category'
		}
		return none
	}
	return mapping
}

// po_plural_header reads `nplurals` and `plural` from the `Plural-Forms` header.
fn po_plural_header(header string) ?PoPluralForms {
	for field in header.split('\n') {
		text := field.trim_space()
		if !text.starts_with('Plural-Forms:') {
			continue
		}
		mut nplurals := -1
		mut expression := ''
		for part in text[13..].split(';') {
			piece := part.trim_space()
			if piece.starts_with('nplurals=') {
				value := piece[9..].trim_space()
				if value != '' && value.bytes().all(it >= `0` && it <= `9`) {
					nplurals = value.int()
				}
			}
			if piece.starts_with('plural=') {
				expression = piece[7..].trim_space()
			}
		}
		if nplurals < 0 || expression == '' {
			return none
		}
		return PoPluralForms{
			nplurals:   nplurals
			expression: expression
		}
	}
	return none
}

// plural_probe_values returns the numbers the mapping is derived from: all
// small integers plus the magnitudes a modulus-based rule can distinguish.
fn plural_probe_values() []i64 {
	mut values := []i64{cap: 220}
	for i in 0 .. 201 {
		values << i64(i)
	}
	for n in [i64(1000), 10000, 100000, 1000000, 1000001, 1000002, 1000005, 10000000, 100000000,
		1000000000] {
		values << n
	}
	return values
}

// dominant_category picks the most frequent category, breaking a tie by the CLDR
// reporting order so the choice does not depend on map iteration.
fn dominant_category(counts map[string]int) string {
	mut best := ''
	mut best_count := -1
	for name in plural_category_names {
		count := counts[name] or { continue }
		if count > best_count {
			best = name
			best_count = count
		}
	}
	return best
}

// PluralOp is one node of a parsed gettext plural expression.
enum PluralOp {
	literal
	variable
	not
	mul
	div
	mod
	add
	sub
	less
	less_equal
	greater
	greater_equal
	equal
	not_equal
	and
	or
	conditional
}

// PluralNode is one node of the C expression in a `Plural-Forms` header; the
// child fields are optional because a leaf has none, and the parser fills every
// child its operator needs.
struct PluralNode {
	op    PluralOp
	value i64
	left  ?&PluralNode
	right ?&PluralNode
	third ?&PluralNode
}

// PluralParser parses the arithmetic, comparison, logical and conditional subset
// of C that gettext allows in a `plural=` field.
struct PluralParser {
	text string
mut:
	pos   int
	depth int
}

// parse_plural_expression compiles a `plural=` expression into a tree that is
// evaluated for each probe number.
fn parse_plural_expression(text string) !&PluralNode {
	if text.len > po_max_plural_length {
		return error('the expression is longer than ${po_max_plural_length} bytes')
	}
	mut parser := PluralParser{ text: text }
	node := parser.parse_conditional()!
	parser.skip_spaces()
	if parser.pos < parser.text.len {
		return error('unexpected "${parser.text[parser.pos..]}"')
	}
	return node
}

// skip_spaces advances over spaces and tabs.
fn (mut p PluralParser) skip_spaces() {
	for p.pos < p.text.len && (p.text[p.pos] == ` ` || p.text[p.pos] == `\t`) {
		p.pos++
	}
}

// peek returns the current byte, or 0 at the end of the expression.
fn (p &PluralParser) peek() u8 {
	if p.pos >= p.text.len {
		return 0
	}
	return p.text[p.pos]
}

// eat consumes op when it comes next.
fn (mut p PluralParser) eat(op string) bool {
	p.skip_spaces()
	if !p.text[p.pos..].starts_with(op) {
		return false
	}
	p.pos += op.len
	return true
}

// parse_conditional parses `cond ? then : else`, the lowest precedence level.
fn (mut p PluralParser) parse_conditional() !&PluralNode {
	condition := p.parse_or()!
	p.skip_spaces()
	if p.peek() != `?` {
		return condition
	}
	p.pos++
	then := p.parse_conditional()!
	p.skip_spaces()
	if p.peek() != `:` {
		return error('expected `:` after the condition')
	}
	p.pos++
	otherwise := p.parse_conditional()!
	return &PluralNode{
		op:    .conditional
		left:  condition
		right: then
		third: otherwise
	}
}

// parse_or parses `a || b`.
fn (mut p PluralParser) parse_or() !&PluralNode {
	mut node := p.parse_and()!
	for p.eat('||') {
		node = &PluralNode{
			op:    .or
			left:  node
			right: p.parse_and()!
		}
	}
	return node
}

// parse_and parses `a && b`.
fn (mut p PluralParser) parse_and() !&PluralNode {
	mut node := p.parse_equality()!
	for p.eat('&&') {
		node = &PluralNode{
			op:    .and
			left:  node
			right: p.parse_equality()!
		}
	}
	return node
}

// parse_equality parses `a == b` and `a != b`.
fn (mut p PluralParser) parse_equality() !&PluralNode {
	mut node := p.parse_relational()!
	for {
		if p.eat('==') {
			node = &PluralNode{
				op:    .equal
				left:  node
				right: p.parse_relational()!
			}
			continue
		}
		if p.eat('!=') {
			node = &PluralNode{
				op:    .not_equal
				left:  node
				right: p.parse_relational()!
			}
			continue
		}
		break
	}
	return node
}

// parse_relational parses the four ordering comparisons.
fn (mut p PluralParser) parse_relational() !&PluralNode {
	mut node := p.parse_additive()!
	for {
		mut op := PluralOp.less
		if p.eat('<=') {
			op = .less_equal
		} else if p.eat('>=') {
			op = .greater_equal
		} else if p.eat('<') {
			op = .less
		} else if p.eat('>') {
			op = .greater
		} else {
			break
		}
		node = &PluralNode{
			op:    op
			left:  node
			right: p.parse_additive()!
		}
	}
	return node
}

// parse_additive parses `a + b` and `a - b`.
fn (mut p PluralParser) parse_additive() !&PluralNode {
	mut node := p.parse_multiplicative()!
	for {
		mut op := PluralOp.add
		if p.eat('+') {
			op = .add
		} else if p.eat('-') {
			op = .sub
		} else {
			break
		}
		node = &PluralNode{
			op:    op
			left:  node
			right: p.parse_multiplicative()!
		}
	}
	return node
}

// parse_multiplicative parses `a * b`, `a / b` and `a % b`.
fn (mut p PluralParser) parse_multiplicative() !&PluralNode {
	mut node := p.parse_unary()!
	for {
		mut op := PluralOp.mul
		if p.eat('*') {
			op = .mul
		} else if p.eat('/') {
			op = .div
		} else if p.eat('%') {
			op = .mod
		} else {
			break
		}
		node = &PluralNode{
			op:    op
			left:  node
			right: p.parse_unary()!
		}
	}
	return node
}

// parse_unary parses a logical negation.
fn (mut p PluralParser) parse_unary() !&PluralNode {
	p.depth++
	defer {
		p.depth--
	}
	if p.depth > po_max_plural_depth {
		return error('the expression nests too deep (max ${po_max_plural_depth})')
	}
	if p.eat('!') {
		return &PluralNode{
			op:   .not
			left: p.parse_unary()!
		}
	}
	return p.parse_primary()!
}

// parse_primary parses a number, `n` or a parenthesized expression.
fn (mut p PluralParser) parse_primary() !&PluralNode {
	p.skip_spaces()
	if p.pos >= p.text.len {
		return error('unexpected end of the expression')
	}
	c := p.text[p.pos]
	if c == `(` {
		p.pos++
		node := p.parse_conditional()!
		if !p.eat(')') {
			return error('expected `)`')
		}
		return node
	}
	if c >= `0` && c <= `9` {
		start := p.pos
		for p.pos < p.text.len && p.text[p.pos] >= `0` && p.text[p.pos] <= `9` {
			p.pos++
		}
		return &PluralNode{
			op:    .literal
			value: p.text[start..p.pos].i64()
		}
	}
	if c == `n` {
		if p.pos + 1 < p.text.len && is_plural_ident_char(p.text[p.pos + 1]) {
			return error('unknown identifier "${p.text[p.pos..]}"')
		}
		p.pos++
		return &PluralNode{
			op: .variable
		}
	}
	return error('unexpected `${c.ascii_str()}`')
}

// is_plural_ident_char reports whether c can continue an identifier.
fn is_plural_ident_char(c u8) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)
		|| c == `_`
}

// required_child unwraps a child that the parser always fills; a missing one
// means the tree was built by hand and is incomplete.
fn required_child(child ?&PluralNode) !&PluralNode {
	return child or { error('incomplete plural expression') }
}

// eval_plural evaluates the expression for one value of `n`.
fn eval_plural(node &PluralNode, n i64) !i64 {
	match node.op {
		.literal {
			return node.value
		}
		.variable {
			return n
		}
		.not {
			return bool_value(eval_plural(required_child(node.left)!, n)! == 0)
		}
		.and {
			if eval_plural(required_child(node.left)!, n)! == 0 {
				return 0
			}
			return bool_value(eval_plural(required_child(node.right)!, n)! != 0)
		}
		.or {
			if eval_plural(required_child(node.left)!, n)! != 0 {
				return 1
			}
			return bool_value(eval_plural(required_child(node.right)!, n)! != 0)
		}
		.conditional {
			if eval_plural(required_child(node.left)!, n)! != 0 {
				return eval_plural(required_child(node.right)!, n)!
			}
			return eval_plural(required_child(node.third)!, n)!
		}
		else {}
	}
	left := eval_plural(required_child(node.left)!, n)!
	right := eval_plural(required_child(node.right)!, n)!
	if (node.op == .div || node.op == .mod) && right == 0 {
		return error('division by zero')
	}
	return match node.op {
		.mul { left * right }
		.div { left / right }
		.mod { left % right }
		.add { left + right }
		.sub { left - right }
		.less { bool_value(left < right) }
		.less_equal { bool_value(left <= right) }
		.greater { bool_value(left > right) }
		.greater_equal { bool_value(left >= right) }
		.equal { bool_value(left == right) }
		.not_equal { bool_value(left != right) }
		else { 0 }
	}
}

// bool_value turns a comparison result into the 0/1 C returns.
fn bool_value(value bool) i64 {
	return if value { 1 } else { 0 }
}
