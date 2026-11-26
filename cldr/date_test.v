module cldr

import intl
import time

// DateCase is one generated date pattern applied to the fixed test time.
struct DateCase {
	tag      string
	style    intl.DateStyle
	expected string
}

// date_test_time is 2024-03-05 14:07:09 UTC, a Tuesday.
fn date_test_time() time.Time {
	return time.new(time.Time{
		year:   2024
		month:  3
		day:    5
		hour:   14
		minute: 7
		second: 9
	})
}

const date_cases = [
	DateCase{'en', .short, '3/5/24'},
	DateCase{'en', .medium, 'Mar 5, 2024'},
	DateCase{'en', .long, 'March 5, 2024'},
	DateCase{'en', .full, 'Tuesday, March 5, 2024'},
	DateCase{'ru', .short, '05.03.2024'},
	DateCase{'ru', .medium, '5 мар. 2024\u202fг.'},
	DateCase{'ru', .long, '5 марта 2024\u202fг.'},
	DateCase{'ru', .full, 'вторник, 5 марта 2024\u202fг.'},
]

const time_cases = [
	DateCase{'en', .short, '2:07\u202fPM'},
	DateCase{'en', .medium, '2:07:09\u202fPM'},
	DateCase{'en', .long, '2:07:09\u202fPM'},
	DateCase{'en', .full, '2:07:09\u202fPM'},
	DateCase{'ru', .short, '14:07'},
	DateCase{'ru', .medium, '14:07:09'},
	DateCase{'ru', .long, '14:07:09'},
	DateCase{'ru', .full, '14:07:09'},
]

const datetime_cases = [
	DateCase{'en', .medium, 'Mar 5, 2024, 2:07:09\u202fPM'},
	DateCase{'ru', .full, 'вторник, 5 марта 2024\u202fг., 14:07:09'},
]

// RelativeCase is one generated relative phrase.
struct RelativeCase {
	tag      string
	unit     intl.RelativeUnit
	value    f64
	expected string
}

const relative_cases = [
	RelativeCase{'en', .second, -2, '2 seconds ago'},
	RelativeCase{'en', .hour, 3, 'in 3 hours'},
	RelativeCase{'en', .day, 0, 'today'},
	RelativeCase{'ru', .second, -1, '1 секунду назад'},
	RelativeCase{'ru', .second, -5, '5 секунд назад'},
	RelativeCase{'ru', .minute, 3, 'через 3 минуты'},
	RelativeCase{'ru', .minute, 0, 'в эту минуту'},
]

// ListCase is one generated list rendering.
struct ListCase {
	tag      string
	items    []string
	style    intl.ListStyle
	expected string
}

const list_cases = [
	ListCase{'en', ['A', 'B'], .and, 'A and B'},
	ListCase{'en', ['A', 'B', 'C'], .and, 'A, B, and C'},
	ListCase{'en', ['A', 'B', 'C'], .or, 'A, B, or C'},
	ListCase{'ru', ['A', 'B'], .and, 'A и B'},
	ListCase{'ru', ['A', 'B', 'C'], .and, 'A, B и C'},
	ListCase{'ru', ['A', 'B', 'C'], .or, 'A, B или C'},
]

@[assert_continues]
fn test_generated_date_formats() {
	b := date_bundle()!
	for c in date_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.date(date_test_time(), c.style)
		assert got == c.expected, '${c.tag} ${c.style.str()}: expected "${c.expected}", got "${got}"'
	}
	for c in time_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.datetime(date_test_time(), c.style).all_after_last(', ')
		assert got == c.expected, '${c.tag} ${c.style.str()} time: expected "${c.expected}", got "${got}"'
	}
	for c in datetime_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.datetime(date_test_time(), c.style)
		assert got == c.expected, '${c.tag} ${c.style.str()} datetime: expected "${c.expected}", got "${got}"'
	}
}

@[assert_continues]
fn test_generated_relative_formats() {
	b := date_bundle()!
	for c in relative_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.relative(c.value, c.unit)
		assert got == c.expected, '${c.tag} ${c.unit.str()}: expected "${c.expected}", got "${got}"'
	}
}

@[assert_continues]
fn test_generated_list_formats() {
	b := date_bundle()!
	for c in list_cases {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.list(c.items, c.style)
		assert got == c.expected, '${c.tag} ${c.items.len} items: expected "${c.expected}", got "${got}"'
	}
}

fn test_generated_date_data() {
	en := locale_en()
	assert en.months.wide[0] == 'January', 'en January: got "${en.months.wide[0]}"'
	assert en.months.abbreviated[11] == 'Dec', 'en December: got "${en.months.abbreviated[11]}"'
	assert en.weekdays.wide[0] == 'Monday', 'en Monday: got "${en.weekdays.wide[0]}"'
	assert en.weekdays.wide[6] == 'Sunday', 'en Sunday: got "${en.weekdays.wide[6]}"'
	assert en.date_patterns['short'] == 'M/d/yy', 'en short date: got "${en.date_patterns['short']}"'
	assert en.time_patterns['full'] == 'h:mm:ss\u202fa', 'en full time: got "${en.time_patterns['full']}"'
	assert en.list.and == '{0} and {1}', 'en list pair: got "${en.list.and}"'
	assert en.list.and_many == '{0}, {1}, and {2}', 'en list serial: got "${en.list.and_many}"'
	ru := locale_ru()
	assert ru.months.wide[0] == 'января', 'ru January: got "${ru.months.wide[0]}"'
	assert ru.weekdays.wide[0] == 'понедельник', 'ru Monday: got "${ru.weekdays.wide[0]}"'
	assert ru.date_patterns['medium'] == "d MMM y\u202f'г'.", 'ru medium date: got "${ru.date_patterns['medium']}"'
	assert ru.time_patterns['full'] == 'HH:mm:ss', 'ru full time: got "${ru.time_patterns['full']}"'
	second := ru.relative['second'] or {
		assert false, 'ru: expected a second entry'
		return
	}
	assert second.past['few'] == '{0} секунды назад', 'ru second few: got "${second.past['few']}"'
	assert second.now == 'сейчас', 'ru second now: got "${second.now}"'
	assert ru.list.and_many == '{0}, {1} и {2}', 'ru list serial: got "${ru.list.and_many}"'
}

// date_bundle loads one message per locale with the generated data, so the
// formatters run through the public loader path.
fn date_bundle() !&intl.Bundle {
	return intl.load_files({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
	}, default_locale: 'en', locale_data: all())
}
