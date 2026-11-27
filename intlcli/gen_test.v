module intlcli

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
	path := '@vlib|@vmodules|${os.dir(@VMODROOT)}'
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
	path := '@vlib|@vmodules|${os.dir(@VMODROOT)}'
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
	name := package_name(output)!
	assert name == os.base(dir), 'package: expected the directory name, got "${name}"'
	os.write_file(os.join_path(dir, 'main.v'), 'module main\n\nfn main() {}\n')!
	sibling := package_name(output)!
	assert sibling == 'main', 'package: expected the sibling module, got "${sibling}"'
	os.write_file(os.join_path(dir, 'other.v'), 'module other\n')!
	package_name(output) or {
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
	name := package_name(os.join_path(invalid, 'messages_gen.v'))!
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
}
