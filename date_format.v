module intl

import intl.datefields
import time

// DateStyle selects one of the four CLDR pattern lengths.
pub enum DateStyle {
	short
	medium
	long
	full
}

// DateFormat is the date and time pattern of one style. The names and
// skeletons live in datefields.Data, which the formatter parses once per
// locale.
struct DateFormat {
	date_parsed datefields.Pattern
	time_parsed datefields.Pattern
}

// date formats the date part of t with the locale's pattern for style. A
// locale without date data formats like the root locale: the root pattern and
// the root (English) month and weekday names.
pub fn (l &Localizer) date(t time.Time, style DateStyle) string {
	return l.formatter().date(t, style)
}

// time formats the time of day of t with the locale's time pattern of style.
// It is the time-only counterpart of date and datetime.
pub fn (l &Localizer) time(t time.Time, style DateStyle) string {
	return l.formatter().time(t, style)
}

// datetime formats the wall clock of t: the locale's date and time patterns
// for style joined as "date, time". Time zone names are outside the v1 subset.
pub fn (l &Localizer) datetime(t time.Time, style DateStyle) string {
	return l.formatter().datetime(t, style)
}

// date_data returns the date names and skeletons the datefields package
// formats with. It is the bridge for a caller that wants field-based
// formatting without the core package owning that engine.
pub fn (l &Localizer) date_data() datefields.Data {
	return l.formatter().date_data()
}

// date_fields formats the requested date and time fields of t. It is the
// Localizer bridge to datefields.format, so a caller that already has a
// localizer does not pass the data itself.
pub fn (l &Localizer) date_fields(t time.Time, opts datefields.Options) string {
	return datefields.format(t, opts, l.date_data())
}

// date formats the date part of t with the pattern of style.
fn (f &Formatter) date(t time.Time, style DateStyle) string {
	format := f.date_format(style)
	return format.date_parsed.format(t, f.date_data().names)
}

// time formats the wall clock of t with the time pattern of style.
fn (f &Formatter) time(t time.Time, style DateStyle) string {
	format := f.date_format(style)
	return format.time_parsed.format(t, f.date_data().names)
}

// datetime formats the date and the time of t with the same style.
fn (f &Formatter) datetime(t time.Time, style DateStyle) string {
	return f.datetime_styles(t, style, style)
}

// datetime_styles formats the date with date_style and the time with
// time_style, joined with the locale's date-time pattern.
fn (f &Formatter) datetime_styles(t time.Time, date_style DateStyle, time_style DateStyle) string {
	return datefields.format_datetime(f.datetime_pattern(date_style), f.date(t, date_style),
		f.time(t, time_style))
}

// date_data returns the names and skeletons of the formatter's locale, falling
// back to the root data when the locale has none.
fn (f &Formatter) date_data() datefields.Data {
	if formats := f.formats {
		return formats.date_data
	}
	return date_data_of(f.locale_data())
}

// date_data_of builds the datefields data of one locale. Slices and maps are
// shared with the immutable LocaleData, so a formatter does not copy them.
fn date_data_of(data ?&LocaleData) datefields.Data {
	if d := data {
		return datefields.Data{
			names:            datefields.Names{
				months:      datefields.MonthNames{
					wide:        d.months.wide
					abbreviated: d.months.abbreviated
					narrow:      d.months.narrow
				}
				weekdays:    datefields.WeekdayNames{
					wide:        d.weekdays.wide
					abbreviated: d.weekdays.abbreviated
					narrow:      d.weekdays.narrow
				}
				day_periods: datefields.DayPeriods{
					am: d.day_periods.am
					pm: d.day_periods.pm
				}
			}
			skeletons:        d.skeletons
			twelve_hour:      twelve_hour_of(data)
			datetime_pattern: d.datetime_patterns['medium'] or { '{1}, {0}' }
		}
	}
	return datefields.Data{
		datetime_pattern: '{1}, {0}'
	}
}

// twelve_hour_of reports whether the locale's short time pattern uses a
// 12-hour clock with a day period.
fn twelve_hour_of(data ?&LocaleData) bool {
	if d := data {
		pattern := d.time_patterns['short'] or { '' }
		if pattern.contains('h') && !pattern.contains('H') {
			return true
		}
	}
	return false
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

// date_format reads the parsed date and time patterns of the localizer's
// locale. A missing style falls back to the root locale, never to a partial
// result.
fn (f &Formatter) date_format(style DateStyle) DateFormat {
	if formats := f.formats {
		return formats.dates[int(style)]
	}
	return date_format_of(f.locale_data(), style)
}

// date_format_of parses the date and time patterns of one style.
fn date_format_of(data ?&LocaleData, style DateStyle) DateFormat {
	key := style.str()
	date_pattern := if d := data {
		pattern_or(d.date_patterns, key, default_date_pattern(style))
	} else {
		default_date_pattern(style)
	}
	time_pattern := if d := data {
		pattern_or(d.time_patterns, key, default_time_pattern(style))
	} else {
		default_time_pattern(style)
	}
	return DateFormat{
		date_parsed: datefields.parse(date_pattern)
		time_parsed: datefields.parse(time_pattern)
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
