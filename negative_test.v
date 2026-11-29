module intl

import intl.internal.testfix

// invalid_dir holds the negative fixtures: a resource tree that a loader must
// reject, or one that must degrade instead of taking the application down.
const invalid_dir = 'testdata/invalid'

// negative_localizer resolves a tag against a fixture bundle with isolation off,
// so the expected text stays readable; FSI/PDI are verified separately.
fn negative_localizer(b &Bundle, tag string, config LocalizerConfig) &Localizer {
	return b.localizer(tag, default_locale: 'en', bidi_isolation: config.bidi_isolation) or {
		panic('localizer "${tag}": unexpected error "${err.msg()}"')
	}
}

fn test_broken_entries_degrade_to_their_ids() {
	b := load_dir('${invalid_dir}/broken',
		locale_data: testfix.data_for_files({
			'en.ftl': ''
			'ru.ftl': ''
		})
	) or {
		assert false, 'load_dir: unexpected error "${err.msg()}"'
		return
	}
	assert b.locales() == ['en', 'ru'], 'locales: expected ["en", "ru"], got ${b.locales()}'
	en := negative_localizer(b, 'en', bidi_isolation: .off)
	// The parser skips a broken entry and resumes at the next one, so the
	// entries around it load.
	assert en.tr('good', {}) == 'Good', 'en good: expected "Good", got "${en.tr('good', {})}"'
	assert en.tr('after', {}) == 'After', 'en after: expected "After", got "${en.tr('after', {})}"'
	assert en.tr('after_select', {}) == 'After select', 'en after_select: expected "After select", got "${en.tr('after_select', {})}"'
	// A skipped entry is not a message: its own ID degrades to the requested ID.
	assert en.tr('bad', {}) == 'bad', 'en bad: expected the ID, got "${en.tr('bad', {})}"'
	// A select without a default variant is a parse error, so the entry is
	// skipped like any other broken entry.
	select_args := map[string]Value{
		'n': 1
	}
	assert en.tr('no_default', select_args) == 'no_default', 'en no_default: expected the ID, got "${en.tr('no_default', select_args)}"'
	assert !en.has('bad'), 'has("bad"): expected false, got true'
	assert en.has('good'), 'has("good"): expected true, got false'

	ru := negative_localizer(b, 'ru', bidi_isolation: .off)
	assert ru.tr('good', {}) == 'Хорошо', 'ru good: expected "Хорошо", got "${ru.tr('good', {})}"'
	// The default locale still provides the messages the broken locale lacks.
	assert ru.tr('after', {}) == 'After', 'ru after: expected "After", got "${ru.tr('after', {})}"'
	assert ru.tr('bad', {}) == 'bad', 'ru bad: expected the ID, got "${ru.tr('bad', {})}"'
}

fn test_broken_entry_is_reported_as_a_missing_key() {
	b := load_dir('${invalid_dir}/broken',
		locale_data: testfix.data_for_files({
			'en.ftl': ''
			'ru.ftl': ''
		})
	) or {
		assert false, 'load_dir: unexpected error "${err.msg()}"'
		return
	}
	l := negative_localizer(b, 'en')
	l.tr_opt('bad', {}) or {
		assert err is IntlError, 'tr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == .missing_key, 'tr_opt: expected kind missing_key, got ${err.kind}'
		return
	}
	assert false, 'tr_opt: expected an error for a skipped entry'
}

fn test_a_reference_to_a_skipped_entry_is_a_load_error() {
	testfix.load_files({
		'en.ftl': 'bad =\nuses_bad = { bad }'
	}, on_diagnostics: .ignore) or {
		assert err is IntlError, 'skipped reference: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'skipped reference: expected kind invalid_data, got ${err.kind}'
		assert err.msg().contains('message "uses_bad" references "bad"'), 'skipped reference: got "${err.msg()}"'
		return
	}
	assert false, 'skipped reference: expected an error'
}

struct CycleCase {
	name     string
	files    map[string]string
	expected string
}

const cycle_cases = [
	CycleCase{
		name:     'self reference'
		files:    {
			'en.ftl': 'a = { a }'
		}
		expected: 'reference cycle: a -> a'
	},
	CycleCase{
		name:     'two messages'
		files:    {
			'en.ftl': 'a = { b }\nb = { a }'
		}
		expected: 'reference cycle: a -> b -> a'
	},
	CycleCase{
		name:     'message through a term'
		files:    {
			'en.ftl': 'a = { -t }\n-t = { a }'
		}
		expected: 'reference cycle: a -> -t -> a'
	},
	CycleCase{
		name:     'two terms'
		files:    {
			'en.ftl': '-t = { -u }\n-u = { -t }'
		}
		expected: 'reference cycle: -t -> -u -> -t'
	},
	CycleCase{
		name:     'attribute reference'
		files:    {
			'en.ftl': 'a = A\n    .x = { b }\nb = { a }'
		}
		expected: 'reference cycle: a -> b -> a'
	},
	CycleCase{
		name:     'select variant'
		files:    {
			'en.ftl': 'a = { $n ->\n    [one] { b }\n   *[other] other\n}\nb = { a }'
		}
		expected: 'reference cycle: a -> b -> a'
	},
]

@[assert_continues]
fn test_reference_cycles_are_load_errors() {
	for c in cycle_cases {
		testfix.load_files(c.files) or {
			assert err is IntlError, '${c.name}: expected IntlError, got "${err.msg()}"'
			assert err.msg().ends_with(c.expected), '${c.name}: expected "${c.expected}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected an error'
	}
}

fn test_a_cycle_across_files_is_rejected_by_load_dir() {
	load_dir('${invalid_dir}/cycle') or {
		assert err is IntlError, 'cycle: expected IntlError, got "${err.msg()}"'
		assert err.msg().starts_with('locale "en":'), 'cycle: expected the locale in "${err.msg()}"'
		assert err.msg().ends_with('reference cycle: b -> a -> b'), 'cycle: expected the cycle path, got "${err.msg()}"'
		return
	}
	assert false, 'cycle: expected an error'
}

fn test_duplicate_ids_across_files_are_rejected_by_load_dir() {
	load_dir('${invalid_dir}/duplicates') or {
		assert err is IntlError, 'duplicate: expected IntlError, got "${err.msg()}"'
		assert err.kind == .duplicate_id, 'duplicate: expected kind duplicate_id, got ${err.kind}'
		assert err.msg() == 'locale "en": duplicate message id "shared"', 'duplicate: got "${err.msg()}"'
		return
	}
	assert false, 'duplicate: expected an error'
}
