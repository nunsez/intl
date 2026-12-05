module intlcli

import intl.internal.fs
import os
import parser

// usage_callees are the Localizer methods whose first argument is a message id.
// They are matched by name, because the scan has no type information: a call is
// what it looks like.
const usage_callees = ['tr', 'tr_or', 'tr_opt', 'tr_attr', 'tr_attr_opt', 'has', 'has_attr', 'has_local',
	'message_locale']

// usage_skipped_dirs are never scanned: vendored code and dependency trees do not
// call the project's messages.
const usage_skipped_dirs = ['vendor', 'node_modules']

// UsageSite is one place in the sources the scan wants to report: a message id
// passed as a literal, or a call the scan cannot resolve.
struct UsageSite {
	file string
	line int
	id   string
}

// UsageReport is what the scan of one source tree found. A typed method pins its
// id exactly; a literal is only a candidate, because the checker decides whether
// the locale defines it; a dynamic call site is an id the scan cannot resolve.
struct UsageReport {
mut:
	used     map[string]bool // ids used through a generated method
	literals []UsageSite     // ids passed as a string literal
	dynamic  []UsageSite     // calls whose id is not a literal
	files    int
}

// UsageScanner walks one V source file and records the message ids it uses. The
// cursor lives in the struct because V has no mutable integer arguments, and the
// scan is a single pass that both reading and skipping advance.
struct UsageScanner {
	file    string
	text    string
	methods map[string]string
mut:
	i      int
	line   int
	report UsageReport
}

// scan_usage walks every V source under dir and records the message ids it uses.
// methods maps a generated method name to its message id, so `msgs.greeting()`
// counts as a use of `greeting`.
fn scan_usage(dir string, methods map[string]string) !UsageReport {
	if !os.is_dir(dir) {
		return error('source directory "${dir}" is not a directory')
	}
	mut report := UsageReport{
		used: map[string]bool{}
	}
	for file in usage_files(dir)! {
		text := os.read_file(file) or { return error('cannot read "${file}": ${err.msg()}') }
		mut scanner := UsageScanner{
			file:    file
			text:    text
			methods: methods
			line:    1
			report:  UsageReport{
				used: map[string]bool{}
			}
		}
		scanner.scan_code(false)
		for id, used in scanner.report.used {
			report.used[id] = used
		}
		report.literals << scanner.report.literals
		report.dynamic << scanner.report.dynamic
		report.files++
	}
	return report
}

// usage_files lists the V sources under path in sorted path order. Dot entries,
// symbolic links and dependency directories are skipped, so the scan sees the
// project's own code only.
fn usage_files(path string) ![]string {
	return fs.walk_files(path, '.v', usage_skipped_dirs)
}

// scan_code scans V code from the cursor. With in_interpolation it stops at the
// `}` that closes the interpolation it was called for, and counts the braces of
// the expressions inside.
fn (mut s UsageScanner) scan_code(in_interpolation bool) {
	mut depth := 0
	for s.i < s.text.len {
		c := s.text[s.i]
		if c == `\n` {
			s.line++
			s.i++
			continue
		}
		if in_interpolation {
			if c == `}` {
				if depth == 0 {
					s.i++
					return
				}
				depth--
				s.i++
				continue
			}
			if c == `{` {
				depth++
				s.i++
				continue
			}
		}
		if c == `/` && s.i + 1 < s.text.len {
			if s.text[s.i + 1] == `/` {
				s.skip_line_comment()
				continue
			}
			if s.text[s.i + 1] == `*` {
				s.skip_block_comment()
				continue
			}
		}
		if quote := usage_quote_at(s.text, s.i) {
			s.skip_string(quote)
			continue
		}
		if usage_is_ident_start(c) {
			start := s.i
			ident := s.read_ident()
			s.check_call(ident, start)
			continue
		}
		s.i++
	}
}

// UsageQuote is the opening of a string literal: the delimiter and whether the
// literal is raw, which turns off escapes and interpolation.
struct UsageQuote {
	marker u8
	raw    bool
}

// usage_quote_at reports the string literal that starts at i, or none. It also
// matches the `r'...'` and `c'...'` prefixes V allows, and the backtick of a rune
// literal, which would otherwise open a string at the quote it contains.
fn usage_quote_at(text string, i int) ?UsageQuote {
	c := text[i]
	if c == `'` || c == `"` || c == `\`` {
		return UsageQuote{
			marker: c
		}
	}
	if (c == `r` || c == `c`) && i + 1 < text.len {
		next := text[i + 1]
		if next == `'` || next == `"` {
			return UsageQuote{
				marker: next
				raw:    c == `r`
			}
		}
	}
	return none
}

// skip_string consumes one string literal. A literal that ends the file is
// consumed to the end, because a broken source must not hang the scan.
fn (mut s UsageScanner) skip_string(quote UsageQuote) {
	if s.text[s.i] != quote.marker {
		s.i++ // the prefix of `r'...'` or `c'...'`
	}
	s.i++
	for s.i < s.text.len {
		c := s.text[s.i]
		if c == `\n` {
			s.line++
			s.i++
			continue
		}
		if !quote.raw && c == `\\` {
			s.i += 2
			continue
		}
		if !quote.raw && c == `$` && s.i + 1 < s.text.len && s.text[s.i + 1] == `{` {
			s.i += 2
			s.scan_code(true)
			continue
		}
		if c == quote.marker {
			s.i++
			return
		}
		s.i++
	}
}

// skip_line_comment consumes `// ...` up to and including the newline.
fn (mut s UsageScanner) skip_line_comment() {
	for s.i < s.text.len && s.text[s.i] != `\n` {
		s.i++
	}
}

// skip_block_comment consumes `/* ... */`.
fn (mut s UsageScanner) skip_block_comment() {
	s.i += 2
	for s.i < s.text.len {
		if s.text[s.i] == `\n` {
			s.line++
			s.i++
			continue
		}
		if s.text[s.i] == `*` && s.i + 1 < s.text.len && s.text[s.i + 1] == `/` {
			s.i += 2
			return
		}
		s.i++
	}
}

// usage_is_ident_start reports whether c can start a V identifier.
fn usage_is_ident_start(c u8) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || c == `_`
}

// usage_is_ident_char reports whether c can continue a V identifier.
fn usage_is_ident_char(c u8) bool {
	return usage_is_ident_start(c) || (c >= `0` && c <= `9`)
}

// read_ident reads the identifier at the cursor and advances past it.
fn (mut s UsageScanner) read_ident() string {
	start := s.i
	for s.i < s.text.len && usage_is_ident_char(s.text[s.i]) {
		s.i++
	}
	return s.text[start..s.i]
}

// check_call records the id of the call that starts at ident, when it is one. The
// scan never consumes the arguments: the main loop visits them again, so a literal
// stays a literal and an interpolation inside it is scanned.
fn (mut s UsageScanner) check_call(ident string, ident_start int) {
	mut j := s.i
	for j < s.text.len && (s.text[j] == ` ` || s.text[j] == `\t`) {
		j++
	}
	if j >= s.text.len || s.text[j] != `(` {
		return
	}
	if id := s.methods[ident] {
		s.report.used[id] = true
		return
	}
	if ident !in usage_callees {
		return
	}
	// A declaration also reads `tr(`. The token before the name tells it apart: a
	// `fn` keyword or a receiver list ends with `)`, while a call has neither.
	if usage_is_declaration(s.text, ident_start) {
		return
	}
	j++
	for j < s.text.len && (s.text[j] == ` ` || s.text[j] == `\t` || s.text[j] == `\n`) {
		j++
	}
	if j >= s.text.len || (s.text[j] != `'` && s.text[j] != `"`) {
		s.dynamic_site()
		return
	}
	literal := usage_read_literal(s.text, j) or {
		s.dynamic_site()
		return
	}
	// The id is the literal when the argument ends there, as in `tr('id')` and
	// `tr('id', args)`. A literal the call continues, such as `tr('prefix' + x)`,
	// is a prefix rather than an exact id.
	mut k := literal.end
	for k < s.text.len && (s.text[k] == ` ` || s.text[k] == `\t` || s.text[k] == `\n`) {
		k++
	}
	if k >= s.text.len || (s.text[k] != `)` && s.text[k] != `,`) {
		s.dynamic_site()
		return
	}
	s.report.literals << UsageSite{
		file: s.file
		line: s.line
		id:   literal.value
	}
}

// dynamic_site records a call whose id the scan cannot resolve.
fn (mut s UsageScanner) dynamic_site() {
	s.report.dynamic << UsageSite{
		file: s.file
		line: s.line
	}
}

// usage_is_declaration reports whether the name at ident_start is a function
// declaration rather than a call. A declaration is `fn name(` or, for a method,
// `fn (receiver) name(`: in both cases the word before the name, or before the
// receiver list, is `fn`. A call has no such word, which is what keeps
// `foo().tr(...)` a call.
fn usage_is_declaration(text string, ident_start int) bool {
	mut j := ident_start - 1
	for j >= 0 && (text[j] == ` ` || text[j] == `\t`) {
		j--
	}
	if j >= 0 && text[j] == `)` {
		mut depth := 0
		for j >= 0 {
			if text[j] == `)` {
				depth++
			} else if text[j] == `(` {
				depth--
				if depth == 0 {
					break
				}
			}
			j--
		}
		if j < 0 {
			return false
		}
		j--
		for j >= 0 && (text[j] == ` ` || text[j] == `\t`) {
			j--
		}
	}
	if j < 0 || !usage_is_ident_char(text[j]) {
		return false
	}
	end := j + 1
	for j >= 0 && usage_is_ident_char(text[j]) {
		j--
	}
	return text[j + 1..end] == 'fn'
}

// UsageLiteral is one decoded string literal: its value and the index just past
// the closing quote.
struct UsageLiteral {
	value string
	end   int
}

// usage_read_literal decodes the string literal that starts at i. A literal with
// an escape or an interpolation has no fixed value, so it is not one.
fn usage_read_literal(text string, i int) ?UsageLiteral {
	marker := text[i]
	mut j := i + 1
	for j < text.len {
		c := text[j]
		if c == `\\` || c == `$` {
			return none
		}
		if c == marker {
			return UsageLiteral{
				value: text[i + 1..j]
				end:   j + 1
			}
		}
		j++
	}
	return none
}

// check_usage compares the ids the sources use with the entries of the reference
// locale. A literal the locale does not define is an error: nothing can render it.
// An entry the sources never mention is a warning, because the entry is dead
// rather than broken. A dynamic call site makes that warning unreliable, so the
// scan reports the site once and stops guessing per entry.
fn check_usage(reference string, entries LocaleEntries, dir string, mut report CheckReport) ! {
	mut methods := map[string]string{}
	mut ids := map[string]bool{}
	mut used := map[string]bool{}
	mut used_terms := map[string]bool{}
	for message in entries.resource.messages {
		ids[message.id] = true
		// Only a message with a value becomes a typed method, which is why the
		// method table is narrower than the id set.
		if message.value.len > 0 {
			methods[v_identifier(message.id)] = message.id
		}
	}
	// A reference from another entry is a use too: a message reachable only as
	// `{ other }` is alive even when no source names it.
	for message in entries.resource.messages {
		collect_usage_references(message.value, mut used, mut used_terms)
		for attribute in message.attributes {
			collect_usage_references(attribute.value, mut used, mut used_terms)
		}
	}
	for term in entries.resource.terms {
		collect_usage_references(term.value, mut used, mut used_terms)
		for attribute in term.attributes {
			collect_usage_references(attribute.value, mut used, mut used_terms)
		}
	}
	found := scan_usage(dir, methods)!
	for id, hit in found.used {
		used[id] = hit
	}
	mut reported := map[string]bool{}
	for site in found.literals {
		if site.id in ids {
			used[site.id] = true
			continue
		}
		if site.id in reported {
			continue
		}
		reported[site.id] = true
		report.findings << Finding{
			file:     site.file
			line:     site.line
			severity: .error
			code:     .usage
			message:  'message "${site.id}" is used by the sources but not defined in "${reference}"'
		}
	}
	if found.dynamic.len > 0 {
		first := found.dynamic[0]
		report.findings << Finding{
			file:     first.file
			line:     first.line
			severity: .warning
			code:     .usage
			message:  'usage: ${found.dynamic.len} call sites do not pass a message id literally, so unused entries are not reported; a dynamic id needs tr_or with a text'
		}
		return
	}
	for i, message in entries.resource.messages {
		if message.id in used {
			continue
		}
		origin := entries.message_origins[i]
		report.findings << Finding{
			file:     origin.file
			line:     origin.line
			severity: .warning
			code:     .usage
			message:  'message "${message.id}" is not used by the sources'
		}
	}
	for i, term in entries.resource.terms {
		if term.id in used_terms {
			continue
		}
		origin := entries.term_origins[i]
		report.findings << Finding{
			file:     origin.file
			line:     origin.line
			severity: .warning
			code:     .usage
			message:  'term "-${term.id}" is not used by the sources'
		}
	}
}

// collect_usage_references adds the messages and terms a pattern refers to. A
// term is never rendered on its own, so a term reference marks the term as used
// but does not make the enclosing message used.
fn collect_usage_references(pattern parser.Pattern, mut used map[string]bool, mut used_terms map[string]bool) {
	for part in pattern {
		if part is parser.Placeable {
			if part.expr is parser.SelectExpression {
				collect_usage_inline_references(part.expr.selector, mut used, mut used_terms)
				for variant in part.expr.variants {
					collect_usage_references(variant.value, mut used, mut used_terms)
				}
				continue
			}
			if part.expr is parser.InlineExpression {
				collect_usage_inline_references(part.expr, mut used, mut used_terms)
			}
		}
	}
}

// collect_usage_inline_references adds the messages and terms one inline
// expression refers to, including the ones inside the arguments of a function
// call.
fn collect_usage_inline_references(expr parser.InlineExpression, mut used map[string]bool, mut used_terms map[string]bool) {
	if expr is parser.MessageReference {
		used[expr.id] = true
		return
	}
	if expr is parser.TermReference {
		used_terms[expr.id] = true
		return
	}
	if expr is parser.FunctionCall {
		for arg in expr.positional {
			collect_usage_inline_references(arg, mut used, mut used_terms)
		}
		for arg in expr.named {
			collect_usage_inline_references(arg.value, mut used, mut used_terms)
		}
	}
}
