module intl

import errors
import os
import parser
import rand
import intl.internal.testfix
import time

// load_bundle unwraps a successful load, so a test body only describes what it
// checks. A failing load is an assertion, not a returned error.
fn load_bundle(files map[string]string, config LoaderConfig) &Bundle {
	b := testfix.load_files(files, config) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return &Bundle{}
	}
	return b
}

// resource returns the merged resource of one locale.
fn locale_resource(b &Bundle, tag string) parser.Resource {
	return b.resources[tag] or {
		assert false, 'resources: no resource for "${tag}"'
		return parser.Resource{}
	}
}

// message_ids lists the message IDs of a resource in source order.
fn message_ids(resource parser.Resource) []string {
	return resource.messages.map(it.id)
}

struct ResourceTagCase {
	path     string
	expected string
}

const resource_tag_cases = [
	ResourceTagCase{'en.ftl', 'en'},
	ResourceTagCase{'EN.ftl', 'en'},
	ResourceTagCase{'./en.ftl', 'en'},
	ResourceTagCase{'ru-RU.ftl', 'ru-RU'},
	ResourceTagCase{'ru/main.ftl', 'ru'},
	ResourceTagCase{'ru\\main.ftl', 'ru'},
	ResourceTagCase{'./ru//main.ftl', 'ru'},
]

@[assert_continues]
fn test_resource_tag() {
	for c in resource_tag_cases {
		got := resource_tag(c.path) or {
			assert false, '${c.path}: unexpected error "${err.msg()}"'
			continue
		}
		assert got == c.expected, '${c.path}: expected "${c.expected}", got "${got}"'
	}
}

struct ResourceTagErrorCase {
	path     string
	expected string
}

const resource_tag_error_cases = [
	ResourceTagErrorCase{'', 'must be "<tag>.ftl" or "<tag>/<file>.ftl"'},
	ResourceTagErrorCase{'./', 'must be "<tag>.ftl" or "<tag>/<file>.ftl"'},
	ResourceTagErrorCase{'a/b/c.ftl', 'must be "<tag>.ftl" or "<tag>/<file>.ftl"'},
	ResourceTagErrorCase{'../en.ftl', 'must stay inside the locale directory'},
	ResourceTagErrorCase{'ru/../en.ftl', 'must stay inside the locale directory'},
	ResourceTagErrorCase{'/en.ftl', 'must be relative to the locale directory'},
	ResourceTagErrorCase{'\\en.ftl', 'must be relative to the locale directory'},
	ResourceTagErrorCase{'//server/en.ftl', 'must be relative to the locale directory'},
	ResourceTagErrorCase{'C:/en.ftl', 'must be relative to the locale directory'},
	ResourceTagErrorCase{'C:\\en.ftl', 'must be relative to the locale directory'},
	ResourceTagErrorCase{'c:en.ftl', 'must be relative to the locale directory'},
	ResourceTagErrorCase{'en.txt', 'must end with ".ftl"'},
	ResourceTagErrorCase{'ru/main', 'must end with ".ftl"'},
	ResourceTagErrorCase{'ru_RU.ftl', 'invalid locale tag ru_RU'},
	ResourceTagErrorCase{'ru-RU-x.ftl', 'invalid locale tag ru-RU-x'},
]

@[assert_continues]
fn test_resource_tag_rejects_bad_paths() {
	for c in resource_tag_error_cases {
		resource_tag(c.path) or {
			assert err.msg().contains(c.expected), '${c.path}: expected "${c.expected}" in "${err.msg()}"'
			continue
		}
		assert false, '${c.path}: expected an error'
	}
}

fn test_load_files_rejects_an_absolute_path() {
	testfix.load_files({
		'/en.ftl': 'hello = Hello'
	}) or {
		assert err is IntlError, 'absolute path: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('must be relative to the locale directory'), 'absolute path: unexpected message "${err.msg()}"'
		return
	}
	assert false, 'absolute path: expected an error'
}

fn test_load_files_loads_a_locale() {
	b := load_bundle({
		'en.ftl': 'hello = Hello\nbye = Bye'
	})
	assert b.locales() == ['en'], 'locales: expected ["en"], got ${b.locales()}'
	assert message_ids(locale_resource(b, 'en')) == ['hello', 'bye'], 'message ids: expected ["hello", "bye"]'
}

fn test_load_files_normalizes_tags() {
	b := load_bundle({
		'EN.ftl': 'hello = Hello'
	})
	assert b.has_locale('en'), 'has_locale("en"): expected true, got false'
	assert b.has_locale('EN'), 'has_locale("EN"): expected true, got false'
}

fn test_load_files_merges_files_of_one_locale() {
	b := load_bundle({
		'ru/b.ftl': 'b = B'
		'ru/a.ftl': 'a = A'
		'en.ftl':   'e = E'
	})
	assert b.locales() == ['en', 'ru'], 'locales: expected ["en", "ru"], got ${b.locales()}'
	// Files are merged in path order, so the result does not depend on map
	// iteration order.
	assert message_ids(locale_resource(b, 'ru')) == ['a', 'b'], 'ru message ids: expected ["a", "b"]'
}

fn test_load_files_merges_normalized_tags() {
	b := load_bundle({
		'EN.ftl': 'x = X'
		'en.ftl': 'y = Y'
	})
	assert b.locales() == ['en'], 'locales: expected ["en"], got ${b.locales()}'
	assert message_ids(locale_resource(b, 'en')) == ['x', 'y'], 'message ids: expected ["x", "y"]'
}

fn test_load_files_skips_a_broken_entry() {
	b := load_bundle({
		'en.ftl': 'good = Good\nbad =\nafter = After'
	})
	assert message_ids(locale_resource(b, 'en')) == ['good', 'after'], 'message ids: expected ["good", "after"]'
}

fn test_load_files_keeps_diagnostics_of_a_skipped_entry() {
	b := load_bundle({
		'en.ftl': 'good = Good\nbad =\nafter = After'
	})
	diagnostics := b.diagnostics()
	assert diagnostics.len == 1, 'diagnostics: expected 1, got ${diagnostics.len}'
	assert diagnostics[0].file == 'en.ftl', 'file: expected "en.ftl", got "${diagnostics[0].file}"'
	assert diagnostics[0].line == 2, 'line: expected 2, got ${diagnostics[0].line}'
	assert diagnostics[0].message == 'message `bad` has no value', 'message: got "${diagnostics[0].message}"'
}

fn test_load_files_keeps_diagnostics_in_path_order() {
	b := load_bundle({
		'ru/b.ftl': 'b = B\nbad_b ='
		'ru/a.ftl': 'a = A\nbad_a ='
	})
	diagnostics := b.diagnostics()
	assert diagnostics.len == 2, 'diagnostics: expected 2, got ${diagnostics.len}'
	assert diagnostics[0].file == 'ru/a.ftl', 'first file: expected "ru/a.ftl", got "${diagnostics[0].file}"'
	assert diagnostics[1].file == 'ru/b.ftl', 'second file: expected "ru/b.ftl", got "${diagnostics[1].file}"'
}

fn test_load_files_rejects_diagnostics_when_configured() {
	testfix.load_files({
		'en.ftl': 'good = Good\nbad =\nafter = After'
	}, on_diagnostics: .error) or {
		assert err is IntlError, 'error policy: expected IntlError, got "${err.msg()}"'
		assert err.msg() == 'message `bad` has no value', 'error policy: got "${err.msg()}"'
		assert err.path == 'en.ftl', 'error policy path: expected "en.ftl", got "${err.path}"'
		assert err.line == 2, 'error policy line: expected 2, got ${err.line}'
		assert err.column == 1, 'error policy column: expected 1, got ${err.column}'
		return
	}
	assert false, 'error policy: expected an error'
}

fn test_load_files_collects_diagnostics_when_ignored() {
	// The default policy keeps the loaded resource and the diagnostics; it never
	// writes to stderr.
	b := load_bundle({
		'en.ftl': 'good = Good\nbad ='
	})
	assert message_ids(locale_resource(b, 'en')) == ['good'], 'message ids: expected ["good"]'
	assert b.diagnostics().len == 1, 'diagnostics: expected 1, got ${b.diagnostics().len}'
}

fn test_load_files_has_no_diagnostics_for_a_clean_resource() {
	b := load_bundle({
		'en.ftl': 'good = Good'
	})
	assert b.diagnostics().len == 0, 'diagnostics: expected 0, got ${b.diagnostics().len}'
}

fn test_diagnostics_returns_a_snapshot() {
	b := load_bundle({
		'en.ftl': 'good = Good\nbad ='
	})
	mut diagnostics := b.diagnostics()
	assert diagnostics.len == 1, 'diagnostics: expected 1, got ${diagnostics.len}'
	diagnostics[0] = errors.ParseError{
		file:    'mutated.ftl'
		line:    99
		column:  1
		message: 'mutated'
	}
	fresh := b.diagnostics()
	assert fresh.len == 1, 'snapshot: expected 1, got ${fresh.len}'
	assert fresh[0].file == 'en.ftl', 'snapshot: expected "en.ftl", got "${fresh[0].file}"'
	assert fresh[0].message == 'message `bad` has no value', 'snapshot: got "${fresh[0].message}"'
}

fn test_locales_returns_a_snapshot() {
	b := load_bundle({
		'en.ftl': 'good = Good'
		'ru.ftl': 'good = Privet'
	})
	mut tags := b.locales()
	assert tags == ['en', 'ru'], 'locales: expected ["en", "ru"], got ${tags}'
	tags[0] = 'mutated'
	tags << 'de'
	fresh := b.locales()
	assert fresh == ['en', 'ru'], 'snapshot: expected ["en", "ru"], got ${fresh}'
}

fn test_load_files_rejects_a_cycle_in_one_file() {
	testfix.load_files({
		'en.ftl': 'a = { b }\nb = { a }'
	}) or {
		assert err is IntlError, 'cycle: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('reference cycle'), 'cycle: expected a reference cycle, got "${err.msg()}"'
		return
	}
	assert false, 'cycle: expected an error'
}

fn test_load_files_rejects_a_cycle_across_files() {
	testfix.load_files({
		'ru/a.ftl': 'a = { b }'
		'ru/b.ftl': 'b = { a }'
	}) or {
		assert err is IntlError, 'cross-file cycle: expected IntlError, got "${err.msg()}"'
		assert err.msg().starts_with('locale "ru":'), 'cross-file cycle: expected the locale in "${err.msg()}"'
		assert err.msg().contains('reference cycle'), 'cross-file cycle: expected a reference cycle, got "${err.msg()}"'
		return
	}
	assert false, 'cross-file cycle: expected an error'
}

fn test_load_files_rejects_a_missing_message_reference() {
	testfix.load_files({
		'en.ftl': 'a = { b }'
	}) or {
		assert err is IntlError, 'missing message: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'missing message: expected kind invalid_data, got ${err.kind}'
		assert err.msg() == 'locale "en": message "a" references "b", which is not defined in the locale', 'missing message: got "${err.msg()}"'
		return
	}
	assert false, 'missing message: expected an error'
}

fn test_load_files_rejects_a_missing_term_reference() {
	testfix.load_files({
		'en.ftl': 'a = { -b }'
	}) or {
		assert err is IntlError, 'missing term: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'missing term: expected kind invalid_data, got ${err.kind}'
		assert err.msg() == 'locale "en": message "a" references "-b", which is not defined in the locale', 'missing term: got "${err.msg()}"'
		return
	}
	assert false, 'missing term: expected an error'
}

fn test_load_files_rejects_a_missing_reference_in_a_translated_locale() {
	testfix.load_files({
		'en.ftl': 'a = A'
		'de.ftl': 'a = { b }'
	}) or {
		assert err is IntlError, 'translated locale: expected IntlError, got "${err.msg()}"'
		assert err.msg() == 'locale "de": message "a" references "b", which is not defined in the locale', 'translated locale: got "${err.msg()}"'
		return
	}
	assert false, 'translated locale: expected an error'
}

fn test_load_files_allows_a_reference_across_files_of_one_locale() {
	b := load_bundle({
		'en/a.ftl': 'a = { b }'
		'en/b.ftl': 'b = B'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.tr('a', {})
	assert got == 'B', 'cross-file reference: expected "B", got "${got}"'
}

fn test_load_files_allows_a_missing_top_level_message_in_a_translated_locale() {
	b := load_bundle({
		'en.ftl': 'a = A'
		'de.ftl': 'b = B'
	})
	l := b.localizer('de', default_locale: 'en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.tr('a', {})
	assert got == 'A', 'top-level fallback: expected "A", got "${got}"'
}

struct DuplicateIdCase {
	name     string
	files    map[string]string
	default  string
	expected string
}

fn test_load_files_rejects_duplicate_ids() {
	cases := [
		DuplicateIdCase{'one file', {
			'en.ftl': 'a = A\na = B'
		}, 'en', 'locale "en": duplicate message id "a"'},
		DuplicateIdCase{'two files', {
			'ru/a.ftl': 'x = X'
			'ru/b.ftl': 'x = Y'
		}, 'ru', 'locale "ru": duplicate message id "x"'},
		DuplicateIdCase{'normalized tags', {
			'EN.ftl': 'x = X'
			'en.ftl': 'x = Y'
		}, 'en', 'locale "en": duplicate message id "x"'},
		DuplicateIdCase{'terms', {
			'en.ftl': '-a = A\n-a = B'
		}, 'en', 'locale "en": duplicate term id "-a"'},
		DuplicateIdCase{'message attributes', {
			'en.ftl': 'a = A\n    .title = T\n    .title = U'
		}, 'en', 'locale "en": duplicate attribute ".title" on message "a"'},
		DuplicateIdCase{'term attributes', {
			'en.ftl': '-a = A\n    .title = T\n    .title = U'
		}, 'en', 'locale "en": duplicate attribute ".title" on term "-a"'},
	]
	for c in cases {
		testfix.load_files(c.files) or {
			if err is IntlError {
				assert err.kind == .duplicate_id, '${c.name}: expected kind duplicate_id, got ${err.kind}'
				assert err.code() == int(IntlErrorKind.duplicate_id), '${c.name}: expected code ${int(IntlErrorKind.duplicate_id)}, got ${err.code()}'
			}
			assert err.msg() == c.expected, '${c.name}: expected "${c.expected}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected an error'
	}
}

fn test_load_files_allows_one_id_in_separate_namespaces() {
	// A term is reachable only through `{ -a }`, so a message and a term may
	// share a name, and the same id may appear in two locales.
	b := load_bundle({
		'en.ftl': 'a = Message\n-a = Term'
		'ru.ftl': 'a = Сообщение'
	})
	assert message_ids(locale_resource(b, 'en')) == ['a'], 'en message ids: expected ["a"], got ${message_ids(locale_resource(b, 'en'))}'
	assert locale_resource(b, 'en').terms.map(it.id) == ['a'], 'en term ids: expected ["a"], got ${locale_resource(b, 'en').terms.map(it.id)}'
	assert message_ids(locale_resource(b, 'ru')) == ['a'], 'ru message ids: expected ["a"], got ${message_ids(locale_resource(b, 'ru'))}'
}

fn test_has_locale() {
	b := load_bundle({
		'en.ftl': 'hello = Hello'
	})
	assert b.has_locale('en'), 'has_locale("en"): expected true, got false'
	assert b.has_locale('EN'), 'has_locale("EN"): expected true, got false'
	assert !b.has_locale('ru'), 'has_locale("ru"): expected false, got true'
	assert !b.has_locale('ru_RU'), 'has_locale("ru_RU"): expected false, got true'
	assert !b.has_locale(''), 'has_locale(""): expected false, got true'
}

fn test_locales_are_sorted() {
	b := load_bundle({
		'ru.ftl':    ''
		'en.ftl':    ''
		'de.ftl':    ''
		'ru-RU.ftl': ''
	})
	assert b.locales() == ['de', 'en', 'ru', 'ru-RU'], 'locales: expected ["de", "en", "ru", "ru-RU"], got ${b.locales()}'
}

fn test_load_files_normalizes_locale_data_tags() {
	b := load_bundle({
		'en.ftl': 'items = { $n ->\n    [one] one\n   *[other] other\n}'
	},
		locale_data: [
			LocaleData{
				tag:         'EN'
				plural_rule: testfix.plural_en
			},
		]
	)
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	assert l.tr('items', {
		'n': num(1)
	}) == 'one', 'locale data tag: expected the EN data to apply to en'
}

fn test_load_files_rejects_duplicate_locale_data() {
	testfix.load_files({
		'en.ftl': 'hello = Hello'
	},
		locale_data: [
			LocaleData{
				tag:         'en'
				plural_rule: testfix.plural_en
			},
			LocaleData{
				tag:         'EN'
				plural_rule: testfix.plural_en
			},
		]
	) or {
		assert err.msg() == 'duplicate locale data tag "en"', 'duplicate data: expected a duplicate tag error, got "${err.msg()}"'
		return
	}
	assert false, 'duplicate data: expected an error'
}

fn test_load_files_rejects_an_overlong_resource() {
	// One byte over the limit: the parser rejects it before building an AST.
	big := '# ' + 'x'.repeat(parser.max_resource_bytes)
	testfix.load_files({
		'en.ftl': big
	}) or {
		assert err is IntlError, 'overlong: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('resource is too large'), 'expected a size error, got "${err.msg()}"'
		assert !err.msg().contains('en.ftl'), 'expected no path in the message, got "${err.msg()}"'
		assert err.path == 'en.ftl', 'expected path "en.ftl", got "${err.path}"'
		assert err.line == 1, 'expected line 1, got ${err.line}'
		assert err.column == 1, 'expected column 1, got ${err.column}'
		return
	}
	assert false, 'expected an overlong resource to be rejected'
}

fn test_load_dir_rejects_an_overlong_resource() {
	// load_dir checks the size before reading, so the file never reaches memory.
	dir := write_locale_dir({
		'en.ftl': '# ' + 'x'.repeat(parser.max_resource_bytes)
	})
	defer {
		os.rmdir_all(dir) or {}
	}
	load_dir(dir) or {
		assert err.msg().contains('the file is too large'), 'expected a size error, got "${err.msg()}"'
		assert err.msg().contains('en.ftl'), 'expected the path in the error, got "${err.msg()}"'
		return
	}
	assert false, 'expected an overlong resource to be rejected'
}

fn test_load_files_without_locale_data() {
	load_files({
		'en.ftl': 'hello = Hello'
	}) or {
		assert err.msg().contains('has no locale data'), 'expected a data error, got "${err.msg()}"'
		return
	}
	assert false, 'load_files: expected an error for a locale without data'
}

fn test_load_dir_loads_and_merges() {
	files := {
		'en.ftl':         'e = E'
		'README.md':      'not a resource'
		'.hidden.ftl':    'hidden = Hidden'
		'ru/a.ftl':       'a = A'
		'ru/b.ftl':       'b = B'
		'ru/notes.txt':   'not a resource'
		'ru/.hidden.ftl': 'hidden = Hidden'
		'ru/deep/c.ftl':  'c = C'
	}
	dir := write_locale_dir(files)
	defer {
		os.rmdir_all(dir) or {}
	}
	b := load_dir(dir, locale_data: testfix.data_for_files(files)) or {
		assert false, 'load_dir: unexpected error "${err.msg()}"'
		return
	}
	assert b.locales() == ['en', 'ru'], 'locales: expected ["en", "ru"], got ${b.locales()}'
	assert message_ids(locale_resource(b, 'en')) == ['e'], 'en message ids: expected ["e"]'
	// Only '<tag>.ftl' and '<tag>/<file>.ftl' are resources: a second level, a
	// non-.ftl name and a hidden entry are skipped, and the merge keeps the
	// same path order as load_files.
	assert message_ids(locale_resource(b, 'ru')) == ['a', 'b'], 'ru message ids: expected ["a", "b"]'
}

fn test_load_dir_normalizes_tags() {
	files := {
		'EN.ftl':    'x = X'
		'en/y.ftl':  'y = Y'
		'ru-RU.ftl': 'z = Z'
	}
	dir := write_locale_dir(files)
	defer {
		os.rmdir_all(dir) or {}
	}
	b := load_dir(dir, locale_data: testfix.data_for_files(files)) or {
		assert false, 'load_dir: unexpected error "${err.msg()}"'
		return
	}
	assert b.locales() == ['en', 'ru-RU'], 'locales: expected ["en", "ru-RU"], got ${b.locales()}'
	assert message_ids(locale_resource(b, 'en')) == ['x', 'y'], 'en message ids: expected ["x", "y"]'
}

fn test_load_dir_does_not_follow_symlinks() {
	tag := rand.ulid()
	outside := os.join_path(os.temp_dir(), 'intl_load_dir_outside_${tag}')
	os.mkdir_all(os.join_path(outside, 'ru')) or {
		assert false, 'mkdir "${outside}": ${err.msg()}'
		return
	}
	os.write_file(os.join_path(outside, 'linked.ftl'), 'leak = Leak') or {
		assert false, 'write outside file: ${err.msg()}'
		return
	}
	os.write_file(os.join_path(outside, 'ru', 'a.ftl'), 'a = A') or {
		assert false, 'write outside ru: ${err.msg()}'
		return
	}
	dir := write_locale_dir({
		'en.ftl': 'e = E'
	})
	defer {
		os.rmdir_all(dir) or {}
		os.rmdir_all(outside) or {}
	}
	os.symlink(os.join_path(outside, 'linked.ftl'), os.join_path(dir, 'linked.ftl')) or {
		assert false, 'symlink file: ${err.msg()}'
		return
	}
	os.symlink(os.join_path(outside, 'ru'), os.join_path(dir, 'ru')) or {
		assert false, 'symlink dir: ${err.msg()}'
		return
	}
	os.symlink(dir, os.join_path(dir, 'loop')) or {
		assert false, 'symlink loop: ${err.msg()}'
		return
	}
	b := load_dir(dir,
		locale_data: testfix.data_for_files({
			'en.ftl': 'e = E'
		})
	) or {
		assert false, 'load_dir: unexpected error "${err.msg()}"'
		return
	}
	assert b.locales() == ['en'], 'symlinks: expected ["en"], got ${b.locales()}'
	assert message_ids(locale_resource(b, 'en')) == ['e'], 'symlinks: expected ["e"], got ${message_ids(locale_resource(b, 'en'))}'
}

fn test_walk_locale_dir_lists_resources_in_order() {
	dir := write_locale_dir({
		'en.ftl':          'e = E'
		'README.md':       'not a resource'
		'.hidden.ftl':     'hidden = Hidden'
		'not_a_tag!.ftl':  'x = X'
		'empty/notes.txt': 'no resources'
		'ru/a.ftl':        'a = A'
		'ru/b.ftl':        'b = B'
		'ru/notes.txt':    'not a resource'
		'ru/.hidden.ftl':  'hidden = Hidden'
		'ru/deep/c.ftl':   'c = C'
		'ru-AA.ftl':       'aa = AA'
	})
	defer {
		os.rmdir_all(dir) or {}
	}
	outside := os.join_path(os.temp_dir(), 'intl_walk_outside_${rand.ulid()}')
	os.mkdir_all(os.join_path(outside, 'ru')) or {
		assert false, 'mkdir "${outside}": ${err.msg()}'
		return
	}
	defer {
		os.rmdir_all(outside) or {}
	}
	os.write_file(os.join_path(outside, 'linked.ftl'), 'leak = Leak') or {
		assert false, 'write outside file: ${err.msg()}'
		return
	}
	os.write_file(os.join_path(outside, 'ru', 'a.ftl'), 'a = A') or {
		assert false, 'write outside ru: ${err.msg()}'
		return
	}
	os.symlink(os.join_path(outside, 'linked.ftl'), os.join_path(dir, 'linked.ftl')) or {
		assert false, 'symlink file: ${err.msg()}'
		return
	}
	os.symlink(os.join_path(outside, 'ru'), os.join_path(dir, 'ru-link')) or {
		assert false, 'symlink dir: ${err.msg()}'
		return
	}
	files := walk_locale_dir(dir)!
	assert files.map(it.rel) == ['en.ftl', 'not_a_tag!.ftl', 'ru-AA.ftl', 'ru/a.ftl', 'ru/b.ftl'], 'walk: got ${files.map(it.rel)}'
	assert files[0].path == os.join_path(dir, 'en.ftl'), 'walk: got "${files[0].path}"'
	assert files[3].path == os.join_path(dir, 'ru', 'a.ftl'), 'walk: got "${files[3].path}"'
	walk_locale_dir(os.join_path(dir, 'absent')) or {
		assert err is IntlError, 'walk missing: expected IntlError, got "${err.msg()}"'
		assert err.msg() == 'locale directory "${os.join_path(dir, 'absent')}" is not a directory', 'walk missing: got "${err.msg()}"'
		return
	}
	assert false, 'walk missing: expected an error'
}

fn test_load_dir_rejects_an_empty_path() {
	load_dir('') or {
		assert err is IntlError, 'empty path: expected IntlError, got "${err.msg()}"'
		assert err.msg() == 'locale directory is required', 'empty path: expected the required message, got "${err.msg()}"'
		return
	}
	assert false, 'empty path: expected an error'
}

fn test_load_dir_rejects_a_missing_directory() {
	missing := os.join_path(os.temp_dir(), 'intl_missing_${rand.ulid()}')
	load_dir(missing) or {
		assert err is IntlError, 'missing directory: expected IntlError, got "${err.msg()}"'
		assert err.msg() == 'locale directory "${missing}" is not a directory', 'missing directory: expected the path in "${err.msg()}"'
		return
	}
	assert false, 'missing directory: expected an error'
}

fn test_load_dir_accepts_an_empty_directory() {
	dir := write_locale_dir({
		'README.md': 'no resources here'
	})
	defer {
		os.rmdir_all(dir) or {}
	}
	b := load_dir(dir) or {
		assert false, 'load_dir: unexpected error "${err.msg()}"'
		return
	}
	assert b.locales() == []string{}, 'locales: expected [], got ${b.locales()}'
}

fn test_load_dir_rejects_a_cycle_across_files() {
	dir := write_locale_dir({
		'ru/a.ftl': 'a = { b }'
		'ru/b.ftl': 'b = { a }'
	})
	defer {
		os.rmdir_all(dir) or {}
	}
	load_dir(dir) or {
		assert err is IntlError, 'cross-file cycle: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('reference cycle'), 'cross-file cycle: expected a reference cycle, got "${err.msg()}"'
		return
	}
	assert false, 'cross-file cycle: expected an error'
}

// write_locale_dir materializes path -> text under a fresh temporary directory,
// so each load_dir test owns its layout.
fn write_locale_dir(files map[string]string) string {
	dir := os.join_path(os.temp_dir(), 'intl_load_dir_${rand.ulid()}')
	for path, text in files {
		full := os.join_path(dir, path)
		os.mkdir_all(os.dir(full)) or {
			assert false, 'mkdir "${os.dir(full)}": ${err.msg()}'
			return dir
		}
		os.write_file(full, text) or {
			assert false, 'write "${full}": ${err.msg()}'
			return dir
		}
	}
	return dir
}

// The embedded fixtures are listed by hand, because V has no compile-time glob:
// this is exactly how a consumer calls load_embedded.
const embedded_dir = 'testdata/embedded'
const embedded_en = $embed_file('testdata/embedded/en.ftl')
const embedded_ru_main = $embed_file('testdata/embedded/ru/main.ftl')
const embedded_ru_extra = $embed_file('testdata/embedded/ru/extra.ftl')
const embedded_outside = $embed_file('testdata/plurals/cldr49_plural_samples.tsv')

fn test_load_embedded_loads_every_file() {
	b := load_embedded(embedded_dir, [embedded_en, embedded_ru_main, embedded_ru_extra],
		locale_data: [
			LocaleData{
				tag:         'en'
				plural_rule: testfix.plural_en
			},
			LocaleData{
				tag:         'ru'
				plural_rule: testfix.plural_ru
			},
		]
	) or {
		assert false, 'load_embedded: unexpected error "${err.msg()}"'
		return
	}
	assert b.locales() == ['en', 'ru'], 'locales: expected ["en", "ru"], got ${b.locales()}'

	ru := b.localizer('ru', default_locale: 'en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert ru.tr('hello', {}) == 'Привет', "tr('hello'): got '${ru.tr('hello', {})}'"
	// ru/extra.ftl was merged into the ru resource.
	assert ru.tr('bye', {}) == 'Пока', "tr('bye'): got '${ru.tr('bye', {})}'"
	// A message only en has falls back to the default locale.
	assert ru.tr('only-en', {}) == 'Only English', "tr('only-en'): got '${ru.tr('only-en', {})}'"
}

struct EmbeddedKeyCase {
	path     string
	dir      string
	expected string
}

const embedded_key_cases = [
	EmbeddedKeyCase{'testdata/embedded/en.ftl', 'testdata/embedded', 'en.ftl'},
	EmbeddedKeyCase{'testdata/embedded/ru/main.ftl', 'testdata/embedded', 'ru/main.ftl'},
	EmbeddedKeyCase{'testdata/embedded/en.ftl', 'testdata/embedded/', 'en.ftl'},
	EmbeddedKeyCase{'testdata\\embedded\\en.ftl', 'testdata/embedded', 'en.ftl'},
	EmbeddedKeyCase{'testdata/embedded/ru/main.ftl', 'testdata\\embedded', 'ru/main.ftl'},
	EmbeddedKeyCase{'en.ftl', '', 'en.ftl'},
]

@[assert_continues]
fn test_embedded_key() {
	for c in embedded_key_cases {
		got := embedded_key(c.path, c.dir) or {
			assert false, '${c.path}: unexpected error "${err.msg()}"'
			continue
		}
		assert got == c.expected, '${c.path}: expected "${c.expected}", got "${got}"'
	}
}

const embedded_key_error_cases = [
	EmbeddedKeyCase{'en.ftl', 'testdata/embedded', 'is not under "testdata/embedded"'},
	EmbeddedKeyCase{'testdata/embeddedness/en.ftl', 'testdata/embedded', 'is not under'},
	EmbeddedKeyCase{'testdata/plurals/cldr49_plural_samples.tsv', 'testdata/embedded', 'is not under'},
]

@[assert_continues]
fn test_embedded_key_rejects_a_file_outside_dir() {
	for c in embedded_key_error_cases {
		embedded_key(c.path, c.dir) or {
			assert err is IntlError, '${c.path}: expected IntlError, got "${err.msg()}"'
			assert err.msg().contains(c.expected), '${c.path}: expected "${c.expected}" in "${err.msg()}"'
			continue
		}
		assert false, '${c.path}: expected an error'
	}
}

fn test_load_embedded_rejects_a_file_outside_dir() {
	load_embedded(embedded_dir, [embedded_outside]) or {
		assert err is IntlError, 'load_embedded: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('is not under "${embedded_dir}"'), 'load_embedded: expected the path error, got "${err.msg()}"'
		return
	}
	assert false, 'load_embedded: expected an error for a file outside the directory'
}

fn test_load_files_does_not_alias_locale_data() {
	// Every mutable field of the caller's data is non-empty here, so a shallow
	// copy of any of them is visible in the output below.
	mut currencies := {
		'USD': CurrencyInfo{
			symbol:          '$'
			fraction_digits: 2
		}
	}
	mut months := ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September',
		'October', 'November', 'December']
	mut weekdays := ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
	mut date_patterns := {
		'medium': 'MMMM d, y'
		'full':   'EEEE, MMMM d, y'
	}
	mut relative_past := {
		'one': '{0} day ago'
	}
	mut compact_other := {
		'other': '0K'
	}
	mut ordinal_suffixes := {
		'one':   'st'
		'other': 'th'
	}
	mut spellout_categories := {
		'other': ' units'
	}
	data := LocaleData{
		tag:           'en'
		plural_rule:   testfix.plural_en
		number:        NumberFormat{
			group_sep:   ','
			decimal_sep: '.'
			decimal:     '#,##0.###'
			currency:    '¤#,##0.00'
		}
		currencies:    currencies
		months:        MonthNames{
			wide: months
		}
		weekdays:      WeekdayNames{
			wide: weekdays
		}
		date_patterns: date_patterns
		relative:      {
			'day': RelativePatterns{
				past: relative_past
			}
		}
		compact:       CompactPatterns{
			short: {
				i64(1000): compact_other
			}
		}
		ordinal:       OrdinalFormat{
			forms: {
				'default': OrdinalForm{
					suffixes: ordinal_suffixes
				}
			}
		}
		spellout:      SpelloutRules{
			entry:    'default'
			rulesets: {
				'default': SpelloutRuleset{
					rules: [
						SpelloutRule{
							base:    0
							divisor: 1
							tokens:  [
								SpelloutToken{
									kind: .text
									text: 'n'
								},
								SpelloutToken{
									kind:       .plural
									categories: spellout_categories
								},
							]
						},
					]
				}
			}
		}
	}
	b := load_bundle({
		'en.ftl': 'a = A'
	}, locale_data: [data])
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	day := time.new(time.Time{ year: 2024, month: 3, day: 5 })
	assert l.currency(money(5, 'USD')) == '$5.00', 'currency: got "${l.currency(money(5, 'USD'))}"'
	assert l.date(day, .medium) == 'March 5, 2024', 'date: got "${l.date(day, .medium)}"'
	assert l.date(day, .full) == 'Tuesday, March 5, 2024', 'full date: got "${l.date(day, .full)}"'
	assert l.relative(-1, .day) == '1 day ago', 'relative: got "${l.relative(-1, .day)}"'
	assert l.compact(1500, .short) == '1.5K', 'compact: got "${l.compact(1500, .short)}"'
	assert l.ordinal(1) == '1st', 'ordinal: got "${l.ordinal(1)}"'
	assert l.spellout(1) == 'n units', 'spellout: got "${l.spellout(1)}"'

	currencies['USD'] = CurrencyInfo{
		symbol:          'X'
		fraction_digits: 0
	}
	months[0] = 'Mutated'
	weekdays[1] = 'Mutated'
	date_patterns['medium'] = 'y'
	date_patterns['full'] = 'y'
	relative_past['one'] = '{0} MUTATED'
	compact_other['other'] = '0M'
	ordinal_suffixes['one'] = 'MUTATED'
	spellout_categories['other'] = ' MUTATED'

	assert l.currency(money(5, 'USD')) == '$5.00', 'currency after mutation: got "${l.currency(money(5, 'USD'))}"'
	assert l.date(day, .medium) == 'March 5, 2024', 'date after mutation: got "${l.date(day, .medium)}"'
	assert l.date(day, .full) == 'Tuesday, March 5, 2024', 'full date after mutation: got "${l.date(day, .full)}"'
	assert l.relative(-1, .day) == '1 day ago', 'relative after mutation: got "${l.relative(-1, .day)}"'
	assert l.compact(1500, .short) == '1.5K', 'compact after mutation: got "${l.compact(1500, .short)}"'
	assert l.ordinal(1) == '1st', 'ordinal after mutation: got "${l.ordinal(1)}"'
	assert l.spellout(1) == 'n units', 'spellout after mutation: got "${l.spellout(1)}"'
}

fn test_reload_builds_a_new_bundle_with_fresh_derived_state() {
	// A reload is a new Bundle, not a mutation: the message index and the parsed
	// patterns are built from the text and the data of that load. The old bundle
	// keeps serving its own snapshot to readers that already hold it.
	first := load_bundle({
		'en.ftl': 'price = Price\nsummary = { price }: { NUMBER($total) }'
	},
		locale_data: [
			LocaleData{
				tag:         'en'
				plural_rule: testfix.plural_en
				number:      NumberFormat{
					group_sep:   ','
					decimal_sep: '.'
					decimal:     '#,##0.###'
				}
			},
		]
	)
	second := load_bundle({
		'en.ftl': 'price = Cost\nsummary = { price }: { NUMBER($total) }'
	},
		locale_data: [
			LocaleData{
				tag:         'en'
				plural_rule: testfix.plural_en
				number:      NumberFormat{
					group_sep:   '.'
					decimal_sep: ','
					decimal:     '#,##0.###'
				}
			},
		]
	)
	old := first.localizer('en', bidi_isolation: .off) or {
		assert false, 'first localizer: ${err.msg()}'
		return
	}
	reloaded := second.localizer('en', bidi_isolation: .off) or {
		assert false, 'second localizer: ${err.msg()}'
		return
	}
	args := {
		'total': Value(num(1234.5))
	}
	assert old.tr('price', {}) == 'Price', 'old bundle: expected "Price", got "${old.tr('price', {})}"'
	assert reloaded.tr('price', {}) == 'Cost', 'reloaded bundle: expected "Cost", got "${reloaded.tr('price', {})}"'
	// The reference resolves through the index of the bundle it was loaded into,
	// so the summary of each bundle names its own text.
	assert old.tr('summary', args) == 'Price: 1,234.5', 'old bundle summary: got "${old.tr('summary', args)}"'
	assert reloaded.tr('summary', args) == 'Cost: 1.234,5', 'reloaded bundle summary: got "${reloaded.tr('summary', args)}"'
}

fn test_regional_locale_uses_language_data() {
	b := load_bundle({
		'qaa.ftl':    'base = base { $n }'
		'qaa-AT.ftl': 'regional = regional { $n }\ncount = { $n ->\n    [one] one\n   *[other] other\n}'
	}, locale_data: [testfix.test_locale()])
	l := b.localizer('qaa-AT') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.locale() == 'qaa-AT', 'locale: expected "qaa-AT", got "${l.locale()}"'
	assert l.number(1234567) == '1_234_567', 'number: expected "1_234_567", got "${l.number(1234567)}"'
	regional := l.tr('regional', {
		'n': 1234567
	})
	assert regional == 'regional 1_234_567', 'regional: expected "regional 1_234_567", got "${regional}"'
	base := l.tr('base', {
		'n': 1234567
	})
	assert base == 'base 1_234_567', 'base: expected "base 1_234_567", got "${base}"'
	one := l.tr('count', {
		'n': 1
	})
	assert one == 'one', 'count(1): expected "one", got "${one}"'
}

fn test_string_literal_select_does_not_require_a_plural_rule() {
	b := load_bundle({
		'xx.ftl': 'x = { "one" ->\n    [one] ONE\n   *[other] OTHER\n}'
	},
		locale_data: [LocaleData{
			tag:         'xx'
			plural_rule: testfix.plural_en
		}]
	)
	l := b.localizer('xx') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('x', {}) == 'ONE', 'string select: expected "ONE", got "${l.tr('x', {})}"'
}

fn test_numeric_select_still_requires_locale_data() {
	load_files({
		'xx.ftl': 'x = { $n ->\n    [0] none\n   *[other] other\n}'
	}) or {
		assert err.msg().contains('has no locale data'), 'expected a data error, got "${err.msg()}"'
		return
	}
	assert false, 'numeric select without data: expected an error'
}
