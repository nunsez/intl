module parser

// Resource is the parsed content of one Fluent resource: messages and terms in
// source order.
pub struct Resource {
pub mut:
	messages []Message
	terms    []Term
}

// PatternPiece is one element of a value while it is parsed: literal text or the
// line break and indentation before a continuation line.
type PatternPiece = PatternIndent | string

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
// TODO: terms, placeables, select, function calls, reference cycles and parse
// errors with file/line/column. A broken entry is skipped; the rest of the
// resource still loads.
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
			else {
				return error('parser: expected a message id at ${tok.line}:${tok.col}')
			}
		}
	}
	return resource
}

// parse_message parses `id = value` and the attribute lines that follow it. A
// message may have no value when it has at least one attribute. Terms are not
// parsed yet.
fn (mut p Parser) parse_message(id Token) !Message {
	eq := p.t.next()!
	if eq.kind != .equal {
		return error('parser: expected `=` after `${id.value}` at ${eq.line}:${eq.col}')
	}
	if eq.line != id.line {
		return error('parser: `=` must be on the same line as `${id.value}` at ${eq.line}:${eq.col}')
	}
	value := p.parse_value()!
	mut attributes := []Attribute{}
	for !p.t.at_end() && p.t.current() == `.` {
		attributes << p.parse_attribute()!
	}
	if value.len == 0 && attributes.len == 0 {
		return error('parser: message `${id.value}` has no value at ${id.line}:${id.col}')
	}
	return Message{
		id:         id.value
		value:      value
		attributes: attributes
	}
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
			return error('parser: placeables are not supported yet at ${p.t.line}:${p.t.col}')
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

// dedent strips the common indent from every continuation line, merges adjacent
// text into one part and trims trailing whitespace from the pattern.
fn dedent(pieces []PatternPiece, common int) Pattern {
	mut parts := []Part{}
	for piece in pieces {
		text := match piece {
			PatternIndent {
				indent := if piece.spaces > common { piece.spaces - common } else { 0 }
				'\n'.repeat(piece.breaks) + ' '.repeat(indent)
			}
			string {
				piece
			}
		}
		if text == '' {
			continue
		}
		if parts.len > 0 && parts.last() is string {
			parts[parts.len - 1] = Part((parts.last() as string) + text)
			continue
		}
		parts << Part(text)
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
