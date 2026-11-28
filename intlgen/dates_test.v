module intlgen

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

fn test_serial_pattern_keeps_one_head_separator() {
	forms := ListForms{
		start:  '{0}, {1}'
		middle: '{0}, {1}'
		end:    '{0}, and {1}'
		two:    '{0} and {1}'
	}
	got := serial_pattern(forms, 'en') or { '' }
	assert got == '{0}, {1}, and {2}', 'en: expected the three-item form, got "${got}"'
	mut differing := ''
	serial_pattern(ListForms{
		start:  '{0}, {1}'
		middle: '{0}; {1}'
		end:    '{0}, and {1}'
	}, 'en') or { differing = err.msg() }
	assert differing.contains('the start and middle forms differ'), 'differing forms: expected a representation error, got "${differing}"'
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

fn test_read_date_data() {
	data := read_date_data(@VMODROOT, all_locales)!
	assert data.len == all_locales.len, 'locales: expected ${all_locales.len}, got ${data.len}'
	for i, tag in all_locales {
		assert data[i].tag == tag, 'tag ${i}: expected ${tag}, got ${data[i].tag}'
	}
	en := data[all_locales.index('en')]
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
	second := relative_of(en.relative, 'second') or {
		assert false, 'en: expected a second entry'
		return
	}
	assert second.now == 'now', 'en second now: got "${second.now}"'
	de := data[all_locales.index('de')]
	assert de.months.wide[2] == 'März', 'de March: got "${de.months.wide[2]}"'
	assert de.date_patterns[2].pattern == 'd. MMMM y', 'de long date: got "${de.date_patterns[2].pattern}"'
	ar := data[all_locales.index('ar')]
	assert ar.day_periods.am == 'ص', 'ar AM: got "${ar.day_periods.am}"'
	assert ar.day_periods.pm == 'م', 'ar PM: got "${ar.day_periods.pm}"'
	hi := data[all_locales.index('hi')]
	assert hi.day_periods.pm == 'pm', 'hi PM: got "${hi.day_periods.pm}"'
	ko := data[all_locales.index('ko')]
	assert ko.day_periods.pm == '오후', 'ko PM: got "${ko.day_periods.pm}"'
	ja := data[all_locales.index('ja')]
	assert ja.date_patterns[3].pattern == 'y年M月d日EEEE', 'ja full date: got "${ja.date_patterns[3].pattern}"'
	assert ja.list.and_many == '{0}、{1}、{2}', 'ja list serial: got "${ja.list.and_many}"'
	assert (pattern_of(ja.datetime_patterns, 'medium') or { '' }) == '{1} {0}', 'ja medium datetime pattern'
	assert (pattern_of(en.datetime_patterns, 'medium') or { '' }) == '{1}, {0}', 'en medium datetime pattern'
	ru := data[all_locales.index('ru')]
	assert ru.months.wide[0] == 'января', 'ru January: got "${ru.months.wide[0]}"'
	assert ru.weekdays.wide[0] == 'понедельник', 'ru Monday: got "${ru.weekdays.wide[0]}"'
	ru_medium := pattern_of(ru.date_patterns, 'medium') or { '' }
	assert ru_medium == "d MMM y\u202f'г'.", 'ru medium date: got "${ru_medium}"'
	ru_second := relative_of(ru.relative, 'second') or {
		assert false, 'ru: expected a second entry'
		return
	}
	assert ru_second.past.map(it.key) == ['one', 'few', 'many', 'other'], 'ru second past: got ${ru_second.past.map(it.key)}'
	ru_few := pattern_of(ru_second.past, 'few') or { '' }
	assert ru_few == '{0} секунды назад', 'ru second few: got "${ru_few}"'
	assert ru.list.and_many == '{0}, {1} и {2}', 'ru list serial: got "${ru.list.and_many}"'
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
