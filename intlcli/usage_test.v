module intlcli

import cldr
import os

// usage_fixture returns a path under the usage fixture tree.
fn usage_fixture(name string) string {
	return os.join_path(@DIR, 'testdata', 'usage', name)
}

// temp_usage_dir creates a fresh directory for one test. The tag keeps the
// directories of the tests in one binary apart.
fn temp_usage_dir(tag string) !string {
	dir := os.join_path(os.temp_dir(), 'intl_usage_${tag}_${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	return dir
}

// scan_usage_source writes one source file and scans its directory.
fn scan_usage_source(tag string, text string) !UsageReport {
	dir := temp_usage_dir(tag)!
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'app.v'), text)!
	return scan_usage(dir, {
		'farewell': 'farewell'
	})
}

// The scan reads code, not text: a call inside a comment or a string is not a
// use, and a comment does not hide a real one.
fn test_scan_usage_skips_comments_and_strings() {
	report := scan_usage_source('comments', 'module main

// l.tr(\'commented\')
/* l.tr(\'blocked\') */
fn greet(l &Localizer) {
	println(\'l.tr("quoted")\')
	println(r\'l.tr("raw")\')
	println(`\'`)
	println(l.tr(\'real\'))
}
')!
	ids := report.literals.map(it.id)
	assert ids == ['real'], 'scan comments: expected only "real", got ${ids}'
	assert report.dynamic.len == 0, 'scan comments: expected no dynamic sites, got ${report.dynamic}'
	assert report.files == 1, 'scan comments: expected 1 file, got ${report.files}'
}

// Both APIs count: a generated method pins its id, and a literal is the id of a
// Localizer call. A literal the call continues is a prefix, not an id.
fn test_scan_usage_reads_literals_and_methods() {
	report := scan_usage_source('calls', "module main

fn greet(l &Localizer, msgs &Msgs, key string) {
	println(l.tr('plain'))
	println(l.tr('with-args', {'a': 1}))
	println(l.tr_attr('attrs', 'label'))
	println(msgs.farewell())
	println(l.tr('prefix' + key))
	println(l.has(key))
	println(l.tr_or('or-fallback', 'F', {}))
	println(l.has_local('local'))
	println(l.message_locale('locale'))
}
")!
	ids := report.literals.map(it.id)
	assert ids == ['plain', 'with-args', 'attrs', 'or-fallback', 'local', 'locale'], 'scan calls: got ${ids}'
	assert 'farewell' in report.used, 'scan calls: expected the typed method to be a use, got ${report.used}'
	dynamic := report.dynamic.map(it.line)
	assert dynamic == [8, 9], 'scan calls: expected dynamic sites on lines 8 and 9, got ${dynamic}'
}

// A call inside `${...}` is code again, so it is found.
fn test_scan_usage_reads_an_interpolation() {
	report := scan_usage_source('interpolation', "module main

fn greet(l &Localizer) {
	println('value: \${l.tr('inner')}')
}
")!
	ids := report.literals.map(it.id)
	assert ids == ['inner'], 'scan interpolation: got ${ids}'
}

// A declaration reads like a call, so the scan tells them apart by the `fn` that
// precedes the name or the receiver list.
fn test_scan_usage_ignores_declarations() {
	report := scan_usage_source('declarations', "module main

fn tr(id string) string {
	return id
}

fn (l &Localizer) tr_opt(id string) string {
	return id
}

fn call(l &Localizer) string {
	return l.tr_opt('real', {})
}
")!
	assert report.dynamic.len == 0, 'scan declarations: expected no dynamic sites, got ${report.dynamic}'
	ids := report.literals.map(it.id)
	assert ids == ['real'], 'scan declarations: got ${ids}'
}

// A method call on a call result is not a declaration, so its literal still
// counts.
fn test_scan_usage_reads_a_call_after_a_call() {
	report := scan_usage_source('chained', "module main

fn call(b &Bundle) string {
	return b.localizer().tr('chained')
}
")!
	ids := report.literals.map(it.id)
	assert ids == ['chained'], 'scan chained: got ${ids}'
}

// The unused check needs a reference locale, and it points at the entry it is
// about. A message reachable only through `{ other }` is alive.
fn test_check_reports_unused_messages() {
	root := usage_fixture('locales')
	report := check_dir(root,
		locale_data: [cldr.en()]
		usage_dir:   usage_fixture('clean')
	)!
	assert report.findings.len == 3, 'usage: expected 3 findings, got ${report.findings}'
	unknown := report.findings[0]
	assert unknown.severity == .error, 'usage: expected an error first, got ${unknown.severity}'
	assert unknown.line == 8, 'usage: expected the typo on line 8, got ${unknown.line}'
	assert unknown.message == 'message "typo" is used by the sources but not defined in "en"', 'usage: got "${unknown.message}"'
	unused := report.findings[1]
	assert unused.severity == .warning, 'usage: expected a warning, got ${unused.severity}'
	assert unused.line == 4, 'usage: expected "unused" on line 4, got ${unused.line}'
	assert unused.message == 'message "unused" is not used by the sources', 'usage: got "${unused.message}"'
	attributes := report.findings[2]
	assert attributes.line == 5, 'usage: expected the attributes-only entry on line 5, got ${attributes.line}'
	assert attributes.message == 'message "attrs-only" is not used by the sources', 'usage: got "${attributes.message}"'
	assert report.exit_code() == 1, 'usage: expected exit code 1, got ${report.exit_code()}'
}

// A term is reachable only through a `{ -term }` reference, so a term that no
// message or term references is dead even when every message is used.
fn test_check_reports_unused_terms() {
	base := temp_usage_dir('term')!
	defer {
		os.rmdir_all(base) or {}
	}
	root := os.join_path(base, 'locales')
	src := os.join_path(base, 'src')
	os.mkdir_all(root)!
	os.mkdir_all(src)!
	en := os.join_path(root, 'en.ftl')
	os.write_file(en, 'greeting = Hello { -brand }\n-brand = Brand\n-unused = Dead\n')!
	os.write_file(os.join_path(src, 'app.v'), "module main

fn greet(l &Localizer) {
	println(l.tr('greeting'))
}
")!
	report := check_dir(root,
		locale_data: [cldr.en()]
		usage_dir:   src
	)!
	assert report.findings.len == 1, 'usage term: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.file == en, 'usage term: expected "${en}", got "${finding.file}"'
	assert finding.severity == .warning, 'usage term: expected a warning, got ${finding.severity}'
	assert finding.line == 3, 'usage term: expected line 3, got ${finding.line}'
	assert finding.message == 'term "-unused" is not used by the sources', 'usage term: got "${finding.message}"'
	assert report.exit_code() == 0, 'usage term: expected exit code 0, got ${report.exit_code()}'
}

// A dynamic call site makes every "unused" verdict a guess, so the scan reports
// the site once and reports no entry at all.
fn test_check_skips_unused_when_a_call_is_dynamic() {
	root := usage_fixture('locales')
	report := check_dir(root,
		locale_data: [cldr.en()]
		usage_dir:   usage_fixture('dynamic')
	)!
	assert report.findings.len == 1, 'usage dynamic: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.severity == .warning, 'usage dynamic: expected a warning, got ${finding.severity}'
	assert finding.line == 4, 'usage dynamic: expected the call on line 4, got ${finding.line}'
	assert finding.message == 'usage: 1 call sites do not pass a message id literally, so unused entries are not reported; a dynamic id needs tr_or with a text', 'usage dynamic: got "${finding.message}"'
	assert report.exit_code() == 0, 'usage dynamic: expected exit code 0, got ${report.exit_code()}'
}

fn test_check_rejects_a_missing_source_directory() {
	check_dir(usage_fixture('locales'),
		locale_data: [cldr.en()]
		usage_dir:   os.join_path(usage_fixture('locales'), 'missing')
	) or {
		assert err.msg() == 'source directory "${os.join_path(usage_fixture('locales'), 'missing')}" is not a directory', 'usage missing: got "${err.msg()}"'
		return
	}
	assert false, 'usage missing: expected an error for a source directory that does not exist'
}

fn test_parse_check_args_reads_the_usage_directory() {
	parsed := parse_check_args(['--usage', 'src', 'locales'])!
	assert parsed.usage_dir == 'src', 'usage flag: expected "src", got "${parsed.usage_dir}"'
	assert parsed.path == 'locales', 'usage flag: expected "locales", got "${parsed.path}"'
	plain := parse_check_args(['locales'])!
	assert plain.usage_dir == '', 'usage flag: expected no scan by default, got "${plain.usage_dir}"'
}
