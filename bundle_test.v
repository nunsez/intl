module intl

import parser

// load_bundle unwraps a successful load, so a test body only describes what it
// checks. A failing load is an assertion, not a returned error.
fn load_bundle(files map[string]string, config LoaderConfig) &Bundle {
	b := load_files(files, config) or {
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

fn test_load_files_loads_a_locale() {
	b := load_bundle({
		'en.ftl': 'hello = Hello\nbye = Bye'
	}, default_locale: 'en')
	assert b.default_locale == 'en', 'default_locale: expected "en", got "${b.default_locale}"'
	assert b.locales() == ['en'], 'locales: expected ["en"], got ${b.locales()}'
	assert message_ids(locale_resource(b, 'en')) == ['hello', 'bye'], 'message ids: expected ["hello", "bye"]'
}

fn test_load_files_normalizes_tags() {
	b := load_bundle({
		'EN.ftl': 'hello = Hello'
	}, default_locale: 'EN')
	assert b.default_locale == 'en', 'default_locale: expected "en", got "${b.default_locale}"'
	assert b.has_locale('en'), 'has_locale("en"): expected true, got false'
	assert b.has_locale('EN'), 'has_locale("EN"): expected true, got false'
}

fn test_load_files_merges_files_of_one_locale() {
	b := load_bundle({
		'ru/b.ftl': 'b = B'
		'ru/a.ftl': 'a = A'
		'en.ftl':   'e = E'
	}, default_locale: 'en')
	assert b.locales() == ['en', 'ru'], 'locales: expected ["en", "ru"], got ${b.locales()}'
	// Files are merged in path order, so the result does not depend on map
	// iteration order.
	assert message_ids(locale_resource(b, 'ru')) == ['a', 'b'], 'ru message ids: expected ["a", "b"]'
}

fn test_load_files_merges_normalized_tags() {
	b := load_bundle({
		'EN.ftl': 'x = X'
		'en.ftl': 'y = Y'
	}, default_locale: 'en')
	assert b.locales() == ['en'], 'locales: expected ["en"], got ${b.locales()}'
	assert message_ids(locale_resource(b, 'en')) == ['x', 'y'], 'message ids: expected ["x", "y"]'
}

fn test_load_files_skips_a_broken_entry() {
	b := load_bundle({
		'en.ftl': 'good = Good\nbad =\nafter = After'
	}, default_locale: 'en')
	assert message_ids(locale_resource(b, 'en')) == ['good', 'after'], 'message ids: expected ["good", "after"]'
}

fn test_load_files_rejects_a_cycle_in_one_file() {
	load_files({
		'en.ftl': 'a = { b }\nb = { a }'
	}, default_locale: 'en') or {
		assert err is IntlError, 'cycle: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('reference cycle'), 'cycle: expected a reference cycle, got "${err.msg()}"'
		return
	}
	assert false, 'cycle: expected an error'
}

fn test_load_files_rejects_a_cycle_across_files() {
	load_files({
		'ru/a.ftl': 'a = { b }'
		'ru/b.ftl': 'b = { a }'
	}, default_locale: 'ru') or {
		assert err is IntlError, 'cross-file cycle: expected IntlError, got "${err.msg()}"'
		assert err.msg().starts_with('locale "ru":'), 'cross-file cycle: expected the locale in "${err.msg()}"'
		assert err.msg().contains('reference cycle'), 'cross-file cycle: expected a reference cycle, got "${err.msg()}"'
		return
	}
	assert false, 'cross-file cycle: expected an error'
}

struct DefaultLocaleCase {
	name     string
	files    map[string]string
	raw      string
	expected string
}

fn test_load_files_validates_the_default_locale() {
	cases := [
		DefaultLocaleCase{'empty tag', {
			'en.ftl': ''
		}, '', 'default_locale is required'},
		DefaultLocaleCase{'invalid tag', {
			'en.ftl': ''
		}, 'ru_RU', 'invalid default_locale "ru_RU": invalid locale tag ru_RU: invalid character `95`: 2'},
		DefaultLocaleCase{'not loaded', {
			'en.ftl': ''
		}, 'ne', 'default locale "ne" is not loaded (available: en)'},
		DefaultLocaleCase{'empty source', map[string]string{}, 'en', 'default locale "en" is not loaded (available: none)'},
		DefaultLocaleCase{'available list', {
			'ru.ftl': ''
			'en.ftl': ''
		}, 'de', 'default locale "de" is not loaded (available: en, ru)'},
	]
	for c in cases {
		load_files(c.files, default_locale: c.raw) or {
			assert err.msg() == c.expected, '${c.name}: expected "${c.expected}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected an error'
	}
}

fn test_has_locale() {
	b := load_bundle({
		'en.ftl': 'hello = Hello'
	}, default_locale: 'en')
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
	}, default_locale: 'en')
	assert b.locales() == ['de', 'en', 'ru', 'ru-RU'], 'locales: expected ["de", "en", "ru", "ru-RU"], got ${b.locales()}'
}

fn test_load_files_indexes_locale_data() {
	b := load_bundle({
		'en.ftl': 'hello = Hello'
	},
		default_locale: 'en'
		locale_data:    [
			LocaleData{
				tag:         'EN'
				plural_rule: plural_en
			},
		]
	)
	got := locale_data_get(b.locale_data, 'en') or {
		assert false, 'locale_data: expected data for "en"'
		return
	}
	assert got.tag == 'en', 'locale_data tag: expected "en", got "${got.tag}"'
	assert got.plural_rule(num(1), .cardinal) == .one, 'plural rule: expected one for 1'
}

fn test_load_files_rejects_duplicate_locale_data() {
	load_files({
		'en.ftl': 'hello = Hello'
	},
		default_locale: 'en'
		locale_data:    [
			LocaleData{
				tag:         'en'
				plural_rule: plural_en
			},
			LocaleData{
				tag:         'EN'
				plural_rule: plural_en
			},
		]
	) or {
		assert err.msg() == 'duplicate locale data tag "en"', 'duplicate data: expected a duplicate tag error, got "${err.msg()}"'
		return
	}
	assert false, 'duplicate data: expected an error'
}

fn test_load_files_without_locale_data() {
	b := load_bundle({
		'en.ftl': 'hello = Hello'
	}, default_locale: 'en')
	if _ := locale_data_get(b.locale_data, 'en') {
		assert false, 'locale_data: expected no data for "en"'
	}
}

fn test_load_dir_returns_todo() {
	load_dir('/nonexistent', default_locale: 'en') or {
		assert err is IntlError, 'load_dir: expected IntlError, got "${err.msg()}"'
		assert err.msg().starts_with('TODO'), 'load_dir: expected a TODO error, got "${err.msg()}"'
		return
	}
	assert false, 'load_dir: expected an error, got a bundle'
}
