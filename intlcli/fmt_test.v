module intlcli

import os

// fmt_fixture_dir creates an empty directory for one test of the command line.
fn fmt_fixture_dir(tag string) !string {
	dir := os.join_path(os.temp_dir(), 'intl_fmt_${tag}_${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	return dir
}

// A messy resource comes out with its structure normalized: one space around
// `=`, one blank line between entries, the indentation of attributes and
// variants, and one line break at the end.
fn test_format_normalizes_the_structure() {
	text := 'a = x\n\n\n\nb   =   y\n  .label  =  L\nitems = { $n ->\n    [one] one\n   *[other] other\n}\n'
	expected := 'a = x\n\nb = y\n    .label = L\n\nitems = { $n ->\n    [one] one\n    *[other] other\n}\n'
	got := format_resource(text)!
	assert got == expected, 'format: expected\n${expected}\ngot\n${got}'
}

// A pattern is never touched: the indentation of a continuation line, its
// trailing spaces and the blank line inside a select stay as written.
fn test_format_keeps_patterns_verbatim() {
	text := 'a = first\n   second   \n\nitems = { $n ->\n    [one] one\n\n   *[other] other\n}\n'
	got := format_resource(text)!
	// The continuation line keeps its three spaces and its trailing spaces; the
	// blank line between the variants stays, because it is inside the entry.
	assert got.contains('a = first\n   second   \n'), 'format patterns: lost the continuation line\n${got}'
	assert got.contains('[one] one\n\n    *[other] other'), 'format patterns: lost the blank line inside the select\n${got}'
}

// Formatting twice is formatting once.
fn test_format_is_idempotent() {
	text := '  a=1\nb = 2\n  .x=3\n# note\n\n\n\n-c = { $v ->\n  [one] o\n *[other] x\n}\n'
	once := format_resource(text)!
	twice := format_resource(once)!
	assert once == twice, 'format idempotent: expected\n${once}\ngot\n${twice}'
}

// A comment keeps its text and its distance from the entry it documents; a run
// of blank lines collapses to one.
fn test_format_keeps_comments() {
	text := '   # header\n\n\n\n  # about a\na = x\n\n\n# tail\n'
	expected := '# header\n\n# about a\na = x\n\n# tail\n'
	got := format_resource(text)!
	assert got == expected, 'format comments: expected\n${expected}\ngot\n${got}'
}

// The indentation before a comment is structure, but the text after it is not:
// trailing and repeated spaces stay as the author wrote them.
fn test_format_keeps_comment_text_verbatim() {
	text := '  #  keep   this  \n'
	got := format_resource(text)!
	assert got == '#  keep   this  \n', 'format comment text: got "${got.replace('\n', '\\n')}"'
}

// A file the parser cannot read is refused with the position of the error, so
// the structure around a broken entry is never rewritten.
fn test_format_refuses_a_broken_file() {
	format_resource('a = { $x \n') or {
		assert err.msg() == '2:1: expected `}`', 'format broken: got "${err.msg()}"'
		return
	}
	assert false, 'format broken: expected an error'
}

fn test_format_handles_an_empty_file_and_a_missing_final_break() {
	assert format_resource('')! == '', 'format empty: expected an empty file'
	assert format_resource('a = x')! == 'a = x\n', 'format eof: expected one final break'
}

// The formatter writes `\n` everywhere, so a CRLF resource comes out as LF.
fn test_format_normalizes_line_endings() {
	got := format_resource('a = x\r\nb = y\r\n')!
	shown := got.replace('\n', '\\n')
	assert got == 'a = x\n\nb = y\n', 'format crlf: got "${shown}"'
}

// `--check` reports the file and writes nothing; a plain run writes it.
fn test_run_fmt_check_and_write() {
	dir := fmt_fixture_dir('run')!
	defer {
		os.rmdir_all(dir) or {}
	}
	file := os.join_path(dir, 'a.ftl')
	os.write_file(file, 'a = x\n\n\n\nb = y\n')!
	mut code := run_fmt(['--check', file])
	assert code == 1, 'fmt check: expected exit code 1, got ${code}'
	kept := os.read_file(file)!
	assert kept == 'a = x\n\n\n\nb = y\n', 'fmt check: the file must not change'
	code = run_fmt([file])
	assert code == 0, 'fmt write: expected exit code 0, got ${code}'
	written := os.read_file(file)!
	shown := written.replace('\n', '\\n')
	assert written == 'a = x\n\nb = y\n', 'fmt write: got "${shown}"'
	code = run_fmt(['--check', file])
	assert code == 0, 'fmt check after write: expected exit code 0, got ${code}'
}

// A directory is walked, and a broken file makes the run fail without stopping
// the others.
fn test_run_fmt_walks_a_directory() {
	dir := fmt_fixture_dir('dir')!
	defer {
		os.rmdir_all(dir) or {}
	}
	os.mkdir_all(os.join_path(dir, 'nested'))!
	os.write_file(os.join_path(dir, 'a.ftl'), 'a = x\n\n\n\nb = y\n')!
	os.write_file(os.join_path(dir, 'nested', 'c.ftl'), 'c = z\n')!
	os.write_file(os.join_path(dir, 'broken.ftl'), 'a = { $x \n')!
	code := run_fmt([dir])
	assert code == 1, 'fmt dir: expected exit code 1 for the broken file, got ${code}'
	fixed := os.read_file(os.join_path(dir, 'a.ftl'))!
	shown := fixed.replace('\n', '\\n')
	assert fixed == 'a = x\n\nb = y\n', 'fmt dir: expected the good file to be written, got "${shown}"'
}

// A missing path is an error of the call, not a usage error: exit 1.
fn test_run_fmt_missing_path_exits_one() {
	assert run(['intl', 'fmt', '/nonexistent-intl-fmt-path']) == 1, 'fmt missing path: expected exit code 1'
}

fn test_parse_fmt_args_reads_check() {
	parsed := parse_fmt_args(['--check', 'locales'])!
	assert parsed.check, 'fmt args: expected --check'
	assert parsed.path == 'locales', 'fmt args: expected "locales", got "${parsed.path}"'
	plain := parse_fmt_args(['locales'])!
	assert !plain.check, 'fmt args: expected no --check by default'
}

fn test_parse_fmt_args_rejects_no_path() {
	parse_fmt_args([]) or {
		assert err.msg() == 'expected exactly one resource file or directory', 'fmt args none: got "${err.msg()}"'
		return
	}
	assert false, 'fmt args none: expected an error'
}

fn test_parse_fmt_args_rejects_two_paths() {
	parse_fmt_args(['a', 'b']) or {
		assert err.msg() == 'expected exactly one resource file or directory', 'fmt args two: got "${err.msg()}"'
		return
	}
	assert false, 'fmt args two: expected an error'
}
