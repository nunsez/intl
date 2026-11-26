module intl

import math
import number
import strings

// default_decimal_pattern is the CLDR root decimal pattern. A locale without
// number data formats like the root locale instead of failing.
const default_decimal_pattern = '#,##0.###'
const default_group_sep = ','
const default_decimal_sep = '.'

// max_fraction_digits is the largest fraction digit count a Number can carry;
// beyond it f64 digits stop being exact, so a longer pattern is clamped.
const max_fraction_digits = 15

// max_int_value is 2^63 as f64: above it the integer part does not fit an int,
// and the value is printed with its own notation instead.
const max_int_value = 9223372036854775808.0

// DecimalPattern is the part of a CLDR decimal pattern the formatter reads.
struct DecimalPattern {
	group_size int // digits per group, 0 = no grouping
	min_fd     int
	max_fd     int
}

// DecimalFormat is everything the decimal formatter needs from LocaleData.
struct DecimalFormat {
	group_sep   string
	decimal_sep string
	pattern     DecimalPattern
}

// number formats x with the locale's decimal pattern: grouping, the locale's
// decimal separator and the fraction digits the pattern asks for. The visible
// scale of a Number is not used; non-finite values are printed as they are.
pub fn (l &Localizer) number(x f64) string {
	format := l.decimal_format()
	return format_number(x, format, format.pattern.min_fd, format.pattern.max_fd)
}

// number_scaled formats x with an explicit fraction digit range: at least
// min_fd and at most max_fd digits, rounded half away from zero. Grouping and
// the decimal separator still come from the locale. A range outside 0..15 is
// clamped, and a minimum above the maximum prints max_fd digits.
pub fn (l &Localizer) number_scaled(x f64, min_fd int, max_fd int) string {
	return format_number(x, l.decimal_format(), min_fd, max_fd)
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
	out += group_digits(n.i().str(), format.pattern.group_size, format.group_sep)
	if frac != '' {
		out += format.decimal_sep + frac
	}
	return out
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

// DecimalFormat reads the number pattern and separators of the localizer's
// locale. Every missing or unparsable piece falls back to the root locale, so
// formatting degrades instead of failing.
fn (l &Localizer) decimal_format() DecimalFormat {
	mut f := NumberFormat{}
	if data := locale_data_get(l.bundle.locale_data, l.locale) {
		f = data.number
	}
	pattern := if f.decimal == '' { default_decimal_pattern } else { f.decimal }
	parsed := parse_decimal_pattern(pattern) or {
		parse_decimal_pattern(default_decimal_pattern) or { DecimalPattern{} }
	}
	return DecimalFormat{
		group_sep:   if f.group_sep == '' { default_group_sep } else { f.group_sep }
		decimal_sep: if f.decimal_sep == '' { default_decimal_sep } else { f.decimal_sep }
		pattern:     parsed
	}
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
	for c in int_part.bytes() {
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
		for c in positive[dot + 1..].bytes() {
			match c {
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
	comma := int_part.last_index_u8(`,`)
	if comma >= 0 {
		for c in int_part[comma + 1..].bytes() {
			if c == `0` || c == `#` {
				group_size++
			}
		}
	}
	if min_fd > max_fraction_digits {
		min_fd = max_fraction_digits
	}
	if max_fd > max_fraction_digits {
		max_fd = max_fraction_digits
	}
	return DecimalPattern{
		group_size: group_size
		min_fd:     min_fd
		max_fd:     max_fd
	}
}

// group_digits inserts sep every size digits from the right. A size of zero or
// a number that fits one group is returned unchanged.
fn group_digits(digits string, size int, sep string) string {
	if size <= 0 || digits.len <= size {
		return digits
	}
	mut out := strings.Builder{}
	mut first := digits.len % size
	if first == 0 {
		first = size
	}
	out.write_string(digits[..first])
	mut pos := first
	for pos < digits.len {
		out.write_string(sep)
		out.write_string(digits[pos..pos + size])
		pos += size
	}
	return out.str()
}
