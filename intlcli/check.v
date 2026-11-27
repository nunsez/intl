module intlcli

import intl
import os
import parser

// CheckConfig holds the data a check needs besides the source tree itself.
@[params]
struct CheckConfig {
pub:
	locale_data []intl.LocaleData
}

// Severity is the weight of a finding: an error fails the check, a warning does
// not.
enum Severity {
	warning
	error
}

// Finding is one problem reported by a CLI command. line and column are 0 when
// the problem can only be attributed to the file as a whole.
struct Finding {
	file     string
	line     int
	column   int
	severity Severity
	message  string
}

// str formats a finding the way compilers do: `file:line:column: severity:
// message`, dropping the position parts that are unknown.
fn (f Finding) str() string {
	severity := f.severity.str()
	if f.line > 0 && f.column > 0 {
		return '${f.file}:${f.line}:${f.column}: ${severity}: ${f.message}'
	}
	if f.line > 0 {
		return '${f.file}:${f.line}: ${severity}: ${f.message}'
	}
	return '${f.file}: ${severity}: ${f.message}'
}

// CheckReport is the result of one `intl check` run.
struct CheckReport {
mut:
	files    int
	findings []Finding
}

// error_count returns the number of findings that fail the check.
fn (r &CheckReport) error_count() int {
	mut count := 0
	for finding in r.findings {
		if finding.severity == .error {
			count++
		}
	}
	return count
}

// warning_count returns the number of findings that do not fail the check.
fn (r &CheckReport) warning_count() int {
	return r.findings.len - r.error_count()
}

// exit_code maps the report to a process exit code.
fn (r &CheckReport) exit_code() int {
	if r.error_count() > 0 {
		return 1
	}
	return 0
}

// ResourceFile is one `.ftl` file found under the checked directory together
// with the locale it belongs to.
struct ResourceFile {
	path string
	tag  string
}

// Origin is where an entry was first defined, used to explain a duplicate.
struct Origin {
	file string
	line int
}

// where formats the origin as `file:line`, or just `file` without a position.
fn (o Origin) where() string {
	if o.line > 0 {
		return '${o.file}:${o.line}'
	}
	return o.file
}

// plural_category_names lists the CLDR categories in reporting order.
const plural_category_names = ['zero', 'one', 'two', 'few', 'many', 'other']!

// check_dir checks every Fluent resource under path: syntax, duplicate ids and
// attributes, reference cycles and plural category coverage. A broken file does
// not stop the run, so one invocation reports every problem it can find.
fn check_dir(path string, config CheckConfig) !CheckReport {
	if path == '' {
		return error('a locale directory is required')
	}
	if !os.is_dir(path) {
		return error('"${path}" is not a directory')
	}
	mut report := CheckReport{}
	files := collect_files(path, mut report.findings)!
	report.files = files.len
	if files.len == 0 && report.findings.len == 0 {
		report.findings << Finding{
			file:     path
			severity: .error
			message:  'no Fluent files found'
		}
		return report
	}
	mut texts := map[string]string{}
	mut by_locale := map[string][]ResourceFile{}
	for file in files {
		text := os.read_file(file.path) or {
			return error('cannot read "${file.path}": ${err.msg()}')
		}
		texts[file.path] = text
		by_locale[file.tag] << file
	}
	mut tags := by_locale.keys()
	tags.sort()
	for tag in tags {
		check_locale(tag, by_locale[tag], texts, config, mut report)
	}
	return report
}

// collect_files walks the locale directory with the same walker as load_dir,
// so both see the same resources. An invalid tag is a finding, not a failed
// run.
fn collect_files(root string, mut findings []Finding) ![]ResourceFile {
	mut files := []ResourceFile{}
	for file in intl.walk_locale_dir(root)! {
		tag := locale_tag(resource_tag(file.rel)) or {
			findings << Finding{
				file:     file.path
				severity: .error
				message:  err.msg()
			}
			continue
		}
		files << ResourceFile{
			path: file.path
			tag:  tag
		}
	}
	return files
}

// resource_tag extracts the raw locale tag from a walked resource path: the
// directory name for "<tag>/<file>.ftl" and the file stem for "<tag>.ftl".
fn resource_tag(rel string) string {
	segments := rel.split('/')
	if segments.len == 2 {
		return segments[0]
	}
	return segments[0][..segments[0].len - 4]
}

// locale_tag normalizes a resource tag and rejects one that is not BCP-47.
fn locale_tag(raw string) !string {
	return intl.parse_locale(raw)!.str()
}

// check_locale checks all files of one locale. Files are visited in path order,
// so duplicate reports and the merged cycle check are deterministic.
fn check_locale(tag string, files []ResourceFile, texts map[string]string, config CheckConfig, mut report CheckReport) {
	required := required_categories(tag, config)
	mut messages := []parser.Message{}
	mut terms := []parser.Term{}
	// Origins run parallel to the merged slices, so a duplicate found by
	// parser.duplicates can be mapped back to the file and line it came from.
	mut message_origins := []Origin{}
	mut term_origins := []Origin{}
	for file in files {
		text := texts[file.path]
		resource, diagnostics := parser.parse(text, file.path) or {
			report.findings << Finding{
				file:     file.path
				severity: .error
				message:  clean_parser_message(err.msg())
			}
			continue
		}
		for diagnostic in diagnostics {
			report.findings << Finding{
				file:     diagnostic.file
				line:     diagnostic.line
				column:   diagnostic.column
				severity: .error
				message:  diagnostic.message
			}
		}
		mut file_message_ids := map[string]int{}
		for message in resource.messages {
			file_message_ids[message.id] = (file_message_ids[message.id] or { 0 }) + 1
			line := find_entry_line(text, message.id, false, file_message_ids[message.id])
			messages << message
			message_origins << Origin{file.path, line}
			mut patterns := [message.value]
			for attribute in message.attributes {
				patterns << attribute.value
			}
			check_plural_categories(tag, 'message', message.id, file.path, line, required,
				patterns, mut report)
		}
		mut file_term_ids := map[string]int{}
		for term in resource.terms {
			file_term_ids[term.id] = (file_term_ids[term.id] or { 0 }) + 1
			line := find_entry_line(text, term.id, true, file_term_ids[term.id])
			terms << term
			term_origins << Origin{file.path, line}
			mut patterns := [term.value]
			for attribute in term.attributes {
				patterns << attribute.value
			}
			check_plural_categories(tag, 'term', '-${term.id}', file.path, line, required,
				patterns, mut report)
		}
	}
	// Without data the category coverage cannot be checked. Say so once per
	// locale, but only when there is a plural select that would have been
	// checked: a static resource has nothing to report.
	if required.len == 0 && resource_has_plural_select(messages, terms) {
		report.findings << Finding{
			file:     files[0].path
			severity: .warning
			message:  'locale "${tag}" has no data: plural categories are not checked'
		}
	}
	merged := parser.Resource{
		messages: messages
		terms:    terms
	}
	for duplicate in parser.duplicates(merged) {
		origins := match duplicate.kind {
			.message { message_origins }
			.term { term_origins }
		}
		repeat := origins[duplicate.second]
		mut message := duplicate.str()
		mut line := 0
		if duplicate.attribute == '' {
			line = repeat.line
			message = '${message} (first defined in ${origins[duplicate.first].where()})'
		}
		report.findings << Finding{
			file:     repeat.file
			line:     line
			severity: .error
			message:  message
		}
	}
	parser.check_reference_cycles(merged) or {
		report.findings << Finding{
			file:     files[0].path
			severity: .error
			message:  'locale "${tag}": ${clean_parser_message(err.msg())}'
		}
	}
}

// find_entry_line returns the 1-based line of the occurrence-th entry with id
// at column 0, or 0 when the source cannot be matched. Fluent keeps entry heads
// at column 0, so this locates a duplicate without source positions in the AST.
fn find_entry_line(text string, id string, is_term bool, occurrence int) int {
	prefix := if is_term { '-${id}' } else { id }
	mut seen := 0
	for i, line in text.split_into_lines() {
		if !line.starts_with(prefix) {
			continue
		}
		rest := line[prefix.len..]
		if rest.len > 0 && rest[0] != ` ` && rest[0] != `\t` && rest[0] != `=`
			&& rest[0] != `.` {
			continue
		}
		seen++
		if seen == occurrence {
			return i + 1
		}
	}
	return 0
}

// clean_parser_message drops the package prefix the parser puts on its own
// errors, so the CLI output reads like any other finding.
fn clean_parser_message(message string) string {
	return message.trim_string_left('parser: ')
}

// required_categories returns the categories the locale's rule can produce, or
// an empty list when the locale has no data.
fn required_categories(tag string, config CheckConfig) []string {
	data := locale_data_for(tag, config.locale_data) or { return [] }
	return produced_categories(data)
}

// check_plural_categories warns when one entry's plural selects do not cover
// every category the locale can produce. The finding names the entry and points
// at its head line, so the gap is fixable without searching the file.
fn check_plural_categories(tag string, kind string, id string, file string, line int, required []string, patterns []parser.Pattern, mut report CheckReport) {
	if required.len == 0 {
		return
	}
	mut missing := map[string]bool{}
	for pattern in patterns {
		collect_missing_categories(pattern, required, mut missing)
	}
	if missing.len == 0 {
		return
	}
	mut names := []string{}
	for name in plural_category_names {
		if name in missing {
			names << name
		}
	}
	report.findings << Finding{
		file:     file
		line:     line
		severity: .warning
		message:  '${kind} "${id}" is missing plural categories for "${tag}": ${names.join(', ')}'
	}
}

// resource_has_plural_select reports whether any message or term has a plural
// select, so a locale without data can name what it could not check.
fn resource_has_plural_select(messages []parser.Message, terms []parser.Term) bool {
	for message in messages {
		if pattern_has_plural_select(message.value) {
			return true
		}
		for attribute in message.attributes {
			if pattern_has_plural_select(attribute.value) {
				return true
			}
		}
	}
	for term in terms {
		if pattern_has_plural_select(term.value) {
			return true
		}
		for attribute in term.attributes {
			if pattern_has_plural_select(attribute.value) {
				return true
			}
		}
	}
	return false
}

// pattern_has_plural_select walks a pattern for a plural select, including the
// ones nested in the variants of another select.
fn pattern_has_plural_select(pattern parser.Pattern) bool {
	for part in pattern {
		if part is parser.Placeable {
			if part.expr is parser.SelectExpression {
				if is_plural_select(part.expr) {
					return true
				}
				for variant in part.expr.variants {
					if pattern_has_plural_select(variant.value) {
						return true
					}
				}
			}
		}
	}
	return false
}

// collect_missing_categories walks a pattern and adds the categories that its
// plural selects do not cover. Nested selects inside variants are walked too.
fn collect_missing_categories(pattern parser.Pattern, required []string, mut missing map[string]bool) {
	for part in pattern {
		if part is parser.Placeable {
			if part.expr is parser.SelectExpression {
				sel := part.expr
				if is_plural_select(sel) {
					mut present := map[string]bool{}
					for variant in sel.variants {
						present[variant_key_name(variant.key)] = true
					}
					for name in required {
						if name !in present {
							missing[name] = true
						}
					}
				}
				for variant in sel.variants {
					collect_missing_categories(variant.value, required, mut missing)
				}
			}
		}
	}
}

// is_plural_select reports whether every variant key is a CLDR plural category,
// which is how a plural select is told apart from a string or numeric one.
fn is_plural_select(sel parser.SelectExpression) bool {
	if sel.variants.len == 0 {
		return false
	}
	for variant in sel.variants {
		match variant.key {
			string {
				if variant.key !in plural_category_names {
					return false
				}
			}
			else {
				return false
			}
		}
	}
	return true
}

// variant_key_name returns the string form of a variant key, or an empty string
// for a numeric key.
fn variant_key_name(key parser.VariantKey) string {
	match key {
		string {
			return key
		}
		else {
			return ''
		}
	}
}

// produced_categories returns the categories a locale's cardinal rule can
// produce, in CLDR reporting order. Generated data carries the exact set; a
// hand-written locale that leaves plural_categories empty is probed instead,
// because a rule function cannot be inspected.
fn produced_categories(data intl.LocaleData) []string {
	if data.plural_categories.len > 0 {
		return data.plural_categories.map(it.str())
	}
	return probed_categories(data.plural_rule)
}

// probed_categories discovers the categories of a rule by probing small
// integers, decimals and magnitude boundaries: the `many` of es/fr/pt is only
// reachable at 10^6. It is the fallback for data without plural_categories.
fn probed_categories(rule intl.PluralRuleFn) []string {
	mut seen := map[string]bool{}
	for i in 0 .. 201 {
		seen[rule(intl.num(f64(i)), .cardinal).str()] = true
	}
	for literal in ['0.5', '1.5', '2.5', '10.5'] {
		n := intl.num_str(literal) or { continue }
		seen[rule(n, .cardinal).str()] = true
	}
	mut base := i64(1)
	for _ in 0 .. 9 {
		base *= 10
		for value in [base, base + 1, 2 * base] {
			seen[rule(intl.num(f64(value)), .cardinal).str()] = true
		}
	}
	mut names := []string{}
	for name in plural_category_names {
		if name in seen {
			names << name
		}
	}
	return names
}

// locale_data_for finds the data for tag through its fallback chain, so a
// `ru-RU.ftl` uses the `ru` rule.
fn locale_data_for(tag string, all []intl.LocaleData) ?intl.LocaleData {
	mut by_tag := map[string]intl.LocaleData{}
	for data in all {
		locale := intl.parse_locale(data.tag) or { continue }
		by_tag[locale.str()] = data
	}
	locale := intl.parse_locale(tag) or { return none }
	for candidate in locale.fallbacks() {
		normalized := candidate.str()
		if normalized in by_tag {
			return by_tag[normalized]
		}
	}
	return none
}
