module intlcli

import os

// extract_fixture returns a path under the extract fixture tree.
fn extract_fixture(name string) string {
	return os.join_path(@DIR, 'testdata', 'extract', name)
}

// temp_extract_dir creates a fresh directory for one test. The tag keeps the
// directories of the tests in one binary apart.
fn temp_extract_dir(tag string) !string {
	path := os.join_path(os.temp_dir(), 'intl_extract_${tag}_${os.getpid()}')
	os.rmdir_all(path) or {}
	os.mkdir_all(path)!
	return path
}

fn test_extract_creates_a_skeleton() {
	dir := temp_extract_dir('create')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'en.ftl')
	report := extract_dir(extract_fixture('src'), output)!
	assert report.files == 2, 'create: expected 2 files, got ${report.files}'
	assert report.usages.len == 4, 'create: expected 4 usages, got ${report.usages.len}'
	assert report.warnings.len == 1, 'create: expected 1 warning, got ${report.warnings.len}'
	text := os.read_file(output)!
	expected := 'cart-items = cart-items\n\ngreeting = greeting\n    .title = greeting.title\n\nnested = nested\n'
	assert text == expected, 'create: expected "${expected}", got "${text}"'
}

fn test_extract_updates_an_existing_resource() {
	dir := temp_extract_dir('update')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'en.ftl')
	os.cp(extract_fixture('en.ftl'), output)!
	extract_dir(extract_fixture('src'), output)!
	text := os.read_file(output)!
	expected := 'old = Keep me\n\ngreeting = Hello\n    .title = greeting.title\n\ncart-items = cart-items\n\nnested = nested\n'
	assert text == expected, 'update: expected "${expected}", got "${text}"'
}

fn test_extract_keeps_existing_attributes() {
	dir := temp_extract_dir('existing_attrs')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'en.ftl')
	os.cp(extract_fixture('en_full.ftl'), output)!
	extract_dir(extract_fixture('src'), output)!
	text := os.read_file(output)!
	assert text.count('.title =') == 1, 'existing attrs: expected one .title, got "${text}"'
	assert text.contains('.title = Hello title'), 'existing attrs: expected the old value, got "${text}"'
}

fn test_extract_skips_comments_and_literals() {
	dir := temp_extract_dir('skip')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'en.ftl')
	extract_dir(extract_fixture('src'), output)!
	text := os.read_file(output)!
	for skipped in ['commented-out', 'inside-a-string', 'inside-a-raw-string'] {
		assert !text.contains(skipped), 'skip: expected no "${skipped}" in "${text}"'
	}
}

fn test_extract_warns_about_non_literal_ids() {
	dir := temp_extract_dir('warn')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'en.ftl')
	report := extract_dir(extract_fixture('src'), output)!
	assert report.warnings.len == 1, 'warn: expected 1 warning, got ${report.warnings.len}'
	warning := report.warnings[0]
	assert warning.severity == .warning, 'warn: expected a warning, got ${warning.severity}'
	assert warning.line == 16, 'warn: expected line 16, got ${warning.line}'
	assert warning.message == 'skipping tr with a non-literal id', 'warn: got "${warning.message}"'
}

fn test_scan_source_ignores_comments_and_literals() {
	mut report := ExtractReport{}
	source := "// a.tr('commented', {})\n/* b.tr('block', {}) */\n_ = l.tr('real', {})\n"
	scan_source(source, 'x.v', mut report)
	assert report.usages.len == 1, 'scan: expected 1 usage, got ${report.usages.len}'
	assert report.usages[0].id == 'real', 'scan: expected "real", got "${report.usages[0].id}"'
	assert report.usages[0].line == 3, 'scan: expected line 3, got ${report.usages[0].line}'
}

fn test_extract_rejects_a_broken_resource() {
	dir := temp_extract_dir('broken')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'en.ftl')
	broken := 'no_default = { $n ->\n    [one] one\n}\n'
	os.write_file(output, broken)!
	extract_dir(extract_fixture('src'), output) or {
		assert err.msg().starts_with('cannot update "${output}": '), 'broken: got "${err.msg()}"'
		assert os.read_file(output)! == broken, 'broken: expected the file to be unchanged'
		return
	}
	assert false, 'broken: expected an error for a broken resource'
}

fn test_extract_rejects_an_empty_source_tree() {
	dir := temp_extract_dir('empty')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'en.ftl')
	extract_dir(dir, output) or {
		assert err.msg() == 'no tr or tr_attr calls found under "${dir}"', 'empty: got "${err.msg()}"'
		assert !os.exists(output), 'empty: expected no output file'
		return
	}
	assert false, 'empty: expected an error for an empty source tree'
}

fn test_extract_does_not_follow_symlinks() {
	base := temp_extract_dir('symlinks')!
	defer {
		os.rmdir_all(base) or {}
	}
	src := os.join_path(base, 'src')
	outside := os.join_path(base, 'outside')
	os.mkdir_all(src)!
	os.mkdir_all(os.join_path(outside, 'nested'))!
	os.write_file(os.join_path(src, 'main.v'), "_ = l.tr('real', {})\n")!
	os.write_file(os.join_path(outside, 'leaked.v'), "_ = l.tr('leaked', {})\n")!
	os.write_file(os.join_path(outside, 'nested', 'deep.v'), "_ = l.tr('deep', {})\n")!
	os.symlink(os.join_path(outside, 'leaked.v'), os.join_path(src, 'leaked.v')) or {
		assert false, 'symlink file: ${err.msg()}'
		return
	}
	os.symlink(os.join_path(outside, 'nested'), os.join_path(src, 'nested')) or {
		assert false, 'symlink dir: ${err.msg()}'
		return
	}
	os.symlink(src, os.join_path(src, 'loop')) or {
		assert false, 'symlink loop: ${err.msg()}'
		return
	}
	output := os.join_path(base, 'en.ftl')
	report := extract_dir(src, output)!
	assert report.files == 1, 'symlinks: expected 1 file, got ${report.files}'
	assert report.usages.len == 1, 'symlinks: expected 1 usage, got ${report.usages.len}'
	assert report.usages[0].id == 'real', 'symlinks: expected "real", got "${report.usages[0].id}"'
}

fn test_parse_extract_args() {
	root, output := parse_extract_args(['src', '-o', 'en.ftl'])!
	assert root == 'src', 'args: expected "src", got "${root}"'
	assert output == 'en.ftl', 'args: expected "en.ftl", got "${output}"'
	parse_extract_args(['src']) or {
		assert err.msg() == 'an output file is required (-o)', 'args: got "${err.msg()}"'
		return
	}
	assert false, 'args: expected an error for a missing -o'
}

fn test_parse_extract_args_rejects_extra_arguments() {
	parse_extract_args(['src', 'extra', '-o', 'en.ftl']) or {
		assert err.msg() == 'unexpected argument "extra"', 'args extra: got "${err.msg()}"'
		return
	}
	assert false, 'args extra: expected an error for an extra argument'
}

fn test_run_extract_maps_errors_to_exit_codes() {
	dir := temp_extract_dir('run')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'en.ftl')
	assert run(['intl', 'extract', extract_fixture('src'), '-o', output]) == 0, 'run extract: expected exit code 0'
	assert os.exists(output), 'run extract: expected the output file'
	assert run(['intl', 'extract']) == 2, 'run extract without arguments: expected exit code 2'
	assert run(['intl', 'extract', extract_fixture('src')]) == 2, 'run extract without -o: expected exit code 2'
}

fn test_scan_source_rejects_an_interpolated_id() {
	mut report := ExtractReport{}
	scan_source("_ = l.tr('item-\${n}', {})\n", 'x.v', mut report)
	assert report.usages.len == 0, 'interpolated: expected no usages, got ${report.usages.len}'
	assert report.warnings.len == 1, 'interpolated: expected 1 warning, got ${report.warnings.len}'
	assert report.warnings[0].message == 'skipping tr with a non-literal id', 'interpolated: got "${report.warnings[0].message}"'
}
