module datefields

import strings
import time

// Fields is one field request after the optional options are mapped to the
// pattern width strings the skeleton builder uses. An empty field is unset.
struct Fields {
mut:
	year    string
	month   string
	day     string
	weekday string
	hour    string
	minute  string
	second  string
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
fn (o Options) fields() Fields {
	return Fields{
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
fn (f Fields) has_date() bool {
	return f.year != '' || f.month != '' || f.day != '' || f.weekday != ''
}

// has_time reports whether the request names at least one time field.
fn (f Fields) has_time() bool {
	return f.hour != '' || f.minute != '' || f.second != ''
}

// format renders the requested date and time fields of t. The locale's CLDR
// skeleton supplies the field order and the separators; a field that is not set
// is not printed. A date and a time part are joined with the data's date-time
// pattern.
pub fn format(t time.Time, opts Options, data Data) string {
	fields := opts.fields()
	twelve := fields.hour != '' && data.twelve_hour
	mut date_pattern := ''
	mut time_pattern := ''
	if fields.has_date() {
		date_pattern = skeleton_pattern(date_skeleton(fields), fields, data, false, twelve)
	}
	if fields.has_time() {
		time_pattern = skeleton_pattern(time_skeleton(fields, twelve), fields, data, true, twelve)
	}
	if date_pattern != '' && time_pattern != '' {
		pattern := if data.datetime_pattern != '' { data.datetime_pattern } else { '{1}, {0}' }
		return format_datetime(pattern, format_pattern(date_pattern, t, data.names),
			format_pattern(time_pattern, t, data.names))
	}
	if date_pattern != '' {
		return format_pattern(date_pattern, t, data.names)
	}
	return format_pattern(time_pattern, t, data.names)
}

// skeleton_pattern resolves a skeleton to a pattern. An exact key wins, then a
// skeleton with the same field set, then the root order. The widths of the
// requested fields are applied last.
fn skeleton_pattern(key string, fields Fields, data Data, is_time bool, twelve bool) string {
	mut pattern := data.skeletons[key] or { '' }
	if pattern == '' {
		pattern = skeleton_by_fields(data.skeletons, key)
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
fn date_skeleton(fields Fields) string {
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
fn time_skeleton(fields Fields, twelve bool) string {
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
fn fallback_pattern(fields Fields, is_time bool, twelve bool) string {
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
fn apply_skeleton_widths(pattern string, fields Fields) string {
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
		if is_supported_field(c) {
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

// DatePatternPart is one piece of a parsed date pattern: literal text, or a
// field letter repeated count times. field is 0 for text.
struct DatePatternPart {
	field rune
	count int
	text  string
}

// Pattern is a CLDR date or time pattern split into its literal and field
// runs, so formatting a date does not rescan the pattern text. Parse a pattern
// once and format it many times; format_pattern parses on every call.
pub struct Pattern {
	parts []DatePatternPart
}

// format_pattern renders one CLDR date or time pattern with the locale names.
// It parses the pattern on every call; a hot caller parses once with parse and
// formats the Pattern.
pub fn format_pattern(pattern string, t time.Time, names Names) string {
	return parse(pattern).format(t, names)
}

// format_datetime substitutes the formatted date for {1} and the time for {0}
// in one pass, so braces inside the formatted parts are never re-read.
pub fn format_datetime(pattern string, date string, clock string) string {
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

// parse splits a CLDR date or time pattern into literal text and field
// runs, supporting y, M, L, d, E, c, H, h, m, s and a. A letter outside the
// subset is copied literally, but locale data validation rejects it before a
// bundle is built. Text between single quotes is literal, and '' is one
// apostrophe.
pub fn parse(pattern string) Pattern {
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
		if is_supported_field(c) {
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
	return Pattern{
		parts: parts
	}
}

// format renders the parsed pattern for t.
// format renders the parsed pattern for t.
pub fn (p Pattern) format(t time.Time, names Names) string {
	mut out := strings.Builder{}
	for part in p.parts {
		if part.field == 0 {
			out.write_string(part.text)
			continue
		}
		out.write_string(date_field(part.field, part.count, t, names))
	}
	return out.str()
}

// allowed_date_pattern_letters are the pattern fields the formatter renders.
const allowed_date_pattern_letters = [`y`, `M`, `L`, `d`, `E`, `c`, `H`, `h`, `m`, `s`, `a`]

// is_supported_field reports whether the pattern letter is in the supported subset.
pub fn is_supported_field(c rune) bool {
	return c in allowed_date_pattern_letters
}

// date_field renders one run of the same pattern letter. A year run is padded
// to its own width, so y adds no zeros and yy keeps the last two digits.
fn date_field(c rune, count int, t time.Time, names Names) string {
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
				3 { month_name(names.months, t.month, .abbreviated) }
				4 { month_name(names.months, t.month, .wide) }
				else { month_name(names.months, t.month, .narrow) }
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
				return weekday_name(names.weekdays, index, .narrow)
			}
			if count == 4 {
				return weekday_name(names.weekdays, index, .wide)
			}
			return weekday_name(names.weekdays, index, .abbreviated)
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
			return day_period(names.day_periods, t.hour >= 12)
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

// NameWidth selects one of the three CLDR name widths.
enum NameWidth {
	abbreviated
	wide
	narrow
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
