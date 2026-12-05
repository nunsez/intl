module intlgen

import os

// ZoneCase is one time pattern and the text left after removing the time zone
// fields.
struct ZoneCase {
	input    string
	expected string
}

const zone_cases = [
	ZoneCase{'h:mm:ss\u202fa zzzz', 'h:mm:ss\u202fa'},
	ZoneCase{'H:mm:ss (zzzz)', 'H:mm:ss'},
	ZoneCase{'h:mm:ss\u202fa z', 'h:mm:ss\u202fa'},
	ZoneCase{'HH:mm:ss z', 'HH:mm:ss'},
	ZoneCase{'HH:mm:ss', 'HH:mm:ss'},
	ZoneCase{"HH:mm:ss 'z'", "HH:mm:ss 'z'"},
	ZoneCase{'a zzzz b', 'a b'},
	ZoneCase{'z HH:mm', 'HH:mm'},
]

// EndCase is one CLDR end form with the separator and the expected runtime
// three-item form.
struct EndCase {
	end       string
	separator string
	expected  string
}

const end_cases = [
	EndCase{'{0}, and {1}', ', ', '{0}, {1}, and {2}'},
	EndCase{'{0} и {1}', ', ', '{0}, {1} и {2}'},
	EndCase{'{0}, or {1}', ', ', '{0}, {1}, or {2}'},
]

// SeparatorCase is one two-item form and the text between its placeholders.
struct SeparatorCase {
	input    string
	expected string
}

const separator_cases = [
	SeparatorCase{'{0}, {1}', ', '},
	SeparatorCase{'{0} {1}', ' '},
	SeparatorCase{'{0} and {1}', ' and '},
]

@[assert_continues]
fn test_strip_time_zone_fields() {
	for c in zone_cases {
		got := strip_time_zone_fields(c.input)
		assert got == c.expected, '"${c.input}": expected "${c.expected}", got "${got}"'
	}
}

@[assert_continues]
fn test_expand_end() {
	for c in end_cases {
		got := expand_end(c.end, c.separator)
		assert got == c.expected, '"${c.end}": expected "${c.expected}", got "${got}"'
	}
}

@[assert_continues]
fn test_list_separator() {
	for c in separator_cases {
		got := list_separator(c.input) or { '' }
		assert got == c.expected, '"${c.input}": expected "${c.expected}", got "${got}"'
	}
	missing := list_separator('{0}') or { 'none' }
	assert missing == 'none', 'no {1}: expected "none", got "${missing}"'
}

fn test_list_forms_keep_start_and_middle_apart() {
	forms := ListForms{
		start:  '{0}, {1}'
		middle: '{0}, {1}'
		end:    '{0}, and {1}'
		two:    '{0} and {1}'
	}
	got := list_forms(forms, 'en')!
	assert got.many == '{0}, {1}, and {2}', 'en: expected the three-item form, got "${got.many}"'
	assert got.start == '{0}, {1}', 'en: expected the start form, got "${got.start}"'
	assert got.middle == '{0}, {1}', 'en: expected the middle form, got "${got.middle}"'
	assert got.end == '{0}, and {1}', 'en: expected the end form, got "${got.end}"'
	differing := list_forms(ListForms{
		start:  '{0}, {1}'
		middle: '{0}; {1}'
		end:    '{0}, and {1}'
		two:    '{0} and {1}'
	}, 'en')!
	assert differing.middle == '{0}; {1}', 'differing forms: expected the middle form to survive, got "${differing.middle}"'
	assert differing.many == '{0}, {1}, and {2}', 'differing forms: expected the legacy form to use the start separator, got "${differing.many}"'
}

fn test_relative_forms_require_other() {
	mut missing := ''
	relative_forms(RelativeForms{
		one: 'x'
	}, 'en second past') or { missing = err.msg() }
	assert missing.contains('no other pattern'), 'relative_forms: expected a missing-other error, got "${missing}"'
	forms := relative_forms(RelativeForms{
		one:   'one'
		other: 'other'
	}, 'en second past')!
	assert forms.map(it.key) == ['one', 'other'], 'relative_forms: expected one and other, got ${forms.map(it.key)}'
}

fn test_month_list_requires_twelve_months() {
	mut texts := map[string]string{}
	for month in 1 .. 12 {
		texts[month.str()] = 'M${month}'
	}
	mut message := ''
	month_list(texts, 'en') or { message = err.msg() }
	assert message.contains('no month name for 12'), 'month_list: expected a missing-month error, got "${message}"'
}

fn test_weekday_list_requires_seven_names() {
	mut texts := map[string]string{}
	for key in weekday_keys {
		texts[key] = key
	}
	texts.delete('sun')
	mut message := ''
	weekday_list(texts, 'en') or { message = err.msg() }
	assert message.contains('no weekday name for "sun"'), 'weekday_list: expected a missing-day error, got "${message}"'
}

fn test_time_pattern_entries_reject_an_unsupported_field() {
	patterns := {
		'short':  'HH:mm'
		'medium': 'HH:mm:ss'
		'long':   'HH:mm:ss G'
		'full':   'HH:mm:ss'
	}
	mut message := ''
	time_pattern_entries(patterns, 'en') or { message = err.msg() }
	assert message.contains('unsupported field "G"'), 'time patterns: expected an unsupported-field error, got "${message}"'
}

// cldr_fixture is the pinned CLDR input this test file reads. It is repeated in
// every file because `v test` compiles each _test.v as its own program.
fn cldr_fixture() string {
	return os.join_path(@VMODROOT, 'intlgen', 'testdata', 'cldr')
}

fn test_read_date_data() ! {
	tags := read_locale_tags(cldr_fixture())!
	data := read_date_data(cldr_fixture(), tags)!
	assert data.len == tags.len, 'locales: expected ${tags.len}, got ${data.len}'
	for i, tag in tags {
		assert data[i].tag == tag, 'tag ${i}: expected ${tag}, got ${data[i].tag}'
	}
	en := data[tags.index('en')]
	assert en.months.wide[0] == 'January', 'en January: got "${en.months.wide[0]}"'
	assert en.months.wide[11] == 'December', 'en December: got "${en.months.wide[11]}"'
	assert en.weekdays.wide[0] == 'Monday', 'en Monday: got "${en.weekdays.wide[0]}"'
	assert en.weekdays.wide[6] == 'Sunday', 'en Sunday: got "${en.weekdays.wide[6]}"'
	en_short := pattern_of(en.date_patterns, 'short') or { '' }
	assert en_short == 'M/d/yy', 'en short date: got "${en_short}"'
	en_time := pattern_of(en.time_patterns, 'full') or { '' }
	assert en_time == 'h:mm:ss\u202fa', 'en full time: got "${en_time}"'
	assert en.skeletons.len > 0, 'en: expected CLDR skeletons'
	ymmm_ed := pattern_of(en.skeletons, 'yMMMEd') or { '' }
	assert ymmm_ed == 'E, MMM d, y', 'en yMMMEd skeleton: got "${ymmm_ed}"'
	en_weekday := pattern_of(en.skeletons, 'E') or { '' }
	assert en_weekday == 'ccc', 'en weekday skeleton: got "${en_weekday}"'
	assert (pattern_of(en.skeletons, 'Gy') or { '' }) == '', 'en: era skeleton should be skipped'
	assert en.list.and == '{0} and {1}', 'en list pair: got "${en.list.and}"'
	assert en.list.and_many == '{0}, {1}, and {2}', 'en list serial: got "${en.list.and_many}"'
	assert (pattern_of(en.datetime_patterns, 'medium') or { '' }) == '{1}, {0}', 'en medium datetime pattern'
	second := relative_of(en.relative, 'second') or {
		assert false, 'en: expected a second entry'
		return
	}
	assert second.now == 'now', 'en second now: got "${second.now}"'
}

// pattern_of finds one pattern by its style key.
fn pattern_of(entries []PatternEntry, key string) ?string {
	for entry in entries {
		if entry.key == key {
			return entry.pattern
		}
	}
	return none
}

// relative_of finds one unit's relative data.
fn relative_of(entries []RelativeEntry, unit string) ?RelativeEntry {
	for entry in entries {
		if entry.unit == unit {
			return entry
		}
	}
	return none
}
