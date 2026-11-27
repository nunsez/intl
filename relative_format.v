module intl

import math
import number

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

// relative formats a time offset as a relative phrase: a negative n is in the
// past, a positive one in the future, and zero uses the unit's "now" form. The
// plural category is chosen from the number as it is printed.
pub fn (l &Localizer) relative(n f64, unit RelativeUnit) string {
	return l.formatter().relative(n, unit)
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
	if math.is_nan(abs) || math.is_inf(abs, 0) || abs >= number.max_abs_value {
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
