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
	DateCase{'ar', .short, '5\u200f/3\u200f/2024'},
	DateCase{'ar', .medium, '05\u200f/03\u200f/2024'},
	DateCase{'ar', .long, '5 مارس 2024'},
	DateCase{'ar', .full, 'الثلاثاء، 5 مارس 2024'},
	DateCase{'de', .short, '05.03.24'},
	DateCase{'de', .medium, '05.03.2024'},
	DateCase{'de', .long, '5. März 2024'},
	DateCase{'de', .full, 'Dienstag, 5. März 2024'},
	DateCase{'en', .short, '3/5/24'},
	DateCase{'en', .medium, 'Mar 5, 2024'},
	DateCase{'en', .long, 'March 5, 2024'},
	DateCase{'en', .full, 'Tuesday, March 5, 2024'},
	DateCase{'es', .short, '5/3/24'},
	DateCase{'es', .medium, '5 mar 2024'},
	DateCase{'es', .long, '5 de marzo de 2024'},
	DateCase{'es', .full, 'martes, 5 de marzo de 2024'},
	DateCase{'fr', .short, '05/03/2024'},
	DateCase{'fr', .medium, '5 mars 2024'},
	DateCase{'fr', .long, '5 mars 2024'},
	DateCase{'fr', .full, 'mardi 5 mars 2024'},
	DateCase{'hi', .short, '5/3/24'},
	DateCase{'hi', .medium, '5 मार्च 2024'},
	DateCase{'hi', .long, '5 मार्च 2024'},
	DateCase{'hi', .full, 'मंगलवार, 5 मार्च 2024'},
	DateCase{'ja', .short, '2024/03/05'},
	DateCase{'ja', .medium, '2024/03/05'},
	DateCase{'ja', .long, '2024年3月5日'},
	DateCase{'ja', .full, '2024年3月5日火曜日'},
	DateCase{'ko', .short, '24. 3. 5.'},
	DateCase{'ko', .medium, '2024. 3. 5.'},
	DateCase{'ko', .long, '2024년 3월 5일'},
	DateCase{'ko', .full, '2024년 3월 5일 화요일'},
	DateCase{'pl', .short, '5.03.2024'},
	DateCase{'pl', .medium, '5 mar 2024'},
	DateCase{'pl', .long, '5 marca 2024'},
	DateCase{'pl', .full, 'wtorek, 5 marca 2024'},
	DateCase{'pt', .short, '05/03/2024'},
	DateCase{'pt', .medium, '5 de mar. de 2024'},
	DateCase{'pt', .long, '5 de março de 2024'},
	DateCase{'pt', .full, 'terça-feira, 5 de março de 2024'},
	DateCase{'ru', .short, '05.03.2024'},
	DateCase{'ru', .medium, '5 мар. 2024\u202fг.'},
	DateCase{'ru', .long, '5 марта 2024\u202fг.'},
	DateCase{'ru', .full, 'вторник, 5 марта 2024\u202fг.'},
	DateCase{'zh', .short, '2024/3/5'},
	DateCase{'zh', .medium, '2024年3月5日'},
	DateCase{'zh', .long, '2024年3月5日'},
	DateCase{'zh', .full, '2024年3月5日星期二'},
]

const time_cases = [
	DateCase{'ar', .short, '2:07 م'},
	DateCase{'ar', .medium, '2:07:09 م'},
	DateCase{'ar', .long, '2:07:09 م'},
	DateCase{'ar', .full, '2:07:09 م'},
	DateCase{'de', .short, '14:07'},
	DateCase{'de', .full, '14:07:09'},
	DateCase{'en', .short, '2:07\u202fPM'},
	DateCase{'en', .medium, '2:07:09\u202fPM'},
	DateCase{'en', .long, '2:07:09\u202fPM'},
	DateCase{'en', .full, '2:07:09\u202fPM'},
	DateCase{'es', .short, '14:07'},
	DateCase{'es', .full, '14:07:09'},
	DateCase{'fr', .short, '14:07'},
	DateCase{'fr', .full, '14:07:09'},
	DateCase{'hi', .short, '2:07 pm'},
	DateCase{'hi', .medium, '2:07:09 pm'},
	DateCase{'hi', .long, '2:07:09 pm'},
	DateCase{'hi', .full, '2:07:09 pm'},
	DateCase{'ja', .short, '14:07'},
	DateCase{'ja', .full, '14時07分09秒'},
	DateCase{'ko', .short, '오후 2:07'},
	DateCase{'ko', .long, '오후 2시 7분 9초'},
	DateCase{'pl', .short, '14:07'},
	DateCase{'pl', .full, '14:07:09'},
	DateCase{'pt', .short, '14:07'},
	DateCase{'pt', .full, '14:07:09'},
	DateCase{'ru', .short, '14:07'},
	DateCase{'ru', .medium, '14:07:09'},
	DateCase{'ru', .long, '14:07:09'},
	DateCase{'ru', .full, '14:07:09'},
	DateCase{'zh', .short, '14:07'},
	DateCase{'zh', .full, '14:07:09'},
]

const datetime_cases = [
	DateCase{'ar', .medium, '05\u200f/03\u200f/2024\u060c 2:07:09 م'},
	DateCase{'de', .medium, '05.03.2024, 14:07:09'},
	DateCase{'en', .medium, 'Mar 5, 2024, 2:07:09\u202fPM'},
	DateCase{'es', .medium, '5 mar 2024, 14:07:09'},
	DateCase{'fr', .medium, '5 mars 2024, 14:07:09'},
	DateCase{'hi', .medium, '5 मार्च 2024, 2:07:09 pm'},
	DateCase{'ja', .short, '2024/03/05 14:07'},
	DateCase{'ja', .medium, '2024/03/05 14:07:09'},
	DateCase{'ja', .long, '2024年3月5日 14:07:09'},
	DateCase{'ja', .full, '2024年3月5日火曜日 14時07分09秒'},
	DateCase{'ko', .short, '24. 3. 5. 오후 2:07'},
	DateCase{'ko', .medium, '2024. 3. 5. 오후 2:07:09'},
	DateCase{'ko', .long, '2024년 3월 5일 오후 2시 7분 9초'},
	DateCase{'ko', .full, '2024년 3월 5일 화요일 오후 2시 7분 9초'},
	DateCase{'pl', .medium, '5 mar 2024, 14:07:09'},
	DateCase{'pt', .medium, '5 de mar. de 2024 14:07:09'},
	DateCase{'ru', .full, 'вторник, 5 марта 2024\u202fг., 14:07:09'},
	DateCase{'zh', .short, '2024/3/5 14:07'},
	DateCase{'zh', .medium, '2024年3月5日 14:07:09'},
	DateCase{'zh', .long, '2024年3月5日 14:07:09'},
	DateCase{'zh', .full, '2024年3月5日星期二 14:07:09'},
]

// RelativeCase is one generated relative phrase.
struct RelativeCase {
	tag      string
	unit     intl.RelativeUnit
	value    f64
	expected string
}

const relative_cases = [
	RelativeCase{'ar', .second, -3, 'قبل 3 ثوانِ'},
	RelativeCase{'ar', .day, -2, 'قبل يومين'},
	RelativeCase{'ar', .day, 0, 'اليوم'},
	RelativeCase{'de', .second, -1, 'vor 1 Sekunde'},
	RelativeCase{'de', .minute, 3, 'in 3 Minuten'},
	RelativeCase{'de', .day, 0, 'heute'},
	RelativeCase{'en', .second, -2, '2 seconds ago'},
	RelativeCase{'en', .hour, 3, 'in 3 hours'},
	RelativeCase{'en', .day, 0, 'today'},
	RelativeCase{'es', .second, -2, 'hace 2 segundos'},
	RelativeCase{'es', .minute, 3, 'dentro de 3 minutos'},
	RelativeCase{'es', .day, 0, 'hoy'},
	RelativeCase{'fr', .second, -2, 'il y a 2 secondes'},
	RelativeCase{'fr', .minute, 3, 'dans 3 minutes'},
	RelativeCase{'fr', .day, 0, 'aujourd’hui'},
	RelativeCase{'hi', .second, -5, '5 सेकंड पहले'},
	RelativeCase{'hi', .minute, 3, '3 मिनट में'},
	RelativeCase{'hi', .day, 0, 'आज'},
	RelativeCase{'ja', .second, -5, '5 秒前'},
	RelativeCase{'ja', .day, 0, '今日'},
	RelativeCase{'ko', .second, -5, '5초 전'},
	RelativeCase{'ko', .minute, 3, '3분 후'},
	RelativeCase{'ko', .day, 0, '오늘'},
	RelativeCase{'pl', .second, -5, '5 sekund temu'},
	RelativeCase{'pl', .minute, 3, 'za 3 minuty'},
	RelativeCase{'pl', .day, 0, 'dzisiaj'},
	RelativeCase{'pt', .second, -2, 'há 2 segundos'},
	RelativeCase{'pt', .minute, 3, 'em 3 minutos'},
	RelativeCase{'pt', .day, 0, 'hoje'},
	RelativeCase{'ru', .second, -1, '1 секунду назад'},
	RelativeCase{'ru', .second, -5, '5 секунд назад'},
	RelativeCase{'ru', .minute, 3, 'через 3 минуты'},
	RelativeCase{'ru', .minute, 0, 'в эту минуту'},
	RelativeCase{'zh', .second, -5, '5秒钟前'},
	RelativeCase{'zh', .minute, 3, '3分钟后'},
	RelativeCase{'zh', .day, 0, '今天'},
]

// ListCase is one generated list rendering.
struct ListCase {
	tag      string
	items    []string
	style    intl.ListStyle
	expected string
}

const list_cases = [
	ListCase{'ar', ['A', 'B', 'C'], .and, 'A وB وC'},
	ListCase{'ar', ['A', 'B', 'C'], .or, 'A أو B أو C'},
	ListCase{'de', ['A', 'B', 'C'], .and, 'A, B und C'},
	ListCase{'de', ['A', 'B', 'C'], .or, 'A, B oder C'},
	ListCase{'en', ['A', 'B'], .and, 'A and B'},
	ListCase{'en', ['A', 'B', 'C'], .and, 'A, B, and C'},
	ListCase{'en', ['A', 'B', 'C'], .or, 'A, B, or C'},
	ListCase{'es', ['A', 'B', 'C'], .and, 'A, B y C'},
	ListCase{'es', ['A', 'B', 'C'], .or, 'A, B o C'},
	ListCase{'fr', ['A', 'B', 'C'], .and, 'A, B et C'},
	ListCase{'fr', ['A', 'B', 'C'], .or, 'A, B ou C'},
	ListCase{'hi', ['A', 'B', 'C'], .and, 'A, B और C'},
	ListCase{'hi', ['A', 'B', 'C'], .or, 'A, B या C'},
	ListCase{'ja', ['A', 'B', 'C'], .and, 'A、B、C'},
	ListCase{'ja', ['A', 'B', 'C'], .or, 'A、B、またはC'},
	ListCase{'ko', ['A', 'B', 'C'], .and, 'A, B 및 C'},
	ListCase{'ko', ['A', 'B', 'C'], .or, 'A, B 또는 C'},
	ListCase{'pl', ['A', 'B', 'C'], .and, 'A, B i C'},
	ListCase{'pl', ['A', 'B', 'C'], .or, 'A, B lub C'},
	ListCase{'pt', ['A', 'B', 'C'], .and, 'A, B e C'},
	ListCase{'pt', ['A', 'B', 'C'], .or, 'A, B ou C'},
	ListCase{'ru', ['A', 'B'], .and, 'A и B'},
	ListCase{'ru', ['A', 'B', 'C'], .and, 'A, B и C'},
	ListCase{'ru', ['A', 'B', 'C'], .or, 'A, B или C'},
	ListCase{'zh', ['A', 'B', 'C'], .and, 'A、B和C'},
	ListCase{'zh', ['A', 'B', 'C'], .or, 'A、B或C'},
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
		got := l.datetime(date_test_time(), c.style)
		date := l.date(date_test_time(), c.style)
		assert got.starts_with(date), '${c.tag} ${c.style.str()} time: "${got}" does not start with the date "${date}"'
		assert got.ends_with(c.expected), '${c.tag} ${c.style.str()} time: expected the time "${c.expected}", got "${got}"'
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
	assert en.datetime_patterns['medium'] == '{1}, {0}', 'en medium datetime: got "${en.datetime_patterns['medium']}"'
	assert en.list.and == '{0} and {1}', 'en list pair: got "${en.list.and}"'
	assert en.list.and_many == '{0}, {1}, and {2}', 'en list serial: got "${en.list.and_many}"'
	ru := locale_ru()
	assert ru.months.wide[0] == 'января', 'ru January: got "${ru.months.wide[0]}"'
	assert ru.weekdays.wide[0] == 'понедельник', 'ru Monday: got "${ru.weekdays.wide[0]}"'
	assert ru.date_patterns['medium'] == "d MMM y\u202f'г'.", 'ru medium date: got "${ru.date_patterns['medium']}"'
	assert ru.time_patterns['full'] == 'HH:mm:ss', 'ru full time: got "${ru.time_patterns['full']}"'
	assert locale_ja().datetime_patterns['medium'] == '{1} {0}', 'ja medium datetime: got "${locale_ja().datetime_patterns['medium']}"'
	assert locale_zh().datetime_patterns['medium'] == '{1} {0}', 'zh medium datetime: got "${locale_zh().datetime_patterns['medium']}"'
	assert locale_ko().datetime_patterns['medium'] == '{1} {0}', 'ko medium datetime: got "${locale_ko().datetime_patterns['medium']}"'
	second := ru.relative['second'] or {
		assert false, 'ru: expected a second entry'
		return
	}
	assert second.past['few'] == '{0} секунды назад', 'ru second few: got "${second.past['few']}"'
	assert second.now == 'сейчас', 'ru second now: got "${second.now}"'
	assert ru.list.and_many == '{0}, {1} и {2}', 'ru list serial: got "${ru.list.and_many}"'
	de := locale_de()
	assert de.months.wide[2] == 'März', 'de March: got "${de.months.wide[2]}"'
	assert de.date_patterns['full'] == 'EEEE, d. MMMM y', 'de full date: got "${de.date_patterns['full']}"'
	pl := locale_pl()
	assert pl.months.wide[2] == 'marca', 'pl March: got "${pl.months.wide[2]}"'
	ar := locale_ar()
	assert ar.months.wide[2] == 'مارس', 'ar March: got "${ar.months.wide[2]}"'
	assert ar.weekdays.wide[1] == 'الثلاثاء', 'ar Tuesday: got "${ar.weekdays.wide[1]}"'
	assert ar.day_periods.pm == 'م', 'ar PM: got "${ar.day_periods.pm}"'
	es := locale_es()
	assert es.date_patterns['long'] == "d 'de' MMMM 'de' y", 'es long date: got "${es.date_patterns['long']}"'
	assert es.time_patterns['full'] == 'H:mm:ss', 'es full time: got "${es.time_patterns['full']}"'
	fr := locale_fr()
	assert fr.weekdays.wide[1] == 'mardi', 'fr Tuesday: got "${fr.weekdays.wide[1]}"'
	assert fr.list.and_many == '{0}, {1} et {2}', 'fr list serial: got "${fr.list.and_many}"'
	hi := locale_hi()
	assert hi.months.wide[2] == 'मार्च', 'hi March: got "${hi.months.wide[2]}"'
	assert hi.day_periods.pm == 'pm', 'hi PM: got "${hi.day_periods.pm}"'
	assert hi.date_patterns['full'] == 'EEEE, d MMMM y', 'hi full date: got "${hi.date_patterns['full']}"'
	ja := locale_ja()
	assert ja.months.wide[2] == '3月', 'ja March: got "${ja.months.wide[2]}"'
	ko := locale_ko()
	assert ko.date_patterns['full'] == 'y년 MMMM d일 EEEE', 'ko full date: got "${ko.date_patterns['full']}"'
	assert ko.day_periods.pm == '오후', 'ko PM: got "${ko.day_periods.pm}"'
	pt := locale_pt()
	assert pt.months.wide[2] == 'março', 'pt March: got "${pt.months.wide[2]}"'
	assert pt.weekdays.wide[1] == 'terça-feira', 'pt Tuesday: got "${pt.weekdays.wide[1]}"'
	zh := locale_zh()
	assert zh.date_patterns['full'] == 'y年M月d日EEEE', 'zh full date: got "${zh.date_patterns['full']}"'
	assert zh.list.and_many == '{0}、{1}和{2}', 'zh list serial: got "${zh.list.and_many}"'
}

// date_bundle loads one message per locale with the generated data, so the
// formatters run through the public loader path.
fn date_bundle() !&intl.Bundle {
	mut files := map[string]string{}
	for data in all() {
		files['${data.tag}.ftl'] = 'a = A'
	}
	return intl.load_files(files, default_locale: 'en', locale_data: all())
}
