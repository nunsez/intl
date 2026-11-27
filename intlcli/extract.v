module intlcli

import os
import parser

// SourceTokenKind classifies the tokens of the minimal V source scanner.
enum SourceTokenKind {
	identifier
	literal
	punctuation
}

// SourceToken is one token of a scanned V source file. A literal token holds
// the text between its quotes; static is false when that text interpolates.
struct SourceToken {
	kind   SourceTokenKind
	text   string
	line   int
	static bool = true
}

// SourceScanner walks V source text just far enough to find string literals
// and identifiers, skipping whitespace and comments.
struct SourceScanner {
	text string
mut:
	pos  int
	line int
}

// Usage is one static `tr`/`tr_attr` reference found in the sources. attr is
// empty for `tr`.
struct Usage {
	id   string
	attr string
	file string
	line int
}

// ExtractReport is the result of one `intl extract` run.
struct ExtractReport {
mut:
	files    int
	usages   []Usage
	warnings []Finding
}

// extract_dir scans every `.v` file under root for `tr`/`tr_attr` calls and
// writes their ids into output, creating it or updating the existing resource.
fn extract_dir(root string, output string) !ExtractReport {
	if root == '' {
		return error('a source directory is required')
	}
	if !os.is_dir(root) {
		return error('"${root}" is not a directory')
	}
	if output == '' {
		return error('an output file is required (-o)')
	}
	mut report := ExtractReport{}
	mut sources := []string{}
	collect_sources(root, mut sources)!
	report.files = sources.len
	for path in sources {
		text := os.read_file(path) or {
			return error('cannot read "${path}": ${err.msg()}')
		}
		scan_source(text, path, mut report)
	}
	if report.usages.len == 0 {
		return error('no tr or tr_attr calls found under "${root}"')
	}
	write_resource(output, report.usages)!
	return report
}

// collect_sources appends every `.v` file under root in a deterministic order.
// Symbolic links are not followed.
fn collect_sources(root string, mut sources []string) ! {
	mut entries := os.ls(root) or {
		return error('cannot list "${root}": ${err.msg()}')
	}
	entries.sort()
	for entry in entries {
		if entry.starts_with('.') {
			continue
		}
		full := os.join_path(root, entry)
		if os.is_link(full) {
			continue
		}
		if os.is_dir(full) {
			collect_sources(full, mut sources)!
			continue
		}
		if entry.ends_with('.v') {
			sources << full
		}
	}
}

// scan_source records the static `tr`/`tr_attr` calls of one file. A call whose
// id is not a plain string literal is reported as a warning, not an error: it
// can only be resolved at runtime.
fn scan_source(text string, file string, mut report ExtractReport) {
	mut scanner := new_source_scanner(text)
	tokens := scanner.tokenize()
	for i, token in tokens {
		if token.kind != .identifier {
			continue
		}
		if token.text != 'tr' && token.text != 'tr_attr' {
			continue
		}
		if i == 0 || tokens[i - 1].kind != .punctuation || tokens[i - 1].text != '.' {
			continue
		}
		if i + 1 >= tokens.len || tokens[i + 1].kind != .punctuation || tokens[i + 1].text != '(' {
			continue
		}
		if i + 2 >= tokens.len || tokens[i + 2].kind != .literal || !tokens[i + 2].static {
			report.warnings << Finding{
				file:     file
				line:     token.line
				severity: .warning
				message:  'skipping ${token.text} with a non-literal id'
			}
			continue
		}
		id := tokens[i + 2].text
		if !is_message_id(id) {
			report.warnings << Finding{
				file:     file
				line:     token.line
				severity: .warning
				message:  'skipping ${token.text} with an invalid message id "${id}"'
			}
			continue
		}
		mut attr := ''
		if token.text == 'tr_attr' {
			if i + 4 >= tokens.len || tokens[i + 3].text != ',' || tokens[i + 4].kind != .literal
				|| !tokens[i + 4].static {
				report.warnings << Finding{
					file:     file
					line:     token.line
					severity: .warning
					message:  'skipping tr_attr for "${id}" with a non-literal attribute name'
				}
				continue
			}
			attr = tokens[i + 4].text
			if !is_message_id(attr) {
				report.warnings << Finding{
					file:     file
					line:     token.line
					severity: .warning
					message:  'skipping tr_attr for "${id}" with an invalid attribute name "${attr}"'
				}
				continue
			}
		}
		report.usages << Usage{
			id:   id
			attr: attr
			file: file
			line: token.line
		}
	}
}

// is_message_id reports whether id matches the Fluent id grammar
// `[A-Za-z][A-Za-z0-9_-]*`, which is what a `tr` id must be.
fn is_message_id(id string) bool {
	if id.len == 0 {
		return false
	}
	first := id[0]
	if !is_source_letter(first) {
		return false
	}
	for c in id {
		if !is_source_letter(c) && !is_source_digit(c) && c != `_` && c != `-` {
			return false
		}
	}
	return true
}

// write_resource creates or updates the Fluent resource at path: existing
// entries are kept verbatim, a missing message is appended and a missing
// attribute is added to its message.
fn write_resource(path string, usages []Usage) ! {
	plans := plan_messages(usages)
	existing := if os.exists(path) {
		os.read_file(path) or {
			return error('cannot read "${path}": ${err.msg()}')
		}
	} else {
		''
	}
	mut lines := existing.split_into_lines()
	known := existing_messages(existing, path)!
	mut insertions := []Insertion{}
	mut blocks := []string{}
	mut ids := plans.keys()
	ids.sort()
	for id in ids {
		attrs := plans[id]
		if id in known {
			mut missing := []string{}
			for attr in attrs {
				if attr !in known[id] {
					missing << attr
				}
			}
			if missing.len == 0 {
				continue
			}
			start := entry_head_index(lines, id) or {
				return error('cannot locate message "${id}" in "${path}"')
			}
			end := entry_end_index(lines, start)
			mut attr_lines := []string{}
			for attr in missing {
				attr_lines << '    .${attr} = ${id}.${attr}'
			}
			insertions << Insertion{
				after: end
				lines: attr_lines
			}
			continue
		}
		mut block := '${id} = ${id}'
		for attr in attrs {
			block += '\n    .${attr} = ${id}.${attr}'
		}
		blocks << block
	}
	insertions.sort(a.after > b.after)
	for insertion in insertions {
		for i := insertion.lines.len - 1; i >= 0; i-- {
			lines.insert(insertion.after + 1, insertion.lines[i])
		}
	}
	mut text := lines.join('\n')
	if lines.len > 0 {
		text += '\n'
	}
	if blocks.len > 0 {
		if text.trim_space() != '' && !text.ends_with('\n\n') {
			text += '\n'
		}
		text += blocks.join('\n\n') + '\n'
	}
	dir := os.dir(path)
	if dir != '' && !os.is_dir(dir) {
		os.mkdir_all(dir) or { return error('cannot create "${dir}": ${err.msg()}') }
	}
	os.write_file(path, text) or { return error('cannot write "${path}": ${err.msg()}') }
}

// Insertion is a run of attribute lines to add after one line of the resource.
struct Insertion {
	after int
	lines []string
}

// plan_messages groups the usages by message id and keeps attribute order, so
// the resource is written in a stable shape.
fn plan_messages(usages []Usage) map[string][]string {
	mut plans := map[string][]string{}
	for found in usages {
		mut attrs := plans[found.id] or { []string{} }
		if found.attr != '' && found.attr !in attrs {
			attrs << found.attr
		}
		plans[found.id] = attrs
	}
	return plans
}

// existing_messages parses the resource that is about to be updated and returns
// its message ids with their attribute names. A resource that cannot be parsed
// or that has duplicate ids is refused instead of being rewritten.
fn existing_messages(text string, path string) !map[string][]string {
	mut known := map[string][]string{}
	if text.trim_space() == '' {
		return known
	}
	resource, diagnostics := parser.parse(text, path) or {
		return error('cannot parse "${path}": ${err.msg()}')
	}
	if diagnostics.len > 0 {
		first := diagnostics[0]
		return error('cannot update "${path}": ${first.file}:${first.line}:${first.column}: ${first.message}')
	}
	for message in resource.messages {
		if message.id in known {
			return error('cannot update "${path}": duplicate message id "${message.id}"')
		}
		mut attrs := []string{}
		for attribute in message.attributes {
			attrs << attribute.name
		}
		known[message.id] = attrs
	}
	return known
}

// entry_head_index returns the 0-based line of the message head with id at
// column 0, or none when the entry cannot be found.
fn entry_head_index(lines []string, id string) ?int {
	for i, line in lines {
		if !line.starts_with(id) {
			continue
		}
		rest := line[id.len..]
		if rest.len > 0 && rest[0] != ` ` && rest[0] != `\t` && rest[0] != `=` && rest[0] != `.` {
			continue
		}
		return i
	}
	return none
}

// entry_end_index returns the 0-based line of the last non-blank line of the
// entry that starts at head. Fluent keeps entry heads at column 0, so the next
// non-indented line belongs to another entry.
fn entry_end_index(lines []string, head int) int {
	mut end := head
	for i := head + 1; i < lines.len; i++ {
		line := lines[i]
		if line.len > 0 && line[0] != ` ` && line[0] != `\t` {
			break
		}
		if line.trim_space() != '' {
			end = i
		}
	}
	return end
}

// new_source_scanner creates a scanner positioned at the start of text.
fn new_source_scanner(text string) SourceScanner {
	return SourceScanner{
		text: text
		line: 1
	}
}

// tokenize splits the source into identifiers, string literals and single-byte
// punctuation, dropping whitespace and both comment forms.
fn (mut s SourceScanner) tokenize() []SourceToken {
	mut tokens := []SourceToken{}
	for s.pos < s.text.len {
		c := s.text[s.pos]
		if c == `\n` {
			s.line++
			s.pos++
			continue
		}
		if c == ` ` || c == `\t` || c == `\r` {
			s.pos++
			continue
		}
		if c == `/` && s.pos + 1 < s.text.len && s.text[s.pos + 1] == `/` {
			for s.pos < s.text.len && s.text[s.pos] != `\n` {
				s.pos++
			}
			continue
		}
		if c == `/` && s.pos + 1 < s.text.len && s.text[s.pos + 1] == `*` {
			s.skip_block_comment()
			continue
		}
		if c == `'` || c == `"` || c == `\`` {
			tokens << s.scan_literal(false)
			continue
		}
		if is_source_letter(c) {
			start := s.pos
			for s.pos < s.text.len && is_source_ident_char(s.text[s.pos]) {
				s.pos++
			}
			word := s.text[start..s.pos]
			if word == 'r' && s.pos < s.text.len
				&& (s.text[s.pos] == `'` || s.text[s.pos] == `"`) {
				tokens << s.scan_literal(true)
				continue
			}
			tokens << SourceToken{
				kind: .identifier
				text: word
				line: s.line
			}
			continue
		}
		tokens << SourceToken{
			kind: .punctuation
			text: s.text[s.pos..s.pos + 1]
			line: s.line
		}
		s.pos++
	}
	return tokens
}

// skip_block_comment consumes a `/* ... */` comment, including nested ones.
fn (mut s SourceScanner) skip_block_comment() {
	mut depth := 1
	s.pos += 2
	for s.pos < s.text.len && depth > 0 {
		if s.text[s.pos] == `\n` {
			s.line++
			s.pos++
			continue
		}
		if s.text[s.pos] == `/` && s.pos + 1 < s.text.len && s.text[s.pos + 1] == `*` {
			depth++
			s.pos += 2
			continue
		}
		if s.text[s.pos] == `*` && s.pos + 1 < s.text.len && s.text[s.pos + 1] == `/` {
			depth--
			s.pos += 2
			continue
		}
		s.pos++
	}
}

// scan_literal consumes a quoted literal and returns its text. In a raw string
// a backslash is literal; in a regular one it protects the next byte.
fn (mut s SourceScanner) scan_literal(raw bool) SourceToken {
	quote := s.text[s.pos]
	line := s.line
	s.pos++
	mut value := []u8{}
	mut is_static := true
	for s.pos < s.text.len {
		c := s.text[s.pos]
		if c == quote {
			s.pos++
			break
		}
		if c == `\n` {
			break
		}
		if c == `$` && s.pos + 1 < s.text.len && s.text[s.pos + 1] == `{` {
			is_static = false
		}
		if c == `\\` && !raw && s.pos + 1 < s.text.len {
			value << s.text[s.pos + 1]
			s.pos += 2
			continue
		}
		value << c
		s.pos++
	}
	return SourceToken{
		kind:   .literal
		text:   value.bytestr()
		line:   line
		static: is_static
	}
}

// is_source_letter reports whether c can start a V identifier or a Fluent id.
fn is_source_letter(c u8) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)
}

// is_source_digit reports whether c is an ASCII digit.
fn is_source_digit(c u8) bool {
	return c >= `0` && c <= `9`
}

// is_source_ident_char reports whether c can continue a V identifier.
fn is_source_ident_char(c u8) bool {
	return is_source_letter(c) || is_source_digit(c) || c == `_`
}
