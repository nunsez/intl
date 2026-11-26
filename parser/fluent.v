module parser

import number

// Resource is the parsed content of one Fluent resource: messages and terms in
// source order.
pub struct Resource {
pub mut:
	messages []Message
	terms    []Term
}

// PatternPiece is one element of a value while it is parsed: literal text, a
// placeable or the line break and indentation before a continuation line.
type PatternPiece = PatternIndent | Placeable | string

// PatternIndent is the line break and indentation that precede a continuation
// line of a pattern.
struct PatternIndent {
	breaks int
	spaces int
}

// Parser turns Fluent text into a Resource. The tokenizer owns the cursor; the
// parser asks it for head tokens and for pattern text in turn.
struct Parser {
mut:
	t Tokenizer
}

// parse parses Fluent text into messages and terms. References that form a
// cycle, directly or through a term, are an error: rendering one would never
// terminate.
//
// TODO: parse errors with file/line/column. A broken entry is skipped; the rest
// of the resource still loads.
pub fn parse(text string) !Resource {
	mut p := Parser{
		t: new_tokenizer(text)
	}
	return p.parse_resource()
}

fn (mut p Parser) parse_resource() !Resource {
	mut resource := Resource{}
	for {
		tok := p.t.next()!
		match tok.kind {
			.eof {
				break
			}
			.comment {}
			.id {
				resource.messages << p.parse_message(tok)!
			}
			.dash {
				resource.terms << p.parse_term(tok)!
			}
			else {
				return error('parser: expected a message or a term id at ${tok.line}:${tok.col}')
			}
		}
	}
	check_reference_cycles(resource)!
	return resource
}

// parse_message parses `id = value` and the attribute lines that follow it. A
// message may have no value when it has at least one attribute.
fn (mut p Parser) parse_message(id Token) !Message {
	value, attributes := p.parse_entry_head(id, id.value)!
	if value.len == 0 && attributes.len == 0 {
		return error('parser: message `${id.value}` has no value at ${id.line}:${id.col}')
	}
	return Message{
		id:         id.value
		value:      value
		attributes: attributes
	}
}

// parse_term parses `-id = value` and the attribute lines that follow it. The
// cursor is at the dash. Unlike a message, a term always needs a value.
fn (mut p Parser) parse_term(dash Token) !Term {
	id := p.t.next()!
	if id.kind != .id {
		return error('parser: expected a term id after `-` at ${id.line}:${id.col}')
	}
	if id.line != dash.line {
		return error('parser: `-` and the term id must be on the same line at ${id.line}:${id.col}')
	}
	value, attributes := p.parse_entry_head(id, '-${id.value}')!
	if value.len == 0 {
		return error('parser: term `-${id.value}` has no value at ${dash.line}:${dash.col}')
	}
	return Term{
		id:         id.value
		value:      value
		attributes: attributes
	}
}

// parse_entry_head parses what follows an entry id: `= value` and the attribute
// lines after it. display is the id as written, for error messages.
fn (mut p Parser) parse_entry_head(id Token, display string) !(Pattern, []Attribute) {
	eq := p.t.next()!
	if eq.kind != .equal {
		return error('parser: expected `=` after `${display}` at ${eq.line}:${eq.col}')
	}
	if eq.line != id.line {
		return error('parser: `=` must be on the same line as `${display}` at ${eq.line}:${eq.col}')
	}
	value := p.parse_value()!
	mut attributes := []Attribute{}
	for !p.t.at_end() && p.t.current() == `.` {
		attributes << p.parse_attribute()!
	}
	return value, attributes
}

// parse_attribute parses one `.name = value` line. The cursor is at the dot; it
// is left at the first character of the next entry.
fn (mut p Parser) parse_attribute() !Attribute {
	dot := p.t.next()!
	name := p.t.next()!
	if name.kind != .id {
		return error('parser: expected an attribute name after `.` at ${name.line}:${name.col}')
	}
	if name.line != dot.line {
		return error('parser: `.` and the attribute name must be on the same line at ${name.line}:${name.col}')
	}
	eq := p.t.next()!
	if eq.kind != .equal {
		return error('parser: expected `=` after `.${name.value}` at ${eq.line}:${eq.col}')
	}
	if eq.line != name.line {
		return error('parser: `=` must be on the same line as `.${name.value}` at ${eq.line}:${eq.col}')
	}
	value := p.parse_value()!
	if value.len == 0 {
		return error('parser: attribute `.${name.value}` has no value at ${dot.line}:${dot.col}')
	}
	return Attribute{
		name:  name.value
		value: value
	}
}

// parse_value parses what follows `=` or a variant key: a pattern that starts
// on the same line, a block pattern that starts on the next indented line, or
// nothing. An empty pattern means the entry has no value.
fn (mut p Parser) parse_value() !Pattern {
	p.t.skip_blank_inline()
	if p.t.at_end() || p.t.current() == `\n` || p.t.current() == `\r` {
		start := p.t.scan_pattern_break()
		if !start.continues {
			return []Part{}
		}
		return p.parse_pattern(true, start.indent)!
	}
	return p.parse_pattern(false, 0)!
}

// parse_pattern parses a value pattern and leaves the cursor at the first
// character of the next entry.
//
// A block pattern starts on the line after `=`, so its first line counts towards
// the common indent; the line break before it is not part of the value.
fn (mut p Parser) parse_pattern(is_block bool, first_indent int) !Pattern {
	mut pieces := []PatternPiece{}
	mut common := -1
	if is_block {
		pieces << PatternPiece(PatternIndent{
			spaces: first_indent
		})
		common = first_indent
	}
	for {
		if p.t.at_end() {
			break
		}
		c := p.t.current()
		if c == `}` {
			return error('parser: unbalanced `}` at ${p.t.line}:${p.t.col}')
		}
		if c == `{` {
			pieces << PatternPiece(p.parse_placeable()!)
			continue
		}
		if c == `\n` || c == `\r` {
			line_break := p.t.scan_pattern_break()
			if !line_break.continues {
				break
			}
			if common < 0 || line_break.indent < common {
				common = line_break.indent
			}
			pieces << PatternPiece(PatternIndent{
				breaks: line_break.breaks
				spaces: line_break.indent
			})
			continue
		}
		pieces << PatternPiece(p.t.scan_text())
	}
	if common < 0 {
		common = 0
	}
	return dedent(pieces, common)
}

// parse_placeable parses one `{ expression }` placeable and leaves the cursor
// after the closing brace. An inline expression must stay on one line; a select
// spans lines, one variant per line.
fn (mut p Parser) parse_placeable() !Placeable {
	open := p.t.next()!
	first := p.t.next()!
	inline, next := p.parse_inline_expression(first)!
	mut expr := Expression(inline)
	mut close := next
	if next.kind == .arrow {
		if next.line != first.line {
			return error('parser: `->` must be on the same line as the selector at ${next.line}:${next.col}')
		}
		select_expr, select_close := p.parse_select(inline)!
		expr = Expression(select_expr)
		close = select_close
	}
	if close.kind != .close_brace {
		return error('parser: expected `}` at ${close.line}:${close.col}')
	}
	if expr is InlineExpression && close.line != open.line {
		return error('parser: a placeable must stay on one line at ${close.line}:${close.col}')
	}
	return Placeable{
		expr: expr
	}
}

// parse_select parses the variants that follow `->`. The cursor is after the
// arrow; the returned token is the closing brace of the placeable. Every select
// needs at least one variant and exactly one default variant.
fn (mut p Parser) parse_select(selector InlineExpression) !(SelectExpression, Token) {
	mut variants := []Variant{}
	mut has_default := false
	for {
		start := p.t.next()!
		mut is_default := false
		mut key_start := start
		if start.kind == .star {
			if has_default {
				return error('parser: a select must have exactly one default variant at ${start.line}:${start.col}')
			}
			is_default = true
			key_start = p.t.next()!
		}
		if key_start.kind == .close_brace {
			if is_default {
				return error('parser: expected `[` after `*` at ${key_start.line}:${key_start.col}')
			}
			if variants.len == 0 {
				return error('parser: a select needs at least one variant at ${key_start.line}:${key_start.col}')
			}
			if !has_default {
				return error('parser: a select needs a default variant at ${key_start.line}:${key_start.col}')
			}
			return SelectExpression{
				selector: selector
				variants: variants
			}, key_start
		}
		if key_start.kind != .open_bracket {
			return error('parser: expected a variant or `}` at ${key_start.line}:${key_start.col}')
		}
		key := p.parse_variant_key()!
		close_bracket := p.t.next()!
		if close_bracket.kind != .close_bracket {
			return error('parser: expected `]` at ${close_bracket.line}:${close_bracket.col}')
		}
		if close_bracket.line != key_start.line {
			return error('parser: a variant key must stay on one line at ${close_bracket.line}:${close_bracket.col}')
		}
		value := p.parse_value()!
		variants << Variant{
			key:     key
			value:   value
			default: is_default
		}
		if is_default {
			has_default = true
		}
	}
}

// parse_variant_key parses the key between `[` and `]`: a number or an
// identifier. Both are stored as written.
fn (mut p Parser) parse_variant_key() !VariantKey {
	tok := p.t.next()!
	match tok.kind {
		.number {
			n := number.num_str(tok.value) or {
				return error('parser: invalid number `${tok.value}` at ${tok.line}:${tok.col}')
			}
			return VariantKey(n)
		}
		.id {
			return VariantKey(tok.value)
		}
		else {
			return error('parser: expected a variant key at ${tok.line}:${tok.col}')
		}
	}
}

// parse_inline_expression parses an expression given its first token and
// returns it with the token that follows it: the caller reads that token as a
// closing brace, an arrow, a comma or a named-argument colon.
fn (mut p Parser) parse_inline_expression(first Token) !(InlineExpression, Token) {
	match first.kind {
		.variable {
			return InlineExpression(VariableReference{
				name: first.value
			}), p.t.next()!
		}
		.string, .number {
			return parse_literal(first)!, p.t.next()!
		}
		.id {
			next := p.t.next()!
			if next.kind == .open_paren {
				call := p.parse_call(first)!
				return InlineExpression(call), p.t.next()!
			}
			return InlineExpression(MessageReference{
				id: first.value
			}), next
		}
		.dash {
			return p.parse_term_reference(first)!, p.t.next()!
		}
		else {
			return error('parser: expected an expression at ${first.line}:${first.col}')
		}
	}
}

// parse_call parses a call's arguments and leaves the cursor after the closing
// parenthesis. Positional arguments are inline expressions; a named argument
// value is a string or a number literal, as in the Fluent grammar.
fn (mut p Parser) parse_call(callee Token) !FunctionCall {
	mut positional := []InlineExpression{}
	mut named := []NamedArgument{}
	mut tok := p.t.next()!
	if tok.kind == .close_paren {
		return FunctionCall{
			callee: callee.value
		}
	}
	for {
		expr, next := p.parse_inline_expression(tok)!
		mut separator := next
		if next.kind == .colon {
			name := match expr {
				MessageReference { expr.id }
				else {
					return error('parser: expected an argument name before `:` at ${next.line}:${next.col}')
				}
			}
			value, after := p.parse_named_value(name)!
			named << NamedArgument{
				name:  name
				value: value
			}
			separator = after
		} else {
			positional << expr
		}
		match separator.kind {
			.comma {
				tok = p.t.next()!
			}
			.close_paren {
				return FunctionCall{
					callee:     callee.value
					positional: positional
					named:      named
				}
			}
			else {
				return error('parser: expected `,` or `)` at ${separator.line}:${separator.col}')
			}
		}
	}
}

// parse_named_value parses the value of a named argument. The cursor is after
// the colon; only a string or a number literal is allowed.
fn (mut p Parser) parse_named_value(name string) !(InlineExpression, Token) {
	tok := p.t.next()!
	value := parse_literal(tok) or {
		return error('parser: expected a string or a number as the value of `${name}` at ${tok.line}:${tok.col}')
	}
	return value, p.t.next()!
}

// parse_literal parses a string or a number literal token into an inline
// expression; any other token is an error.
fn parse_literal(tok Token) !InlineExpression {
	match tok.kind {
		.string {
			return InlineExpression(tok.value)
		}
		.number {
			n := number.num_str(tok.value) or {
				return error('parser: invalid number `${tok.value}` at ${tok.line}:${tok.col}')
			}
			return InlineExpression(n)
		}
		else {
			return error('parser: expected a string or a number at ${tok.line}:${tok.col}')
		}
	}
}

// parse_term_reference parses `-id` inside a placeable. The cursor is at the
// dash; the id must stay on the same line.
fn (mut p Parser) parse_term_reference(dash Token) !InlineExpression {
	id := p.t.next()!
	if id.kind != .id {
		return error('parser: expected a term id after `-` at ${id.line}:${id.col}')
	}
	if id.line != dash.line {
		return error('parser: `-` and the term id must be on the same line at ${id.line}:${id.col}')
	}
	return InlineExpression(TermReference{
		id: id.value
	})
}

// dedent strips the common indent from every continuation line, merges adjacent
// text into one part and trims trailing whitespace from the pattern.
fn dedent(pieces []PatternPiece, common int) Pattern {
	mut parts := []Part{}
	for piece in pieces {
		match piece {
			Placeable {
				parts << Part(piece)
			}
			PatternIndent {
				indent := if piece.spaces > common { piece.spaces - common } else { 0 }
				append_text(mut parts, '\n'.repeat(piece.breaks) + ' '.repeat(indent))
			}
			string {
				append_text(mut parts, piece)
			}
		}
	}
	// The last part of a pattern never keeps trailing spaces or line breaks.
	if parts.len > 0 && parts.last() is string {
		last := (parts.last() as string).trim_right(' \n\r')
		if last == '' {
			parts.delete_last()
		} else {
			parts[parts.len - 1] = Part(last)
		}
	}
	return parts
}

// CycleState is the depth-first search colour of a message or a term: not
// visited yet, on the current reference path, or fully explored.
enum CycleState {
	unvisited
	visiting
	done
}

// check_reference_cycles rejects a resource whose references form a cycle. A
// node is named as written in the source: `footer` for a message, `-brand` for
// a term, so the two namespaces stay apart and the error names what the author
// sees.
fn check_reference_cycles(resource Resource) ! {
	mut graph := map[string][]string{}
	for message in resource.messages {
		graph[message.id] = reference_targets(message.value, message.attributes)
	}
	for term in resource.terms {
		graph['-${term.id}'] = reference_targets(term.value, term.attributes)
	}
	mut state := map[string]CycleState{}
	mut path := []string{}
	// Entries are walked in source order, so the reported cycle does not depend
	// on map iteration order.
	for message in resource.messages {
		check_cycles_from(message.id, graph, mut state, mut path)!
	}
	for term in resource.terms {
		check_cycles_from('-${term.id}', graph, mut state, mut path)!
	}
}

// check_cycles_from walks the references of one node depth first. A reference
// to a node that is already on the path closes a cycle; a reference to an id
// this resource does not define cannot close one.
fn check_cycles_from(name string, graph map[string][]string, mut state map[string]CycleState, mut path []string) ! {
	if (state[name] or { CycleState.unvisited }) == .done {
		return
	}
	state[name] = .visiting
	path << name
	targets := graph[name] or { []string{} }
	for target in targets {
		match state[target] or { CycleState.unvisited } {
			.visiting {
				idx := path.index(target)
				if idx >= 0 {
					mut cycle := path[idx..].clone()
					cycle << target
					return error('parser: reference cycle: ${cycle.join(' -> ')}')
				}
			}
			.unvisited {
				if target in graph {
					check_cycles_from(target, graph, mut state, mut path)!
				}
			}
			.done {}
		}
	}
	path.delete_last()
	state[name] = .done
}

// reference_targets collects the message and term references of an entry in
// source order: its value first, then its attributes.
fn reference_targets(value Pattern, attributes []Attribute) []string {
	mut targets := []string{}
	collect_pattern_references(value, mut targets)
	for attribute in attributes {
		collect_pattern_references(attribute.value, mut targets)
	}
	return targets
}

fn collect_pattern_references(pattern Pattern, mut targets []string) {
	for part in pattern {
		match part {
			Placeable {
				collect_expression_references(part.expr, mut targets)
			}
			string {}
		}
	}
}

// collect_expression_references walks every expression of a pattern. Both
// matches are exhaustive: a new AST variant breaks the build here, so no
// reference can be added to the grammar without being checked for cycles.
fn collect_expression_references(expr Expression, mut targets []string) {
	match expr {
		InlineExpression {
			collect_inline_references(expr, mut targets)
		}
		SelectExpression {
			collect_inline_references(expr.selector, mut targets)
			for variant in expr.variants {
				collect_pattern_references(variant.value, mut targets)
			}
		}
	}
}

fn collect_inline_references(expr InlineExpression, mut targets []string) {
	match expr {
		FunctionCall {
			for argument in expr.positional {
				collect_inline_references(argument, mut targets)
			}
			for argument in expr.named {
				collect_inline_references(argument.value, mut targets)
			}
		}
		MessageReference {
			targets << expr.id
		}
		TermReference {
			targets << '-${expr.id}'
		}
		number.Number {}
		VariableReference {}
		string {}
	}
}

// append_text adds text to the pattern, merging it into the previous part when
// that part is text too.
fn append_text(mut parts []Part, text string) {
	if text == '' {
		return
	}
	if parts.len > 0 && parts.last() is string {
		parts[parts.len - 1] = Part((parts.last() as string) + text)
		return
	}
	parts << Part(text)
}
