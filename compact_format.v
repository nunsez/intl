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
// 1,2 тыс. Values below the smallest magnitude use compact rounding, and a value
// beyond the largest pattern keeps that pattern and grows its digits. A locale
// without compact data uses the standard decimal pattern.
pub fn (l &Localizer) compact(x f64, style CompactStyle) string {
	return l.formatter().format_number_options(x, NumberOptions{
		notation:      .compact
		compact_style: style
	})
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

// CompactDigits is the unsigned digit text of a compact number and the literal
// text its CLDR pattern puts around it.
struct CompactDigits {
	prefix   string
	suffix   string
	digits   string
	negative bool
}

// format_compact_options formats x with compact notation and the style and
// options of opts. Compact owns the digits and the compact affixes; the style
// contributes the outer affixes. A locale without compact data falls back to the
// standard style format.
fn (f &Formatter) format_compact_options(x f64, opts NumberOptions) string {
	if math.is_nan(x) || math.is_inf(x, 0) {
		return x.str()
	}
	fallback := NumberOptions{
		...opts
		notation: .standard
	}
	style := f.style_format(x, opts)
	data := f.locale_data() or { return f.format_number_options(x, fallback) }
	formats := f.formats or { return f.format_number_options(x, fallback) }
	table := if opts.compact_style == .short { formats.compact_short } else { formats.compact_long }
	if table.magnitudes.len == 0 {
		return f.format_number_options(x, fallback)
	}
	compact := f.compact_digits(style.value, opts, data, table) or {
		return f.format_number_options(x, fallback)
	}
	base := f.decimal_format()
	zero := opts.sign_display == .except_zero && compact.digits != ''
		&& formatted_zero(compact.digits, base.group_sep, base.decimal_sep)
	use_negative, show_plus := sign_plan(compact.negative, zero, opts.sign_display)
	prefix := if use_negative { style.negative_prefix } else { style.prefix }
	suffix := if use_negative { style.negative_suffix } else { style.suffix }
	mut out := prefix + compact.prefix + compact.digits + compact.suffix + suffix
	if show_plus {
		out = '+' + out
	}
	return out
}

// compact_digits selects the magnitude and plural category of value and returns
// the unsigned digits. A value below the smallest magnitude still uses compact
// rounding and is promoted when it rounds up to the smallest magnitude.
fn (f &Formatter) compact_digits(value f64, opts NumberOptions, data &LocaleData,
	table CompactTable) ?CompactDigits {
	abs := math.abs(value)
	negative := value < 0
	if abs == 0 {
		return CompactDigits{ digits: '0' }
	}
	mut magnitude := i64(0)
	if found := table.magnitude(abs) {
		magnitude = found
	} else {
		rounded, min_fd, max_fd := compact_round(abs, opts, 0, compact_below_max_fd(abs))
		if rounded >= f64(table.magnitudes[0]) {
			magnitude = table.magnitudes[0]
		} else {
			digits := compact_digits_text(rounded, min_fd, max_fd, opts.grouping, f.decimal_format())
			return CompactDigits{
				digits:   digits
				negative: negative
			}
		}
	}
	for {
		other := table.pattern(magnitude, 'other') or { return none }
		if other.broken || other.literal_only || other.identity {
			return none
		}
		divisor := magnitude / compact_pow10(other.zeros - 1)
		raw := abs / f64(divisor)
		rounded, _, max_fd := compact_round(raw, opts, other.min_fd,
			compact_max_fd(other.zeros, other.max_fd))
		if rounded >= f64(compact_pow10(other.zeros)) {
			if next := table.next(magnitude) {
				magnitude = next
				continue
			}
			// The largest magnitude keeps its pattern and lets the digits grow,
			// so 1e15 with a T pattern prints 1000T instead of falling back.
		}
		visible := compact_visible_scale_of(rounded, max_fd) or { return none }
		n := number.num_scaled(rounded, visible, exponent: compact_exponent(magnitude)) or {
			return none
		}
		mut category := data.plural_rule(n, .cardinal).str()
		if abs == f64(magnitude) && table.has(magnitude, '1') {
			category = '1'
		}
		chosen := table.pattern(magnitude, category) or { other }
		if chosen.broken || chosen.identity {
			return none
		}
		if chosen.literal_only {
			return CompactDigits{
				prefix:   chosen.prefix
				suffix:   chosen.suffix
				negative: negative
			}
		}
		chosen_rounded, min_fd, chosen_max_fd := compact_round(raw, opts, chosen.min_fd,
			compact_max_fd(chosen.zeros, chosen.max_fd))
		digits := compact_digits_text(chosen_rounded, min_fd, chosen_max_fd, opts.grouping,
			f.decimal_format())
		return CompactDigits{
			prefix:   chosen.prefix
			suffix:   chosen.suffix
			digits:   digits
			negative: negative
		}
	}
	return none
}

// compact_round rounds one compact operand. Explicit significant digits win
// over explicit fraction digits, which win over the compact pattern's bounds.
// The fraction mode defaults to at most three digits, as CLDR compact does when
// a fraction option is present.
fn compact_round(raw f64, opts NumberOptions, default_min int, default_max int) (f64, int, int) {
	if opts.min_sig >= 0 || opts.max_sig >= 0 {
		return significant_bounds(raw, opts.min_sig, opts.max_sig)
	}
	mut min_fd := default_min
	mut max_fd := default_max
	if opts.min_fd >= 0 || opts.max_fd >= 0 {
		min_fd = if opts.min_fd >= 0 { opts.min_fd } else { 0 }
		max_fd = if opts.max_fd >= 0 { opts.max_fd } else { 3 }
	}
	if max_fd < min_fd {
		max_fd = min_fd
	}
	rounded, _ := compact_rounded(raw, max_fd)
	return rounded, min_fd, max_fd
}

// compact_rounded rounds raw to max_fd digits and returns the value together
// with its visible fraction digits.
fn compact_rounded(raw f64, max_fd int) (f64, int) {
	n := number.num_scaled(raw, max_fd) or { return raw, max_fd }
	visible := compact_visible_scale(n, max_fd)
	return f64(n.i()) + f64(n.t()) / math.pow10(visible), visible
}

// compact_visible_scale_of returns the fraction digits of a rounded compact
// operand, which the plural rule reads.
fn compact_visible_scale_of(value f64, max_fd int) ?int {
	n := number.num_scaled(value, max_fd) or { return none }
	return compact_visible_scale(n, max_fd)
}

// compact_digits_text formats the unsigned compact digits with the locale's
// separators and the given bounds.
fn compact_digits_text(value f64, min_fd int, max_fd int, grouping bool, base DecimalFormat) string {
	return format_number(value, DecimalFormat{
		group_sep:               base.group_sep
		decimal_sep:             base.decimal_sep
		pattern:                 DecimalPattern{
			group_size:           base.pattern.group_size
			secondary_group_size: base.pattern.secondary_group_size
			min_fd:               min_fd
			max_fd:               max_fd
		}
		minimum_grouping_digits: if base.minimum_grouping_digits > 2 {
			base.minimum_grouping_digits
		} else {
			2
		}
		grouping:                grouping
	}, min_fd, max_fd)
}

// compact_below_max_fd is the default maximum fraction digits below the
// smallest magnitude: two significant digits, but never round left of the
// decimal point.
fn compact_below_max_fd(abs f64) int {
	e := decimal_exponent(abs)
	return if 1 - e > 0 { 1 - e } else { 0 }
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
