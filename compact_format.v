module intl

import math
import number
import strings

// max_compact_zeros is the largest integer digit run a compact pattern may
// carry. The divisor is 10^(zeros-1) and the overflow check 10^zeros, so a
// longer run would overflow i64 and then divide by zero.
const max_compact_zeros = 18

// CompactStyle selects the CLDR short or long compact notation.
pub enum CompactStyle {
	short
	long
}

// CompactTable is one compact style of a locale: every pattern parsed once and
// the magnitudes ascending, so a magnitude lookup is a binary search.
struct CompactTable {
	magnitudes []i64
	patterns   map[i64]map[string]CompactPattern
}

// compact formats x with the locale's compact notation, such as 1.2K or
// 1,2 тыс. Values below the smallest magnitude, and locales without compact
// data, use the decimal pattern.
pub fn (l &Localizer) compact(x f64, style CompactStyle) string {
	return l.formatter().compact(x, style)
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
	if zeros == 0 || zeros > max_compact_zeros {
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
