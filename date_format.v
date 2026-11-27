module intl

import strings
import time

// DateStyle selects one of the four CLDR pattern lengths.
pub enum DateStyle {
	short
	medium
	long
	full
}

// DatePatternPart is one piece of a parsed date pattern: literal text, or a
// field letter repeated count times. field is 0 for text.
struct DatePatternPart {
	field rune
	count int
	text  string
}

// DatePattern is a CLDR date or time pattern split into its literal and field
// runs, so formatting a date does not rescan the pattern text.
struct DatePattern {
	parts []DatePatternPart
}

// DateFormat is everything the date formatter needs from LocaleData.
struct DateFormat {
	date_pattern DatePattern
	time_pattern DatePattern
	months       MonthNames
	weekdays     WeekdayNames
	day_periods  DayPeriods
}

// date formats the date part of t with the locale's pattern for style. A
// locale without date data formats like the root locale: the root pattern and
// the root (English) month and weekday names.
pub fn (l &Localizer) date(t time.Time, style DateStyle) string {
	return l.formatter().date(t, style)
}

// datetime formats the wall clock of t: the locale's date and time patterns
// for style joined as "date, time". Time zone names are outside the v1 subset.
pub fn (l &Localizer) datetime(t time.Time, style DateStyle) string {
	return l.formatter().datetime(t, style)
}

// date formats the date part of t with the pattern of style.
fn (f &Formatter) date(t time.Time, style DateStyle) string {
	format := f.date_format(style)
	return format.date_pattern.format(t, format.months, format.weekdays, format.day_periods)
}

// time formats the wall clock of t with the time pattern of style.
fn (f &Formatter) time(t time.Time, style DateStyle) string {
	format := f.date_format(style)
	return format.time_pattern.format(t, format.months, format.weekdays, format.day_periods)
}

// datetime formats the date and the time of t with the same style.
fn (f &Formatter) datetime(t time.Time, style DateStyle) string {
	return f.datetime_styles(t, style, style)
}

// datetime_styles formats the date with date_style and the time with
// time_style, joined with the locale's date-time pattern.
fn (f &Formatter) datetime_styles(t time.Time, date_style DateStyle, time_style DateStyle) string {
	return format_datetime_pattern(f.datetime_pattern(date_style), f.date(t, date_style),
		f.time(t, time_style))
}

// datetime_pattern returns the locale's date-time join pattern for style. The
// root `{1}, {0}` (date, time) is the fallback.
fn (f &Formatter) datetime_pattern(style DateStyle) string {
	if data := f.locale_data() {
		pattern := data.datetime_patterns[style.str()] or { '' }
		if pattern != '' {
			return pattern
		}
	}
	return '{1}, {0}'
}

// format_datetime_pattern substitutes the formatted date for {1} and the time
// for {0} in one pass, so braces inside the formatted parts are never re-read.
fn format_datetime_pattern(pattern string, date string, clock string) string {
	mut out := strings.Builder{}
	mut i := 0
	for i < pattern.len {
		if i + 2 < pattern.len && pattern[i] == `{` && pattern[i + 2] == `}` {
			match pattern[i + 1] {
				`0` {
					out.write_string(clock)
					i += 3
					continue
				}
				`1` {
					out.write_string(date)
					i += 3
					continue
				}
				else {}
			}
		}
		out.write_u8(pattern[i])
		i++
	}
	return out.str()
}

// date_format reads the parsed date and time patterns and the month and
// weekday names of the localizer's locale. A missing style or an incomplete
// name list falls back to the root locale, never to a partial result.
fn (f &Formatter) date_format(style DateStyle) DateFormat {
	if formats := f.formats {
		return formats.dates[int(style)]
	}
	return date_format_of(f.locale_data(), style)
}

// date_format_of parses the date and time patterns of one style.
fn date_format_of(data ?&LocaleData, style DateStyle) DateFormat {
	key := style.str()
	if d := data {
		date_pattern := pattern_or(d.date_patterns, key, default_date_pattern(style))
		time_pattern := pattern_or(d.time_patterns, key, default_time_pattern(style))
		return DateFormat{
			date_pattern: parse_date_pattern(date_pattern)
			time_pattern: parse_date_pattern(time_pattern)
			months:       d.months
			weekdays:     d.weekdays
			day_periods:  d.day_periods
		}
	}
	return DateFormat{
		date_pattern: parse_date_pattern(default_date_pattern(style))
		time_pattern: parse_date_pattern(default_time_pattern(style))
	}
}

// pattern_or returns the pattern stored under key, or fallback when the key is
// missing or holds an empty pattern: an empty pattern would print nothing.
fn pattern_or(patterns map[string]string, key string, fallback string) string {
	pattern := patterns[key] or { '' }
	return if pattern == '' { fallback } else { pattern }
}

// default_date_pattern is the CLDR root date pattern for style.
fn default_date_pattern(style DateStyle) string {
	return match style {
		.short { 'y-MM-dd' }
		.medium { 'y MMM d' }
		.long { 'y MMMM d' }
		.full { 'y MMMM d, EEEE' }
	}
}

// default_time_pattern is the CLDR root time pattern for style. The root long
// and full patterns name a time zone, which v1 has no data for, so they print
// the same wall clock as medium.
fn default_time_pattern(style DateStyle) string {
	return match style {
		.short { 'HH:mm' }
		else { 'HH:mm:ss' }
	}
}

// NameWidth selects one of the three CLDR name widths.
enum NameWidth {
	abbreviated
	wide
	narrow
}

// parse_date_pattern splits a CLDR date or time pattern into literal text and
// field runs, supporting y, M, L, d, E, H, h, m, s and a. A letter outside the
// subset is copied literally, but locale data validation rejects it before a
// bundle is built. Text between single quotes is literal, and '' is one
// apostrophe.
fn parse_date_pattern(pattern string) DatePattern {
	mut parts := []DatePatternPart{}
	mut literal := strings.Builder{}
	mut i := 0
	for i < pattern.len {
		c := pattern[i]
		if c == `'` {
			if i + 1 < pattern.len && pattern[i + 1] == `'` {
				literal.write_u8(`'`)
				i += 2
				continue
			}
			i++
			for i < pattern.len {
				if pattern[i] == `'` {
					if i + 1 < pattern.len && pattern[i + 1] == `'` {
						literal.write_u8(`'`)
						i += 2
						continue
					}
					i++
					break
				}
				literal.write_u8(pattern[i])
				i++
			}
			continue
		}
		if is_date_field(c) {
			if literal.len > 0 {
				parts << DatePatternPart{
					text: literal.str()
				}
				literal = strings.Builder{}
			}
			start := i
			for i < pattern.len && pattern[i] == c {
				i++
			}
			parts << DatePatternPart{
				field: rune(c)
				count: i - start
			}
			continue
		}
		literal.write_u8(c)
		i++
	}
	if literal.len > 0 {
		parts << DatePatternPart{
			text: literal.str()
		}
	}
	return DatePattern{
		parts: parts
	}
}

// format renders the parsed pattern for t.
fn (p DatePattern) format(t time.Time, months MonthNames, weekdays WeekdayNames,
	periods DayPeriods) string {
	mut out := strings.Builder{}
	for part in p.parts {
		if part.field == 0 {
			out.write_string(part.text)
			continue
		}
		out.write_string(date_field(part.field, part.count, t, months, weekdays, periods))
	}
	return out.str()
}

// allowed_date_pattern_letters are the pattern fields the formatter renders.
const allowed_date_pattern_letters = [`y`, `M`, `L`, `d`, `E`, `H`, `h`, `m`, `s`, `a`]

// is_date_field reports whether the pattern letter is in the v1 subset.
fn is_date_field(c rune) bool {
	return c in allowed_date_pattern_letters
}

// is_ascii_letter reports whether c is an ASCII letter, which CLDR reserves as
// a pattern field.
fn is_ascii_letter(c rune) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)
}

// validate_date_pattern rejects a pattern letter the formatter would print
// literally. Text in single quotes is literal and is skipped, so a quoted
// unsupported letter stays visible in the output.
fn validate_date_pattern(pattern string, label string) ! {
	runes := pattern.runes()
	mut quoted := false
	mut i := 0
	for i < runes.len {
		c := runes[i]
		if c == `'` {
			if i + 1 < runes.len && runes[i + 1] == `'` {
				i += 2
				continue
			}
			quoted = !quoted
			i++
			continue
		}
		if !quoted && is_ascii_letter(c) && !is_date_field(c) {
			return IntlError{
				kind:    .unsupported
				message: '${label} "${pattern}" uses the unsupported field "${c}"'
			}
		}
		i++
	}
}

// date_field renders one run of the same pattern letter. A year run is padded
// to its own width, so y adds no zeros and yy keeps the last two digits.
fn date_field(c rune, count int, t time.Time, months MonthNames, weekdays WeekdayNames,
	periods DayPeriods) string {
	match c {
		`y` {
			if count == 2 {
				return '${t.year % 100:02}'
			}
			magnitude := if t.year < 0 { -t.year } else { t.year }
			sign := if t.year < 0 { '-' } else { '' }
			return sign + strings.pad_left(magnitude.str(), count, '0')
		}
		`M`, `L` {
			return match count {
				1 { t.month.str() }
				2 { '${t.month:02}' }
				3 { month_name(months, t.month, .abbreviated) }
				4 { month_name(months, t.month, .wide) }
				else { month_name(months, t.month, .narrow) }
			}
		}
		`d` {
			if count == 1 {
				return t.day.str()
			}
			return '${t.day:02}'
		}
		`E` {
			index := t.day_of_week() - 1
			if count >= 5 {
				return weekday_name(weekdays, index, .narrow)
			}
			if count == 4 {
				return weekday_name(weekdays, index, .wide)
			}
			return weekday_name(weekdays, index, .abbreviated)
		}
		`H` {
			if count == 1 {
				return t.hour.str()
			}
			return '${t.hour:02}'
		}
		`h` {
			h := (t.hour + 11) % 12 + 1
			if count == 1 {
				return h.str()
			}
			return '${h:02}'
		}
		`m` {
			if count == 1 {
				return t.minute.str()
			}
			return '${t.minute:02}'
		}
		`s` {
			if count == 1 {
				return t.second.str()
			}
			return '${t.second:02}'
		}
		`a` {
			return day_period(periods, t.hour >= 12)
		}
		else {}
	}
	return ''
}

// day_period returns the locale's AM or PM name, falling back to the root name
// when the locale has no day-period data.
fn day_period(periods DayPeriods, pm bool) string {
	if pm {
		return if periods.pm != '' { periods.pm } else { 'PM' }
	}
	return if periods.am != '' { periods.am } else { 'AM' }
}

// month_name returns the month name at width. A locale with an incomplete list
// falls back to the root names, so a half-filled array never leaks out.
fn month_name(names MonthNames, month int, width NameWidth) string {
	if month < 1 || month > 12 {
		return month.str()
	}
	list := match width {
		.abbreviated {
			if names.abbreviated.len == 12 {
				names.abbreviated
			} else {
				root_months_abbreviated[..]
			}
		}
		.wide {
			if names.wide.len == 12 { names.wide } else { root_months_wide[..] }
		}
		.narrow {
			if names.narrow.len == 12 { names.narrow } else { root_months_narrow[..] }
		}
	}
	return list[month - 1]
}

// weekday_name returns the weekday name at width, indexed 0..6 with Monday as
// 0. A locale with an incomplete list falls back to the root names.
fn weekday_name(names WeekdayNames, index int, width NameWidth) string {
	if index < 0 || index > 6 {
		return (index + 1).str()
	}
	list := match width {
		.abbreviated {
			if names.abbreviated.len == 7 {
				names.abbreviated
			} else {
				root_weekdays_abbreviated[..]
			}
		}
		.wide {
			if names.wide.len == 7 { names.wide } else { root_weekdays_wide[..] }
		}
		.narrow {
			if names.narrow.len == 7 { names.narrow } else { root_weekdays_narrow[..] }
		}
	}
	return list[index]
}

// The CLDR root names are the fallback for a locale without date names.
const root_months_wide = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
	'September', 'October', 'November', 'December']!
const root_months_abbreviated = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep',
	'Oct', 'Nov', 'Dec']!
const root_months_narrow = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D']!
const root_weekdays_wide = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
	'Sunday']!
const root_weekdays_abbreviated = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']!
const root_weekdays_narrow = ['M', 'T', 'W', 'T', 'F', 'S', 'S']!
