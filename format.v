module intl

import math
import number
import strings
import time

// default_decimal_pattern is the CLDR root decimal pattern. A locale without
// number data formats like the root locale instead of failing.
const default_decimal_pattern = '#,##0.###'
const default_group_sep = ','
const default_decimal_sep = '.'

// default_currency_pattern is the CLDR root currency pattern. A locale without
// a currency pattern formats like the root locale instead of failing.
const default_currency_pattern = '¤#,##0.00'

// default_currency_fraction_digits is what an unknown currency code prints.
const default_currency_fraction_digits = 2

// default_percent_pattern is the CLDR root percent pattern. A locale without a
// percent pattern formats like the root locale instead of failing.
const default_percent_pattern = '#,##0%'

// default_list_* are the CLDR root list patterns. A locale without list data
// joins items like the root locale instead of failing.
const default_list_and = '{0} and {1}'
const default_list_and_many = '{0}, {1}, and {2}'
const default_list_or = '{0} or {1}'
const default_list_or_many = '{0}, {1}, or {2}'

// DateStyle selects one of the four CLDR pattern lengths.
pub enum DateStyle {
	short
	medium
	long
	full
}

// RelativeUnit is the CLDR relative time field a phrase describes.
pub enum RelativeUnit {
	second
	minute
	hour
	day
	week
	month
	quarter
	year
}

// ListStyle selects the conjunction between the items of a list.
pub enum ListStyle {
	and
	or
}

// CompactStyle selects the CLDR short or long compact notation.
pub enum CompactStyle {
	short
	long
}

// OrdinalGender is the grammatical gender of the noun an ordinal agrees with.
pub enum OrdinalGender {
	masculine
	feminine
	neuter
}

// OrdinalOptions selects an ordinal form. Without a gender the call uses the
// locale's `%digits-ordinal` form, which is what a date ordinal needs.
@[params]
pub struct OrdinalOptions {
pub:
	gender ?OrdinalGender
}

// max_fraction_digits is the largest fraction digit count a Number can carry;
// beyond it f64 digits stop being exact, so a longer pattern is clamped.
const max_fraction_digits = 15

// max_int_value is 2^63 as f64: above it the integer part does not fit an int,
// and the value is printed with its own notation instead.
const max_int_value = 9223372036854775808.0

// DecimalPattern is the part of a CLDR decimal pattern the formatter reads.
struct DecimalPattern {
	group_size           int // digits in the rightmost group, 0 = no grouping
	secondary_group_size int // digits in the groups to its left, 0 = same as group_size
	min_fd               int
	max_fd               int
}

// AffixPattern is a CLDR pattern split around the number: the literal text
// before and after it and the digit pattern itself. The placeholder marks where
// the symbol goes (¤ for currency, % for percent).
struct AffixPattern {
	prefix string
	suffix string
	digits DecimalPattern
}

// DecimalFormat is everything the decimal formatter needs from LocaleData.
struct DecimalFormat {
	group_sep               string
	decimal_sep             string
	pattern                 DecimalPattern
	minimum_grouping_digits int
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

// CompactTable is one compact style of a locale: every pattern parsed once and
// the magnitudes ascending, so a magnitude lookup is a binary search.
struct CompactTable {
	magnitudes []i64
	patterns   map[i64]map[string]CompactPattern
}

// LocaleFormats is the parsed form of one locale's patterns and the data they
// came from. LocaleData is immutable, so a bundle parses each locale once and
// every formatter of that locale reads the same result.
struct LocaleFormats {
	data          ?&LocaleData
	decimal       DecimalFormat
	percent       AffixPattern
	currency      AffixPattern
	dates         [4]DateFormat
	compact_short CompactTable
	compact_long  CompactTable
}

// Formatter formats values with one locale's parsed patterns. The zero value
// carries no data and formats like the root locale, which is the degradation a
// locale without data gets. A Localizer exposes the same formatting for its
// locale.
struct Formatter {
	formats ?&LocaleFormats
}

// locale_data returns the raw data behind the formatter's parsed patterns; none
// means the root locale.
fn (f &Formatter) locale_data() ?&LocaleData {
	if formats := f.formats {
		return formats.data
	}
	return none
}

// formatter returns the formatter of the localizer's own locale.
fn (l &Localizer) formatter() Formatter {
	return Formatter{
		formats: locale_formats_get(l.bundle.formats, l.locale)
	}
}

// NumberStyle selects the CLDR pattern a number is formatted with.
enum NumberStyle {
	decimal
	currency
	percent
}

// NumberOptions is one number formatting request: the pattern style, the
// currency code of the currency style, the fraction digit bounds and the
// visible scale of a Number argument. A negative bound or scale is unset, so
// the style's own value applies.
struct NumberOptions {
mut:
	style    NumberStyle
	currency string
	min_fd   int = -1
	max_fd   int = -1
	scale    int = -1
}

// number formats x with the locale's decimal pattern: grouping, the locale's
// decimal separator and the fraction digits the pattern asks for. The visible
// scale of a Number is not used; non-finite values are printed as they are.
pub fn (l &Localizer) number(x f64) string {
	return l.formatter().format_number_options(x, NumberOptions{})
}

// number_scaled formats x with an explicit fraction digit range: at least
// min_fd and at most max_fd digits, rounded half away from zero. Grouping and
// the decimal separator still come from the locale. A range outside 0..15 is
// clamped, and a minimum above the maximum prints max_fd digits.
pub fn (l &Localizer) number_scaled(x f64, min_fd int, max_fd int) string {
	return l.formatter().format_number_options(x, NumberOptions{
		min_fd: min_fd
		max_fd: max_fd
	})
}

// currency formats a money amount with the locale's currency pattern: the
// symbol and the fraction digits come from the currency data, the position from
// the pattern. An unknown code prints as its uppercase code with two digits.
pub fn (l &Localizer) currency(m Money) string {
	return l.formatter().format_number_options(m.amount, NumberOptions{
		style:    .currency
		currency: m.code
	})
}

// percent formats a fraction with the locale's percent pattern: x is
// multiplied by 100, and the % position, grouping and fraction digits come from
// the pattern. A locale without a percent pattern uses the root one.
pub fn (l &Localizer) percent(x f64) string {
	return l.formatter().format_number_options(x, NumberOptions{
		style: .percent
	})
}

// compact formats x with the locale's compact notation, such as 1.2K or
// 1,2 тыс. Values below the smallest magnitude, and locales without compact
// data, use the decimal pattern.
pub fn (l &Localizer) compact(x f64, style CompactStyle) string {
	return l.formatter().compact(x, style)
}

// ordinal formats n as an ordinal, such as 1st or 第1: the locale's decimal
// pattern prints the number and the CLDR ordinal affixes surround it. A negative
// n is outside the contract and prints the bare number, as does a locale without
// ordinal data; the suffix otherwise follows the ordinal plural category. An
// explicit gender picks the gendered affixes, and a locale that has none falls
// back to the default form.
pub fn (l &Localizer) ordinal(n int, opts OrdinalOptions) string {
	return l.formatter().ordinal(n, opts)
}

// format_number_options is the single number formatting path. The style picks
// the CLDR pattern and, for currency, the symbol and its digit count. A Number's
// visible scale raises the pattern's fraction range, and an explicit bound
// overrides it, so the printed digits stay the digits its plural operands see.
fn (f &Formatter) format_number_options(x f64, opts NumberOptions) string {
	base := f.decimal_format()
	mut value := x
	mut pattern := base.pattern
	mut prefix := ''
	mut suffix := ''
	mut min_fd := base.pattern.min_fd
	mut max_fd := base.pattern.max_fd
	match opts.style {
		.decimal {}
		.percent {
			percent_pattern := f.percent_pattern()
			pattern = percent_pattern.digits
			min_fd = pattern.min_fd
			max_fd = pattern.max_fd
			prefix = percent_pattern.prefix
			suffix = percent_pattern.suffix
			value = x * 100
		}
		.currency {
			info := f.currency_info_for(opts.currency)
			currency_pattern := f.currency_pattern()
			pattern = currency_pattern.digits
			min_fd = info.fraction_digits
			max_fd = info.fraction_digits
			prefix = currency_pattern.prefix.replace('¤', info.symbol)
			suffix = currency_pattern.suffix.replace('¤', info.symbol)
			// spacing only fills a gap the pattern left, so a pattern with its own
			// space (or a non-breaking space) is never doubled.
			if info.spacing {
				if currency_pattern.prefix.ends_with('¤') {
					prefix += ' '
				}
				if currency_pattern.suffix.starts_with('¤') {
					suffix = ' ' + suffix
				}
			}
		}
	}
	if opts.scale >= 0 {
		if opts.scale > min_fd {
			min_fd = opts.scale
		}
		if opts.scale > max_fd {
			max_fd = opts.scale
		}
	}
	if opts.min_fd >= 0 {
		min_fd = opts.min_fd
	}
	if opts.max_fd >= 0 {
		max_fd = opts.max_fd
	}
	digits := format_number(value, DecimalFormat{
		group_sep:               base.group_sep
		decimal_sep:             base.decimal_sep
		pattern:                 pattern
		minimum_grouping_digits: base.minimum_grouping_digits
	}, min_fd, max_fd)
	return affix_number(prefix, suffix, digits)
}

// CompactPattern is one parsed CLDR compact pattern: the literal text around
// the number and the placeholders inside it. literal_only marks a count-1 form
// such as "mille", which prints no number at all.
struct CompactPattern {
	prefix       string
	suffix       string
	zeros        int
	min_fd       int
	max_fd       int
	literal_only bool
	identity     bool
	// broken marks a pattern of the locale's data that does not parse; a compact
	// call then degrades to the decimal format, as it does for a missing one.
	broken bool
}

// compact formats x with one compact style. The magnitude is the largest key
// not above |x|; the number of integer placeholders sets both the divisor and
// the significant digits. A value that rounds into the next magnitude is
// promoted, and a locale without a fitting pattern falls back to the decimal
// format instead of printing a wrong magnitude.
fn (f &Formatter) compact(x f64, style CompactStyle) string {
	if math.is_nan(x) || math.is_inf(x, 0) {
		return x.str()
	}
	data := f.locale_data() or { return f.format_number_options(x, NumberOptions{}) }
	formats := f.formats or { return f.format_number_options(x, NumberOptions{}) }
	table := if style == .short { formats.compact_short } else { formats.compact_long }
	abs := math.abs(x)
	mut magnitude := table.magnitude(abs) or {
		return f.format_number_options(x, NumberOptions{})
	}
	mut other := table.pattern(magnitude, 'other') or {
		return f.format_number_options(x, NumberOptions{})
	}
	base := f.decimal_format()
	for {
		if other.broken || other.literal_only || other.identity {
			return f.format_number_options(x, NumberOptions{})
		}
		divisor := magnitude / compact_pow10(other.zeros - 1)
		scaled := abs / f64(divisor)
		max_fd := compact_max_fd(other.zeros, other.max_fd)
		rounded := number.num_scaled(scaled, max_fd) or {
			return f.format_number_options(x, NumberOptions{})
		}
		if rounded.i() >= compact_pow10(other.zeros) {
			magnitude = table.next(magnitude) or {
				return f.format_number_options(x, NumberOptions{})
			}
			other = table.pattern(magnitude, 'other') or {
				return f.format_number_options(x, NumberOptions{})
			}
			continue
		}
		visible := compact_visible_scale(rounded, max_fd)
		rounded_value := f64(rounded.i()) + f64(rounded.t()) / math.pow10(visible)
		// The magnitude is the exponent the value was compacted by, which the
		// rules of es/fr/pt read as the CLDR operand e.
		n := number.num_scaled(rounded_value, visible, exponent: compact_exponent(magnitude)) or {
			return f.format_number_options(x, NumberOptions{})
		}
		mut category := data.plural_rule(n, .cardinal).str()
		if abs == f64(magnitude) && table.has(magnitude, '1') {
			category = '1'
		}
		chosen := table.pattern(magnitude, category) or { other }
		if chosen.broken || chosen.identity {
			return f.format_number_options(x, NumberOptions{})
		}
		if chosen.literal_only {
			return affix_number(chosen.prefix, chosen.suffix, if x < 0 { '-' } else { '' })
		}
		chosen_max_fd := compact_max_fd(chosen.zeros, chosen.max_fd)
		signed := if x < 0 { -rounded_value } else { rounded_value }
		digits := format_number(signed, DecimalFormat{
			group_sep:   base.group_sep
			decimal_sep: base.decimal_sep
			pattern:     DecimalPattern{
				min_fd: chosen.min_fd
				max_fd: chosen_max_fd
			}
		}, chosen.min_fd, chosen_max_fd)
		return affix_number(chosen.prefix, chosen.suffix, digits)
	}
	return f.format_number_options(x, NumberOptions{})
}

// ordinal formats n with the ordinal affixes of the formatter's locale.
fn (f &Formatter) ordinal(n int, opts OrdinalOptions) string {
	digits := f.format_number_options(f64(n), NumberOptions{})
	if n < 0 {
		return digits
	}
	data := f.locale_data() or { return digits }
	forms := data.ordinal.forms
	form := if gender := opts.gender {
		forms[gender.str()] or { forms[ordinal_default_form] or { return digits } }
	} else {
		forms[ordinal_default_form] or { return digits }
	}
	mut suffix := form.suffix
	if form.suffixes.len > 0 {
		category := data.plural_rule(num(f64(n)), .ordinal).str()
		suffix = form.suffixes[category] or { form.suffixes['other'] or { '' } }
	}
	return form.prefix + digits + suffix
}

// compact_visible_scale returns the fraction digits that stay after trailing
// zeros are trimmed. Plural selection reads the printed number, so a padded
// zero must not turn a `one` into `other`.
fn compact_visible_scale(n number.Number, max_fd int) int {
	if max_fd == 0 {
		return 0
	}
	frac := strings.pad_left(n.f().str(), max_fd, '0')
	mut visible := frac.len
	for visible > 0 && frac[visible - 1] == `0` {
		visible--
	}
	return visible
}

// magnitude returns the largest magnitude not above abs, so a value between two
// keys uses the lower one and rounds up on overflow.
fn (t CompactTable) magnitude(abs f64) ?i64 {
	mut low := 0
	mut high := t.magnitudes.len - 1
	mut best := -1
	for low <= high {
		mid := (low + high) / 2
		if f64(t.magnitudes[mid]) <= abs {
			best = mid
			low = mid + 1
		} else {
			high = mid - 1
		}
	}
	if best < 0 {
		return none
	}
	return t.magnitudes[best]
}

// next returns the smallest magnitude above current, the one a rounded value is
// promoted to. A table has a dozen entries at most, so a scan is enough.
fn (t CompactTable) next(current i64) ?i64 {
	for magnitude in t.magnitudes {
		if magnitude > current {
			return magnitude
		}
	}
	return none
}

// pattern returns the parsed pattern of one magnitude and plural category.
fn (t CompactTable) pattern(magnitude i64, category string) ?CompactPattern {
	return t.patterns[magnitude][category] or { return none }
}

// has reports whether the magnitude has a pattern for the category.
fn (t CompactTable) has(magnitude i64, category string) bool {
	return category in t.patterns[magnitude]
}

// compact_pow10 returns 10^exp as an i64; exp is a small pattern digit count.
fn compact_pow10(exp int) i64 {
	mut out := i64(1)
	for _ in 0 .. exp {
		out *= 10
	}
	return out
}

// compact_exponent returns the decimal exponent of a compact magnitude: the CLDR
// operand e of the scaled number, so the magnitude 1000000 gives 6.
fn compact_exponent(magnitude i64) int {
	mut exponent := 0
	mut rest := magnitude
	for rest >= 10 {
		rest /= 10
		exponent++
	}
	return exponent
}

// compact_max_fd returns the fraction digits of one compact pattern. CLDR
// compact notation keeps at least two significant digits, so a pattern with a
// single integer placeholder gains one fraction digit.
fn compact_max_fd(zeros int, pattern_max_fd int) int {
	significant := if zeros < 2 { 2 } else { zeros }
	extra := significant - zeros
	if extra > pattern_max_fd {
		return extra
	}
	return pattern_max_fd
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

// relative formats a time offset as a relative phrase: a negative n is in the
// past, a positive one in the future, and zero uses the unit's "now" form. The
// plural category is chosen from the number as it is printed.
pub fn (l &Localizer) relative(n f64, unit RelativeUnit) string {
	return l.formatter().relative(n, unit)
}

// list joins items with the locale's conjunction: an and/or pair for two items
// and the locale's serial pattern for three or more. An empty list renders as
// an empty string and a single item as itself.
pub fn (l &Localizer) list(items []string, style ListStyle) string {
	return l.formatter().list(items, style)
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

// relative formats a time offset as a relative phrase.
fn (f &Formatter) relative(n f64, unit RelativeUnit) string {
	patterns := f.relative_patterns(unit)
	if n == 0 && patterns.now != '' {
		return patterns.now
	}
	format := f.decimal_format()
	abs := math.abs(n)
	digits := format_number(abs, format, format.pattern.min_fd, format.pattern.max_fd)
	forms := if n < 0 { patterns.past } else { patterns.future }
	category := f.relative_category(abs, digits, format.decimal_sep)
	pattern := forms[category] or { forms['other'] or { default_relative_pattern(n < 0, unit) } }
	return pattern.replace('{0}', digits)
}

// list joins items with the locale's conjunction.
fn (f &Formatter) list(items []string, style ListStyle) string {
	if items.len == 0 {
		return ''
	}
	if items.len == 1 {
		return items[0]
	}
	patterns := f.list_patterns(style)
	if items.len == 2 {
		return format_list_pattern(patterns.pair(style), items)
	}
	last := items.len - 1
	many := patterns.many(style)
	separator := list_head_separator(many)
	mut head := items[0]
	for i in 1 .. last - 1 {
		head += separator + items[i]
	}
	return format_list_pattern(many, [head, items[last - 1], items[last]])
}

// list_patterns returns the locale's patterns for style, filling an empty
// pattern from the root data; a locale without list data uses the root data.
fn (f &Formatter) list_patterns(style ListStyle) ListPatterns {
	defaults := default_list_patterns()
	data := f.locale_data() or { return defaults }
	list := data.list
	return match style {
		.and {
			ListPatterns{
				and:      if list.and == '' { defaults.and } else { list.and }
				and_many: if list.and_many == '' { defaults.and_many } else { list.and_many }
			}
		}
		.or {
			ListPatterns{
				or:      if list.or == '' { defaults.or } else { list.or }
				or_many: if list.or_many == '' { defaults.or_many } else { list.or_many }
			}
		}
	}
}

// default_list_patterns is the CLDR root data: English forms with the Oxford
// comma, the same fallback the relative and date formatters use.
fn default_list_patterns() ListPatterns {
	return ListPatterns{
		and:      default_list_and
		and_many: default_list_and_many
		or:       default_list_or
		or_many:  default_list_or_many
	}
}

// pair returns the two-item pattern of style.
fn (p ListPatterns) pair(style ListStyle) string {
	return match style {
		.and { p.and }
		.or { p.or }
	}
}

// many returns the serial pattern of style; {0} is the joined head.
fn (p ListPatterns) many(style ListStyle) string {
	return match style {
		.and { p.and_many }
		.or { p.or_many }
	}
}

// list_head_separator returns the text between {0} and {1} in a serial pattern,
// which is the separator between the leading items.
fn list_head_separator(pattern string) string {
	open := pattern.index('{0}') or { return ', ' }
	rest := pattern[open + 3..]
	end := rest.index('{1}') or { return ', ' }
	return rest[..end]
}

// format_list_pattern substitutes {0}, {1}, ... in one pass, so braces inside an
// item are never read as placeholders.
fn format_list_pattern(pattern string, parts []string) string {
	mut out := ''
	mut i := 0
	for i < pattern.len {
		if pattern[i] == `{` && i + 2 < pattern.len && pattern[i + 2] == `}`
			&& pattern[i + 1] >= `0` && pattern[i + 1] <= `9` {
			index := int(pattern[i + 1] - `0`)
			if index < parts.len {
				out += parts[index]
				i += 3
				continue
			}
		}
		out += pattern[i..i + 1]
		i++
	}
	return out
}

// relative_patterns returns the locale's patterns for unit. A missing unit or a
// locale without relative data uses the root patterns, never a partial result.
fn (f &Formatter) relative_patterns(unit RelativeUnit) RelativePatterns {
	if data := f.locale_data() {
		return data.relative[unit.str()] or { default_relative_patterns(unit) }
	}
	return default_relative_patterns(unit)
}

// relative_category returns the plural category name of the number as printed,
// so a trimmed '1' selects "one" although the pattern allowed more digits.
fn (f &Formatter) relative_category(abs f64, digits string, decimal_sep string) string {
	// A non-finite or oversized value has no integer digits, so no rule to read.
	if math.is_nan(abs) || math.is_inf(abs, 0) || abs >= max_int_value {
		return 'other'
	}
	n := number.num_scaled(abs, visible_fraction_digits(digits, decimal_sep)) or {
		number.num(abs)
	}
	data := f.locale_data() or { return 'other' }
	return data.plural_rule(n, .cardinal).str()
}

// visible_fraction_digits counts the fraction digits of a formatted number,
// which is the scale its plural operands must use.
fn visible_fraction_digits(digits string, decimal_sep string) int {
	if decimal_sep == '' {
		return 0
	}
	dot := digits.last_index(decimal_sep) or { return 0 }
	return digits.len - dot - decimal_sep.len
}

// default_relative_pattern is the root form of one direction: English "other",
// the same fallback the date formatter uses for its names.
fn default_relative_pattern(past bool, unit RelativeUnit) string {
	if past {
		return '{0} ${unit.str()}s ago'
	}
	return 'in {0} ${unit.str()}s'
}

// default_relative_patterns is the root data for a unit. The root has no plural
// rule, so a locale without relative data always selects "other".
fn default_relative_patterns(unit RelativeUnit) RelativePatterns {
	return RelativePatterns{
		past:   {
			'other': default_relative_pattern(true, unit)
		}
		future: {
			'other': default_relative_pattern(false, unit)
		}
		now:    default_relative_now(unit)
	}
}

// default_relative_now is the CLDR root zero form of a unit.
fn default_relative_now(unit RelativeUnit) string {
	return match unit {
		.second, .minute, .hour { 'now' }
		.day { 'today' }
		.week { 'this week' }
		.month { 'this month' }
		.quarter { 'this quarter' }
		.year { 'this year' }
	}
}

// affix_number puts a formatted number between the pattern's affixes. The minus
// sign belongs before the whole pattern: CLDR writes -¤1.00 and -1.00 ¤, never
// ¤-1.00.
fn affix_number(prefix string, suffix string, digits string) string {
	if digits.starts_with('-') {
		return '-' + prefix + digits[1..] + suffix
	}
	return prefix + digits + suffix
}

// format_number is the shared body of number and number_scaled. The sign is
// dropped when the rounded value is zero, so a padded zero never prints as -0.
fn format_number(x f64, format DecimalFormat, min_fd int, max_fd int) string {
	if math.is_nan(x) || math.is_inf(x, 0) {
		return x.str()
	}
	max := clamp_fraction_digits(max_fd)
	// The trim loop never removes digits below max, so min_fd > max_fd needs no
	// special case; a negative minimum behaves like zero.
	min := clamp_fraction_digits(min_fd)
	negative := x < 0
	abs := math.abs(x)
	// A value this large has no exact integer digits and would saturate int.
	if abs >= max_int_value {
		return x.str()
	}
	n := number.num_scaled(abs, max) or { return x.str() }
	f := n.f()
	mut frac := strings.pad_left(f.str(), max, '0')
	for frac.len > min && frac.ends_with('0') {
		frac = frac[..frac.len - 1]
	}
	mut out := if negative && (n.i() != 0 || f != 0) { '-' } else { '' }
	out += group_digits(n.i().str(), format.pattern.group_size, format.pattern.secondary_group_size,
		format.group_sep, format.minimum_grouping_digits)
	if frac != '' {
		out += format.decimal_sep + frac
	}
	return out
}

// format_integer formats an integer with the locale's decimal grouping. It
// bypasses the f64 model on purpose: spellout takes an int, and above 2^53 an
// f64 round trip would print the wrong digits.
fn format_integer(n i64, format DecimalFormat) string {
	text := n.str()
	sign := if text.starts_with('-') { '-' } else { '' }
	digits := group_digits(text[sign.len..], format.pattern.group_size,
		format.pattern.secondary_group_size, format.group_sep, format.minimum_grouping_digits)
	return sign + digits
}

// clamp_fraction_digits keeps a caller-supplied digit count inside the f64
// exact range instead of failing the whole format call.
fn clamp_fraction_digits(count int) int {
	if count < 0 {
		return 0
	}
	if count > max_fraction_digits {
		return max_fraction_digits
	}
	return count
}

// currency_info returns the locale's data for an uppercase code; an unknown
// locale or code returns the zero value.
fn (f &Formatter) currency_info(code string) CurrencyInfo {
	if data := f.locale_data() {
		return data.currencies[code] or { CurrencyInfo{} }
	}
	return CurrencyInfo{}
}

// currency_info_for returns the currency data of a code as written: the lookup
// is case-insensitive, and an unknown or incomplete entry degrades to the
// uppercase code as the symbol with two fraction digits, so a missing currency
// never prints a bare number.
fn (f &Formatter) currency_info_for(code string) CurrencyInfo {
	// The generated data is keyed by uppercase code, which is also how callers
	// usually spell it, so the direct lookup skips the uppercase allocation.
	info := f.currency_info(code)
	if info.symbol != '' {
		return info
	}
	uppercase := code.to_upper_ascii()
	if uppercase != code {
		upper_info := f.currency_info(uppercase)
		if upper_info.symbol != '' {
			return upper_info
		}
	}
	return CurrencyInfo{
		symbol:          uppercase
		fraction_digits: default_currency_fraction_digits
	}
}

// number_format returns the number data of the formatter's locale; a locale
// without data formats with the root defaults.
fn (f &Formatter) number_format() NumberFormat {
	if data := f.locale_data() {
		return data.number
	}
	return NumberFormat{}
}

// decimal_format reads the number pattern and separators of the formatter's
// locale. Every missing or unparsable piece falls back to the root locale, so
// formatting degrades instead of failing.
fn (f &Formatter) decimal_format() DecimalFormat {
	if formats := f.formats {
		return formats.decimal
	}
	return decimal_format_of(f.number_format())
}

// percent_pattern returns the parsed percent affix pattern of the formatter's
// locale, falling back to the root one.
fn (f &Formatter) percent_pattern() AffixPattern {
	if formats := f.formats {
		return formats.percent
	}
	return affix_pattern_of(f.number_format().percent, '%', default_percent_pattern)
}

// currency_pattern returns the parsed currency affix pattern of the formatter's
// locale, falling back to the root one.
fn (f &Formatter) currency_pattern() AffixPattern {
	if formats := f.formats {
		return formats.currency
	}
	return affix_pattern_of(f.number_format().currency, '¤', default_currency_pattern)
}

// build_locale_formats parses every pattern the formatter reads. A missing or
// unparsable pattern falls back to the root one, the same degradation a locale
// without data gets.
fn build_locale_formats(data ?&LocaleData) &LocaleFormats {
	mut dates := [4]DateFormat{}
	for style in [DateStyle.short, .medium, .long, .full] {
		dates[int(style)] = date_format_of(data, style)
	}
	number_format := number_format_of(data)
	return &LocaleFormats{
		data:          data
		decimal:       decimal_format_of(number_format)
		percent:       affix_pattern_of(number_format.percent, '%', default_percent_pattern)
		currency:      affix_pattern_of(number_format.currency, '¤', default_currency_pattern)
		dates:         dates
		compact_short: compact_table_of(data, .short)
		compact_long:  compact_table_of(data, .long)
	}
}

// locale_formats_get returns the parsed patterns stored for tag, which must
// already be normalized; a locale without data is not an error.
fn locale_formats_get(formats map[string]&LocaleFormats, tag string) ?&LocaleFormats {
	f := formats[tag] or { return none }
	return f
}

// locale_formats_map parses the patterns of every locale in tags that has data,
// so a bundle parses a locale once instead of on every formatting call. Only
// tags with resources are reachable through a Localizer, so the rest are left
// out and their formatting parses on demand.
fn locale_formats_map(data map[string]&LocaleData, tags []string) map[string]&LocaleFormats {
	mut formats := map[string]&LocaleFormats{}
	for tag in tags {
		if d := locale_data_get(data, tag) {
			formats[tag] = build_locale_formats(d)
		}
	}
	return formats
}

// number_format_of returns the number data of a locale; a locale without data
// formats with the root defaults.
fn number_format_of(data ?&LocaleData) NumberFormat {
	d := data or { return NumberFormat{} }
	return d.number
}

// decimal_format_of parses one locale's decimal pattern and separators.
fn decimal_format_of(format NumberFormat) DecimalFormat {
	pattern := if format.decimal == '' { default_decimal_pattern } else { format.decimal }
	parsed := parse_decimal_pattern(pattern) or {
		parse_decimal_pattern(default_decimal_pattern) or { DecimalPattern{} }
	}
	group_sep := if format.group_sep == '' { default_group_sep } else { format.group_sep }
	decimal_sep := if format.decimal_sep == '' { default_decimal_sep } else { format.decimal_sep }
	return DecimalFormat{
		group_sep:               group_sep
		decimal_sep:             decimal_sep
		pattern:                 parsed
		minimum_grouping_digits: format.minimum_grouping_digits
	}
}

// affix_pattern_of parses a locale affix pattern, falling back to the root one
// when the locale has none or it is unparsable.
fn affix_pattern_of(pattern string, placeholder string, fallback string) AffixPattern {
	return parse_affix_pattern(pattern, placeholder) or {
		parse_affix_pattern(fallback, placeholder) or { AffixPattern{} }
	}
}

// compact_table_of parses every pattern of one compact style. A locale without
// compact data gets an empty table, which formats like the root locale.
fn compact_table_of(data ?&LocaleData, style CompactStyle) CompactTable {
	d := data or { return CompactTable{} }
	raw := if style == .short { d.compact.short } else { d.compact.long }
	mut magnitudes := raw.keys()
	magnitudes.sort()
	mut patterns := map[i64]map[string]CompactPattern{}
	for magnitude, categories in raw {
		mut parsed := map[string]CompactPattern{}
		for category, pattern in categories {
			parsed[category] = parse_compact_pattern(pattern) or {
				CompactPattern{
					broken: true
				}
			}
		}
		patterns[magnitude] = parsed
	}
	return CompactTable{
		magnitudes: magnitudes
		patterns:   patterns
	}
}

// parse_compact_pattern splits one CLDR compact pattern into its affixes and
// digit shape. A pattern with no digit placeholder is a literal count-1 form.
// The apostrophes CLDR uses to quote literals are removed.
fn parse_compact_pattern(pattern string) ?CompactPattern {
	mut start := -1
	mut end := -1
	for i in 0 .. pattern.len {
		c := pattern[i]
		if c == `0` || c == `#` {
			if start < 0 {
				start = i
			}
			end = i + 1
		}
	}
	if start < 0 {
		literal := unquote_compact_literal(pattern)
		if literal == '' {
			return none
		}
		return CompactPattern{
			prefix:       literal
			literal_only: true
		}
	}
	digits := pattern[start..end]
	dot := digits.index_u8(`.`)
	int_part := if dot >= 0 { digits[..dot] } else { digits }
	zeros := pattern_digit_count(int_part)
	if zeros == 0 {
		return none
	}
	parsed := parse_decimal_pattern(digits) or { return none }
	prefix := unquote_compact_literal(pattern[..start])
	suffix := unquote_compact_literal(pattern[end..])
	return CompactPattern{
		prefix:   prefix
		suffix:   suffix
		zeros:    zeros
		min_fd:   parsed.min_fd
		max_fd:   parsed.max_fd
		identity: prefix == '' && suffix == ''
	}
}

// unquote_compact_literal removes the CLDR apostrophe quoting: a quoted run is
// literal text, and a doubled apostrophe is one literal apostrophe.
fn unquote_compact_literal(text string) string {
	if !text.contains("'") {
		return text
	}
	mut out := strings.Builder{}
	runes := text.runes()
	mut i := 0
	for i < runes.len {
		if runes[i] == `'` {
			if i + 1 < runes.len && runes[i + 1] == `'` {
				out.write_rune(`'`)
				i += 2
				continue
			}
			i++
			continue
		}
		out.write_rune(runes[i])
		i++
	}
	return out.str()
}

// parse_decimal_pattern reads the positive subpattern of a CLDR decimal
// pattern: the grouping size is the digits after the last comma, the minimum
// fraction digits are the zeros after the decimal point and the maximum is
// every placeholder there. A pattern without an integer placeholder is not a
// number pattern.
fn parse_decimal_pattern(pattern string) ?DecimalPattern {
	positive := pattern.all_before(';')
	dot := positive.index_u8(`.`)
	int_part := if dot >= 0 { positive[..dot] } else { positive }
	mut int_digits := 0
	for i in 0 .. int_part.len {
		c := int_part[i]
		if c == `0` || c == `#` {
			int_digits++
		}
	}
	if int_digits == 0 {
		return none
	}
	mut min_fd := 0
	mut max_fd := 0
	if dot >= 0 {
		frac := positive[dot + 1..]
		for i in 0 .. frac.len {
			match frac[i] {
				`0` {
					min_fd++
					max_fd++
				}
				`#` {
					max_fd++
				}
				else {}
			}
		}
	}
	mut group_size := 0
	mut secondary_group_size := 0
	mut commas := []int{}
	for i in 0 .. int_part.len {
		if int_part[i] == `,` {
			commas << i
		}
	}
	if commas.len > 0 {
		last := commas.last()
		group_size = pattern_digit_count(int_part[last + 1..])
		if commas.len > 1 {
			previous := commas[commas.len - 2]
			secondary_group_size = pattern_digit_count(int_part[previous + 1..last])
		}
	}
	if min_fd > max_fraction_digits {
		min_fd = max_fraction_digits
	}
	if max_fd > max_fraction_digits {
		max_fd = max_fraction_digits
	}
	return DecimalPattern{
		group_size:           group_size
		secondary_group_size: secondary_group_size
		min_fd:               min_fd
		max_fd:               max_fd
	}
}

// pattern_digit_count counts the `0` and `#` placeholders in one pattern part.
fn pattern_digit_count(text string) int {
	mut count := 0
	for i in 0 .. text.len {
		c := text[i]
		if c == `0` || c == `#` {
			count++
		}
	}
	return count
}

// parse_affix_pattern splits a CLDR pattern into the literal text around the
// number and the digit pattern. A pattern without the placeholder or without a
// digit placeholder is not a pattern of that kind and returns none.
fn parse_affix_pattern(pattern string, placeholder string) ?AffixPattern {
	positive := pattern.all_before(';')
	if !positive.contains(placeholder) {
		return none
	}
	mut start := -1
	mut end := -1
	for i in 0 .. positive.len {
		c := positive[i]
		if c == `#` || c == `0` {
			if start < 0 {
				start = i
			}
			end = i + 1
		}
	}
	if start < 0 {
		return none
	}
	digits := parse_decimal_pattern(positive) or { return none }
	return AffixPattern{
		prefix: positive[..start]
		suffix: positive[end..]
		digits: digits
	}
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
		date_pattern := d.date_patterns[key] or { default_date_pattern(style) }
		time_pattern := d.time_patterns[key] or { default_time_pattern(style) }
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
// field runs, supporting y, M, L, d, E, H, h, m, s and a; any other letter is
// literal text. Text between single quotes is literal, and '' is one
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

// is_date_field reports whether the pattern letter is in the v1 subset.
fn is_date_field(c rune) bool {
	return match c {
		`y`, `M`, `L`, `d`, `E`, `H`, `h`, `m`, `s`, `a` { true }
		else { false }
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

// group_digits inserts sep from the right: the first group has size digits,
// every group to its left secondary_size. A size of zero, or fewer digits than
// the first group plus min_grouping, is returned unchanged.
fn group_digits(digits string, size int, secondary_size int, sep string, min_grouping int) string {
	if size <= 0 || digits.len < size + min_grouping {
		return digits
	}
	step := if secondary_size > 0 { secondary_size } else { size }
	left := digits.len - size
	if left <= 0 {
		return digits
	}
	left_groups := (left + step - 1) / step
	first := left - (left_groups - 1) * step
	// With one or two leading groups, concatenation is a single allocation and
	// beats the builder; longer numbers are rare enough to share the loop below.
	if left_groups == 1 {
		return digits[..first] + sep + digits[first..]
	}
	if left_groups == 2 {
		mid := first + step
		return digits[..first] + sep + digits[first..mid] + sep + digits[mid..]
	}
	mut out := strings.Builder{}
	out.ensure_cap(digits.len + left_groups * sep.len)
	mut start := 0
	for group in 0 .. left_groups {
		width := if group == 0 { first } else { step }
		if group > 0 {
			out.write_string(sep)
		}
		out.write_string(digits[start..start + width])
		start += width
	}
	out.write_string(sep)
	out.write_string(digits[start..])
	return out.str()
}
