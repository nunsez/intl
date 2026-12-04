module intlcli

import intl
import os
import parser

// CheckConfig holds the data a check needs besides the source tree itself.
@[params]
pub struct CheckConfig {
pub:
	locale_data []intl.LocaleData
	// plural_categories maps a normalized tag to the cardinal categories its rule
	// can produce. It is the override for a caller that knows the categories but
	// has no full LocaleData for the locale, such as the CLI reading them from a
	// flag. An entry takes precedence over locale_data and is looked up through
	// the fallback chain, so `ru-RU` uses the `ru` entry.
	plural_categories map[string][]intl.PluralCategory
	// default_locale is the reference of the cross-locale check. Empty means
	// `en` when it is loaded, otherwise the first sorted tag.
	default_locale string
	// usage_dir is a tree of V sources to scan for the message ids the project
	// uses. Empty skips the scan. The scan compares against the reference locale:
	// a literal the locale does not define is an error, an entry the sources never
	// mention is a warning.
	usage_dir string
}

// Severity is the weight of a finding: an error fails the check, a warning does
// not.
pub enum Severity {
	warning
	error
}

// FindingCode is the machine-readable kind of a finding. A tool branches on it
// instead of on the message text; new values are appended. The code is coarse
// on purpose: the message carries the detail.
pub enum FindingCode {
	unknown
	io          // a file or directory cannot be read, or holds no .ftl
	syntax      // the parser rejected a resource
	structure   // duplicate entry, reference cycle or invalid reference
	coverage    // missing or stale translation, plural categories, no data
	consistency // variable, attribute, select variant or function mismatch
	usage       // undefined, dynamic or unused message id
	generation  // a `gen` warning or error
}

// Finding is one problem reported by a CLI command. line and column are 0 when
// the problem can only be attributed to the file as a whole. code is stable
// across releases, so a tool reads it instead of matching message.
pub struct Finding {
pub:
	file     string
	line     int
	column   int
	severity Severity
	code     FindingCode
	message  string
}

// str formats a finding the way compilers do: `file:line:column: severity:
// message`, dropping the position parts that are unknown.
pub fn (f Finding) str() string {
	severity := f.severity.str()
	if f.line > 0 && f.column > 0 {
		return '${f.file}:${f.line}:${f.column}: ${severity}: ${f.message}'
	}
	if f.line > 0 {
		return '${f.file}:${f.line}: ${severity}: ${f.message}'
	}
	return '${f.file}: ${severity}: ${f.message}'
}

// CheckReport is the result of one `intl check` run. The fields are mutable so
// the checker can fill the report in place; a caller reads them. stats is empty
// when the run has no reference to compare with, which is the case for a single
// locale.
pub struct CheckReport {
pub mut:
	files    int
	findings []Finding
	stats    []LocaleStats
}

// LocaleStats is the coverage of one locale against the reference one, counted
// over messages and terms together. translated is derived, not stored, so it
// cannot disagree with total and missing.
pub struct LocaleStats {
pub:
	locale  string
	total   int // entries the reference defines
	missing int // reference entries the locale does not define
	stale   int // locale entries the reference does not define
}

// translated returns the number of reference entries the locale defines.
pub fn (s LocaleStats) translated() int {
	return s.total - s.missing
}

// error_count returns the number of findings that fail the check.
pub fn (r &CheckReport) error_count() int {
	mut count := 0
	for finding in r.findings {
		if finding.severity == .error {
			count++
		}
	}
	return count
}

// warning_count returns the number of findings that do not fail the check.
pub fn (r &CheckReport) warning_count() int {
	return r.findings.len - r.error_count()
}

// exit_code maps the report to a process exit code.
pub fn (r &CheckReport) exit_code() int {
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
// attributes, reference cycles, missing reference targets, plural category
// coverage and, when more than one locale is loaded, the coverage of every
// locale against the reference one. A broken file does not stop the run, so one
// invocation reports every problem it can find.
pub fn check_dir(path string, config CheckConfig) !CheckReport {
	return check_dir_impl(path, config) or {
		if err is intl.IntlError {
			return err
		}
		return intl.IntlError{
			kind:    .io
			message: err.msg()
		}
	}
}

// check_dir_impl is the body of check_dir; the public wrapper classifies any
// plain error from the internal walkers as an IntlError.
fn check_dir_impl(path string, config CheckConfig) !CheckReport {
	if path == '' {
		return intl.IntlError{
			kind:    .invalid_path
			message: 'a locale directory is required'
		}
	}
	if !os.is_dir(path) {
		return intl.IntlError{
			kind:    .invalid_path
			message: '"${path}" is not a directory'
		}
	}
	mut report := CheckReport{}
	files := collect_files(path, mut report.findings)!
	if files.len == 0 && report.findings.len == 0 {
		report.findings << Finding{
			file:     path
			severity: .error
			code:     .io
			message:  'no Fluent files found'
		}
		return report
	}
	mut texts := map[string]string{}
	mut by_locale := map[string][]ResourceFile{}
	for file in files {
		info := os.stat(file.path) or {
			return intl.IntlError{
				kind:    .io
				message: 'cannot read "${file.path}": ${err.msg()}'
			}
		}
		if info.size > parser.max_resource_bytes {
			report.findings << Finding{
				file:     file.path
				severity: .error
				code:     .io
				message:  'cannot read "${file.path}": the file is too large (${info.size} bytes, max ${parser.max_resource_bytes})'
			}
			continue
		}
		text := os.read_file(file.path) or {
			return intl.IntlError{
				kind:    .io
				message: 'cannot read "${file.path}": ${err.msg()}'
			}
		}
		texts[file.path] = text
		by_locale[file.tag] << file
	}
	report.files = texts.len
	mut tags := by_locale.keys()
	tags.sort()
	mut parsed := map[string]LocaleEntries{}
	for tag in tags {
		parsed[tag] = check_locale(tag, by_locale[tag], texts, config, mut report)
	}
	check_placeables(tags, parsed, path, config, mut report)
	if config.usage_dir != '' {
		// An unloaded reference already produced its own finding, so the usage scan
		// has nothing to compare against and stays silent.
		if reference := reference_tag(tags, config.default_locale) {
			check_usage(reference, parsed[reference], config.usage_dir, mut report)!
		}
	}
	return report
}

// collect_files walks the locale directory with the same walker as load_dir,
// so both see the same resources. An invalid tag is a finding, not a failed
// run.
fn collect_files(root string, mut findings []Finding) ![]ResourceFile {
	mut files := []ResourceFile{}
	for file in walk_locale_dir(root)! {
		tag := locale_tag(resource_tag(file.rel)) or {
			findings << Finding{
				file:     file.path
				severity: .error
				code:     .structure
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

// WalkedFile is one Fluent resource under a locale directory.
struct WalkedFile {
	path string
	rel  string
}

// walk_locale_dir lists the Fluent resources under path in sorted path order.
// Only a top-level "<tag>.ftl" and one level of "<tag>/<file>.ftl" are
// resources; dot entries and symbolic links are skipped.
fn walk_locale_dir(path string) ![]WalkedFile {
	if !os.is_dir(path) {
		return intl.IntlError{
			kind:    .invalid_path
			message: 'locale directory "${path}" is not a directory'
		}
	}
	mut files := []WalkedFile{}
	for entry in walk_entries(path)! {
		if entry.starts_with('.') {
			continue
		}
		full := os.join_path(path, entry)
		if os.is_link(full) {
			continue
		}
		if os.is_dir(full) {
			for name in walk_entries(full)! {
				if name.starts_with('.') || !name.ends_with('.ftl') {
					continue
				}
				file := os.join_path(full, name)
				if os.is_link(file) {
					continue
				}
				files << WalkedFile{
					path: file
					rel:  '${entry}/${name}'
				}
			}
		} else if entry.ends_with('.ftl') {
			files << WalkedFile{
				path: full
				rel:  entry
			}
		}
	}
	files.sort(a.path < b.path)
	return files
}

// walk_entries lists a directory in sorted order, so the walk does not depend on
// the file system's order.
fn walk_entries(path string) ![]string {
	mut entries := os.ls(path) or {
		return intl.IntlError{
			kind:    .io
			message: 'cannot list "${path}": ${err.msg()}'
		}
	}
	entries.sort()
	return entries
}

// walk_files lists the files under path whose name ends with ext, in sorted path
// order. Dot entries, symbolic links and the directories in skip are left out.
fn walk_files(path string, ext string, skip []string) ![]string {
	mut files := []string{}
	for entry in walk_entries(path)! {
		if entry.starts_with('.') {
			continue
		}
		full := os.join_path(path, entry)
		if os.is_link(full) {
			continue
		}
		if os.is_dir(full) {
			if entry in skip {
				continue
			}
			files << walk_files(full, ext, skip)!
			continue
		}
		if entry.ends_with(ext) {
			files << full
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

// LocaleEntries is the merged resource of one locale with the origin of every
// entry, so a cross-locale finding can point at the file and line.
struct LocaleEntries {
	resource        parser.Resource
	message_origins []Origin
	term_origins    []Origin
}

// check_locale checks all files of one locale. Files are visited in path order,
// so duplicate reports and the merged cycle check are deterministic.
fn check_locale(tag string, files []ResourceFile, texts map[string]string, config CheckConfig, mut report CheckReport) LocaleEntries {
	required := required_categories(tag, config)
	mut messages := []parser.Message{}
	mut terms := []parser.Term{}
	// Origins run parallel to the merged slices, so a duplicate found by
	// parser.duplicates can be mapped back to the file and line it came from.
	mut message_origins := []Origin{}
	mut term_origins := []Origin{}
	for file in files {
		text := texts[file.path]
		resource, diagnostics := parser.parse(text, file.path, skip_cycle_check: true) or {
			report.findings << Finding{
				file:     file.path
				severity: .error
				code:     .syntax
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
				code:     .syntax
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
			code:     .coverage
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
			code:     .structure
			message:  message
		}
	}
	mut origins := map[string]Origin{}
	for i, message in messages {
		origins[message.id] = message_origins[i]
	}
	for i, term in terms {
		origins['-${term.id}'] = term_origins[i]
	}
	cycles := parser.reference_cycles(merged) or {
		report.findings << Finding{
			file:     files[0].path
			severity: .error
			code:     .structure
			message:  'locale "${tag}": ${clean_parser_message(err.msg())}'
		}
		[]string{}
	}
	for cycle in cycles {
		start := cycle.split(' -> ')[0]
		origin := origins[start] or { Origin{ file: files[0].path } }
		report.findings << Finding{
			file:     origin.file
			severity: .error
			code:     .structure
			message:  'locale "${tag}": reference cycle: ${cycle}'
		}
	}
	for missing in parser.missing_references(merged) {
		origin := origins[missing.entry] or { Origin{ file: files[0].path } }
		kind := if missing.entry.starts_with('-') { 'term' } else { 'message' }
		report.findings << Finding{
			file:     origin.file
			line:     origin.line
			severity: .error
			code:     .structure
			message:  '${kind} "${missing.entry}" in "${tag}" references "${missing.target}", which is not defined in "${tag}"'
		}
	}
	return LocaleEntries{
		resource:        merged
		message_origins: message_origins
		term_origins:    term_origins
	}
}

// check_placeables compares every non-reference locale with the reference one:
// the variables its entries use and the attributes they carry. An entry that only
// one side defines is skipped here, because it has no counterpart to compare
// with: compare_coverage reports it as a coverage finding.
fn check_placeables(tags []string, parsed map[string]LocaleEntries, root string, config CheckConfig, mut report CheckReport) {
	if tags.len < 2 {
		return
	}
	reference := reference_tag(tags, config.default_locale) or {
		report.findings << Finding{
			file:     root
			severity: .error
			code:     .structure
			message:  err.msg()
		}
		return
	}
	for tag in tags {
		if tag == reference {
			continue
		}
		compare_locale(reference, tag, parsed[reference], parsed[tag], mut report)
	}
}

// reference_tag picks the locale a cross-locale check compares against: the
// configured one when it is loaded, else `en`, else the first sorted tag. gen uses
// it too, because the typed API is the reference locale's.
fn reference_tag(tags []string, default_locale string) !string {
	if default_locale != '' {
		if default_locale !in tags {
			return error('default locale "${default_locale}" is not loaded')
		}
		return default_locale
	}
	if 'en' in tags {
		return 'en'
	}
	return tags[0]
}

// compare_locale compares the messages and terms that both locales define, then
// reports the entries only one of them has.
fn compare_locale(reference string, tag string, ref LocaleEntries, other LocaleEntries, mut report CheckReport) {
	mut ref_messages := map[string]int{}
	for i, message in ref.resource.messages {
		ref_messages[message.id] = i
	}
	for i, message in other.resource.messages {
		ri := ref_messages[message.id] or { continue }
		ref_message := ref.resource.messages[ri]
		compare_entry('message', message.id, ref_message.value, ref_message.attributes, message.value,
			message.attributes, other.message_origins[i], reference, tag, mut report)
	}
	mut ref_terms := map[string]int{}
	for i, term in ref.resource.terms {
		ref_terms[term.id] = i
	}
	for i, term in other.resource.terms {
		ri := ref_terms[term.id] or { continue }
		ref_term := ref.resource.terms[ri]
		compare_entry('term', '-${term.id}', ref_term.value, ref_term.attributes, term.value,
			term.attributes, other.term_origins[i], reference, tag, mut report)
	}
	messages := compare_coverage('message', reference, tag, ref.resource.messages.map(it.id),
		ref.message_origins, other.resource.messages.map(it.id), other.message_origins,
		mut report)
	terms := compare_coverage('term', reference, tag, ref.resource.terms.map(it.id).map('-${it}'),
		ref.term_origins, other.resource.terms.map(it.id).map('-${it}'), other.term_origins,
		mut report)
	report.stats << LocaleStats{
		locale:  tag
		total:   messages.total + terms.total
		missing: messages.missing + terms.missing
		stale:   messages.stale + terms.stale
	}
}

// Coverage is how one side of the comparison covers the other: total entries of
// the reference, the ones the locale lacks and the ones it adds.
struct Coverage {
mut:
	total   int
	missing int
	stale   int
}

// compare_coverage reports the entries one side of the comparison defines and the
// other does not, and returns the counts the report needs. Both directions are
// warnings: the fallback chain still renders an entry a locale lacks, so a
// partially translated locale must not fail the gate, and an entry the reference
// does not define is dead data rather than a broken render. ids and origins run
// parallel, so a finding points at the entry it is about.
fn compare_coverage(kind string, reference string, tag string, ref_ids []string, ref_origins []Origin, ids []string, origins []Origin, mut report CheckReport) Coverage {
	mut coverage := Coverage{
		total: ref_ids.len
	}
	mut known := map[string]bool{}
	for id in ids {
		known[id] = true
	}
	for i, id in ref_ids {
		if id in known {
			continue
		}
		coverage.missing++
		origin := ref_origins[i]
		report.findings << Finding{
			file:     origin.file
			line:     origin.line
			severity: .warning
			code:     .coverage
			message:  '${kind} "${id}" of "${reference}" is not translated in "${tag}"'
		}
	}
	mut defined := map[string]bool{}
	for id in ref_ids {
		defined[id] = true
	}
	for i, id in ids {
		if id in defined {
			continue
		}
		coverage.stale++
		origin := origins[i]
		report.findings << Finding{
			file:     origin.file
			line:     origin.line
			severity: .warning
			code:     .coverage
			message:  '${kind} "${id}" in "${tag}" is not defined in "${reference}"'
		}
	}
	return coverage
}

// compare_entry reports the variables and attributes one entry has on one side
// of the comparison and not on the other.
fn compare_entry(kind string, id string, ref_pattern parser.Pattern, ref_attributes []parser.Attribute, pattern parser.Pattern, attributes []parser.Attribute, origin Origin, reference string, tag string, mut report CheckReport) {
	ref_variables := entry_variables(ref_pattern, ref_attributes)
	variables := entry_variables(pattern, attributes)
	for name in ref_variables {
		if name !in variables {
			report.findings << Finding{
				file:     origin.file
				line:     origin.line
				severity: .error
				code:     .consistency
				message:  '${kind} "${id}" in "${tag}" does not use variable "\$${name}" of "${reference}"'
			}
		}
	}
	for name in variables {
		if name !in ref_variables {
			report.findings << Finding{
				file:     origin.file
				line:     origin.line
				severity: .error
				code:     .consistency
				message:  '${kind} "${id}" in "${tag}" uses variable "\$${name}" not in "${reference}"'
			}
		}
	}
	ref_names := attribute_names(ref_attributes)
	names := attribute_names(attributes)
	for name in ref_names {
		if name !in names {
			report.findings << Finding{
				file:     origin.file
				line:     origin.line
				severity: .error
				code:     .consistency
				message:  '${kind} "${id}" in "${tag}" is missing attribute ".${name}" of "${reference}"'
			}
		}
	}
	for name in names {
		if name !in ref_names {
			report.findings << Finding{
				file:     origin.file
				line:     origin.line
				severity: .error
				code:     .consistency
				message:  '${kind} "${id}" in "${tag}" has attribute ".${name}" not in "${reference}"'
			}
		}
	}
	compare_selects(kind, id, ref_pattern, ref_attributes, pattern, attributes, origin,
		reference, tag, mut report)
	compare_functions(kind, id, ref_pattern, ref_attributes, pattern, attributes, origin,
		reference, tag, mut report)
}

// compare_selects reports the variants of a semantic select that a locale adds or
// drops. A select whose keys are all plural categories is left to the plural
// category check: its variants follow the locale's categories, so a locale with
// more of them is not a defect.
fn compare_selects(kind string, id string, ref_pattern parser.Pattern, ref_attributes []parser.Attribute, pattern parser.Pattern, attributes []parser.Attribute, origin Origin, reference string, tag string, mut report CheckReport) {
	ref_selects := entry_selects(ref_pattern, ref_attributes)
	if ref_selects.len == 0 {
		return
	}
	selects := entry_selects(pattern, attributes)
	mut selectors := ref_selects.keys()
	selectors.sort()
	for selector in selectors {
		ref_keys := ref_selects[selector]
		keys := selects[selector] or {
			report.findings << Finding{
				file:     origin.file
				line:     origin.line
				severity: .error
				code:     .consistency
				message:  '${kind} "${id}" in "${tag}" does not select on "\$${selector}" of "${reference}"'
			}
			continue
		}
		for key in ref_keys {
			if key !in keys {
				report.findings << Finding{
					file:     origin.file
					line:     origin.line
					severity: .error
					code:     .consistency
					message:  '${kind} "${id}" in "${tag}" is missing select variant "[${variant_key_label(key)}]" of "\$${selector}" in "${reference}"'
				}
			}
		}
		for key in keys {
			if key !in ref_keys {
				report.findings << Finding{
					file:     origin.file
					line:     origin.line
					severity: .error
					code:     .consistency
					message:  '${kind} "${id}" in "${tag}" has select variant "[${variant_key_label(key)}]" of "\$${selector}" not in "${reference}"'
				}
			}
		}
	}
}

// compare_functions reports a formatting function of the reference that a locale
// does not call, which loses the formatting the reference promised. A function a
// locale adds needs no new input, so it is not reported.
fn compare_functions(kind string, id string, ref_pattern parser.Pattern, ref_attributes []parser.Attribute, pattern parser.Pattern, attributes []parser.Attribute, origin Origin, reference string, tag string, mut report CheckReport) {
	ref_names := entry_functions(ref_pattern, ref_attributes)
	if ref_names.len == 0 {
		return
	}
	names := entry_functions(pattern, attributes)
	for name in ref_names {
		if name !in names {
			report.findings << Finding{
				file:     origin.file
				line:     origin.line
				severity: .error
				code:     .consistency
				message:  '${kind} "${id}" in "${tag}" does not call ${name}() of "${reference}"'
			}
		}
	}
}

// entry_selects maps the selector of every semantic select in an entry to the
// sorted variant keys used with it. Selects on the same selector are merged, which
// keeps the comparison stable for an entry that selects on one variable twice.
fn entry_selects(pattern parser.Pattern, attributes []parser.Attribute) map[string][]string {
	mut seen := map[string]map[string]bool{}
	collect_selects(pattern, mut seen)
	for attribute in attributes {
		collect_selects(attribute.value, mut seen)
	}
	mut selects := map[string][]string{}
	for selector, keys in seen {
		mut names := keys.keys()
		names.sort()
		selects[selector] = names
	}
	return selects
}

// collect_selects adds the variants of every semantic select in one pattern to
// seen, walking the nested ones too.
fn collect_selects(pattern parser.Pattern, mut seen map[string]map[string]bool) {
	for part in pattern {
		if part is parser.Placeable {
			if part.expr is parser.SelectExpression {
				sel := part.expr
				selector := selector_name(sel.selector)
				if selector != '' && !parser.select_is_category_only(sel) {
					mut keys := (seen[selector] or { map[string]bool{} }).clone()
					for variant in sel.variants {
						keys[variant_key_id(variant.key)] = true
					}
					seen[selector] = keys
				}
				for variant in sel.variants {
					collect_selects(variant.value, mut seen)
				}
			}
		}
	}
}

// selector_name returns the variable a select selects on, or an empty string for
// any other selector, which the comparison leaves alone because it has no name to
// report.
fn selector_name(expr parser.InlineExpression) string {
	if expr is parser.VariableReference {
		return expr.name
	}
	return ''
}

// entry_functions returns the sorted names of the functions an entry calls,
// including the ones in its attributes and in nested selects.
fn entry_functions(pattern parser.Pattern, attributes []parser.Attribute) []string {
	mut seen := map[string]bool{}
	collect_functions(pattern, mut seen)
	for attribute in attributes {
		collect_functions(attribute.value, mut seen)
	}
	mut names := seen.keys()
	names.sort()
	return names
}

// collect_functions adds the functions of one pattern to seen.
fn collect_functions(pattern parser.Pattern, mut seen map[string]bool) {
	for part in pattern {
		if part is parser.Placeable {
			collect_expression_functions(part.expr, mut seen)
		}
	}
}

// collect_expression_functions adds the functions of one expression to seen.
fn collect_expression_functions(expr parser.Expression, mut seen map[string]bool) {
	if expr is parser.SelectExpression {
		collect_inline_functions(expr.selector, mut seen)
		for variant in expr.variants {
			collect_functions(variant.value, mut seen)
		}
		return
	}
	if expr is parser.InlineExpression {
		collect_inline_functions(expr, mut seen)
	}
}

// collect_inline_functions adds the function calls of one inline expression to
// seen, including the calls inside their arguments.
fn collect_inline_functions(expr parser.InlineExpression, mut seen map[string]bool) {
	if expr is parser.FunctionCall {
		seen[expr.callee] = true
		for arg in expr.positional {
			collect_inline_functions(arg, mut seen)
		}
		for arg in expr.named {
			collect_inline_functions(arg.value, mut seen)
		}
	}
}

// entry_variables returns the sorted names of the variables an entry uses,
// including the ones in its attributes and in nested selects.
fn entry_variables(pattern parser.Pattern, attributes []parser.Attribute) []string {
	mut seen := map[string]bool{}
	collect_variables(pattern, mut seen)
	for attribute in attributes {
		collect_variables(attribute.value, mut seen)
	}
	mut names := seen.keys()
	names.sort()
	return names
}

// collect_variables adds the variables of one pattern to seen.
fn collect_variables(pattern parser.Pattern, mut seen map[string]bool) {
	for part in pattern {
		if part is parser.Placeable {
			collect_expression_variables(part.expr, mut seen)
		}
	}
}

// collect_expression_variables adds the variables of one expression to seen.
fn collect_expression_variables(expr parser.Expression, mut seen map[string]bool) {
	if expr is parser.SelectExpression {
		collect_inline_variables(expr.selector, mut seen)
		for variant in expr.variants {
			collect_variables(variant.value, mut seen)
		}
		return
	}
	if expr is parser.InlineExpression {
		collect_inline_variables(expr, mut seen)
	}
}

// collect_inline_variables adds the variable references of one inline
// expression, including the arguments of a function call.
fn collect_inline_variables(expr parser.InlineExpression, mut seen map[string]bool) {
	if expr is parser.VariableReference {
		seen[expr.name] = true
		return
	}
	if expr is parser.FunctionCall {
		for arg in expr.positional {
			collect_inline_variables(arg, mut seen)
		}
		for arg in expr.named {
			collect_inline_variables(arg.value, mut seen)
		}
	}
}

// attribute_names returns the sorted attribute names of one entry.
fn attribute_names(attributes []parser.Attribute) []string {
	mut names := attributes.map(it.name)
	names.sort()
	return names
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
// an empty list when the locale has no data. The declared categories win over the
// data, because a caller that names them knows more than the default table does.
fn required_categories(tag string, config CheckConfig) []string {
	if declared := declared_categories(tag, config.plural_categories) {
		return declared
	}
	data := locale_data_for(tag, config.locale_data) or { return [] }
	return produced_categories(data)
}

// declared_categories finds the categories declared for tag, walking the fallback
// chain the way locale_data_for does, so `ru-RU` uses the `ru` entry.
fn declared_categories(tag string, declared map[string][]intl.PluralCategory) ?[]string {
	if declared.len == 0 {
		return none
	}
	mut by_tag := map[string][]intl.PluralCategory{}
	for raw, categories in declared {
		locale := intl.parse_locale(raw) or { continue }
		by_tag[locale.str()] = categories
	}
	locale := intl.parse_locale(tag) or { return none }
	for candidate in locale.fallbacks() {
		normalized := candidate.str()
		if normalized in by_tag {
			return by_tag[normalized].map(it.str())
		}
	}
	return none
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
		code:     .coverage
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
				if parser.select_is_category_only(sel) {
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

// is_plural_select reports whether a select needs a plural rule. It shares the
// rule with the loader, so a numeric key and a category key are classified the
// same way in `check` and at render time.
fn is_plural_select(sel parser.SelectExpression) bool {
	return parser.select_needs_plural_data(sel)
}

// variant_key_name returns the display form of a variant key: a string key as
// written, a numeric key as its value.
fn variant_key_name(key parser.VariantKey) string {
	return key.str()
}

// variant_key_id returns an identity for a variant key that keeps string and
// numeric keys apart: `[1]` and `["1"]` are different variants.
fn variant_key_id(key parser.VariantKey) string {
	if key is string {
		return 's:${key}'
	}
	return 'n:${key.str()}'
}

// variant_key_label turns a variant_key_id back into its display form.
fn variant_key_label(id string) string {
	if id.starts_with('s:') || id.starts_with('n:') {
		return id[2..]
	}
	return id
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
