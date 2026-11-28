module intlgen

import encoding.utf8
import json2
import os

// dates_dir is the vendored CLDR date data, laid out as in the upstream
// repository.
const dates_dir = 'cldr-dates-full'

// misc_dir is the vendored CLDR miscellaneous data, which holds the list
// patterns.
const misc_dir = 'cldr-misc-full'

// date_styles is the CLDR pattern length order used for the generated maps.
const date_styles = ['short', 'medium', 'long', 'full']

// relative_units is the CLDR date field order used for the generated map.
const relative_units = ['second', 'minute', 'hour', 'day', 'week', 'month', 'quarter', 'year']

// relative_categories is the CLDR plural category order used for the generated
// pattern maps.
const relative_categories = ['zero', 'one', 'two', 'few', 'many', 'other']

// weekday_keys are the CLDR day names in the runtime's Monday-first order.
const weekday_keys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']

// allowed_date_letters are the pattern fields the runtime renders. Any other
// field would be printed literally, so the generator rejects it instead.
const allowed_date_letters = [`y`, `M`, `L`, `d`, `E`, `c`, `H`, `h`, `m`, `s`, `a`]

// zone_letters are the CLDR time zone fields. The runtime has no time zone
// data, so the generator drops them from the time patterns.
const zone_letters = [`z`, `Z`, `v`, `V`, `O`, `X`, `x`]

// DatesFile is the root of a vendored `ca-gregorian.json`.
struct DatesFile {
	main map[string]DatesLocale
}

struct DatesLocale {
	dates DatesDates
}

struct DatesDates {
	calendars map[string]GregorianCalendar
}

struct GregorianCalendar {
	months            CalendarMonths
	days              CalendarDays
	day_periods       DayPeriodsData    @[json: 'dayPeriods']
	date_formats      map[string]string @[json: 'dateFormats']
	time_formats      map[string]string @[json: 'timeFormats']
	date_time_formats DateTimeFormats   @[json: 'dateTimeFormats']
}

// DateTimeFormats is the CLDR date-time join pattern per style. In the pattern
// {1} is the date and {0} the time.
struct DateTimeFormats {
	full              string
	long              string
	medium            string
	short             string
	available_formats map[string]string @[json: 'availableFormats']
}

// by_style returns the join pattern of one style.
fn (f DateTimeFormats) by_style(style string) string {
	return match style {
		'full' { f.full }
		'long' { f.long }
		'medium' { f.medium }
		'short' { f.short }
		else { '' }
	}
}

struct CalendarMonths {
	format MonthWidths
}

struct CalendarDays {
	format DayWidths
}

struct MonthWidths {
	abbreviated map[string]string
	narrow      map[string]string
	wide        map[string]string
}

struct DayWidths {
	abbreviated map[string]string
	narrow      map[string]string
	wide        map[string]string
}

struct DayPeriodsData {
	format DayPeriodWidths
}

struct DayPeriodWidths {
	wide map[string]string
}

// DayPeriodData is the generated AM/PM pair.
struct DayPeriodData {
	am string
	pm string
}

// FieldsFile is the root of a vendored `dateFields.json`.
struct FieldsFile {
	main map[string]FieldsLocale
}

struct FieldsLocale {
	dates FieldsDates
}

struct FieldsDates {
	fields map[string]RelativeTexts
}

struct RelativeTexts {
	relative_type_0 string        @[json: 'relative-type-0']
	future          RelativeForms @[json: 'relativeTime-type-future']
	past            RelativeForms @[json: 'relativeTime-type-past']
}

struct RelativeForms {
	zero  string @[json: 'relativeTimePattern-count-zero']
	one   string @[json: 'relativeTimePattern-count-one']
	two   string @[json: 'relativeTimePattern-count-two']
	few   string @[json: 'relativeTimePattern-count-few']
	many  string @[json: 'relativeTimePattern-count-many']
	other string @[json: 'relativeTimePattern-count-other']
}

// by_category returns the pattern of one plural category.
fn (f RelativeForms) by_category(category string) string {
	return match category {
		'zero' { f.zero }
		'one' { f.one }
		'two' { f.two }
		'few' { f.few }
		'many' { f.many }
		'other' { f.other }
		else { '' }
	}
}

// ListsFile is the root of a vendored `listPatterns.json`.
struct ListsFile {
	main map[string]ListsLocale
}

struct ListsLocale {
	list_patterns map[string]ListForms @[json: 'listPatterns']
}

struct ListForms {
	start  string
	middle string
	end    string
	two    string @[json: '2']
}

// MonthNameData is the generated month names, January first.
struct MonthNameData {
	wide        []string
	abbreviated []string
	narrow      []string
}

// WeekdayNameData is the generated weekday names, Monday first.
struct WeekdayNameData {
	wide        []string
	abbreviated []string
	narrow      []string
}

// PatternEntry is one named date or time pattern.
struct PatternEntry {
	key     string
	pattern string
}

// RelativeEntry is the generated relative time data of one unit.
struct RelativeEntry {
	unit   string
	past   []PatternEntry
	future []PatternEntry
	now    string
}

// ListData is the generated list pattern set.
struct ListData {
	and      string
	and_many string
	or       string
	or_many  string
}

// DateData is the parsed date, relative and list data of one locale.
struct DateData {
	tag               string
	months            MonthNameData
	weekdays          WeekdayNameData
	day_periods       DayPeriodData
	date_patterns     []PatternEntry
	time_patterns     []PatternEntry
	datetime_patterns []PatternEntry
	skeletons         []PatternEntry
	relative          []RelativeEntry
	list              ListData
}

// read_date_data parses the date, relative and list data of every requested
// locale. A locale missing from the vendored data is an error, not an empty
// record: a silent fallback would ship a locale that formats like the root one.
fn read_date_data(root string, tags []string) ![]DateData {
	mut all := []DateData{cap: tags.len}
	for tag in tags {
		calendar := read_calendar(root, tag)!
		fields := read_date_fields(root, tag)!
		lists := read_list_patterns(root, tag)!
		all << DateData{
			tag:               tag
			months:            month_names(calendar, tag)!
			weekdays:          weekday_names(calendar, tag)!
			day_periods:       day_period_data(calendar, tag)!
			date_patterns:     pattern_entries(calendar.date_formats, '${tag} date')!
			time_patterns:     time_pattern_entries(calendar.time_formats, tag)!
			datetime_patterns: datetime_pattern_entries(calendar.date_time_formats, tag)!
			skeletons:         skeleton_entries(calendar.date_time_formats.available_formats, tag)!
			relative:          relative_data(fields, tag)!
			list:              list_data(lists, tag)!
		}
	}
	return all
}

// day_period_data reads the wide AM/PM names, which is the form the `a` pattern
// field uses. A missing name is an error, not an empty string.
fn day_period_data(calendar GregorianCalendar, tag string) !DayPeriodData {
	wide := calendar.day_periods.format.wide
	am := wide['am'] or { return error('${tag}: no wide AM day period') }
	pm := wide['pm'] or { return error('${tag}: no wide PM day period') }
	return DayPeriodData{
		am: am
		pm: pm
	}
}

// read_calendar reads the gregorian calendar of one locale.
fn read_calendar(root string, tag string) !GregorianCalendar {
	path := os.join_path(root, vendor_dir, dates_dir, 'main', tag, 'ca-gregorian.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	file := json2.decode[DatesFile](text) or { return error('cannot decode ${path}: ${err}') }
	locale := file.main[tag] or { return error('${path}: no date data for "${tag}"') }
	return locale.dates.calendars['gregorian'] or {
		return error('${path}: no gregorian calendar for "${tag}"')
	}
}

// read_date_fields reads the relative time fields of one locale.
fn read_date_fields(root string, tag string) !map[string]RelativeTexts {
	path := os.join_path(root, vendor_dir, dates_dir, 'main', tag, 'dateFields.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	file := json2.decode[FieldsFile](text) or { return error('cannot decode ${path}: ${err}') }
	locale := file.main[tag] or { return error('${path}: no relative data for "${tag}"') }
	return locale.dates.fields
}

// read_list_patterns reads the list patterns of one locale.
fn read_list_patterns(root string, tag string) !map[string]ListForms {
	path := os.join_path(root, vendor_dir, misc_dir, 'main', tag, 'listPatterns.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	file := json2.decode[ListsFile](text) or { return error('cannot decode ${path}: ${err}') }
	locale := file.main[tag] or { return error('${path}: no list data for "${tag}"') }
	return locale.list_patterns
}

// month_names builds the three month name widths, January first.
fn month_names(calendar GregorianCalendar, tag string) !MonthNameData {
	return MonthNameData{
		wide:        month_list(calendar.months.format.wide, tag)!
		abbreviated: month_list(calendar.months.format.abbreviated, tag)!
		narrow:      month_list(calendar.months.format.narrow, tag)!
	}
}

// month_list returns the twelve month names of one width.
fn month_list(texts map[string]string, tag string) ![]string {
	mut names := []string{cap: 12}
	for month in 1 .. 13 {
		name := texts[month.str()] or {
			return error('${tag}: no month name for ${month}')
		}
		if name == '' {
			return error('${tag}: the month name for ${month} is empty')
		}
		names << name
	}
	return names
}

// weekday_names builds the three weekday name widths, Monday first.
fn weekday_names(calendar GregorianCalendar, tag string) !WeekdayNameData {
	return WeekdayNameData{
		wide:        weekday_list(calendar.days.format.wide, tag)!
		abbreviated: weekday_list(calendar.days.format.abbreviated, tag)!
		narrow:      weekday_list(calendar.days.format.narrow, tag)!
	}
}

// weekday_list returns the seven weekday names of one width.
fn weekday_list(texts map[string]string, tag string) ![]string {
	mut names := []string{cap: 7}
	for key in weekday_keys {
		name := texts[key] or { return error('${tag}: no weekday name for "${key}"') }
		if name == '' {
			return error('${tag}: the weekday name for "${key}" is empty')
		}
		names << name
	}
	return names
}

// pattern_entries returns the four date patterns in style order.
fn pattern_entries(patterns map[string]string, label string) ![]PatternEntry {
	mut entries := []PatternEntry{cap: date_styles.len}
	for style in date_styles {
		pattern := patterns[style] or { return error('${label}: no ${style} pattern') }
		if pattern == '' {
			return error('${label}: the ${style} pattern is empty')
		}
		validate_date_pattern(pattern, '${label} ${style} pattern')!
		entries << PatternEntry{
			key:     style
			pattern: pattern
		}
	}
	return entries
}

// time_pattern_entries returns the four time patterns in style order, with the
// time zone fields removed: the runtime has no time zone data.
fn time_pattern_entries(patterns map[string]string, tag string) ![]PatternEntry {
	mut entries := []PatternEntry{cap: date_styles.len}
	for style in date_styles {
		pattern := patterns[style] or { return error('${tag}: no ${style} time pattern') }
		stripped := strip_time_zone_fields(pattern)
		if stripped == '' {
			return error('${tag}: the ${style} time pattern is empty after removing the time zone fields')
		}
		validate_date_pattern(stripped, '${tag} ${style} time pattern')!
		entries << PatternEntry{
			key:     style
			pattern: stripped
		}
	}
	return entries
}

// datetime_pattern_entries returns the four date-time join patterns in style
// order.
fn datetime_pattern_entries(formats DateTimeFormats, tag string) ![]PatternEntry {
	mut entries := []PatternEntry{cap: date_styles.len}
	for style in date_styles {
		pattern := formats.by_style(style)
		if pattern == '' {
			return error('${tag}: no ${style} date-time pattern')
		}
		if !pattern.contains('{0}') || !pattern.contains('{1}') {
			return error('${tag}: the ${style} date-time pattern "${pattern}" has no {0} and {1}')
		}
		entries << PatternEntry{
			key:     style
			pattern: pattern
		}
	}
	return entries
}

// skeleton_entries returns the CLDR availableFormats the runtime can render.
// A key or pattern outside the runtime field subset is skipped, and a time zone
// field is stripped from the pattern. The keys are sorted for a stable file.
fn skeleton_entries(formats map[string]string, tag string) ![]PatternEntry {
	mut keys := formats.keys()
	keys.sort()
	mut entries := []PatternEntry{}
	for key in keys {
		if key.contains('-alt-') || !skeleton_key_supported(key) {
			continue
		}
		pattern := formats[key]
		stripped := strip_time_zone_fields(pattern)
		if stripped == '' {
			continue
		}
		validate_date_pattern(stripped, '${tag} skeleton ${key}') or { continue }
		entries << PatternEntry{
			key:     key
			pattern: stripped
		}
	}
	return entries
}

// skeleton_key_supported reports whether every letter in a skeleton key is a
// field the runtime renders.
fn skeleton_key_supported(key string) bool {
	for r in key.runes() {
		if is_ascii_letter(r) && r !in allowed_date_letters {
			return false
		}
	}
	return true
}

// strip_time_zone_fields removes the time zone fields and the whitespace next
// to them, so `h:mm:ss a zzzz` becomes `h:mm:ss a`. Text in single quotes is
// literal and is never touched.
fn strip_time_zone_fields(pattern string) string {
	runes := pattern.runes()
	mut out := []rune{}
	mut quoted := false
	mut i := 0
	for i < runes.len {
		r := runes[i]
		if r == `'` {
			if i + 1 < runes.len && runes[i + 1] == `'` {
				out << r
				out << r
				i += 2
				continue
			}
			quoted = !quoted
			out << r
			i++
			continue
		}
		if !quoted && is_zone_letter(r) {
			for i < runes.len && is_zone_letter(runes[i]) {
				i++
			}
			for i < runes.len && utf8.is_space(runes[i]) {
				i++
			}
			for out.len > 0 && utf8.is_space(out.last()) {
				out.pop()
			}
			if i < runes.len && out.len > 0 {
				out << ` `
			}
			continue
		}
		out << r
		i++
	}
	return remove_empty_brackets(out.string())
}

// remove_empty_brackets drops a bracket pair left empty by a removed field, so
// `H:mm:ss (zzzz)` becomes `H:mm:ss` instead of `H:mm:ss ( )`.
fn remove_empty_brackets(text string) string {
	runes := text.runes()
	mut out := []rune{cap: runes.len}
	mut i := 0
	for i < runes.len {
		r := runes[i]
		if r == `(` || r == `[` {
			close := if r == `(` { `)` } else { `]` }
			mut j := i + 1
			for j < runes.len && utf8.is_space(runes[j]) {
				j++
			}
			if j < runes.len && runes[j] == close {
				i = j + 1
				continue
			}
		}
		out << r
		i++
	}
	return out.string().trim_right(' ')
}

// is_zone_letter reports whether r starts a CLDR time zone field.
fn is_zone_letter(r rune) bool {
	return r in zone_letters
}

// is_ascii_letter reports whether r is an ASCII pattern letter.
fn is_ascii_letter(r rune) bool {
	return (r >= `a` && r <= `z`) || (r >= `A` && r <= `Z`)
}

// validate_date_pattern rejects a field the runtime would print literally.
fn validate_date_pattern(pattern string, label string) ! {
	runes := pattern.runes()
	mut quoted := false
	mut i := 0
	for i < runes.len {
		r := runes[i]
		if r == `'` {
			if i + 1 < runes.len && runes[i + 1] == `'` {
				i += 2
				continue
			}
			quoted = !quoted
			i++
			continue
		}
		if !quoted && is_ascii_letter(r) && r !in allowed_date_letters {
			return error('${label} "${pattern}" uses the unsupported field "${r}"')
		}
		i++
	}
}

// relative_data builds the relative time data of every supported unit.
fn relative_data(fields map[string]RelativeTexts, tag string) ![]RelativeEntry {
	mut entries := []RelativeEntry{cap: relative_units.len}
	for unit in relative_units {
		texts := fields[unit] or { return error('${tag}: no relative data for "${unit}"') }
		entries << RelativeEntry{
			unit:   unit
			past:   relative_forms(texts.past, '${tag} ${unit} past')!
			future: relative_forms(texts.future, '${tag} ${unit} future')!
			now:    texts.relative_type_0
		}
	}
	return entries
}

// relative_forms returns the non-empty patterns of one direction, in category
// order. The `other` form is required: it is the fallback of the runtime.
fn relative_forms(forms RelativeForms, label string) ![]PatternEntry {
	mut entries := []PatternEntry{cap: relative_categories.len}
	for category in relative_categories {
		pattern := forms.by_category(category)
		if pattern == '' {
			if category == 'other' {
				return error('${label}: no other pattern')
			}
			continue
		}
		entries << PatternEntry{
			key:     category
			pattern: pattern
		}
	}
	return entries
}

// list_data builds the conjunction patterns from the CLDR standard and or
// forms. The runtime keeps one head separator, so a locale whose start and
// middle forms differ cannot be represented and fails generation.
fn list_data(patterns map[string]ListForms, tag string) !ListData {
	standard := patterns['listPattern-type-standard'] or {
		return error('${tag}: no standard list patterns')
	}
	or_forms := patterns['listPattern-type-or'] or {
		return error('${tag}: no or list patterns')
	}
	return ListData{
		and:      pair_pattern(standard, '${tag} standard list pattern')!
		and_many: serial_pattern(standard, '${tag} standard list pattern')!
		or:       pair_pattern(or_forms, '${tag} or list pattern')!
		or_many:  serial_pattern(or_forms, '${tag} or list pattern')!
	}
}

// pair_pattern returns the two-item form.
fn pair_pattern(forms ListForms, label string) !string {
	if forms.two == '' {
		return error('${label}: no two-item form')
	}
	return forms.two
}

// serial_pattern builds the three-item form the runtime needs from the CLDR
// start, middle and end forms: {0} is the joined head, {1} the penultimate item
// and {2} the last one.
fn serial_pattern(forms ListForms, label string) !string {
	if forms.start == '' || forms.middle == '' || forms.end == '' {
		return error('${label}: the start, middle and end forms are required')
	}
	if forms.start != forms.middle {
		return error('${label}: the start and middle forms differ, the runtime keeps one head separator')
	}
	separator := list_separator(forms.start) or {
		return error('${label}: the start form "${forms.start}" has no {0} and {1}')
	}
	return expand_end(forms.end, separator)
}

// list_separator returns the text between {0} and {1} in a two-item form.
fn list_separator(pattern string) ?string {
	open := pattern.index('{0}') or { return none }
	rest := pattern[open + 3..]
	end := rest.index('{1}') or { return none }
	return rest[..end]
}

// expand_end turns a CLDR end form into the runtime's three-item form: the head
// placeholder gains the penultimate item, and the last placeholder moves to
// {2}.
fn expand_end(end string, separator string) string {
	mut out := ''
	mut i := 0
	for i < end.len {
		if i + 2 < end.len && end[i] == `{` && end[i + 2] == `}` {
			if end[i + 1] == `0` {
				out += '{0}' + separator + '{1}'
				i += 3
				continue
			}
			if end[i + 1] == `1` {
				out += '{2}'
				i += 3
				continue
			}
		}
		out += end[i..i + 1]
		i++
	}
	return out
}
