module parser

import encoding.utf8
import errors

// TokenKind is the lexical class of a token produced by the Fluent tokenizer.
enum TokenKind {
	eof
	id
	equal
	open_brace
	close_brace
	string
	comment
}

// Token is one lexical unit of a Fluent resource. Positions are 1-based, the
// column counts runes, not bytes.
struct Token {
	kind  TokenKind
	value string
	line  int
	col   int
}

// Tokenizer scans a Fluent resource in head mode: identifiers, punctuation,
// strings and comments. Pattern text needs a separate mode and is not scanned
// here.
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

// scan_string scans a single-line string literal. The value keeps the bytes
// between the quotes, escapes are not interpreted yet.
fn (mut t Tokenizer) scan_string() !Token {
	line, col := t.line, t.col
	t.advance() // the opening quote
	start := t.pos
	for t.pos < t.text.len {
		c := t.text[t.pos]
		if c == `"` {
			value := t.text[start..t.pos]
			t.advance()
			return Token{
				kind:  .string
				value: value
				line:  line
				col:   col
			}
		}
		if c == `\n` || c == `\r` {
			break
		}
		t.advance()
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
	return is_id_start(c) || (c >= `0` && c <= `9`) || c == `_` || c == `-`
}

fn is_whitespace(c u8) bool {
	return c == ` ` || c == `\t` || c == `\r` || c == `\n`
}
