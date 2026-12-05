module parser

import errors
import number

// max_nesting_depth bounds placeable and function-call nesting. Untrusted
// resources come from translation systems, and unbounded recursion would
// exhaust the stack instead of producing a diagnostic.
const max_nesting_depth = 64

// max_reference_depth bounds the reference chain walked by the cycle check.
// The deepest chain in a hand-written resource is a handful of entries.
const max_reference_depth = 128

// max_resource_bytes bounds one resource file. Untrusted resources come from
// translation systems, and parsing costs a multiple of the source size, so a
// file over the limit is rejected instead of being turned into an AST.
pub const max_resource_bytes = 4 << 20

// max_entries bounds the messages and terms of one resource file. Source bytes
// alone do not bound the AST: a one-line entry costs about 1.5 KiB of memory, so
// a small file of tiny entries is the expensive shape.
const max_entries = 20_000

// Resource is the parsed content of one Fluent resource: messages and terms in
// source order.
pub struct Resource {
mut:
	// message_index and term_index map an id to its position in the slices, so a
	// lookup does not scan the resource. They are rebuilt by build_index.
	message_index map[string]int
	term_index    map[string]int
pub mut:
	messages []Message
	terms    []Term
}

// build_index rebuilds the id lookup tables. parse and the loader call it after
// filling a resource; a resource assembled by hand must call it before a lookup
// can find its entries.
pub fn (mut r Resource) build_index() {
	mut messages := map[string]int{}
	for i, message in r.messages {
		messages[message.id] = i
	}
	r.message_index = messages
	mut terms := map[string]int{}
	for i, term in r.terms {
		terms[term.id] = i
	}
	r.term_index = terms
}

// message returns the message with the given id, or none.
pub fn (r &Resource) message(id string) ?Message {
	return r.messages[r.message_index[id] or { return none }]
}

// term returns the term with the given id, or none.
pub fn (r &Resource) term(id string) ?Term {
	return r.terms[r.term_index[id] or { return none }]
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
	t     Tokenizer
	depth int
}

// ParseConfig tunes one parse call. It is a trailing @[params] parameter, so a
// plain call keeps the default behaviour.
@[params]
pub struct ParseConfig {
pub:
	// skip_cycle_check turns off the per-resource cycle check. A caller that
	// merges several resources and checks the merged result must set it: the
	// merged resource contains every reference the per-file pass would walk.
	skip_cycle_check bool
}

// parse parses Fluent text into a resource. A broken entry is reported in the
// returned diagnostics and skipped, so one bad message cannot take the whole
// resource down; file names the source in those diagnostics.
//
// A reference cycle, a resource that is too large or one with too many entries
// is returned as an error instead of a diagnostic: it belongs to the resource as
// a whole, and such a resource can never be rendered.
pub fn parse(text string, file string, config ParseConfig) !(Resource, []errors.ParseError) {
	if text.len > max_resource_bytes {
		return errors.ParseError{
			file:    file
			line:    1
			column:  1
			message: 'resource is too large (${text.len} bytes, max ${max_resource_bytes})'
		}
	}
	mut p := Parser{
		t: new_tokenizer(text, file)
	}
	return p.parse_resource(config)
}

fn (mut p Parser) parse_resource(config ParseConfig) !(Resource, []errors.ParseError) {
	mut resource := Resource{}
	mut diagnostics := []errors.ParseError{}
	mut entries := 0
	for {
		tok := p.t.next() or {
			diagnostics << p.diagnostic(err)
			p.t.skip_to_next_entry()
			continue
		}
		match tok.kind {
			.eof {
				break
			}
			.comment {}
			.id {
				start := p.t.token_pos
				message := p.parse_message(tok, start) or {
					diagnostics << p.diagnostic(err)
					p.t.skip_to_next_entry()
					continue
				}
				resource.messages << message
				entries++
			}
			.dash {
				start := p.t.token_pos
				term := p.parse_term(tok, start) or {
					diagnostics << p.diagnostic(err)
					p.t.skip_to_next_entry()
					continue
				}
				resource.terms << term
				entries++
			}
			else {
				diagnostics << p.error_at_token(tok, 'expected a message or a term id')
				p.t.skip_to_next_entry()
			}
		}
		if entries > max_entries {
			return p.error_at_token(tok, 'resource has too many entries (max ${max_entries})')
		}
	}
	if !config.skip_cycle_check {
		check_reference_cycles(resource)!
	}
	resource.build_index()
	return resource, diagnostics
}

// error_at builds a parse error at a 1-based source position.
fn (p &Parser) error_at(line int, column int, message string) errors.ParseError {
	return errors.ParseError{
		file:    p.t.file
		line:    line
		column:  column
		message: message
	}
}

// error_at_token builds a parse error at the position of tok.
fn (p &Parser) error_at_token(tok Token, message string) errors.ParseError {
	return p.error_at(tok.line, tok.col, message)
}

// diagnostic turns a caught error into a parse error. Tokenizer errors already
// carry a position; anything else is reported at the current cursor.
fn (p &Parser) diagnostic(err IError) errors.ParseError {
	if err is errors.ParseError {
		return err
	}
	return p.error_at(p.t.line, p.t.col, err.msg())
}

// parse_message parses `id = value` and the attribute lines that follow it. A
// message may have no value when it has at least one attribute.
fn (mut p Parser) parse_message(id Token, start int) !Message {
	value, attributes := p.parse_entry_head(id, id.value)!
	if value.len == 0 && attributes.len == 0 {
		return p.error_at_token(id, 'message `${id.value}` has no value')
	}
	return Message{
		id:         id.value
		value:      value
		attributes: attributes
		span:       Span{
			start: start
			end:   p.entry_end()
		}
	}
}

// parse_term parses `-id = value` and the attribute lines that follow it. The
// cursor is at the dash. Unlike a message, a term always needs a value.
fn (mut p Parser) parse_term(dash Token, start int) !Term {
	id := p.t.next()!
	if id.kind != .id {
		return p.error_at_token(id, 'expected a term id after `-`')
	}
	if id.line != dash.line {
		return p.error_at_token(id, '`-` and the term id must be on the same line')
	}
	value, attributes := p.parse_entry_head(id, '-${id.value}')!
	if value.len == 0 {
		return p.error_at_token(dash, 'term `-${id.value}` has no value')
	}
	return Term{
		id:         id.value
		value:      value
		attributes: attributes
		span:       Span{
			start: start
			end:   p.entry_end()
		}
	}
}

// entry_end returns the offset just past the last content byte of the entry that
// was just parsed. The cursor has already crossed the line breaks and the
// indentation before the next entry, so the trailing whitespace is trimmed; a
// pattern never keeps trailing spaces or line breaks, so the trim cannot cut
// into a value.
fn (p &Parser) entry_end() int {
	mut end := if p.t.pos < p.t.text.len { p.t.pos } else { p.t.text.len }
	for end > 0 {
		match p.t.text[end - 1] {
			` `, `\t`, `\n`, `\r` {
				end--
			}
			else {
				break
			}
		}
	}
	return end
}

// parse_entry_head parses what follows an entry id: `= value` and the attribute
// lines after it. display is the id as written, for error messages.
fn (mut p Parser) parse_entry_head(id Token, display string) !(Pattern, []Attribute) {
	eq := p.t.next()!
	if eq.kind != .equal {
		return p.error_at_token(eq, 'expected `=` after `${display}`')
	}
	if eq.line != id.line {
		return p.error_at_token(eq, '`=` must be on the same line as `${display}`')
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
		return p.error_at_token(name, 'expected an attribute name after `.`')
	}
	if name.line != dot.line {
		return p.error_at_token(name, '`.` and the attribute name must be on the same line')
	}
	eq := p.t.next()!
	if eq.kind != .equal {
		return p.error_at_token(eq, 'expected `=` after `.${name.value}`')
	}
	if eq.line != name.line {
		return p.error_at_token(eq, '`=` must be on the same line as `.${name.value}`')
	}
	value := p.parse_value()!
	if value.len == 0 {
		return p.error_at_token(dot, 'attribute `.${name.value}` has no value')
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
			return p.error_at(p.t.line, p.t.col, 'unbalanced `}`')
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
	p.depth++
	defer {
		p.depth--
	}
	if p.depth > max_nesting_depth {
		return p.error_at(p.t.line, p.t.col, 'nesting is too deep (max ${max_nesting_depth})')
	}
	open := p.t.next()!
	first := p.t.next()!
	inline, next := p.parse_inline_expression(first)!
	mut expr := Expression(inline)
	mut close := next
	if next.kind == .arrow {
		if next.line != first.line {
			return p.error_at_token(next, '`->` must be on the same line as the selector')
		}
		if inline is FunctionCall {
			return p.error_at_token(next, 'function calls as select selectors are not supported')
		}
		if inline is MessageReference {
			return p.error_at_token(next, 'message references as select selectors are not supported')
		}
		if inline is TermReference {
			return p.error_at_token(next, 'term references as select selectors are not supported')
		}
		select_expr, select_close := p.parse_select(inline)!
		expr = Expression(select_expr)
		close = select_close
	}
	if close.kind != .close_brace {
		return p.error_at_token(close, 'expected `}`')
	}
	if expr is InlineExpression && close.line != open.line {
		return p.error_at_token(close, 'a placeable must stay on one line')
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
	mut seen_keys := map[string]bool{}
	for {
		start := p.t.next()!
		mut is_default := false
		mut key_start := start
		if start.kind == .star {
			if has_default {
				return p.error_at_token(start, 'a select must have exactly one default variant')
			}
			is_default = true
			key_start = p.t.next()!
		}
		if key_start.kind == .close_brace {
			if is_default {
				return p.error_at_token(key_start, 'expected `[` after `*`')
			}
			if variants.len == 0 {
				return p.error_at_token(key_start, 'a select needs at least one variant')
			}
			if !has_default {
				return p.error_at_token(key_start, 'a select needs a default variant')
			}
			return SelectExpression{
				selector: selector
				variants: variants
			}, key_start
		}
		if key_start.kind != .open_bracket {
			return p.error_at_token(key_start, 'expected a variant or `}`')
		}
		key := p.parse_variant_key()!
		identity := variant_key_identity(key)
		if identity in seen_keys {
			return p.error_at_token(key_start, 'duplicate variant key "[${key.str()}]"')
		}
		seen_keys[identity] = true
		close_bracket := p.t.next()!
		if close_bracket.kind != .close_bracket {
			return p.error_at_token(close_bracket, 'expected `]`')
		}
		if close_bracket.line != key_start.line {
			return p.error_at_token(close_bracket, 'a variant key must stay on one line')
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

// variant_key_identity is the identity two variant keys share when the
// renderer would treat them as the same key: a string by text, a number by
// value, so `[1]` and `[1.0]` collide.
pub fn variant_key_identity(key VariantKey) string {
	return match key {
		string { 's:${key}' }
		number.Number {
			// An integer-valued key prints without a fraction, so `[1]` and `[1.0]`
			// share an identity and a label. Non-integers keep their decimal form.
			integer := i64(key.value)
			if f64(integer) == key.value {
				'n:${integer}'
			} else {
				'n:${key.value}'
			}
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
				return p.error_at_token(tok, 'invalid number `${tok.value}`')
			}
			return VariantKey(n)
		}
		.id {
			return VariantKey(tok.value)
		}
		else {
			return p.error_at_token(tok, 'expected a variant key')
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
			return p.parse_literal(first)!, p.t.next()!
		}
		.id {
			next := p.t.next()!
			if next.kind == .open_paren {
				call := p.parse_call(first)!
				return InlineExpression(call), p.t.next()!
			}
			if next.kind == .dot {
				return p.error_at_token(next, 'attribute references are not supported')
			}
			return InlineExpression(MessageReference{
				id: first.value
			}), next
		}
		.dash {
			expr := p.parse_term_reference(first)!
			next := p.t.next()!
			if next.kind == .dot {
				return p.error_at_token(next, 'attribute references are not supported')
			}
			if next.kind == .open_paren {
				return p.error_at_token(next, 'term references with arguments are not supported')
			}
			return expr, next
		}
		else {
			return p.error_at_token(first, 'expected an expression')
		}
	}
}

// parse_call parses a call's arguments and leaves the cursor after the closing
// parenthesis. Positional arguments are inline expressions; a named argument
// value is a string or a number literal, as in the Fluent grammar. A call name
// starts with an uppercase letter, so a lowercase name is a message reference
// with arguments, which this parser does not support.
fn (mut p Parser) parse_call(callee Token) !FunctionCall {
	if !is_function_name(callee.value) {
		return p.error_at_token(callee, 'message references with arguments are not supported')
	}
	p.depth++
	defer {
		p.depth--
	}
	if p.depth > max_nesting_depth {
		return p.error_at(p.t.line, p.t.col, 'nesting is too deep (max ${max_nesting_depth})')
	}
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
					return p.error_at_token(next, 'expected an argument name before `:`')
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
				return p.error_at_token(separator, 'expected `,` or `)`')
			}
		}
	}
}

// parse_named_value parses the value of a named argument. The cursor is after
// the colon; only a string or a number literal is allowed.
fn (mut p Parser) parse_named_value(name string) !(InlineExpression, Token) {
	tok := p.t.next()!
	if tok.kind == .variable {
		return p.error_at_token(tok, 'variable references in named arguments are not supported')
	}
	value := p.parse_literal(tok) or {
		return p.error_at_token(tok, 'expected a string or a number as the value of `${name}`')
	}
	return value, p.t.next()!
}

// parse_literal parses a string or a number literal token into an inline
// expression; any other token is an error.
fn (p &Parser) parse_literal(tok Token) !InlineExpression {
	match tok.kind {
		.string {
			return InlineExpression(tok.value)
		}
		.number {
			n := number.num_str(tok.value) or {
				return p.error_at_token(tok, 'invalid number `${tok.value}`')
			}
			return InlineExpression(n)
		}
		else {
			return p.error_at_token(tok, 'expected a string or a number')
		}
	}
}

// parse_term_reference parses `-id` inside a placeable. The cursor is at the
// dash; the id must stay on the same line.
fn (mut p Parser) parse_term_reference(dash Token) !InlineExpression {
	id := p.t.next()!
	if id.kind != .id {
		return p.error_at_token(id, 'expected a term id after `-`')
	}
	if id.line != dash.line {
		return p.error_at_token(id, '`-` and the term id must be on the same line')
	}
	return InlineExpression(TermReference{
		id: id.value
	})
}

// is_function_name reports whether name follows the Fluent convention for a
// function name: it starts with an uppercase ASCII letter.
fn is_function_name(name string) bool {
	if name.len == 0 {
		return false
	}
	return name[0] >= `A` && name[0] <= `Z`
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
//
// parse runs it on every resource; a caller that merges several resources into
// one must run it again on the result, because a cycle may span two files.
pub fn check_reference_cycles(resource Resource) ! {
	cycles := reference_cycles(resource)!
	if cycles.len > 0 {
		return error('parser: reference cycle: ${cycles[0]}')
	}
}

// reference_cycles returns every reference cycle in the resource, each as a
// `a -> b -> a` path. Entries are walked in source order, so the result is
// deterministic. A caller that reports findings uses this instead of the
// first-error wrapper above.
pub fn reference_cycles(resource Resource) ![]string {
	mut graph := map[string][]string{}
	for message in resource.messages {
		graph[message.id] = reference_targets(message.value, message.attributes)
	}
	for term in resource.terms {
		graph['-${term.id}'] = reference_targets(term.value, term.attributes)
	}
	mut state := map[string]CycleState{}
	mut path := []string{}
	mut cycles := []string{}
	for message in resource.messages {
		collect_cycles_from(message.id, graph, mut state, mut path, 0, mut cycles)!
	}
	for term in resource.terms {
		collect_cycles_from('-${term.id}', graph, mut state, mut path, 0, mut cycles)!
	}
	return cycles
}

// collect_cycles_from walks the references of one node depth first and records
// every cycle it closes. A node is marked done after its subtree, so a cycle is
// reported once even when several paths reach it.
fn collect_cycles_from(name string, graph map[string][]string, mut state map[string]CycleState, mut path []string, depth int, mut cycles []string) ! {
	if depth > max_reference_depth {
		return error('parser: reference chain is too deep (max ${max_reference_depth})')
	}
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
					cycles << cycle.join(' -> ')
				}
			}
			.unvisited {
				if target in graph {
					collect_cycles_from(target, graph, mut state, mut path, depth + 1, mut cycles)!
				}
			}
			.done {}
		}
	}
	path.delete_last()
	state[name] = .done
}

// MissingReference is one reference target the resource does not define. entry
// is the message id or the term id with its leading '-', and target uses the
// same spelling: `footer` for a message, `-brand` for a term.
pub struct MissingReference {
pub:
	entry  string
	target string
}

// missing_references returns every message and term reference whose target is
// not defined in the same resource, in source order. A message reference and a
// term reference live in separate namespaces, so `footer` and `-footer` are
// different targets. The function does not follow references: one entry is
// enough to report a missing target, and a reference cycle is reported by
// check_reference_cycles.
pub fn missing_references(resource Resource) []MissingReference {
	mut message_ids := map[string]bool{}
	for message in resource.messages {
		message_ids[message.id] = true
	}
	mut term_ids := map[string]bool{}
	for term in resource.terms {
		term_ids[term.id] = true
	}
	mut missing := []MissingReference{}
	mut seen := map[string]bool{}
	for message in resource.messages {
		for target in reference_targets(message.value, message.attributes) {
			if reference_exists(target, message_ids, term_ids) {
				continue
			}
			key := '${message.id}|${target}'
			if key in seen {
				continue
			}
			seen[key] = true
			missing << MissingReference{
				entry:  message.id
				target: target
			}
		}
	}
	for term in resource.terms {
		entry := '-${term.id}'
		for target in reference_targets(term.value, term.attributes) {
			if reference_exists(target, message_ids, term_ids) {
				continue
			}
			key := '${entry}|${target}'
			if key in seen {
				continue
			}
			seen[key] = true
			missing << MissingReference{
				entry:  entry
				target: target
			}
		}
	}
	return missing
}

// reference_exists reports whether target names a message or a term of the
// resource. A leading '-' marks the term namespace.
fn reference_exists(target string, message_ids map[string]bool, term_ids map[string]bool) bool {
	if target.starts_with('-') {
		return target[1..] in term_ids
	}
	return target in message_ids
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
