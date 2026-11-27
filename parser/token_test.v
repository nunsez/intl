module parser

import errors

// collect tokenizes text up to and including the eof token.
fn collect(text string) ![]Token {
	mut t := new_tokenizer(text, '')
	mut out := []Token{cap: 8}
	for {
		tok := t.next()!
		out << tok
		if tok.kind == .eof {
			return out
		}
	}
	return out
}

struct TokenCase {
	name   string
	input  string
	kinds  []TokenKind
	values []string
}

const token_cases = [
	TokenCase{
		name:   'entry head'
		input:  'app-title = { "x" }'
		kinds:  [.id, .equal, .open_brace, .string, .close_brace, .eof]
		values: ['app-title', '', '', 'x', '', '']
	},
	TokenCase{
		name:   'attribute head'
		input:  '.title = b'
		kinds:  [.dot, .id, .equal, .id, .eof]
		values: ['', 'title', '', 'b', '']
	},
	TokenCase{
		name:   'no spaces'
		input:  'foo=bar'
		kinds:  [.id, .equal, .id, .eof]
		values: ['foo', '', 'bar', '']
	},
	TokenCase{
		name:   'id characters'
		input:  'a-1_B2'
		kinds:  [.id, .eof]
		values: ['a-1_B2', '']
	},
	TokenCase{
		name:   'variable reference'
		input:  '$count'
		kinds:  [.variable, .eof]
		values: ['count', '']
	},
	TokenCase{
		name:   'variable name characters'
		input:  '$a-1_B2'
		kinds:  [.variable, .eof]
		values: ['a-1_B2', '']
	},
	TokenCase{
		name:   'integer number'
		input:  '42'
		kinds:  [.number, .eof]
		values: ['42', '']
	},
	TokenCase{
		name:   'negative number with a fraction'
		input:  '-1.50'
		kinds:  [.number, .eof]
		values: ['-1.50', '']
	},
	TokenCase{
		name:   'a dash before a letter is a term dash'
		input:  '-brand'
		kinds:  [.dash, .id, .eof]
		values: ['', 'brand', '']
	},
	TokenCase{
		name:   'number followed by an identifier'
		input:  '1abc'
		kinds:  [.number, .id, .eof]
		values: ['1', 'abc', '']
	},
	TokenCase{
		name:   'a trailing dot is not part of a number'
		input:  '1.'
		kinds:  [.number, .dot, .eof]
		values: ['1', '', '']
	},
	TokenCase{
		name:   'empty input'
		input:  ''
		kinds:  [.eof]
		values: ['']
	},
	TokenCase{
		name:   'whitespace only'
		input:  '\n\t  \r\n'
		kinds:  [.eof]
		values: ['']
	},
	TokenCase{
		name:   'comments'
		input:  '# one\n## two\nfoo ='
		kinds:  [.comment, .comment, .id, .equal, .eof]
		values: [' one', ' two', 'foo', '', '']
	},
	TokenCase{
		name:   'empty comment'
		input:  '#'
		kinds:  [.comment, .eof]
		values: ['', '']
	},
	TokenCase{
		name:   'resource comment'
		input:  '### three'
		kinds:  [.comment, .eof]
		values: [' three', '']
	},
	TokenCase{
		name:   'empty string'
		input:  '""'
		kinds:  [.string, .eof]
		values: ['', '']
	},
	TokenCase{
		name:   'string escapes'
		input:  '"a\\"b\\\\c"'
		kinds:  [.string, .eof]
		values: ['a"b\\c', '']
	},
	TokenCase{
		name:   'unicode escape'
		input:  '"\\u0436"'
		kinds:  [.string, .eof]
		values: ['ж', '']
	},
	TokenCase{
		name:   'unicode escape with uppercase hex'
		input:  '"\\u00E9"'
		kinds:  [.string, .eof]
		values: ['é', '']
	},
	TokenCase{
		name:   'select punctuation'
		input:  '{ $count -> [one] a *[other] b }'
		kinds:  [.open_brace, .variable, .arrow, .open_bracket, .id, .close_bracket, .id, .star,
			.open_bracket, .id, .close_bracket, .id, .close_brace, .eof]
		values: ['', 'count', '', '', 'one', '', 'a', '', '', 'other', '', 'b', '', '']
	},
	TokenCase{
		name:   'arrow after a term dash'
		input:  '-brand -> [0]'
		kinds:  [.dash, .id, .arrow, .open_bracket, .number, .close_bracket, .eof]
		values: ['', 'brand', '', '', '0', '', '']
	},
	TokenCase{
		name:   'function call punctuation'
		input:  'NUMBER($total, style: "currency")'
		kinds:  [.id, .open_paren, .variable, .comma, .id, .colon, .string, .close_paren, .eof]
		values: ['NUMBER', '', 'total', '', 'style', '', 'currency', '', '']
	},
]

@[assert_continues]
fn test_token_kinds() {
	for c in token_cases {
		tokens := collect(c.input) or {
			assert false, '${c.name}: expected tokens, got error: ${err.msg()}'
			continue
		}
		mut kinds := []TokenKind{cap: tokens.len}
		mut values := []string{cap: tokens.len}
		for tok in tokens {
			kinds << tok.kind
			values << tok.value
		}
		assert kinds.len == c.kinds.len, '${c.name}: expected ${c.kinds.len} tokens, got ${kinds.len}'
		assert values == c.values, '${c.name}: expected ${c.values}, got ${values}'
		for i, expected in c.kinds {
			assert kinds[i] == expected, '${c.name}: token ${i}: expected ${expected}, got ${kinds[i]}'
		}
	}
}

struct TokenErrCase {
	name     string
	input    string
	expected string
}

const token_err_cases = [
	TokenErrCase{
		name:     'unterminated string at eof'
		input:    'foo = "abc'
		expected: '1:7: unterminated string'
	},
	TokenErrCase{
		name:     'unterminated string at line break'
		input:    '"a\nb"'
		expected: '1:1: unterminated string'
	},
	TokenErrCase{
		name:     'unterminated string at carriage return'
		input:    '"a\rb"'
		expected: '1:1: unterminated string'
	},
	TokenErrCase{
		name:     'non-ascii junk'
		input:    '§'
		expected: '1:1: unexpected character `§`'
	},
	TokenErrCase{
		name:     'underscore starts a token'
		input:    '_foo'
		expected: '1:1: unexpected character `_`'
	},
	TokenErrCase{
		name:     'variable without a name'
		input:    '$'
		expected: '1:1: expected a variable name after `$`'
	},
	TokenErrCase{
		name:     'space after the dollar sign'
		input:    '$ foo'
		expected: '1:1: expected a variable name after `$`'
	},
	TokenErrCase{
		name:     'variable name starts with a digit'
		input:    '$1'
		expected: '1:1: expected a variable name after `$`'
	},
	TokenErrCase{
		name:     'variable name on the next line'
		input:    '$\nfoo'
		expected: '1:1: expected a variable name after `$`'
	},
	TokenErrCase{
		name:     'junk after a valid entry'
		input:    'foo = "x" @'
		expected: '1:11: unexpected character `@`'
	},
	TokenErrCase{
		name:     'junk on a later line'
		input:    'foo =\n    @'
		expected: '2:5: unexpected character `@`'
	},
	TokenErrCase{
		name:     'unknown string escape'
		input:    '"a\\nb"'
		expected: '1:3: unknown escape sequence `\\n`'
	},
	TokenErrCase{
		name:     'short unicode escape'
		input:    '"\\u12"'
		expected: '1:2: invalid unicode escape'
	},
	TokenErrCase{
		name:     'non-hex unicode escape'
		input:    '"\\u12g4"'
		expected: '1:2: invalid unicode escape'
	},
	TokenErrCase{
		name:     'surrogate unicode escape'
		input:    '"\\ud83d"'
		expected: '1:2: invalid unicode escape'
	},
	TokenErrCase{
		name:     'backslash at the end of a string'
		input:    '"abc\\'
		expected: '1:1: unterminated string'
	},
]

@[assert_continues]
fn test_token_errors() {
	for c in token_err_cases {
		_ := collect(c.input) or {
			assert err.msg() == c.expected, '${c.name}: expected `${c.expected}`, got `${err.msg()}`'
			continue
		}
		assert false, '${c.name}: expected an error, got tokens'
	}
}

fn test_token_errors_carry_the_file() {
	mut t := new_tokenizer('§', 'locales/ru.ftl')
	t.next() or {
		assert err is errors.ParseError, 'expected a ParseError, got "${err.msg()}"'
		return
	}
	assert false, 'expected an error for a non-ascii character'
}

fn test_parse_error_message_has_the_file() {
	e := errors.ParseError{
		file:    'locales/ru.ftl'
		line:    2
		column:  5
		message: 'unbalanced `}`'
	}
	assert e.msg() == 'locales/ru.ftl:2:5: unbalanced `}`', 'msg: got `${e.msg()}`'
	no_file := errors.ParseError{
		line:    2
		column:  5
		message: 'unbalanced `}`'
	}
	assert no_file.msg() == '2:5: unbalanced `}`', 'msg without a file: got `${no_file.msg()}`'
}

fn test_skip_to_next_entry_stops_at_an_entry_start() {
	// A continuation line, a blank line and a stray closing brace are skipped;
	// a comment and an identifier are entry starts.
	mut t := new_tokenizer('foo = { bad\n    cont\n\n}\n# note\nbar = x', 'test.ftl')
	_ := t.next()!
	t.skip_to_next_entry()
	tok := t.next()!
	assert tok.kind == .comment && tok.line == 5, 'comment: expected .comment at 5:1, got ${tok.kind} at ${tok.line}:${tok.col}'
	t.skip_to_next_entry()
	next := t.next()!
	assert next.kind == .id && next.value == 'bar' && next.line == 6, 'id: expected `bar` at 6:1, got `${next.value}` at ${next.line}:${next.col}'
}

fn test_skip_to_next_entry_stops_at_the_end() {
	mut t := new_tokenizer('foo = { bad\n    cont', 'test.ftl')
	_ := t.next()!
	t.skip_to_next_entry()
	assert t.at_end(), 'expected the end of the input'
}

fn test_token_positions_count_runes() {
	tokens := collect('# комментарий\n  foo = "привет"')!
	assert tokens.len == 5, 'expected 5 tokens, got ${tokens.len}'
	assert tokens[0].kind == .comment && tokens[0].line == 1 && tokens[0].col == 1, 'comment: expected 1:1, got ${tokens[0].line}:${tokens[0].col}'
	assert tokens[1].kind == .id && tokens[1].line == 2 && tokens[1].col == 3, 'id: expected 2:3, got ${tokens[1].line}:${tokens[1].col}'
	assert tokens[2].kind == .equal && tokens[2].line == 2 && tokens[2].col == 7, 'equal: expected 2:7, got ${tokens[2].line}:${tokens[2].col}'
	assert tokens[3].kind == .string && tokens[3].line == 2 && tokens[3].col == 9, 'string: expected 2:9, got ${tokens[3].line}:${tokens[3].col}'
	assert tokens[3].value == 'привет', 'string: expected `привет`, got `${tokens[3].value}`'
	assert tokens[4].kind == .eof && tokens[4].line == 2 && tokens[4].col == 17, 'eof: expected 2:17 (rune count), got ${tokens[4].line}:${tokens[4].col}'
}

fn test_unicode_escape_keeps_the_rune_column() {
	tokens := collect('"\\u0436" x')!
	assert tokens.len == 3, 'expected 3 tokens, got ${tokens.len}'
	assert tokens[1].kind == .id && tokens[1].line == 1 && tokens[1].col == 10, 'id: expected 1:10, got ${tokens[1].line}:${tokens[1].col}'
}

fn test_tokenizer_eof_is_sticky() {
	mut t := new_tokenizer('foo', '')
	for i in 0 .. 3 {
		tok := t.next()!
		expected := if i == 0 { TokenKind.id } else { TokenKind.eof }
		assert tok.kind == expected, 'call ${i}: expected ${expected}, got ${tok.kind}'
	}
}

fn test_tokenizer_skips_blank_lines_between_tokens() {
	tokens := collect('foo\n\n\n=   \n\n{')!
	assert tokens.len == 4, 'expected 4 tokens, got ${tokens.len}'
	assert tokens[1].line == 4 && tokens[1].col == 1, 'equal: expected 4:1, got ${tokens[1].line}:${tokens[1].col}'
	assert tokens[2].line == 6 && tokens[2].col == 1, 'open_brace: expected 6:1, got ${tokens[2].line}:${tokens[2].col}'
}

fn test_tokenizer_counts_lines_in_a_cr_only_resource() {
	tokens := collect('# one\r# two\r\r# three')!
	assert tokens.len == 4, 'expected 4 tokens, got ${tokens.len}'
	assert tokens[1].kind == .comment && tokens[1].line == 2, 'second comment: expected 2:1, got ${tokens[1].line}:${tokens[1].col}'
	assert tokens[2].kind == .comment && tokens[2].line == 4, 'third comment: expected 4:1, got ${tokens[2].line}:${tokens[2].col}'
}

fn test_tokenizer_counts_a_crlf_as_one_line_break() {
	tokens := collect('# one\r\n# two')!
	assert tokens.len == 3, 'expected 3 tokens, got ${tokens.len}'
	assert tokens[1].kind == .comment && tokens[1].line == 2, 'second comment: expected 2:1, got ${tokens[1].line}:${tokens[1].col}'
}

fn test_scan_text_steps_over_an_invalid_lead_byte_one_byte_at_a_time() {
	// 0xff is not a UTF-8 lead byte, but utf8_char_len trusts the lead byte and
	// claims four bytes, which would step over the line break and the next id.
	mut t := new_tokenizer('x\xff\nnext', '')
	assert t.scan_text() == 'x\xff', 'scan_text: got `${t.scan_text()}`'
	assert t.current() == `\n`, 'scan_text: expected the cursor at the line break'
	tok := t.next()!
	assert tok.kind == .id && tok.value == 'next' && tok.line == 2, 'next: expected `next` at 2:1, got `${tok.value}` at ${tok.line}:${tok.col}'
}
