module intlgen

import crypto.sha256
import os

// temp_root returns a clean temporary directory for one test.
fn temp_root(name string) string {
	dir := os.join_path(os.temp_dir(), 'intlgen_fetch_${name}_${os.getpid()}')
	os.rmdir_all(dir) or {}
	return dir
}

fn test_release_url() {
	url := release_url('49.0.0', 'cldr-core/package.json')
	expected := 'https://raw.githubusercontent.com/unicode-org/cldr-json/49.0.0/cldr-json/cldr-core/package.json'
	assert url == expected, 'release_url: expected "${expected}", got "${url}"'
}

fn test_input_files_covers_the_shared_and_locale_paths() {
	files := input_files(['en'])
	mut paths := files.map(it.path)
	assert paths.len == shared_input_paths.len + locale_input_paths.len +
		optional_locale_input_paths.len, 'input_files: expected every path once, got ${paths}'
	mut sorted := paths.clone()
	sorted.sort()
	assert paths == sorted, 'input_files: expected sorted paths, got ${paths}'
	for path in shared_input_paths {
		assert path in paths, 'input_files: expected the shared "${path}", got ${paths}'
	}
	assert 'cldr-numbers-full/main/en/numbers.json' in paths, 'input_files: expected the en numbers, got ${paths}'
	assert 'cldr-rbnf/rbnf/en-SpelloutRules.txt' in paths, 'input_files: expected the en spellout rules, got ${paths}'
	for file in files {
		want := file.path.starts_with('cldr-rbnf/')
		assert file.optional == want, 'input_files: expected optional=${want} for "${file.path}", got ${file.optional}'
	}
}

fn test_input_files_deduplicates_tags() {
	files := input_files(['de', 'en', 'de'])
	mut paths := files.map(it.path)
	mut seen := map[string]bool{}
	for path in paths {
		assert path !in seen, 'input_files: expected no duplicate "${path}"'
		seen[path] = true
	}
	assert 'cldr-numbers-full/main/de/numbers.json' in paths, 'input_files: expected the de numbers, got ${paths}'
	assert paths.len == shared_input_paths.len + 2 * (locale_input_paths.len +
		optional_locale_input_paths.len), 'input_files: expected both locales once, got ${paths.len}'
}

fn test_parse_fetch_args_reads_the_flags() {
	opts := parse_fetch_args(['--release', '49.0.0', '--locales', 'ru, de,ru'])!
	assert opts.release == '49.0.0', 'release: expected 49.0.0, got ${opts.release}'
	assert opts.locales == ['de', 'ru'], 'locales: expected the sorted tags, got ${opts.locales}'
	assert opts.out == 'cldr-json', 'out: expected the default, got ${opts.out}'
	custom := parse_fetch_args(['--release', '1.2.3', '--locales', 'en', '--out', 'data'])!
	assert custom.out == 'data', 'out: expected data, got ${custom.out}'
}

fn test_parse_fetch_args_rejects_bad_input() {
	cases := [
		FetchArgsCase{['--locales', 'en'], 'invalid release'},
		FetchArgsCase{['--release', '49.0.0'], 'at least one locale is required'},
		FetchArgsCase{['--release', '49.0.0', '--locales', 'en', 'oops'], 'unexpected argument "oops"'},
	]
	for case in cases {
		mut message := ''
		parse_fetch_args(case.input) or { message = err.msg() }
		assert message.contains(case.expected), 'parse_fetch_args(${case.input}): expected "${case.expected}", got "${message}"'
	}
}

// FetchArgsCase is one `parse_fetch_args` input with the part of the error the
// test expects.
struct FetchArgsCase {
	input    []string
	expected string
}

fn test_manifest_round_trip() {
	dir := temp_root('manifest')
	defer {
		os.rmdir_all(dir) or {}
	}
	assert read_fetch_manifest(dir) == none, 'manifest: expected none for a missing file'
	manifest := FetchManifest{
		release: '49.0.0'
		files:   [
			ManifestFile{
				path:   'cldr-core/package.json'
				sha256: 'abc'
			},
		]
	}
	write_fetch_manifest(dir, manifest)!
	got := read_fetch_manifest(dir) or {
		assert false, 'manifest: expected a readable manifest'
		return
	}
	assert got.release == manifest.release, 'manifest: expected ${manifest.release}, got ${got.release}'
	assert got.files == manifest.files, 'manifest: expected ${manifest.files}, got ${got.files}'
	os.write_file(os.join_path(dir, fetch_manifest_name), 'not json')!
	assert read_fetch_manifest(dir) == none, 'manifest: expected none for a malformed file'
}

fn test_up_to_date_compares_the_recorded_hash() {
	dir := temp_root('up_to_date')
	defer {
		os.rmdir_all(dir) or {}
	}
	path := 'cldr-core/package.json'
	text := '{"version": "49.0.0"}'
	write_input_file(dir, path, text)!
	manifest := FetchManifest{
		release: '49.0.0'
		files:   [
			ManifestFile{
				path:   path
				sha256: sha256.hexhash(text)
			},
		]
	}
	assert up_to_date(dir, manifest, path), 'up_to_date: expected a matching file to be kept'
	assert !up_to_date(dir, none, path), 'up_to_date: expected no manifest to force a download'
	assert !up_to_date(dir, manifest, 'cldr-core/missing.json'), 'up_to_date: expected a missing file to be downloaded'
	write_input_file(dir, path, '{"version": "50.0.0"}')!
	assert !up_to_date(dir, manifest, path), 'up_to_date: expected a changed file to be downloaded'
}

fn test_previous_hash_reads_the_recorded_entry() {
	manifest := FetchManifest{
		release: '49.0.0'
		files:   [
			ManifestFile{
				path:   'a'
				sha256: '1'
			},
			ManifestFile{
				path:   'b'
				sha256: '2'
			},
		]
	}
	assert previous_hash(manifest, 'b') == '2', 'previous_hash: expected the b hash, got "${previous_hash(manifest, 'b')}"'
	assert previous_hash(manifest, 'c') == '', 'previous_hash: expected an empty hash for an unknown path'
	assert previous_hash(none, 'a') == '', 'previous_hash: expected an empty hash without a manifest'
}

fn test_run_returns_exit_codes() {
	assert run(['intl']) == 2, 'run without a command: expected exit code 2'
	assert run(['intl', 'fetch']) == 2, 'run fetch without flags: expected exit code 2'
	assert run(['intl', 'fetch', '--release', 'nope', '--locales', 'en']) == 2, 'run fetch with a bad release: expected exit code 2'
	assert run(['intl', 'gen']) == 2, 'run gen without flags: expected exit code 2'
}

fn test_parse_fetch_locales_rejects_path_characters() {
	for raw in ['../en', 'en/../ru', 'en us', 'en\\ru', '-en', 'en-'] {
		parse_fetch_locales(raw) or {
			continue
		}
		assert false, 'parse_fetch_locales("${raw}"): expected an error'
	}
	tags := parse_fetch_locales('pt-PT, en, pt-PT') or {
		assert false, 'parse_fetch_locales: unexpected error "${err.msg()}"'
		return
	}
	assert tags == ['en', 'pt-PT'], 'parse_fetch_locales: expected ["en", "pt-PT"], got ${tags}'
}

fn test_is_safe_relative_path() {
	assert is_safe_relative_path('cldr-core/package.json'), 'expected a safe path'
	assert !is_safe_relative_path('../evil.json'), 'expected .. to be rejected'
	assert !is_safe_relative_path('a/../../evil.json'), 'expected .. segments to be rejected'
	assert !is_safe_relative_path('/etc/passwd'), 'expected an absolute path to be rejected'
	assert !is_safe_relative_path('C:/evil.json'), 'expected a drive path to be rejected'
}
