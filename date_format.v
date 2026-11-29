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

// NumericWidth is the width of a numeric date or time field: numeric or
// 2-digit.
pub enum NumericWidth {
	numeric
	two_digit
}

// MonthWidth is the width of a month field: a number or a name.
pub enum MonthWidth {
	numeric
	two_digit
	long
	short
	narrow
}

// WeekdayWidth is the width of a weekday name.
pub enum WeekdayWidth {
	long
	short
	narrow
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

// DateTimeFields is one DATETIME field request. An empty field is unset.
struct DateTimeFields {
mut:
	year    string
	month   string
	day     string
	weekday string
	hour    string
	minute  string
	second  string
}

// DateTimeOptions selects the date and time fields a call renders. An unset
// field is not printed; the locale's CLDR skeleton supplies the field order and
// the separators. Use datetime for a named style.
@[params]
pub struct DateTimeOptions {
pub:
	year    ?NumericWidth
	month   ?MonthWidth
	day     ?NumericWidth
	weekday ?WeekdayWidth
	hour    ?NumericWidth
	minute  ?NumericWidth
	second  ?NumericWidth
}

// numeric_width_str returns the pattern run width of a numeric field.
fn numeric_width_str(width NumericWidth) string {
	return if width == .two_digit { '2-digit' } else { 'numeric' }
}

// month_width_str returns the pattern run width of a month field.
fn month_width_str(width MonthWidth) string {
	return match width {
		.numeric { 'numeric' }
		.two_digit { '2-digit' }
		.long { 'long' }
		.short { 'short' }
		.narrow { 'narrow' }
	}
}

// weekday_width_str returns the pattern run width of a weekday field.
fn weekday_width_str(width WeekdayWidth) string {
	return match width {
		.long { 'long' }
		.short { 'short' }
		.narrow { 'narrow' }
	}
}

// optional_numeric_width maps an unset numeric field to the empty string.
fn optional_numeric_width(width ?NumericWidth) string {
	if w := width {
		return numeric_width_str(w)
	}
	return ''
}

// optional_month_width maps an unset month field to the empty string.
fn optional_month_width(width ?MonthWidth) string {
	if w := width {
		return month_width_str(w)
	}
	return ''
}

// optional_weekday_width maps an unset weekday field to the empty string.
fn optional_weekday_width(width ?WeekdayWidth) string {
	if w := width {
		return weekday_width_str(w)
	}
	return ''
}

// fields converts the public options to the internal field request.
fn (o DateTimeOptions) fields() DateTimeFields {
	return DateTimeFields{
		year:    optional_numeric_width(o.year)
		month:   optional_month_width(o.month)
		day:     optional_numeric_width(o.day)
		weekday: optional_weekday_width(o.weekday)
		hour:    optional_numeric_width(o.hour)
		minute:  optional_numeric_width(o.minute)
		second:  optional_numeric_width(o.second)
	}
}

// has_date reports whether the request names at least one date field.
fn (f DateTimeFields) has_date() bool {
	return f.year != '' || f.month != '' || f.day != '' || f.weekday != ''
}

// has_time reports whether the request names at least one time field.
fn (f DateTimeFields) has_time() bool {
	return f.hour != '' || f.minute != '' || f.second != ''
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

// datetime_fields formats the requested date and time fields of t. The locale's
// CLDR skeleton supplies the field order and the separators; a field that is
// not set is not printed. Use datetime for a named style.
pub fn (l &Localizer) datetime_fields(t time.Time, opts DateTimeOptions) string {
	return l.formatter().datetime_fields(t, opts.fields())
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

// datetime_fields formats the requested date and time fields. Field options
// override dateStyle and timeStyle; the locale's CLDR skeleton supplies the
// field order and separators, and a missing skeleton falls back to the root
// order. A date and a time part are joined with the medium date-time pattern.
fn (f &Formatter) datetime_fields(t time.Time, fields DateTimeFields) string {
	data := f.locale_data()
	twelve := fields.hour != '' && twelve_hour_of(data)
	mut date_pattern := ''
	mut time_pattern := ''
	if fields.has_date() {
		date_pattern = skeleton_pattern(date_skeleton(fields), fields, data, false, twelve)
	}
	if fields.has_time() {
		time_pattern = skeleton_pattern(time_skeleton(fields, twelve), fields, data, true, twelve)
	}
	if date_pattern != '' && time_pattern != '' {
		return format_datetime_pattern(f.datetime_pattern(.medium),
			format_date_pattern(date_pattern, t, data), format_date_pattern(time_pattern, t, data))
	}
	if date_pattern != '' {
		return format_date_pattern(date_pattern, t, data)
	}
	return format_date_pattern(time_pattern, t, data)
}

// format_date_pattern renders one pattern with the locale's names, falling
// back to the root names when the data is missing.
fn format_date_pattern(pattern string, t time.Time, data ?&LocaleData) string {
	mut months := MonthNames{}
	mut weekdays := WeekdayNames{}
	mut periods := DayPeriods{}
	if d := data {
		months = d.months
		weekdays = d.weekdays
		periods = d.day_periods
	}
	return parse_date_pattern(pattern).format(t, months, weekdays, periods)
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

// skeleton_pattern resolves a skeleton to a pattern. An exact key wins, then a
// skeleton with the same field set, then the root order. The widths of the
// requested fields are applied last.
fn skeleton_pattern(key string, fields DateTimeFields, data ?&LocaleData, is_time bool,
	twelve bool) string {
	mut pattern := ''
	if d := data {
		pattern = d.skeletons[key] or { '' }
		if pattern == '' {
			pattern = skeleton_by_fields(d.skeletons, key)
		}
	}
	if pattern == '' {
		pattern = fallback_pattern(fields, is_time, twelve)
	}
	return apply_skeleton_widths(pattern, fields)
}

// skeleton_by_fields returns the first skeleton with the same field set as key.
fn skeleton_by_fields(skeletons map[string]string, key string) string {
	want := skeleton_letters(key)
	mut keys := skeletons.keys()
	keys.sort()
	for candidate in keys {
		if skeleton_letters(candidate) == want {
			return skeletons[candidate]
		}
	}
	return ''
}

// skeleton_letters returns the sorted, normalized field set of a skeleton key.
// The standalone month and weekday letters map to the format ones.
fn skeleton_letters(key string) string {
	mut letters := []u8{}
	for c in key {
		mut n := c
		if n == `L` {
			n = `M`
		}
		if n == `c` {
			n = `E`
		}
		if ((n >= `a` && n <= `z`) || (n >= `A` && n <= `Z`)) && n !in letters {
			letters << n
		}
	}
	letters.sort()
	return letters.bytestr()
}

// date_skeleton builds the skeleton key of the requested date fields in the
// CLDR canonical order.
fn date_skeleton(fields DateTimeFields) string {
	mut key := ''
	if fields.year != '' {
		key += 'y'
	}
	if fields.month != '' {
		key += if fields.month == 'numeric' || fields.month == '2-digit' { 'M' } else { 'MMM' }
	}
	if fields.weekday != '' {
		key += 'E'
	}
	if fields.day != '' {
		key += 'd'
	}
	return key
}

// time_skeleton builds the skeleton key of the requested time fields. A
// 12-hour locale uses h and the skeleton pattern carries the day period.
fn time_skeleton(fields DateTimeFields, twelve bool) string {
	mut key := ''
	if fields.hour != '' {
		key += if twelve { 'h' } else { 'H' }
	}
	if fields.minute != '' {
		key += 'm'
	}
	if fields.second != '' {
		key += 's'
	}
	return key
}

// fallback_pattern builds a root pattern when the locale has no matching
// skeleton. It is a last resort for hand-written data; generated data always
// carries the CLDR skeletons.
fn fallback_pattern(fields DateTimeFields, is_time bool, twelve bool) string {
	if is_time {
		mut parts := []string{}
		if fields.hour != '' {
			parts << if twelve { 'h' } else { 'H' }
		}
		if fields.minute != '' {
			parts << 'm'
		}
		if fields.second != '' {
			parts << 's'
		}
		mut pattern := parts.join(':')
		if twelve && fields.hour != '' {
			pattern += ' a'
		}
		return pattern
	}
	mut pattern := ''
	if fields.weekday != '' {
		pattern += 'E'
		if fields.year != '' || fields.month != '' || fields.day != '' {
			pattern += ', '
		}
	}
	mut parts := []string{}
	if fields.year != '' {
		parts << 'y'
	}
	if fields.month != '' {
		parts << 'M'
	}
	if fields.day != '' {
		parts << 'd'
	}
	return pattern + parts.join('-')
}

// apply_skeleton_widths replaces every field run in a skeleton pattern with
// the width the caller asked for. Quoted text is copied verbatim.
fn apply_skeleton_widths(pattern string, fields DateTimeFields) string {
	mut replacements := map[rune]string{}
	replacements[`y`] = if fields.year == '2-digit' { 'yy' } else { 'y' }
	replacements[`M`] = month_field_width(fields.month)
	replacements[`L`] = month_field_width(fields.month)
	replacements[`d`] = if fields.day == '2-digit' { 'dd' } else { 'd' }
	replacements[`E`] = weekday_field_width(fields.weekday)
	replacements[`c`] = weekday_field_width(fields.weekday)
	replacements[`h`] = if fields.hour == '2-digit' { 'hh' } else { 'h' }
	replacements[`H`] = if fields.hour == '2-digit' { 'HH' } else { 'H' }
	replacements[`m`] = if fields.minute == '2-digit' { 'mm' } else { 'm' }
	replacements[`s`] = if fields.second == '2-digit' { 'ss' } else { 's' }
	replacements[`a`] = 'a'
	mut out := strings.Builder{}
	mut i := 0
	for i < pattern.len {
		c := pattern[i]
		if c == `'` {
			out.write_u8(c)
			i++
			for i < pattern.len {
				out.write_u8(pattern[i])
				if pattern[i] == `'` {
					i++
					break
				}
				i++
			}
			continue
		}
		if is_date_field(c) {
			start := i
			for i < pattern.len && pattern[i] == c {
				i++
			}
			if replacement := replacements[c] {
				out.write_string(replacement)
			} else {
				out.write_string(pattern[start..i])
			}
			continue
		}
		out.write_u8(c)
		i++
	}
	return out.str()
}

// month_field_width returns the pattern run for one CLDR month width.
fn month_field_width(width string) string {
	return match width {
		'numeric' { 'M' }
		'2-digit' { 'MM' }
		'short' { 'MMM' }
		'long' { 'MMMM' }
		'narrow' { 'MMMMM' }
		else { 'M' }
	}
}

// weekday_field_width returns the pattern run for one CLDR weekday width.
fn weekday_field_width(width string) string {
	return match width {
		'long' { 'EEEE' }
		'short' { 'EEE' }
		'narrow' { 'EEEEE' }
		else { 'EEE' }
	}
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
// field runs, supporting y, M, L, d, E, c, H, h, m, s and a. A letter outside the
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
const allowed_date_pattern_letters = [`y`, `M`, `L`, `d`, `E`, `c`, `H`, `h`, `m`, `s`, `a`]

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

// validate_datetime_pattern checks the placeholders of a datetime pattern. The
// formatter substitutes only {0} (date) and {1} (time); any other placeholder or
// a missing part is a data error, not a literal to print.
fn validate_datetime_pattern(pattern string, label string) ! {
	runes := pattern.runes()
	mut has_date := false
	mut has_time := false
	mut i := 0
	for i < runes.len {
		c := runes[i]
		if c == `{` {
			if i + 2 < runes.len && runes[i + 2] == `}` && (runes[i + 1] == `0` || runes[i + 1] == `1`) {
				if runes[i + 1] == `0` {
					has_date = true
				} else {
					has_time = true
				}
				i += 3
				continue
			}
			return IntlError{
				kind:    .invalid_data
				message: '${label} "${pattern}" has an invalid placeholder'
			}
		}
		if c == `}` {
			return IntlError{
				kind:    .invalid_data
				message: '${label} "${pattern}" has an unmatched "}"'
			}
		}
		i++
	}
	if !has_date || !has_time {
		return IntlError{
			kind:    .invalid_data
			message: '${label} "${pattern}" must contain both {0} and {1}'
		}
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
		`E`, `c` {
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
