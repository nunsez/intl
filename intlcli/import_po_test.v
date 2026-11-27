module intlcli

import cldr
import intl
import os
import parser
import testfix

// ru_locale_data is a minimal Russian rule for the PO tests: the generated data
// no longer ships ru, but the importer still has to map gettext plurals.
fn ru_locale_data() intl.LocaleData {
	return intl.LocaleData{
		tag:               'ru'
		plural_rule:       testfix.plural_ru
		plural_categories: [.one, .few, .many, .other]
	}
}

// po_fixture returns a path under the import-po fixture tree.
fn po_fixture(name string) string {
	return os.join_path(@DIR, 'testdata', 'import-po', name)
}

// temp_po_dir creates a fresh directory for one test. The tag keeps the
// directories of the tests in one binary apart.
fn temp_po_dir(tag string) !string {
	path := os.join_path(os.temp_dir(), 'intl_po_${tag}_${os.getpid()}')
	os.rmdir_all(path) or {}
	os.mkdir_all(path)!
	return path
}

// import_po_text writes text to a fresh directory and imports it. The caller
// owns the directory and removes it.
fn import_po_text(tag string, text string, config ImportPoConfig) !(ImportReport, string) {
	dir := temp_po_dir(tag)!
	source := os.join_path(dir, 'in.po')
	os.write_file(source, text)!
	output := os.join_path(dir, 'out.ftl')
	report := import_po(source, output, config)!
	return report, output
}

fn test_import_po_matches_the_fixture() {
	dir := temp_po_dir('fixture')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'ru.ftl')
	report := import_po(po_fixture('ru.po'), output,
		id_from_comment: true
		locale_data:     [cldr.en(), ru_locale_data()]
	)!
	assert report.exit_code() == 0, 'fixture: expected no errors, got ${report.findings}'
	assert report.messages == 3, 'fixture: expected 3 messages, got ${report.messages}'
	assert report.warnings.len == 2, 'fixture: expected 2 warnings, got ${report.warnings}'
	expected := os.read_file(po_fixture('ru.ftl'))!
	generated := os.read_file(output)!
	assert generated == expected, 'fixture: generated resource differs from ru.ftl'
}

fn test_import_po_output_loads_and_renders() {
	dir := temp_po_dir('render')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'ru.ftl')
	import_po(po_fixture('ru.po'), output,
		id_from_comment: true
		locale_data:     [cldr.en(), ru_locale_data()]
	)!
	text := os.read_file(output)!
	_, diagnostics := parser.parse(text, output)!
	assert diagnostics.len == 0, 'render: the imported resource does not parse: ${diagnostics}'
	bundle := intl.load_files({
		'ru.ftl': text
	}, default_locale: 'ru', locale_data: [cldr.en(), ru_locale_data()])!
	l := bundle.localizer('ru')!
	assert l.tr('cart-items', {
		'count': 1
	}) == 'товар', 'render: expected the one form'
	assert l.tr('cart-items', {
		'count': 3
	}) == 'товара', 'render: expected the few form'
	assert l.tr('cart-items', {
		'count': 5
	}) == 'товаров', 'render: expected the many form'
	assert l.tr('braces-and-stay-literal', {}) == 'Первая строка\nВторая строка с {скобками}', 'render: expected the escaped braces back as text'
}

fn test_import_po_reports_losses() {
	text := os.read_file(po_fixture('messy.po'))!
	report, output := import_po_text('losses', text, ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 0, 'losses: expected no errors, got ${report.findings}'
	assert report.messages == 3, 'losses: expected 3 messages, got ${report.messages}'
	assert report.skipped == 2, 'losses: expected 2 skipped entries, got ${report.skipped}'
	assert report.warnings.len == 4, 'losses: expected 4 warnings, got ${report.warnings}'
	assert report.warnings[0].message.contains('skipping the fuzzy entry'), 'losses: got "${report.warnings[0].message}"'
	assert report.warnings[1].message.contains('skipping the untranslated message'), 'losses: got "${report.warnings[1].message}"'
	assert report.warnings[2].message.contains('dropping the context "button"'), 'losses: got "${report.warnings[2].message}"'
	assert report.warnings[3].message.contains('printf placeholders'), 'losses: got "${report.warnings[3].message}"'
	generated := os.read_file(output)!
	assert !generated.contains('save'), 'losses: a fuzzy entry must not be imported, got "${generated}"'
	assert !generated.contains('delete'), 'losses: an untranslated entry must not be imported, got "${generated}"'
	assert generated.contains('open = Открыть'), 'losses: expected the context entry, got "${generated}"'
}

fn test_import_po_takes_ids_from_comments() {
	text := os.read_file(po_fixture('messy.po'))!
	report, output := import_po_text('comment', text, ImportPoConfig{
		id_from_comment: true
	})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 0, 'comment: expected no errors, got ${report.findings}'
	generated := os.read_file(output)!
	assert generated.contains('greeting = Привет'), 'comment: expected the id of the comment, got "${generated}"'
	assert !generated.contains('hello ='), 'comment: the msgid slug must not be used, got "${generated}"'
	missing := report.warnings.filter(it.message.contains('has no `#. id:` comment'))
	assert missing.len == 3, 'comment: expected 3 missing-id warnings, got ${missing.len}'
}

fn test_import_po_ignores_an_invalid_id_comment() {
	report, output := import_po_text('invalid_comment', '#. id: 1bad
msgid "Hello"
msgstr "Привет"
', ImportPoConfig{
		id_from_comment: true
	})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 0, 'invalid comment: expected no errors, got ${report.findings}'
	assert report.warnings.len == 1, 'invalid comment: expected 1 warning, got ${report.warnings}'
	assert report.warnings[0].message.contains('not a Fluent id'), 'invalid comment: got "${report.warnings[0].message}"'
	assert os.read_file(output)!.contains('hello = Привет'), 'invalid comment: expected the slug fallback'
}

fn test_import_po_rejects_a_broken_file() {
	text := os.read_file(po_fixture('broken.po'))!
	report, output := import_po_text('broken', text, ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 1, 'broken: expected exit code 1'
	assert report.findings.len == 1, 'broken: expected 1 finding, got ${report.findings}'
	assert report.findings[0].line == 5, 'broken: expected line 5, got ${report.findings[0].line}'
	assert report.findings[0].message.contains('unexpected line'), 'broken: got "${report.findings[0].message}"'
	assert !os.exists(output), 'broken: a refused run must not write "${output}"'
}

fn test_import_po_rejects_colliding_ids() {
	report, output := import_po_text('collision', 'msgid "Hello world"
msgstr "Привет"

msgid "Hello, world!"
msgstr "Привет!"
', ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 1, 'collision: expected exit code 1'
	assert report.findings.len == 1, 'collision: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('both map to the id "hello-world"'), 'collision: got "${report.findings[0].message}"'
	assert !os.exists(output), 'collision: a refused run must not write "${output}"'
}

fn test_import_po_rejects_an_unrepresentable_line() {
	report, output := import_po_text('stop_char', 'msgid "List"
msgstr ""
"intro\\n"
"* item"
', ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 1, 'stop char: expected exit code 1'
	assert report.findings.len == 1, 'stop char: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('which Fluent reads as a new entry'), 'stop char: got "${report.findings[0].message}"'
	assert !os.exists(output), 'stop char: a refused run must not write "${output}"'
}

fn test_import_po_refuses_to_overwrite() {
	dir := temp_po_dir('overwrite')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'ru.ftl')
	os.write_file(output, 'hand = edited\n')!
	import_po(po_fixture('ru.po'), output, locale_data: [cldr.en(), ru_locale_data()]) or {
		assert err.msg().contains('already exists'), 'overwrite: got "${err.msg()}"'
		return
	}
	assert false, 'overwrite: expected an error for an existing resource'
}

fn test_import_po_needs_locale_data_for_plurals() {
	report, output := import_po_text('no_data', os.read_file(po_fixture('ru.po'))!,
		ImportPoConfig{
			id_from_comment: true
		})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 1, 'no data: expected exit code 1'
	assert report.findings.len == 1, 'no data: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('no CLDR plural data for "ru"'), 'no data: got "${report.findings[0].message}"'
}

fn test_import_po_hashes_a_non_ascii_msgid() {
	report, output := import_po_text('hash', 'msgid "Привет"
msgstr "Hi"
', ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 0, 'hash: expected no errors, got ${report.findings}'
	generated := os.read_file(output)!
	assert generated.starts_with('msg-'), 'hash: expected a hashed id, got "${generated}"'
	assert generated.ends_with('= Hi\n'), 'hash: expected the translation, got "${generated}"'
}

fn test_import_po_maps_a_non_standard_plural_rule() {
	report, output := import_po_text('rule', 'msgid ""
msgstr ""
"Language: ru\\n"
"Plural-Forms: nplurals=2; plural=(n != 1);\\n"

msgid "One item"
msgid_plural "Many items"
msgstr[0] "товар"
msgstr[1] "товаров"
', ImportPoConfig{
		locale_data: [cldr.en(), ru_locale_data()]
	})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 0, 'rule: expected no errors, got ${report.findings}'
	conflicts := report.warnings.filter(it.message.contains('covers several CLDR categories'))
	assert conflicts.len == 1, 'rule: expected 1 conflict warning, got ${report.warnings}'
	generated := os.read_file(output)!
	assert generated.contains('[one] товар'), 'rule: expected the one form, got "${generated}"'
	assert generated.contains('[few] товаров'), 'rule: expected the few form, got "${generated}"'
	assert generated.contains('[many] товаров'), 'rule: expected the many form from the catch-all, got "${generated}"'
	assert generated.contains('*[other] товаров'), 'rule: expected the other default from the catch-all, got "${generated}"'
}

fn test_import_po_assumes_the_gettext_default_without_a_header() {
	report, output := import_po_text('default_rule', 'msgid ""
msgstr ""
"Language: en\\n"

msgid "One item"
msgid_plural "Many items"
msgstr[0] "one item"
msgstr[1] "many items"
', ImportPoConfig{
		locale_data: [cldr.en()]
	})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 0, 'default rule: expected no errors, got ${report.findings}'
	assert report.warnings.len == 1, 'default rule: expected 1 warning, got ${report.warnings}'
	assert report.warnings[0].message.contains('no Plural-Forms header'), 'default rule: got "${report.warnings[0].message}"'
	generated := os.read_file(output)!
	assert generated.contains('   *[other] many items'), 'default rule: expected the other default, got "${generated}"'
}

fn test_import_po_rejects_an_oversized_nplurals() {
	report, output := import_po_text('huge_nplurals', 'msgid ""
msgstr ""
"Language: en\\n"
"Plural-Forms: nplurals=99999999999999999999; plural=(n != 1);\\n"

msgid "One item"
msgid_plural "Many items"
msgstr[0] "one item"
msgstr[1] "many items"
', ImportPoConfig{
		locale_data: [cldr.en()]
	})!
	os.rmdir_all(os.dir(output)) or {}
	assert report.exit_code() == 1, 'huge nplurals: expected exit code 1, got ${report.findings}'
	assert report.findings.len == 1, 'huge nplurals: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('outside 1..32'), 'huge nplurals: got "${report.findings[0].message}"'
	assert !os.exists(output), 'huge nplurals: a refused run must not write "${output}"'
}

fn test_import_po_rejects_an_oversized_plural_index() {
	for index in ['32', '99999999999999999999'] {
		report, output := import_po_text('huge_index_${index}', 'msgid "One item"
msgid_plural "Many items"
msgstr[${index}] "many items"
', ImportPoConfig{})!
		os.rmdir_all(os.dir(output)) or {}
		assert report.exit_code() == 1, 'index ${index}: expected exit code 1, got ${report.findings}'
		assert report.findings.len == 1, 'index ${index}: expected 1 finding, got ${report.findings}'
		assert report.findings[0].line == 3, 'index ${index}: expected line 3, got ${report.findings[0].line}'
		assert report.findings[0].message.contains('outside 0..31'), 'index ${index}: got "${report.findings[0].message}"'
		assert !os.exists(output), 'index ${index}: a refused run must not write "${output}"'
	}
}

fn test_plural_expression_rejects_deep_nesting() {
	mut parens := 'n'
	for _ in 0 .. po_max_plural_depth + 1 {
		parens = '(${parens})'
	}
	parse_plural_expression(parens) or {
		assert err.msg().contains('nests too deep'), 'parens: got `${err.msg()}`'
		return
	}
	assert false, 'parens: expected a depth error'
}

fn test_plural_expression_rejects_a_long_negation_chain() {
	expression := '!'.repeat(po_max_plural_depth + 1) + 'n'
	parse_plural_expression(expression) or {
		assert err.msg().contains('nests too deep'), 'negations: got `${err.msg()}`'
		return
	}
	assert false, 'negations: expected a depth error'
}

fn test_plural_expression_rejects_an_oversized_expression() {
	expression := 'n' + ' + n'.repeat(po_max_plural_length)
	parse_plural_expression(expression) or {
		assert err.msg().contains('longer than ${po_max_plural_length} bytes'), 'length: got `${err.msg()}`'
		return
	}
	assert false, 'length: expected a length error'
}

fn test_plural_expression_accepts_nesting_within_the_limit() {
	expression := '('.repeat(po_max_plural_depth - 1) + 'n' + ')'.repeat(po_max_plural_depth - 1)
	node := parse_plural_expression(expression) or {
		assert false, 'unexpected parse error: ${err.msg()}'
		return
	}
	assert eval_plural(node, 7)! == 7, 'expected the nested expression to evaluate'
}

fn test_plural_expression_leaves_have_no_children() {
	node := parse_plural_expression('n') or {
		assert false, 'unexpected parse error: ${err.msg()}'
		return
	}
	assert node.op == .variable
	assert node.left == none
	assert node.right == none
	assert node.third == none
}

fn test_plural_expression_fills_only_the_children_of_its_operator() {
	conditional := parse_plural_expression('n ? 1 : 2') or {
		assert false, 'unexpected parse error: ${err.msg()}'
		return
	}
	assert conditional.op == .conditional
	assert conditional.left != none
	assert conditional.right != none
	assert conditional.third != none
	negation := parse_plural_expression('!n') or {
		assert false, 'unexpected parse error: ${err.msg()}'
		return
	}
	assert negation.op == .not
	assert negation.left != none
	assert negation.right == none
	assert negation.third == none
}

fn test_import_po_decodes_the_string_escapes() {
	report, output := import_po_text('escapes', 'msgid "Quoted"
msgstr "a\\tb \\"c\\" d\\\\e"

msgid "Escapes"
msgstr "line\\nnext\\x21"
', ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 0, 'escapes: expected no errors, got ${report.findings}'
	generated := os.read_file(output)!
	assert generated.contains('quoted = a\tb "c" d\\\\e'), 'escapes: got "${generated}"'
	assert generated.contains('escapes = line\n    next!'), 'escapes: got "${generated}"'
}

fn test_import_po_decodes_valid_hex_escapes() {
	assert parse_po_string('"\\x1f"')! == '\x1f', 'hex: expected the lowercase digit byte'
	assert parse_po_string('"\\xFF"')! == '\xFF', 'hex: expected the uppercase digit byte'
}

fn test_import_po_rejects_invalid_hex_escapes() {
	for index, escape in ['\\x1g', '\\xg1', '\\x', '\\x1'] {
		report, output := import_po_text('hex_${index}', 'msgid "Hex"
msgstr "${escape}"
', ImportPoConfig{})!
		os.rmdir_all(os.dir(output)) or {}
		assert report.exit_code() == 1, 'hex ${escape}: expected exit code 1, got ${report.findings}'
		assert report.findings.len == 1, 'hex ${escape}: expected 1 finding, got ${report.findings}'
		assert report.findings[0].line == 2, 'hex ${escape}: expected line 2, got ${report.findings[0].line}'
		assert report.findings[0].message.contains('\\x'), 'hex ${escape}: got "${report.findings[0].message}"'
		assert !os.exists(output), 'hex ${escape}: a refused run must not write "${output}"'
	}
}

fn test_import_po_keeps_a_blank_line() {
	report, output := import_po_text('blank', 'msgid "Para"
msgstr ""
"first\\n"
"\\n"
"second"
', ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(output)) or {}
	}
	assert report.exit_code() == 0, 'blank line: expected no errors, got ${report.findings}'
	text := os.read_file(output)!
	assert text == 'para = first\n\n    second\n', 'blank line: got "${text}"'
	bundle := intl.load_files({
		'ru.ftl': text
	}, default_locale: 'ru', locale_data: [ru_locale_data()])!
	l := bundle.localizer('ru')!
	assert l.tr('para', {}) == 'first\n\nsecond', 'blank line: expected the empty line back'
}

fn test_import_po_normalizes_crlf() {
	text := 'msgid "Hello"\nmsgstr "Привет"\n'
	_, lf := import_po_text('crlf_lf', text, ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(lf)) or {}
	}
	_, crlf := import_po_text('crlf_crlf', text.replace('\n', '\r\n'), ImportPoConfig{})!
	defer {
		os.rmdir_all(os.dir(crlf)) or {}
	}
	assert os.read_file(lf)! == os.read_file(crlf)!, 'crlf: line endings must not change the output'
}

fn test_run_import_po_exit_codes() {
	dir := temp_po_dir('run')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'ru.ftl')
	assert run(['intl', 'import-po', po_fixture('messy.po'), '-o', output]) == 0, 'run import-po: expected exit code 0'
	assert os.exists(output), 'run import-po: expected "${output}" to be written'
	assert run(['intl', 'import-po']) == 2, 'run import-po without arguments: expected exit code 2'
	assert run(['intl', 'import-po', po_fixture('messy.po')]) == 2, 'run import-po without -o: expected exit code 2'
}

struct PoStringErrCase {
	input    string
	expected string
}

// po_string_err_cases are quoted strings a broken catalog can contain. Each must
// be rejected with the named reason instead of decoding to garbage.
const po_string_err_cases = [
	PoStringErrCase{
		input:    '"\\q"'
		expected: 'unknown escape sequence `\\q`'
	},
	PoStringErrCase{
		input:    '"\\u1234"'
		expected: 'unknown escape sequence `\\u`'
	},
	PoStringErrCase{
		input:    '"\\777"'
		expected: 'octal escape is out of range'
	},
	PoStringErrCase{
		input:    '"\\400"'
		expected: 'octal escape is out of range'
	},
	PoStringErrCase{
		input:    '"abc'
		expected: 'unterminated string'
	},
	PoStringErrCase{
		input:    '"abc\\'
		expected: 'unterminated string'
	},
	PoStringErrCase{
		input:    '"abc" junk'
		expected: 'unexpected text after the closing quote'
	},
]

fn test_parse_po_string_rejects_broken_escapes() {
	for c in po_string_err_cases {
		_ := parse_po_string(c.input) or {
			assert err.msg().contains(c.expected), '${c.input}: expected `${c.expected}`, got `${err.msg()}`'
			continue
		}
		assert false, '${c.input}: expected an error, got a decoded string'
	}
}

fn test_parse_po_string_decodes_the_control_escapes() {
	assert parse_po_string('"\\a\\b\\f\\v"')! == '\x07\x08\x0c\x0b', 'control escapes: got the wrong bytes'
}

struct PoMalformedCase {
	input    string
	line     int
	expected string
}

// po_malformed_cases are files whose lines cannot form an entry. The reader must
// report the line and drop the entry instead of panicking or importing garbage.
const po_malformed_cases = [
	PoMalformedCase{
		input:    'msgid "a"\nmsgstr \n'
		line:     2
		expected: 'expected a quoted string'
	},
	PoMalformedCase{
		input:    'msgid "a"\nmsgstr "x" junk\n'
		line:     2
		expected: 'unexpected text after the closing quote'
	},
	PoMalformedCase{
		input:    'msgid "a"\nmsgstr "x\n'
		line:     2
		expected: 'unterminated string'
	},
	PoMalformedCase{
		input:    '"\n'
		line:     1
		expected: 'a quoted string does not continue any field'
	},
	PoMalformedCase{
		input:    'msgid\n'
		line:     1
		expected: 'unexpected line "msgid"'
	},
]

fn test_parse_po_reports_malformed_lines() {
	for c in po_malformed_cases {
		file, findings := parse_po(c.input, 'x.po')
		assert file.entries.len == 0, '${c.input}: expected no entries, got ${file.entries.len}'
		assert findings.len == 1, '${c.input}: expected 1 finding, got ${findings}'
		if findings.len == 1 {
			assert findings[0].line == c.line, '${c.input}: expected line ${c.line}, got ${findings[0].line}'
			assert findings[0].message.contains(c.expected), '${c.input}: got `${findings[0].message}`'
		}
	}
}
