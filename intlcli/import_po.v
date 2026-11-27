module intlcli

import hash.crc32
import intl
import os

// po_max_id is the longest derived message id, so a sentence-long msgid does not
// become a 200-character key.
const po_max_id = 64

// po_count_variable is the Fluent argument a plural message selects on. Gettext
// translations carry no placeables, so the count is not referenced by the text.
const po_count_variable = 'count'

// po_max_plural_forms bounds `nplurals` and the `msgstr[n]` index. No real
// catalog declares more than a handful of forms, and an unbounded value would
// let a hostile header or index allocate gigabytes.
const po_max_plural_forms = 32

// po_max_plural_depth bounds the nesting of parentheses, conditionals and
// negations in a `plural=` expression, which the parser handles recursively.
const po_max_plural_depth = 64

// po_max_plural_length bounds the whole `plural=` expression. A flat chain of
// operators is parsed iteratively but evaluated recursively, so a long
// expression would exhaust the stack at evaluation time.
const po_max_plural_length = 1024

// ImportPoConfig holds what an import needs besides the two paths.
@[params]
struct ImportPoConfig {
pub:
	// id_from_comment takes the message id from a `#. id: ...` comment instead
	// of deriving it from the msgid.
	id_from_comment bool
	locale_data     []intl.LocaleData
}

// ImportReport is the result of one `intl import-po` run.
struct ImportReport {
mut:
	messages int
	skipped  int
	findings []Finding
	warnings []Finding
}

// exit_code maps the report to a process exit code.
fn (r &ImportReport) exit_code() int {
	if r.findings.len > 0 {
		return 1
	}
	return 0
}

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

// import_po converts one PO file into a Fluent resource and writes it to output.
// The file is written only when every entry imported, so a refused run leaves no
// half-written catalog behind.
fn import_po(source string, output string, config ImportPoConfig) !ImportReport {
	if source == '' {
		return error('a PO file is required')
	}
	if output == '' {
		return error('an output file is required (-o)')
	}
	text := os.read_file(source) or {
		return error('cannot read "${source}": ${err.msg()}')
	}
	if os.exists(output) {
		return error('"${output}" already exists; remove it to import again')
	}
	parsed, diagnostics := parse_po(text, source)
	mut report := ImportReport{}
	for diagnostic in diagnostics {
		report.findings << diagnostic
	}
	if report.findings.len > 0 {
		return report
	}
	mut mapping := PluralMapping{}
	if parsed.entries.any(it.is_plural) {
		tag := po_locale(parsed.header, output) or {
			report.findings << Finding{
				file:     source
				severity: .error
				message:  err.msg()
			}
			return report
		}
		data := locale_data_for(tag, config.locale_data) or {
			report.findings << Finding{
				file:     source
				severity: .error
				message:  'no CLDR plural data for "${tag}", so the plural entries cannot be mapped to CLDR categories'
			}
			return report
		}
		mapping = map_plural_forms(parsed.header, data.plural_rule, source, mut report) or {
			return report
		}
	}
	mut blocks := []string{}
	mut origins := map[string]int{}
	for entry in parsed.entries {
		if 'fuzzy' in entry.flags {
			report.warnings << Finding{
				file:     source
				line:     entry.line
				severity: .warning
				message:  'skipping the fuzzy entry "${po_display(entry)}"'
			}
			report.skipped++
			continue
		}
		id := po_entry_id(entry, config.id_from_comment, source, mut report) or { continue }
		if first := origins[id] {
			report.findings << Finding{
				file:     source
				line:     entry.line
				severity: .error
				message:  'entries on lines ${first} and ${entry.line} both map to the id "${id}"; give one of them an `#. id:` comment'
			}
			continue
		}
		origins[id] = entry.line
		if entry.is_plural {
			if block := render_plural_entry(id, entry, mapping, source, mut report) {
				blocks << block
			}
			continue
		}
		if block := render_simple_entry(id, entry, source, mut report) {
			blocks << block
		}
	}
	if report.findings.len > 0 {
		return report
	}
	if blocks.len == 0 {
		report.findings << Finding{
			file:     source
			severity: .error
			message:  'no translatable messages found'
		}
		return report
	}
	content := blocks.join('\n\n') + '\n'
	write_generated(output, content)!
	report.messages = blocks.len
	return report
}

// po_locale returns the locale of the file: the `Language:` header, else the
// output name without `.ftl`, normalized through the BCP-47 parser.
fn po_locale(header string, output string) !string {
	mut raw := ''
	for field in header.split('\n') {
		text := field.trim_space()
		if text.starts_with('Language:') {
			raw = text[9..].trim_space()
			break
		}
	}
	if raw == '' {
		name := os.file_name(output)
		raw = if name.ends_with('.ftl') { name[..name.len - 4] } else { name }
	}
	if raw == '' {
		return error('cannot determine the locale: add a `Language:` header to the PO file or name the output after one ("ru.ftl")')
	}
	locale := intl.parse_locale(raw.replace('_', '-')) or {
		return error('invalid locale "${raw}": ${err.msg()}')
	}
	return locale.str()
}

// po_entry_id returns the Fluent id of one entry: the `#. id:` hint when asked
// for, otherwise a slug of the msgid.
fn po_entry_id(entry PoEntry, from_comment bool, file string, mut report ImportReport) ?string {
	if from_comment {
		if entry.has_id_hint {
			if is_message_id(entry.id_hint) {
				return entry.id_hint
			}
			report.warnings << Finding{
				file:     file
				line:     entry.line
				severity: .warning
				message:  'ignoring the id comment "${entry.id_hint}": not a Fluent id'
			}
		} else {
			report.warnings << Finding{
				file:     file
				line:     entry.line
				severity: .warning
				message:  'entry "${po_display(entry)}" has no `#. id:` comment; deriving the id from the msgid'
			}
		}
	}
	return slugify(entry.msgid)
}

// render_simple_entry renders one message without a plural. An untranslated
// message is skipped, because an empty Fluent value would render its id.
fn render_simple_entry(id string, entry PoEntry, file string, mut report ImportReport) ?string {
	text := entry.msgstr[0]
	if text.trim_space() == '' {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'skipping the untranslated message "${id}"'
		}
		report.skipped++
		return none
	}
	if entry.context != '' {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'dropping the context "${entry.context}" of "${id}": Fluent ids are flat'
		}
	}
	if contains_printf_placeholder(text) {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'the translation of "${id}" contains printf placeholders, which Fluent does not interpolate'
		}
	}
	lines := po_value_lines(text) or {
		report.findings << Finding{
			file:     file
			line:     entry.line
			severity: .error
			message:  'the translation of "${id}" cannot be a Fluent value: ${err.msg()}'
		}
		return none
	}
	return render_pattern(id, lines)
}

// render_plural_entry renders one plural message as a select over the CLDR
// categories of the locale.
fn render_plural_entry(id string, entry PoEntry, mapping PluralMapping, file string, mut report ImportReport) ?string {
	mut variants := []PoVariant{}
	for form in mapping.forms {
		if form.index >= entry.msgstr.len {
			continue
		}
		text := entry.msgstr[form.index]
		if text.trim_space() == '' {
			report.warnings << Finding{
				file:     file
				line:     entry.line
				severity: .warning
				message:  'plural form ${form.index} of "${id}" is untranslated, the "${form.category}" variant is skipped'
			}
			continue
		}
		lines := po_value_lines(text) or {
			report.findings << Finding{
				file:     file
				line:     entry.line
				severity: .error
				message:  'the translation of "${id}" cannot be a Fluent value: ${err.msg()}'
			}
			return none
		}
		variants << PoVariant{
			category: form.category
			lines:    lines
		}
	}
	if variants.len == 0 {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'skipping the untranslated message "${id}"'
		}
		report.skipped++
		return none
	}
	if entry.context != '' {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'dropping the context "${entry.context}" of "${id}": Fluent ids are flat'
		}
	}
	for text in entry.msgstr {
		if contains_printf_placeholder(text) {
			report.warnings << Finding{
				file:     file
				line:     entry.line
				severity: .warning
				message:  'the translation of "${id}" contains printf placeholders, which Fluent does not interpolate'
			}
			break
		}
	}
	mut default := -1
	for i, variant in variants {
		if variant.category == 'other' {
			default = i
		}
	}
	if default < 0 {
		default = variants.len - 1
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'the plural of "${id}" has no "other" variant, so "${variants[default].category}" is the default'
		}
	}
	mut lines := []string{}
	lines << '${id} = { \$${po_count_variable} ->'
	for i, variant in variants {
		prefix := if i == default { '   *' } else { '    ' }
		lines << '${prefix}[${variant.category}] ${variant.lines[0]}'
		for line in variant.lines[1..] {
			lines << if line == '' { '' } else { '        ${line}' }
		}
	}
	lines << '}'
	return lines.join('\n')
}

// PoVariant is one rendered plural category.
struct PoVariant {
	category string
	lines    []string
}

// render_pattern renders a message whose value starts on the line of its id.
fn render_pattern(id string, lines []string) string {
	if lines.len == 1 {
		return '${id} = ${lines[0]}'
	}
	mut out := []string{cap: lines.len}
	out << '${id} = ${lines[0]}'
	for line in lines[1..] {
		out << if line == '' { '' } else { '    ${line}' }
	}
	return out.join('\n')
}

// po_value_lines normalizes a translation into the lines of a Fluent pattern and
// escapes them. Leading and trailing blank lines, the indentation of the first
// line and trailing spaces cannot survive in a pattern, so they are dropped.
fn po_value_lines(text string) ![]string {
	normalized := text.replace('\r\n', '\n').replace('\r', '\n')
	mut raw := normalized.split('\n')
	for i, line in raw {
		raw[i] = line.trim_right(' \t')
	}
	mut start := 0
	mut end := raw.len
	for start < end && raw[start].trim_space() == '' {
		start++
	}
	for end > start && raw[end - 1].trim_space() == '' {
		end--
	}
	lines := raw[start..end].clone()
	if lines.len == 0 {
		return error('the value is empty')
	}
	mut escaped := []string{cap: lines.len}
	for i, line in lines {
		if i == 0 {
			escaped << escape_fluent_text(line.trim_left(' \t'))
			continue
		}
		lead := line.trim_left(' \t')
		if lead.len > 0 && (lead[0] == `.` || lead[0] == `[` || lead[0] == `*`) {
			return error('line ${i + 1} starts with `${lead[0].ascii_str()}`, which Fluent reads as a new entry')
		}
		escaped << escape_fluent_text(line)
	}
	return escaped
}

// escape_fluent_text escapes the characters that Fluent reads as syntax in a
// pattern: a backslash and both braces.
fn escape_fluent_text(text string) string {
	return text.replace('\\', '\\\\').replace('{', '\\{').replace('}', '\\}')
}

// contains_printf_placeholder reports whether text carries a C format
// placeholder. A bare percent ("100%") and a percent before a space are not
// placeholders, so a literal percentage is not reported.
fn contains_printf_placeholder(text string) bool {
	mut i := 0
	for i + 1 < text.len {
		if text[i] != `%` {
			i++
			continue
		}
		next := text[i + 1]
		if next in [`s`, `d`, `i`, `f`, `g`, `u`, `x`, `X`, `o`, `c`] {
			return true
		}
		if next >= `0` && next <= `9` {
			return true
		}
		i++
	}
	return false
}

// slugify turns a msgid into a Fluent id: ASCII letters and digits are kept
// lowercased and every other run becomes one dash. A text without ASCII letters
// or digits has no readable slug, so it becomes a hash.
fn slugify(text string) string {
	mut slug := []u8{}
	mut pending_dash := false
	for c in text.to_lower() {
		if (c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) {
			if pending_dash && slug.len > 0 {
				slug << `-`
			}
			pending_dash = false
			slug << u8(c)
			continue
		}
		pending_dash = true
	}
	if slug.len == 0 {
		return po_hash_id(text)
	}
	mut id := slug.bytestr()
	if id.len > po_max_id {
		id = id[..po_max_id]
		dash := id.last_index_u8(`-`)
		if dash > 0 {
			id = id[..dash]
		}
	}
	if id[0] >= `0` && id[0] <= `9` {
		id = 'msg-${id}'
	}
	return id
}

// po_hash_id returns a stable id for a msgid that has no ASCII slug.
fn po_hash_id(text string) string {
	return 'msg-${crc32.sum(text.bytes()):08x}'
}

// po_display shortens a msgid for a finding, on rune boundaries.
fn po_display(entry PoEntry) string {
	runes := entry.msgid.replace('\n', ' ').runes()
	if runes.len > 40 {
		return runes[..40].string() + '...'
	}
	return runes.string()
}

// map_plural_forms maps the gettext plural indices to CLDR categories. The
// mapping is discovered by evaluating the `plural=` expression for a probe of
// integers and asking the locale's rule for the same numbers, because the
// header and CLDR describe the same set of forms in different words.
fn map_plural_forms(header string, rule intl.PluralRuleFn, file string, mut report ImportReport) ?PluralMapping {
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
		category := rule(intl.num(f64(n)), .cardinal).str()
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
	produced := produced_categories(rule)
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

// PluralNode is one node of the C expression in a `Plural-Forms` header.
struct PluralNode {
	op    PluralOp
	value i64
	left  &PluralNode = unsafe { nil }
	right &PluralNode = unsafe { nil }
	third &PluralNode = unsafe { nil }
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
			return bool_value(eval_plural(node.left, n)! == 0)
		}
		.and {
			if eval_plural(node.left, n)! == 0 {
				return 0
			}
			return bool_value(eval_plural(node.right, n)! != 0)
		}
		.or {
			if eval_plural(node.left, n)! != 0 {
				return 1
			}
			return bool_value(eval_plural(node.right, n)! != 0)
		}
		.conditional {
			if eval_plural(node.left, n)! != 0 {
				return eval_plural(node.right, n)!
			}
			return eval_plural(node.third, n)!
		}
		else {}
	}
	left := eval_plural(node.left, n)!
	right := eval_plural(node.right, n)!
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
