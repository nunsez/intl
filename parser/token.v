module parser

import encoding.utf8
import errors
import strings

// TokenKind is the lexical class of a token produced by the Fluent tokenizer.
enum TokenKind {
	eof
	id
	equal
	dot
	dash
	open_brace
	close_brace
	string
	comment
	variable
	number
	arrow
	open_bracket
	close_bracket
	star
	open_paren
	close_paren
	comma
	colon
}

// Token is one lexical unit of a Fluent resource. Positions are 1-based, the
// column counts runes, not bytes.
struct Token {
	kind  TokenKind
	value string
	line  int
	col   int
}

// PatternBreak is what scanning the line break after a pattern line found: how
// many line breaks it crossed, the width of the next line's indentation and
// whether that line continues the pattern.
struct PatternBreak {
	breaks    int
	indent    int
	continues bool
}

// Tokenizer scans a Fluent resource in head mode: identifiers, punctuation,
// strings and comments. Pattern text is scanned by its own methods over the same
// cursor.
struct Tokenizer {
mut:
	text string
	pos  int
	line int
	col  int
}

// new_tokenizer returns a tokenizer positioned at the start of text.
fn new_tokenizer(text string) Tokenizer {
	return Tokenizer{
		text: text
		line: 1
		col:  1
	}
}

// next returns the next token, skipping spaces and line breaks. At the end of
// the input it returns an eof token on every call.
fn (mut t Tokenizer) next() !Token {
	t.skip_whitespace()
	line, col := t.line, t.col
	if t.pos >= t.text.len {
		return Token{
			kind: .eof
			line: line
			col:  col
		}
	}
	match t.text[t.pos] {
		`=` {
			t.advance()
			return Token{
				kind: .equal
				line: line
				col:  col
			}
		}
		`.` {
			t.advance()
			return Token{
				kind: .dot
				line: line
				col:  col
			}
		}
		`-` {
			if t.pos + 1 < t.text.len && t.text[t.pos + 1] == `>` {
				t.advance()
				t.advance()
				return Token{
					kind: .arrow
					line: line
					col:  col
				}
			}
			if t.pos + 1 < t.text.len && is_digit(t.text[t.pos + 1]) {
				return t.scan_number()
			}
			t.advance()
			return Token{
				kind: .dash
				line: line
				col:  col
			}
		}
		`$` {
			return t.scan_variable()!
		}
		`0`...`9` {
			return t.scan_number()
		}
		`{` {
			t.advance()
			return Token{
				kind: .open_brace
				line: line
				col:  col
			}
		}
		`}` {
			t.advance()
			return Token{
				kind: .close_brace
				line: line
				col:  col
			}
		}
		`[` {
			t.advance()
			return Token{
				kind: .open_bracket
				line: line
				col:  col
			}
		}
		`]` {
			t.advance()
			return Token{
				kind: .close_bracket
				line: line
				col:  col
			}
		}
		`*` {
			t.advance()
			return Token{
				kind: .star
				line: line
				col:  col
			}
		}
		`(` {
			t.advance()
			return Token{
				kind: .open_paren
				line: line
				col:  col
			}
		}
		`)` {
			t.advance()
			return Token{
				kind: .close_paren
				line: line
				col:  col
			}
		}
		`,` {
			t.advance()
			return Token{
				kind: .comma
				line: line
				col:  col
			}
		}
		`:` {
			t.advance()
			return Token{
				kind: .colon
				line: line
				col:  col
			}
		}
		`"` {
			return t.scan_string()!
		}
		`#` {
			return t.scan_comment()
		}
		else {
			if is_id_start(t.text[t.pos]) {
				return t.scan_id()
			}
			r, _ := utf8.decode_rune_at(t.text, t.pos)
			return errors.IntlError{
				message: 'parser: unexpected character `${r.str()}` at ${line}:${col}'
			}
		}
	}
}

// scan_id scans an identifier: `[A-Za-z][A-Za-z0-9_-]*`.
fn (mut t Tokenizer) scan_id() Token {
	line, col := t.line, t.col
	start := t.pos
	for t.pos < t.text.len && is_id_char(t.text[t.pos]) {
		t.advance()
	}
	return Token{
		kind:  .id
		value: t.text[start..t.pos]
		line:  line
		col:   col
	}
}

// scan_number scans a Fluent number literal: `-? digit+ ('.' digit+)?`.
fn (mut t Tokenizer) scan_number() Token {
	line, col := t.line, t.col
	start := t.pos
	if t.text[t.pos] == `-` {
		t.advance()
	}
	for t.pos < t.text.len && is_digit(t.text[t.pos]) {
		t.advance()
	}
	if t.pos + 1 < t.text.len && t.text[t.pos] == `.` && is_digit(t.text[t.pos + 1]) {
		t.advance()
		for t.pos < t.text.len && is_digit(t.text[t.pos]) {
			t.advance()
		}
	}
	return Token{
		kind:  .number
		value: t.text[start..t.pos]
		line:  line
		col:   col
	}
}

// scan_variable scans a `$name` reference. The `$` must be followed by an
// identifier immediately; the value is the name without the `$`.
fn (mut t Tokenizer) scan_variable() !Token {
	line, col := t.line, t.col
	t.advance() // the dollar sign
	if t.pos >= t.text.len || !is_id_start(t.text[t.pos]) {
		return errors.IntlError{
			message: 'parser: expected a variable name after `$` at ${line}:${col}'
		}
	}
	start := t.pos
	for t.pos < t.text.len && is_id_char(t.text[t.pos]) {
		t.advance()
	}
	return Token{
		kind:  .variable
		value: t.text[start..t.pos]
		line:  line
		col:   col
	}
}

// scan_string scans a single-line string literal and decodes the escapes
// `\"`, `\\` and `\uXXXX`. Any other escape is an error.
fn (mut t Tokenizer) scan_string() !Token {
	line, col := t.line, t.col
	t.advance() // the opening quote
	mut value := strings.Builder{}
	for t.pos < t.text.len {
		c := t.text[t.pos]
		if c == `"` {
			t.advance()
			return Token{
				kind:  .string
				value: value.str()
				line:  line
				col:   col
			}
		}
		if c == `\n` || c == `\r` {
			break
		}
		if c != `\\` {
			start := t.pos
			t.advance()
			value.write_string(t.text[start..t.pos])
			continue
		}
		esc_line, esc_col := t.line, t.col
		t.advance() // the backslash
		if t.pos >= t.text.len || t.text[t.pos] == `\n` || t.text[t.pos] == `\r` {
			break
		}
		match t.text[t.pos] {
			`"` {
				value.write_u8(`"`)
				t.advance()
			}
			`\\` {
				value.write_u8(`\\`)
				t.advance()
			}
			`u` {
				t.advance()
				r := decode_unicode_escape(t.text, t.pos) or {
					return errors.IntlError{
						message: 'parser: invalid unicode escape at ${esc_line}:${esc_col}'
					}
				}
				value.write_string(r.str())
				t.pos += 4
				t.col += 4
			}
			else {
				r, _ := utf8.decode_rune_at(t.text, t.pos)
				return errors.IntlError{
					message: 'parser: unknown escape sequence `\\${r.str()}` at ${esc_line}:${esc_col}'
				}
			}
		}
	}
	return errors.IntlError{
		message: 'parser: unterminated string at ${line}:${col}'
	}
}

// scan_comment scans a comment up to the end of the line. The value is the text
// after the leading `#` run; `#` and `##` are not told apart.
fn (mut t Tokenizer) scan_comment() Token {
	line, col := t.line, t.col
	for t.pos < t.text.len && t.text[t.pos] == `#` {
		t.advance()
	}
	start := t.pos
	for t.pos < t.text.len && t.text[t.pos] != `\n` && t.text[t.pos] != `\r` {
		t.advance()
	}
	return Token{
		kind:  .comment
		value: t.text[start..t.pos]
		line:  line
		col:   col
	}
}

// at_end reports whether the cursor is past the end of the input.
fn (t &Tokenizer) at_end() bool {
	return t.pos >= t.text.len
}

// current returns the byte under the cursor; it is only valid when at_end is
// false.
fn (t &Tokenizer) current() u8 {
	return t.text[t.pos]
}

// skip_blank_inline advances over spaces and returns their count.
fn (mut t Tokenizer) skip_blank_inline() int {
	start := t.pos
	for t.pos < t.text.len && t.text[t.pos] == ` ` {
		t.advance()
	}
	return t.pos - start
}

// scan_text scans literal pattern text up to an unescaped brace or the end of
// the line and decodes `\\`, `\{` and `\}`. Any other backslash is literal.
fn (mut t Tokenizer) scan_text() string {
	start := t.pos
	mut escaped := false
	for t.pos < t.text.len {
		c := t.text[t.pos]
		if c == `{` || c == `}` || c == `\n` || c == `\r` {
			break
		}
		if c == `\\` && t.pos + 1 < t.text.len && is_text_escape(t.text[t.pos + 1]) {
			escaped = true
			t.advance()
			t.advance()
			continue
		}
		t.advance()
	}
	raw := t.text[start..t.pos]
	if !escaped {
		return raw
	}
	mut out := strings.Builder{}
	mut i := 0
	for i < raw.len {
		if raw[i] == `\\` && i + 1 < raw.len && is_text_escape(raw[i + 1]) {
			out.write_u8(raw[i + 1])
			i += 2
			continue
		}
		out.write_u8(raw[i])
		i++
	}
	return out.str()
}

// scan_pattern_break advances over the line break that ends a pattern line, any
// blank lines and the indentation of the next line. A line continues the
// pattern only when it is indented and does not start an attribute, a variant
// or a closing brace.
fn (mut t Tokenizer) scan_pattern_break() PatternBreak {
	mut breaks := 0
	for {
		indent := t.skip_blank_inline()
		if t.pos >= t.text.len {
			return PatternBreak{
				breaks: breaks
				indent: indent
			}
		}
		match t.text[t.pos] {
			`\n` {
				t.advance()
				breaks++
			}
			`\r` {
				t.advance()
				if t.pos < t.text.len && t.text[t.pos] == `\n` {
					t.advance()
				}
				breaks++
			}
			else {
				return PatternBreak{
					breaks:    breaks
					indent:    indent
					continues: indent > 0 && !is_pattern_stop_char(t.text[t.pos])
				}
			}
		}
	}
}

// skip_whitespace advances over spaces, tabs and line breaks.
fn (mut t Tokenizer) skip_whitespace() {
	for t.pos < t.text.len && is_whitespace(t.text[t.pos]) {
		t.advance()
	}
}

// advance moves over one rune, so col stays a rune count.
fn (mut t Tokenizer) advance() {
	if t.pos >= t.text.len {
		return
	}
	c := t.text[t.pos]
	if c == `\n` {
		t.pos++
		t.line++
		t.col = 1
		return
	}
	size := utf8_char_len(c)
	t.pos += if t.pos + size > t.text.len { t.text.len - t.pos } else { size }
	t.col++
}

fn is_id_start(c u8) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)
}

fn is_id_char(c u8) bool {
	return is_id_start(c) || is_digit(c) || c == `_` || c == `-`
}

fn is_digit(c u8) bool {
	return c >= `0` && c <= `9`
}

// is_pattern_stop_char reports whether c at the start of an indented line ends
// the current pattern instead of continuing it: `}` closes a select, `.` starts
// an attribute, `[` and `*` start a select variant.
fn is_pattern_stop_char(c u8) bool {
	return c == `}` || c == `.` || c == `[` || c == `*`
}

// is_text_escape reports whether c is one of the characters `\` escapes in a
// pattern: a backslash, an opening brace or a closing brace.
fn is_text_escape(c u8) bool {
	return c == `\\` || c == `{` || c == `}`
}

// decode_unicode_escape reads the four hex digits of a `\uXXXX` escape at pos.
// Surrogates are rejected: they cannot be encoded as a standalone rune.
fn decode_unicode_escape(text string, pos int) ?rune {
	if pos + 4 > text.len {
		return none
	}
	mut value := u32(0)
	for i in pos .. pos + 4 {
		digit := hex_digit(text[i]) or { return none }
		value = value * 16 + digit
	}
	if value >= 0xD800 && value <= 0xDFFF {
		return none
	}
	return rune(value)
}

fn hex_digit(c u8) ?u32 {
	if c >= `0` && c <= `9` {
		return u32(c - `0`)
	}
	if c >= `a` && c <= `f` {
		return u32(c - `a` + 10)
	}
	if c >= `A` && c <= `F` {
		return u32(c - `A` + 10)
	}
	return none
}

fn is_whitespace(c u8) bool {
	return c == ` ` || c == `\t` || c == `\r` || c == `\n`
}
