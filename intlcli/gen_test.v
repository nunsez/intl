module intlcli

import intl.internal.vsrc
import os

// gen_fixture returns a path under the gen fixture tree.
fn gen_fixture(name string) string {
	return os.join_path(@DIR, 'testdata', 'gen', name)
}

// temp_gen_dir creates a fresh directory for one test. The tag keeps the
// directories of the tests in one binary apart.
fn temp_gen_dir(tag string) !string {
	path := os.join_path(os.temp_dir(), 'intl_gen_${tag}_${os.getpid()}')
	os.rmdir_all(path) or {}
	os.mkdir_all(path)!
	return path
}

// write_gen_source writes a Fluent resource for one test.
fn write_gen_source(dir string, text string) !string {
	path := os.join_path(dir, 'en.ftl')
	os.write_file(path, text)!
	return path
}

fn test_gen_matches_the_fixture() {
	dir := temp_gen_dir('fixture')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	report := generate_file(gen_fixture('en.ftl'), output)!
	assert report.exit_code() == 0, 'fixture: expected no errors, got ${report.findings}'
	assert report.messages == 8, 'fixture: expected 8 messages, got ${report.messages}'
	assert report.warnings.len == 2, 'fixture: expected 2 warnings, got ${report.warnings.len}'
	expected := os.read_file(gen_fixture('en_gen.v'))!
	generated := os.read_file(output)!
	assert generated == expected, 'fixture: generated file differs from en_gen.v'
}

fn test_gen_output_compiles() {
	dir := temp_gen_dir('compile')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	generate_file(gen_fixture('en.ftl'), output)!
	os.cp(gen_fixture('api_test.v'), os.join_path(dir, 'gen', 'api_test.v'))!
	path := '${os.dir(@VMODROOT)}|@vlib|@vmodules'
	result := os.exec([@VEXE, '-path', path, 'test', os.join_path(dir, 'gen')])
	assert result.exit_code == 0, 'compile: the generated API does not compile:\n${result.output}'
}

fn test_gen_output_is_formatted() {
	dir := temp_gen_dir('fmt')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	generate_file(gen_fixture('en.ftl'), output)!
	result := os.exec([@VEXE, 'fmt', '-verify', output])
	assert result.exit_code == 0, 'fmt: the generated file is not formatted:\n${result.output}'
}

fn test_gen_reports_parse_errors() {
	dir := temp_gen_dir('broken')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'good = ok\n\nbad = { $x\n')!
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	report := generate_file(source, output)!
	assert report.exit_code() == 1, 'parse errors: expected exit code 1'
	assert report.findings.len == 1, 'parse errors: expected 1 finding, got ${report.findings}'
	assert report.findings[0].line == 4, 'parse errors: expected line 4, got ${report.findings[0].line}'
	assert !os.exists(output), 'parse errors: a refused run must not write "${output}"'
}

fn test_gen_rejects_conflicting_argument_types() {
	dir := temp_gen_dir('conflict')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'both = { $x ->
    [one] one
   *[other] other
} and { $x ->
    [male] male
   *[other] other
}
')!
	report := generate_file(source, os.join_path(dir, 'gen', 'messages_gen.v'))!
	assert report.exit_code() == 1, 'conflict: expected exit code 1'
	assert report.findings.len == 1, 'conflict: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('used both as a number and as a string selector'), 'conflict: got "${report.findings[0].message}"'
}

fn test_gen_rejects_colliding_methods() {
	dir := temp_gen_dir('method')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'cart-items = a\n\ncart_items = b\n')!
	report := generate_file(source, os.join_path(dir, 'gen', 'messages_gen.v'))!
	assert report.exit_code() == 1, 'method collision: expected exit code 1'
	assert report.findings.len == 1, 'method collision: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('both generate the method "cart_items"'), 'method collision: got "${report.findings[0].message}"'
}

fn test_gen_rejects_duplicate_ids() {
	dir := temp_gen_dir('duplicate')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'same = a\nsame = b\n')!
	generate_file(source, os.join_path(dir, 'gen', 'messages_gen.v')) or {
		assert err.msg().contains('duplicate message id "same"'), 'duplicate: got "${err.msg()}"'
		return
	}
	assert false, 'duplicate: expected an error'
}

fn test_gen_rejects_colliding_fields() {
	dir := temp_gen_dir('field')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'x = { $user-name } and { $user_name }\n')!
	report := generate_file(source, os.join_path(dir, 'gen', 'messages_gen.v'))!
	assert report.exit_code() == 1, 'field collision: expected exit code 1'
	assert report.findings.len == 1, 'field collision: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('both generate the field "user_name"'), 'field collision: got "${report.findings[0].message}"'
}

fn test_gen_keeps_underscores_apart_in_struct_names() {
	dir := temp_gen_dir('struct_names')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'a_1 = { $x }\n\na1 = { $y }\n')!
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	report := generate_file(source, output)!
	assert report.exit_code() == 0, 'struct names: expected no errors, got ${report.findings}'
	text := os.read_file(output)!
	assert text.contains('pub struct A_1Args'), 'struct names: expected A_1Args, got "${text}"'
	assert text.contains('pub struct A1Args'), 'struct names: expected A1Args, got "${text}"'
	os.write_file(os.join_path(dir, 'gen', 'check_test.v'), 'module gen\n\nfn test_generated() {}\n')!
	path := '${os.dir(@VMODROOT)}|@vlib|@vmodules'
	result := os.exec([@VEXE, '-path', path, 'test', os.join_path(dir, 'gen')])
	assert result.exit_code == 0, 'struct names: the generated API does not compile:\n${result.output}'
}

fn test_gen_rejects_colliding_structs() {
	dir := temp_gen_dir('struct')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'a-b = { $x }\n\naB = { $y }\n')!
	report := generate_file(source, os.join_path(dir, 'gen', 'messages_gen.v'))!
	assert report.exit_code() == 1, 'struct collision: expected exit code 1'
	assert report.findings.len == 1, 'struct collision: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('both generate the struct "ABArgs"'), 'struct collision: got "${report.findings[0].message}"'
}

fn test_gen_infers_the_argument_types() {
	dir := temp_gen_dir('types')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'mixed = { NUMBER($amount) } { $count ->
    [one] one
   *[other] other
} { $gender ->
    [male] male
   *[other] other
} { $other }
')!
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	generate_file(source, output)!
	text := os.read_file(output)!
	assert text.contains('amount intl.Number'), 'types: expected intl.Number for NUMBER, got "${text}"'
	assert text.contains('count  int'), 'types: expected int for a plural selector, got "${text}"'
	assert text.contains('gender string'), 'types: expected string for a string selector, got "${text}"'
	assert text.contains('other  intl.Value'), 'types: expected intl.Value for a plain reference, got "${text}"'
}

fn test_gen_follows_references() {
	dir := temp_gen_dir('reference')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'first = { $count } items\n\nsecond = { first } and { $name }\n')!
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	generate_file(source, output)!
	text := os.read_file(output)!
	assert text.contains('pub struct SecondArgs'), 'reference: expected a struct for "second", got "${text}"'
	assert text.contains('count intl.Value'), 'reference: expected the argument of "first", got "${text}"'
	assert text.contains('name  intl.Value'), 'reference: expected the own argument of "second", got "${text}"'
}

fn test_gen_rejects_a_missing_reference() {
	dir := temp_gen_dir('missing_reference')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'first = { missing }\n')!
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	generate_file(source, output) or {
		assert err.msg() == 'cannot generate from "${source}": message "first" references "missing", which is not defined in the reference locale', 'missing reference: got "${err.msg()}"'
		assert !os.exists(output), 'missing reference: a refused run must not write "${output}"'
		return
	}
	assert false, 'missing reference: expected an error'
}

fn test_gen_skips_messages_without_a_value() {
	dir := temp_gen_dir('attributes')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'labeled = Value
    .title = Label

attrs-only =
    .title = Only
')!
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	report := generate_file(source, output)!
	assert report.exit_code() == 0, 'attributes: expected exit code 0, got ${report.findings}'
	assert report.messages == 1, 'attributes: expected 1 message, got ${report.messages}'
	assert report.warnings.len == 2, 'attributes: expected 2 warnings, got ${report.warnings.len}'
	text := os.read_file(output)!
	assert !text.contains('attrs_only'), 'attributes: a message without a value must be skipped, got "${text}"'
}

fn test_package_name_follows_the_siblings() {
	dir := temp_gen_dir('package')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'messages_gen.v')
	name := vsrc.package_name(output)!
	assert name == os.base(dir), 'package: expected the directory name, got "${name}"'
	os.write_file(os.join_path(dir, 'main.v'), 'module main\n\nfn main() {}\n')!
	sibling := vsrc.package_name(output)!
	assert sibling == 'main', 'package: expected the sibling module, got "${sibling}"'
	os.write_file(os.join_path(dir, 'other.v'), 'module other\n')!
	vsrc.package_name(output) or {
		assert err.msg().contains('more than one module'), 'package: got "${err.msg()}"'
		return
	}
	assert false, 'package: expected an error for two modules in one directory'
}

fn test_package_name_falls_back_to_main() {
	dir := temp_gen_dir('fallback')!
	defer {
		os.rmdir_all(dir) or {}
	}
	invalid := os.join_path(dir, 'not-a-package')
	os.mkdir_all(invalid)!
	name := vsrc.package_name(os.join_path(invalid, 'messages_gen.v'))!
	assert name == 'main', 'package: expected "main" for an invalid directory name, got "${name}"'
}

fn test_gen_rejects_output_in_the_intl_module() {
	dir := temp_gen_dir('intl_module')!
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'messages.v'), 'module intl\n')!
	output := os.join_path(dir, 'messages_gen.v')
	generate_file(gen_fixture('en.ftl'), output) or {
		assert err.msg().contains('output cannot be in the intl module'), 'intl module: got "${err.msg()}"'
		assert !os.exists(output), 'intl module: a refused run must not write "${output}"'
		return
	}
	assert false, 'intl module: expected an error for a directory declaring "module intl"'
}

fn test_gen_rejects_an_output_directory_named_intl() {
	dir := temp_gen_dir('intl_dir')!
	defer {
		os.rmdir_all(dir) or {}
	}
	intl_dir := os.join_path(dir, 'intl')
	os.mkdir_all(intl_dir)!
	output := os.join_path(intl_dir, 'messages_gen.v')
	generate_file(gen_fixture('en.ftl'), output) or {
		assert err.msg().contains('output cannot be in the intl module'), 'intl dir: got "${err.msg()}"'
		assert !os.exists(output), 'intl dir: a refused run must not write "${output}"'
		return
	}
	assert false, 'intl dir: expected an error for a directory named "intl"'
}

fn test_run_gen_exit_codes() {
	dir := temp_gen_dir('run')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	assert run(['intl', 'gen', gen_fixture('en.ftl'), '-o', output]) == 0, 'run gen: expected exit code 0'
	assert os.exists(output), 'run gen: expected "${output}" to be written'
	assert run(['intl', 'gen']) == 2, 'run gen without arguments: expected exit code 2'
	assert run(['intl', 'gen', gen_fixture('en.ftl')]) == 2, 'run gen without -o: expected exit code 2'
	missing := os.join_path(dir, 'absent.ftl')
	assert run(['intl', 'gen', missing, '-o', output]) == 1, 'run gen missing source: expected exit code 1'
	broken := write_gen_source(dir, 'bad = { $x\n')!
	broken_output := os.join_path(dir, 'broken_gen.v')
	assert run(['intl', 'gen', broken, '-o', broken_output]) == 1, 'run gen broken source: expected exit code 1'
	assert !os.exists(broken_output), 'run gen broken source: the output must not be written'
}

// A locale directory is generated from its reference locale: every locale renders
// the same messages, and check reports the one that drifts.
fn test_gen_from_a_locale_directory_uses_the_reference_locale() {
	dir := temp_gen_dir('dir_reference')!
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'en.ftl'), 'greeting = Hello\n')!
	os.write_file(os.join_path(dir, 'ru.ftl'), 'salutation = Привет\n')!
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	report := generate_dir(dir, output, '')!
	assert report.messages == 1, 'dir reference: expected 1 message, got ${report.messages}'
	text := os.read_file(output)!
	assert text.contains('greeting'), 'dir reference: expected the en message, got "${text}"'
	assert !text.contains('salutation'), 'dir reference: expected no ru message, got "${text}"'
	ru_output := os.join_path(dir, 'gen_ru', 'messages_gen.v')
	ru_report := generate_dir(dir, ru_output, 'ru')!
	assert ru_report.messages == 1, 'dir reference ru: expected 1 message, got ${ru_report.messages}'
	ru_text := os.read_file(ru_output)!
	assert ru_text.contains('salutation'), 'dir reference ru: expected the ru message, got "${ru_text}"'
}

// The fixture directory holds one locale, so generating from the directory must
// produce the same file as generating from its resource.
fn test_gen_from_a_locale_directory_matches_the_fixture() {
	dir := temp_gen_dir('dir_fixture')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	report := generate_dir(os.dir(gen_fixture('en.ftl')), output, '')!
	assert report.exit_code() == 0, 'dir fixture: expected no errors, got ${report.findings}'
	expected := os.read_file(gen_fixture('en_gen.v'))!
	assert os.read_file(output)! == expected, 'dir fixture: expected the generated file to match en_gen.v'
	warnings := report.warnings.map(it.line)
	assert warnings == [26, 29], 'dir fixture: expected warnings on lines 26 and 29, got ${warnings}'
}

fn test_gen_rejects_an_unknown_default_locale() {
	dir := temp_gen_dir('dir_unknown')!
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'en.ftl'), 'greeting = Hello\n')!
	generate_dir(dir, os.join_path(dir, 'gen', 'messages_gen.v'), 'de') or {
		assert err.msg() == 'default locale "de" is not loaded', 'dir unknown: got "${err.msg()}"'
		return
	}
	assert false, 'dir unknown: expected an error for an unloaded reference locale'
}

fn test_gen_rejects_a_default_locale_for_a_file() {
	dir := temp_gen_dir('dir_file_flag')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	assert run(['intl', 'gen', gen_fixture('en.ftl'), '--default-locale', 'en', '-o', output]) == 2, 'file flag: expected exit code 2'
	assert !os.exists(output), 'file flag: expected "${output}" not to be written'
}

fn test_run_gen_from_a_locale_directory() {
	dir := temp_gen_dir('run_dir')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'gen', 'messages_gen.v')
	assert run(['intl', 'gen', os.dir(gen_fixture('en.ftl')), '-o', output]) == 0, 'run gen dir: expected exit code 0'
	assert os.exists(output), 'run gen dir: expected "${output}" to be written'
}

// The AST carries no positions, so the line of a finding comes from the source
// text, the same way check locates a duplicate.
fn test_gen_reports_the_line_of_a_collision() {
	dir := temp_gen_dir('collision_line')!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := write_gen_source(dir, 'cart-items = a\n\ncart_items = b\n')!
	report := generate_file(source, os.join_path(dir, 'gen', 'messages_gen.v'))!
	assert report.findings.len == 1, 'collision line: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.file == source, 'collision line: expected "${source}", got "${finding.file}"'
	assert finding.line == 3, 'collision line: expected line 3, got ${finding.line}'
	assert finding.column == 0, 'collision line: expected no column, got ${finding.column}'
}
