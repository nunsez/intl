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

// parse parses Fluent text into messages and terms.
//
// TODO: select, function calls, reference cycles and parse errors with
// file/line/column. A broken entry is skipped; the rest of the resource still
// loads.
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

// parse_value parses what follows `=`: a pattern that starts on the same line, a
// block pattern that starts on the next indented line, or nothing. An empty
// pattern means the message has no value.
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
// after the closing brace. A placeable must stay on one line.
fn (mut p Parser) parse_placeable() !Placeable {
	open := p.t.next()!
	expr := p.parse_inline_expression()!
	close := p.t.next()!
	if close.kind != .close_brace {
		return error('parser: expected `}` at ${close.line}:${close.col}')
	}
	if close.line != open.line {
		return error('parser: a placeable must stay on one line at ${close.line}:${close.col}')
	}
	return Placeable{
		expr: Expression(expr)
	}
}

// parse_inline_expression parses the single expression inside a placeable: a
// variable, a string, a number, a message reference or a term reference.
fn (mut p Parser) parse_inline_expression() !InlineExpression {
	tok := p.t.next()!
	match tok.kind {
		.variable {
			return InlineExpression(VariableReference{
				name: tok.value
			})
		}
		.string {
			return InlineExpression(tok.value)
		}
		.number {
			n := number.num_str(tok.value) or {
				return error('parser: invalid number `${tok.value}` at ${tok.line}:${tok.col}')
			}
			return InlineExpression(n)
		}
		.id {
			return InlineExpression(MessageReference{
				id: tok.value
			})
		}
		.dash {
			return p.parse_term_reference(tok)!
		}
		else {
			return error('parser: expected an expression at ${tok.line}:${tok.col}')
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
