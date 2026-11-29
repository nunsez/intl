module intlcli

import os

// embed_fixture returns a path under the embed fixture tree.
fn embed_fixture(name string) string {
	return os.join_path(@DIR, 'testdata', 'embed', name)
}

// temp_embed_dir creates a fresh directory for one test. The tag keeps the
// directories of the tests in one binary apart.
fn temp_embed_dir(tag string) !string {
	path := os.join_path(os.temp_dir(), 'intl_embed_${tag}_${os.getpid()}')
	os.rmdir_all(path) or {}
	os.mkdir_all(path)!
	return path
}

// embed_tree copies the locale fixtures into a fresh directory, which then has
// the layout of an application that embeds them.
fn embed_tree(tag string) !string {
	dir := temp_embed_dir(tag)!
	os.cp_all(embed_fixture('locales'), os.join_path(dir, 'locales'), true)!
	return dir
}

fn test_gen_embed_matches_the_fixture() {
	dir := embed_tree('fixture')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'locales_embed.v')
	os.cp(embed_fixture('app.v'), os.join_path(dir, 'app.v'))!
	report := generate_embed(os.join_path(dir, 'locales'), output)!
	assert report.exit_code() == 0, 'fixture: expected no errors, got ${report.findings}'
	assert report.files == 3, 'fixture: expected 3 files, got ${report.files}'
	assert os.read_file(output)! == os.read_file(embed_fixture('locales_embed.v'))!, 'fixture: generated file differs from locales_embed.v'
}

fn test_gen_embed_output_is_formatted() {
	dir := embed_tree('fmt')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'locales_embed.v')
	generate_embed(os.join_path(dir, 'locales'), output)!
	result := os.exec([@VEXE, 'fmt', '-verify', output])
	assert result.exit_code == 0, 'fmt: the generated file is not formatted:\n${result.output}'
}

fn test_gen_embed_output_loads_the_bundle() {
	dir := embed_tree('run')!
	defer {
		os.rmdir_all(dir) or {}
	}
	os.cp(embed_fixture('app.v'), os.join_path(dir, 'app.v'))!
	generate_embed(os.join_path(dir, 'locales'), os.join_path(dir, 'locales_embed.v'))!
	path := '@vlib|@vmodules|${os.dir(@VMODROOT)}'
	dev := os.join_path(dir, 'app')
	mut result := os.exec([@VEXE, '-path', path, '-o', dev, dir])
	assert result.exit_code == 0, 'dev build: the generated file does not compile:\n${result.output}'
	assert os.exec([dev]).output == 'Привет\nПока\n', 'dev run: the bundle was not loaded from the generated list'
	// A -prod build stores the bytes, so the resources can be removed before the
	// binary runs. A development build would panic here, which is the difference
	// the test pins.
	prod := os.join_path(dir, 'app_prod')
	result = os.exec([@VEXE, '-prod', '-path', path, '-o', prod, dir])
	assert result.exit_code == 0, 'prod build: the generated file does not compile:\n${result.output}'
	os.rmdir_all(os.join_path(dir, 'locales'))!
	assert os.exec([prod]).output == 'Привет\nПока\n', 'prod run: the resources are not embedded'
}

fn test_gen_embed_paths_are_relative_to_the_output() {
	dir := embed_tree('relative')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'gen', 'locales_embed.v')
	report := generate_embed(os.join_path(dir, 'locales'), output)!
	assert report.exit_code() == 0, 'relative: expected no errors, got ${report.findings}'
	text := os.read_file(output)!
	assert text.contains("pub const locale_dir = '../locales'"), 'relative: got "${text}"'
	assert text.contains("$embed_file('../locales/en.ftl', .zlib)"), 'relative: got "${text}"'
	assert text.contains("$embed_file('../locales/ru/common.ftl', .zlib)"), 'relative: got "${text}"'
}

fn test_gen_embed_reports_an_empty_directory() {
	dir := temp_embed_dir('empty')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'locales_embed.v')
	report := generate_embed(dir, output)!
	assert report.exit_code() == 1, 'empty: expected exit code 1'
	assert report.findings.len == 1, 'empty: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message == 'no Fluent files found', 'empty: got "${report.findings[0].message}"'
	assert !os.exists(output), 'empty: a refused run must not write "${output}"'
}

fn test_gen_embed_reports_an_invalid_tag() {
	dir := temp_embed_dir('tag')!
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'not_a_tag!.ftl'), 'hello = Hello\n')!
	output := os.join_path(dir, 'locales_embed.v')
	report := generate_embed(dir, output)!
	assert report.exit_code() == 1, 'tag: expected exit code 1'
	assert report.findings.len == 1, 'tag: expected 1 finding, got ${report.findings}'
	assert report.findings[0].file == os.join_path(dir, 'not_a_tag!.ftl'), 'tag: got "${report.findings[0].file}"'
	assert report.findings[0].message.starts_with('invalid locale tag not_a_tag!: '), 'tag: got "${report.findings[0].message}"'
	assert !os.exists(output), 'tag: a refused run must not write "${output}"'
}

fn test_gen_embed_rejects_a_missing_directory() {
	dir := temp_embed_dir('missing')!
	defer {
		os.rmdir_all(dir) or {}
	}
	generate_embed(os.join_path(dir, 'absent'), os.join_path(dir, 'locales_embed.v')) or {
		assert err.msg().contains('is not a directory'), 'missing: got "${err.msg()}"'
		return
	}
	assert false, 'missing: expected an error for a directory that does not exist'
}

fn test_v_literal_escapes_the_path() {
	assert v_literal('locales') == "'locales'", 'literal: a plain path stays as it is'
	assert v_literal("it's") == "'it\\'s'", 'literal: a quote is escaped'
	assert v_literal('a\\b') == "'a\\\\b'", 'literal: a backslash is escaped'
	assert v_literal('a\nb') == "'a\\x0ab'", 'literal: a control character becomes a hex escape'
	assert v_literal('a\${x}b') == "'a\\\${x}b'", 'literal: an interpolation is escaped'
}

fn test_gen_embed_escapes_interpolation_in_paths() {
	dir := temp_embed_dir('dollar')!
	defer {
		os.rmdir_all(dir) or {}
	}
	locales := os.join_path(dir, 'locales_\${x}')
	os.cp_all(embed_fixture('locales'), locales, true)!
	os.write_file(os.join_path(dir, 'main.v'), 'module main\n\nfn main() {\n\tprintln(locale_dir)\n\tprintln(locale_files.len)\n}\n')!
	output := os.join_path(dir, 'locales_embed.v')
	generate_embed(locales, output)!
	text := os.read_file(output)!
	assert text.contains("pub const locale_dir = 'locales_\\\${x}'"), 'dollar: got "${text}"'
	bin := os.join_path(dir, 'app')
	result := os.exec([@VEXE, '-o', bin, dir])
	assert result.exit_code == 0, 'dollar build: the generated file does not compile:\n${result.output}'
	assert os.exec([bin]).output == 'locales_\${x}\n3\n', 'dollar run: the path is not a literal'
}

fn test_run_gen_embed_exit_codes() {
	dir := temp_embed_dir('run-cli')!
	defer {
		os.rmdir_all(dir) or {}
	}
	output := os.join_path(dir, 'locales_embed.v')
	assert run(['intl', 'gen-embed', embed_fixture('locales'), '-o', output]) == 0, 'run gen-embed: expected exit code 0'
	assert os.exists(output), 'run gen-embed: expected "${output}" to be written'
	assert run(['intl', 'gen-embed']) == 2, 'run gen-embed without arguments: expected exit code 2'
	assert run(['intl', 'gen-embed', embed_fixture('locales')]) == 2, 'run gen-embed without -o: expected exit code 2'
	missing := os.join_path(dir, 'absent')
	assert run(['intl', 'gen-embed', missing, '-o', output]) == 1, 'run gen-embed missing directory: expected exit code 1'
	empty := temp_embed_dir('run-empty')!
	defer {
		os.rmdir_all(empty) or {}
	}
	empty_output := os.join_path(empty, 'locales_embed.v')
	assert run(['intl', 'gen-embed', empty, '-o', empty_output]) == 1, 'run gen-embed empty directory: expected exit code 1'
	assert !os.exists(empty_output), 'run gen-embed empty directory: the output must not be written'
}

fn test_gen_embed_does_not_follow_symlinks() {
	dir := temp_embed_dir('symlinks')!
	defer {
		os.rmdir_all(dir) or {}
	}
	locales := os.join_path(dir, 'locales')
	outside := os.join_path(dir, 'outside')
	os.mkdir_all(locales)!
	os.mkdir_all(os.join_path(outside, 'ru'))!
	os.write_file(os.join_path(locales, 'en.ftl'), 'e = E')!
	os.write_file(os.join_path(locales, '.hidden.ftl'), 'hidden = Hidden')!
	os.mkdir_all(os.join_path(locales, '.hidden'))!
	os.write_file(os.join_path(locales, '.hidden', 'x.ftl'), 'hidden = Hidden')!
	os.write_file(os.join_path(outside, 'linked.ftl'), 'leak = Leak')!
	os.write_file(os.join_path(outside, 'ru', 'a.ftl'), 'a = A')!
	os.symlink(os.join_path(outside, 'linked.ftl'), os.join_path(locales, 'linked.ftl')) or {
		assert false, 'symlink file: ${err.msg()}'
		return
	}
	os.symlink(os.join_path(outside, 'ru'), os.join_path(locales, 'ru')) or {
		assert false, 'symlink dir: ${err.msg()}'
		return
	}
	os.symlink(locales, os.join_path(locales, 'loop')) or {
		assert false, 'symlink loop: ${err.msg()}'
		return
	}
	output := os.join_path(dir, 'locales_embed.v')
	report := generate_embed(locales, output)!
	assert report.exit_code() == 0, 'symlinks: expected no errors, got ${report.findings}'
	assert report.files == 1, 'symlinks: expected 1 file, got ${report.files}'
	generated := os.read_file(output)!
	assert generated.contains('en.ftl'), 'symlinks: expected en.ftl in the generated file, got "${generated}"'
	assert !generated.contains('linked.ftl'), 'symlinks: the linked file must not be embedded'
	assert !generated.contains('a.ftl'), 'symlinks: the linked directory must not be embedded'
	assert !generated.contains('.hidden'), 'symlinks: hidden entries must not be embedded'
}
