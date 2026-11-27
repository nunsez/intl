module intlcli

// po_max_plural_forms bounds `nplurals` and the `msgstr[n]` index. No real
// catalog declares more than a handful of forms, and an unbounded value would
// let a hostile header or index allocate gigabytes.
const po_max_plural_forms = 32

// PoEntry is one translation unit of a PO file. context, flags and id_hint are
// kept because the import has to report what it cannot carry into Fluent.
struct PoEntry {
mut:
	line        int
	context     string
	is_plural   bool
	msgid       string
	msgstr      []string
	flags       []string
	id_hint     string
	has_id_hint bool
}

// PoFile is a parsed PO file: the header entry and the translations.
struct PoFile {
mut:
	header  string
	entries []PoEntry
}

// PoField is the part of the current entry that the next quoted line continues.
enum PoField {
	none
	context
	msgid
	plural
	msgstr
}

// PoReader turns PO text into entries. A malformed entry is a finding and the
// reader resumes at the next blank line, so one run reports every problem.
struct PoReader {
	file  string
	lines []string
mut:
	pos      int
	current  PoEntry
	field    PoField
	index    int
	started  bool
	invalid  bool
	file_out PoFile
	findings []Finding
}

// parse_po reads PO text and returns its entries together with the errors found.
fn parse_po(text string, file string) (PoFile, []Finding) {
	mut reader := PoReader{
		file:  file
		lines: text.split_into_lines()
	}
	reader.run()
	return reader.file_out, reader.findings
}

// run consumes every line of the file and flushes the last entry.
fn (mut r PoReader) run() {
	for r.pos < r.lines.len {
		line := r.lines[r.pos]
		r.pos++
		r.line(line)
	}
	r.flush()
}

// line dispatches one source line. Comments, quoted continuations and keywords
// are the only forms a PO file has.
fn (mut r PoReader) line(raw string) {
	line := raw.trim_right('\r')
	if line.trim_space() == '' {
		r.flush()
		return
	}
	if line.starts_with('#') {
		r.comment(line)
		return
	}
	if line.starts_with('"') {
		r.continuation(line)
		return
	}
	r.keyword(line)
}

// comment reads the comment forms that matter: the flags of `#,` and the id
// marker of an extracted comment. Translator and reference comments are dropped.
fn (mut r PoReader) comment(line string) {
	if line.starts_with('#,') {
		for flag in line[2..].split(',') {
			name := flag.trim_space()
			if name != '' {
				r.current.flags << name
			}
		}
		return
	}
	if line.starts_with('#.') {
		comment := line[2..].trim_space()
		if comment.starts_with('id:') {
			r.current.id_hint = comment[3..].trim_space()
			r.current.has_id_hint = true
		}
	}
}

// continuation appends a quoted line to the field that is being read.
fn (mut r PoReader) continuation(line string) {
	if r.field == .none {
		r.error(r.pos, 'a quoted string does not continue any field')
		return
	}
	value := parse_po_string(line) or {
		r.error(r.pos, err.msg())
		r.field = .none
		return
	}
	r.append(value)
}

// keyword reads `msgctxt`, `msgid`, `msgid_plural` or `msgstr[n]` and its first
// quoted part.
fn (mut r PoReader) keyword(line string) {
	if rest := po_keyword(line, 'msgctxt') {
		r.field = .context
		r.current.context = r.value(rest, r.pos) or { return }
		return
	}
	if rest := po_keyword(line, 'msgid_plural') {
		r.field = .plural
		r.current.is_plural = true
		// The plural msgid only marks the entry: the select is built from the
		// translations, so the text is validated and then dropped.
		r.value(rest, r.pos) or { return }
		return
	}
	if rest := po_keyword(line, 'msgid') {
		if r.started {
			r.flush()
		}
		r.field = .msgid
		r.current.line = r.pos
		r.current.msgid = r.value(rest, r.pos) or { return }
		r.started = true
		return
	}
	if rest := po_keyword(line, 'msgstr') {
		r.msgstr(rest, r.pos)
		return
	}
	r.error(r.pos, 'unexpected line "${line.trim_space()}"')
}

// msgstr reads a `msgstr` keyword with its optional plural form index.
fn (mut r PoReader) msgstr(rest string, line int) {
	mut body := rest
	mut index := 0
	if body.starts_with('[') {
		close := body.index_u8(`]`)
		if close < 0 {
			r.error(line, 'missing `]` after the plural form index')
			return
		}
		digits := body[1..close]
		if digits == '' || !digits.bytes().all(it >= `0` && it <= `9`) {
			r.error(line, 'invalid plural form index "${digits}"')
			return
		}
		index = digits.int()
		if index >= po_max_plural_forms {
			r.error(line, 'plural form index ${digits} is outside 0..${po_max_plural_forms - 1}')
			return
		}
		body = body[close + 1..]
	}
	r.field = .msgstr
	r.index = index
	value := r.value(body, line) or { return }
	for r.current.msgstr.len <= index {
		r.current.msgstr << ''
	}
	r.current.msgstr[index] = value
}

// value reads the first quoted part of a keyword line.
fn (mut r PoReader) value(rest string, line int) ?string {
	text := rest.trim_left(' \t')
	if !text.starts_with('"') {
		r.error(line, 'expected a quoted string')
		r.field = .none
		return none
	}
	return parse_po_string(text) or {
		r.error(line, err.msg())
		r.field = .none
		return none
	}
}

// append adds a continuation part to the field being read.
fn (mut r PoReader) append(text string) {
	match r.field {
		.context {
			r.current.context += text
		}
		.msgid {
			r.current.msgid += text
		}
		.plural {}
		.msgstr {
			if r.index < r.current.msgstr.len {
				r.current.msgstr[r.index] += text
			}
		}
		.none {}
	}
}

// flush closes the entry being read, if any, and hands it to the file.
fn (mut r PoReader) flush() {
	r.field = .none
	r.index = 0
	if !r.started {
		r.current = PoEntry{}
		r.invalid = false
		return
	}
	entry := r.current
	r.current = PoEntry{}
	r.started = false
	invalid := r.invalid
	r.invalid = false
	if !invalid {
		r.entry(entry)
	}
}

// entry validates one finished entry and stores it, or reports why it cannot be
// imported.
fn (mut r PoReader) entry(entry PoEntry) {
	if entry.msgid == '' && !entry.is_plural && entry.context == '' {
		r.file_out.header = if entry.msgstr.len > 0 { entry.msgstr[0] } else { '' }
		return
	}
	if entry.msgstr.len == 0 {
		r.error(entry.line, 'entry has no msgstr')
		return
	}
	if !entry.is_plural && entry.msgstr.len > 1 {
		r.error(entry.line, 'entry has plural translations but no msgid_plural')
		return
	}
	r.file_out.entries << entry
}

// error records a problem at a 1-based line.
fn (mut r PoReader) error(line int, message string) {
	r.invalid = true
	r.findings << Finding{
		file:     r.file
		line:     line
		severity: .error
		message:  message
	}
}

// po_keyword returns the text after keyword when line starts with it, or none
// when the line is a different keyword. The rest must start a new word or the
// plural form bracket, so `msgid` does not match `msgid_plural`.
fn po_keyword(line string, keyword string) ?string {
	if !line.starts_with(keyword) {
		return none
	}
	rest := line[keyword.len..]
	if rest.len == 0 {
		return none
	}
	if rest[0] != ` ` && rest[0] != `\t` && rest[0] != `[` {
		return none
	}
	return rest
}

// parse_po_string decodes one quoted PO string. The caller works line by line,
// so a raw line break cannot appear inside the quotes.
fn parse_po_string(text string) !string {
	mut out := []u8{}
	mut i := 1
	mut closed := false
	for i < text.len {
		c := text[i]
		if c == `"` {
			closed = true
			i++
			break
		}
		if c != `\\` {
			out << c
			i++
			continue
		}
		i++
		if i >= text.len {
			break
		}
		match text[i] {
			`n` {
				out << `\n`
				i++
			}
			`t` {
				out << `\t`
				i++
			}
			`r` {
				out << `\r`
				i++
			}
			`"` {
				out << `"`
				i++
			}
			`\\` {
				out << `\\`
				i++
			}
			`a` {
				out << u8(7)
				i++
			}
			`b` {
				out << u8(8)
				i++
			}
			`f` {
				out << u8(12)
				i++
			}
			`v` {
				out << u8(11)
				i++
			}
			`x` {
				if i + 2 >= text.len {
					return error('truncated `\\x` escape')
				}
				high := po_hex_digit(text[i + 1])
				low := po_hex_digit(text[i + 2])
				if high < 0 || low < 0 {
					return error('invalid `\\x` escape `${text[i..i + 3]}`')
				}
				out << u8(high * 16 + low)
				i += 3
			}
			else {
				if text[i] < `0` || text[i] > `7` {
					return error('unknown escape sequence `\\${text[i..i + 1]}`')
				}
				mut value := 0
				mut digits := 0
				for digits < 3 && i < text.len && text[i] >= `0` && text[i] <= `7` {
					value = value * 8 + int(text[i] - `0`)
					i++
					digits++
				}
				if value > 255 {
					return error('octal escape is out of range')
				}
				out << u8(value)
			}
		}
	}
	if !closed {
		return error('unterminated string')
	}
	if text[i..].trim_space() != '' {
		return error('unexpected text after the closing quote')
	}
	return out.bytestr()
}

// po_hex_digit returns the value of one hex digit, or -1.
fn po_hex_digit(c u8) int {
	if c >= `0` && c <= `9` {
		return int(c - `0`)
	}
	if c >= `a` && c <= `f` {
		return int(c - `a`) + 10
	}
	if c >= `A` && c <= `F` {
		return int(c - `A`) + 10
	}
	return -1
}
