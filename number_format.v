module intl

import math
import number
import strings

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

// max_currency_fraction_digits bounds an explicit Money.scale. CLDR carries no
// currency with more than four fraction digits, and the bound keeps a bad
// literal from allocating an arbitrary number of zeros.
const max_currency_fraction_digits = 4

// default_percent_pattern is the CLDR root percent pattern. A locale without a
// percent pattern formats like the root locale instead of failing.
const default_percent_pattern = '#,##0%'

// DecimalPattern is the part of a CLDR decimal pattern the formatter reads.
struct DecimalPattern {
	group_size           int // digits in the rightmost group, 0 = no grouping
	secondary_group_size int // digits in the groups to its left, 0 = same as group_size
	min_fd               int
	max_fd               int
}

// AffixPattern is a CLDR pattern split around the number: the literal text
// before and after it and the digit pattern itself. The placeholder marks where
// the symbol goes (¤ for currency, % for percent). The negative affixes come
// from the pattern's second subpattern, or from a minus before the prefix when
// the pattern has none.
struct AffixPattern {
	prefix          string
	suffix          string
	negative_prefix string
	negative_suffix string
	digits          DecimalPattern
}

// DecimalFormat is everything the decimal formatter needs from LocaleData.
struct DecimalFormat {
	group_sep               string
	decimal_sep             string
	prefix                  string
	suffix                  string
	negative_prefix         string
	negative_suffix         string
	pattern                 DecimalPattern
	minimum_grouping_digits int
	grouping                bool = true
}

// StyleFormat is one number style resolved to its value, digit pattern and
// affixes. Percent has already scaled the value by 100.
struct StyleFormat {
	value           f64
	pattern         DecimalPattern
	prefix          string
	suffix          string
	negative_prefix string
	negative_suffix string
	min_fd          int
	max_fd          int
}

// PatternAffixes is one CLDR pattern split into its positive and negative
// literal text. The digit parts are not kept: the negative subpattern only
// contributes affixes.
struct PatternAffixes {
	prefix          string
	suffix          string
	negative_prefix string
	negative_suffix string
}

// NumberStyle selects the CLDR pattern a number is formatted with.
pub enum NumberStyle {
	decimal
	currency
	percent
}

// Notation selects the standard or compact number notation.
pub enum Notation {
	standard
	compact
}

// SignDisplay selects when a sign is printed before a formatted number.
// `negative` is accepted for Intl compatibility but behaves like `auto`: the
// formatter never prints a negative zero, so the two differ only in a case this
// library does not produce.
pub enum SignDisplay {
	auto
	never
	always
	except_zero
	negative
}

// CurrencyDisplay selects how the currency is named: its symbol or its ISO code.
pub enum CurrencyDisplay {
	symbol
	code
}

// NumberOptions is one number formatting request: the pattern style, currency
// and notation, the fraction and significant digit bounds, the grouping switch,
// the sign display and the visible scale of a Number argument. A negative bound
// or scale is unset, so the style's own value applies.
@[params]
pub struct NumberOptions {
pub mut:
	// style selects the CLDR pattern: decimal, currency or percent.
	style NumberStyle
	// currency is the ISO 4217 code a currency style formats.
	currency string
	// min_fd and max_fd bound the visible fraction digits; a negative value
	// keeps the pattern's own bound.
	min_fd int = -1
	max_fd int = -1
	// scale is the visible fraction digit count of the value; a negative value
	// keeps the value's own scale.
	scale int = -1
	// grouping enables digit grouping; the zero value of the field is true.
	grouping bool = true
	// min_sig and max_sig bound the significant digits; a negative value leaves
	// them unset. They override the fraction bounds.
	min_sig int = -1
	max_sig int = -1
	// sign_display selects when a sign is printed.
	sign_display SignDisplay = .auto
	// currency_display selects the currency symbol or its ISO code.
	currency_display CurrencyDisplay = .symbol
	// notation selects the standard or the compact notation.
	notation Notation = .standard
	// compact_style selects the short or the long compact form.
	compact_style CompactStyle = .short
}

// number formats x with the locale's decimal pattern: grouping, the locale's
// decimal separator and the fraction digits the pattern asks for. The visible
// scale of a Number is not used; non-finite values are printed as they are.
pub fn (l &Localizer) number(x f64) string {
	return l.number_with(x)
}

// number_with formats x with the given options. It is the general number
// formatter; number, currency, percent and compact are the common shorthands.
pub fn (l &Localizer) number_with(x f64, opts NumberOptions) string {
	return l.formatter().format_number_options(x, opts)
}

// currency formats a money amount with the locale's currency pattern: the
// symbol and the fraction digits come from the currency data, the position from
// the pattern. An unknown code prints as its uppercase code with two digits.
// The amount is exact: the integer minor units are never converted through an
// f64.
pub fn (l &Localizer) currency(m Money) string {
	return l.formatter().format_money(m)
}

// format_money formats integer minor units with the currency pattern. The
// fraction digit count is Money.scale when set, otherwise the locale's currency
// data, otherwise two.
fn (f &Formatter) format_money(m Money) string {
	opts := NumberOptions{
		style:    .currency
		currency: m.code
	}
	style := f.style_format(0, opts)
	base := f.decimal_format()
	mut scale := if m.scale >= 0 { m.scale } else { style.min_fd }
	scale = clamp_currency_scale(scale)
	digits := format_minor(m.minor, scale, DecimalFormat{
		group_sep:               base.group_sep
		decimal_sep:             base.decimal_sep
		pattern:                 style.pattern
		minimum_grouping_digits: base.minimum_grouping_digits
	})
	negative := digits.starts_with('-')
	unsigned := if negative { digits[1..] } else { digits }
	if negative {
		return affix_number(style.negative_prefix, style.negative_suffix, unsigned)
	}
	return affix_number(style.prefix, style.suffix, unsigned)
}

// clamp_currency_scale keeps an explicit fraction digit count inside the range
// currency data uses.
fn clamp_currency_scale(scale int) int {
	if scale < 0 {
		return default_currency_fraction_digits
	}
	if scale > max_currency_fraction_digits {
		return max_currency_fraction_digits
	}
	return scale
}

// format_minor formats an integer amount of minor units with exactly scale
// fraction digits. The digits are grouped from the integer part, so the
// grouping never depends on the fraction. No f64 is involved, so the value is
// exact for the whole i64 range.
fn format_minor(minor i64, scale int, format DecimalFormat) string {
	text := minor.str()
	negative := text.starts_with('-')
	digits := if negative { text[1..] } else { text }
	mut int_part := digits
	mut frac := ''
	if scale > 0 {
		padded := strings.pad_left(digits, scale + 1, '0')
		int_part = padded[..padded.len - scale]
		frac = padded[padded.len - scale..]
	}
	mut out := if negative { '-' } else { '' }
	if format.grouping {
		out += group_digits(int_part, format.pattern.group_size, format.pattern.secondary_group_size,
			format.group_sep, format.minimum_grouping_digits)
	} else {
		out += int_part
	}
	if scale > 0 {
		out += format.decimal_sep + frac
	}
	return out
}

// percent formats a fraction with the locale's percent pattern: x is
// multiplied by 100, and the % position, grouping and fraction digits come from
// the pattern. A locale without a percent pattern uses the root one.
pub fn (l &Localizer) percent(x f64) string {
	return l.formatter().format_number_options(x, NumberOptions{
		style: .percent
	})
}

// format_number_options is the single number formatting path. The style picks
// the CLDR pattern and, for currency, the symbol and its digit count. A Number's
// visible scale raises the pattern's fraction range, and an explicit bound
// overrides it, so the printed digits stay the digits its plural operands see.
// Percent prints the value times 100, so the two digits it moves into the
// integer part are no longer fraction digits.
fn (f &Formatter) format_number_options(x f64, opts NumberOptions) string {
	if opts.notation == .compact {
		return f.format_compact_options(x, opts)
	}
	base := f.decimal_format()
	style := f.style_format(x, opts)
	mut value := style.value
	pattern := style.pattern
	prefix := style.prefix
	suffix := style.suffix
	negative_prefix := style.negative_prefix
	negative_suffix := style.negative_suffix
	mut min_fd := style.min_fd
	mut max_fd := style.max_fd
	if opts.scale >= 0 {
		mut scale := opts.scale
		if opts.style == .percent {
			scale = if scale > 2 { scale - 2 } else { 0 }
		}
		if scale > min_fd {
			min_fd = scale
		}
		if scale > max_fd {
			max_fd = scale
		}
	}
	if opts.min_fd >= 0 {
		min_fd = opts.min_fd
	}
	if opts.max_fd >= 0 {
		max_fd = opts.max_fd
		// An explicit maximum wins over a minimum the value's scale raised; a
		// caller asking for one visible digit should not get the scale's two.
		if opts.min_fd < 0 && min_fd > max_fd {
			min_fd = max_fd
		}
	}
	if opts.min_sig >= 0 || opts.max_sig >= 0 {
		value, min_fd, max_fd = significant_bounds(value, opts.min_sig, opts.max_sig)
	}
	// A maximum below the minimum is raised to the minimum, so the caller never
	// silently loses the minimum it asked for.
	if max_fd < min_fd {
		max_fd = min_fd
	}
	digits := format_number(value, DecimalFormat{
		group_sep:               base.group_sep
		decimal_sep:             base.decimal_sep
		pattern:                 pattern
		minimum_grouping_digits: base.minimum_grouping_digits
		grouping:                opts.grouping
	}, min_fd, max_fd)
	negative := digits.starts_with('-')
	unsigned := if negative { digits[1..] } else { digits }
	zero := opts.sign_display == .except_zero && formatted_zero(unsigned, base.group_sep, base.decimal_sep)
	use_negative, show_plus := sign_plan(negative, zero, opts.sign_display)
	mut out := if use_negative {
		affix_number(negative_prefix, negative_suffix, unsigned)
	} else {
		affix_number(prefix, suffix, unsigned)
	}
	if show_plus && !math.is_nan(value) && !math.is_inf(value, 0) {
		out = '+' + out
	}
	return out
}

// sign_plan decides whether a formatted number uses its negative affixes and
// whether a plus sign is printed.
fn sign_plan(negative bool, zero bool, sign_display SignDisplay) (bool, bool) {
	use_negative := negative && sign_display != .never
	show_plus := !negative
		&& (sign_display == .always || (sign_display == .except_zero && !zero))
	return use_negative, show_plus
}

// formatted_zero reports whether the digits of a formatted number are all
// zeros, ignoring the separators. It decides the sign of a value that rounded
// to zero, which the original f64 no longer tells.
fn formatted_zero(digits string, group_sep string, decimal_sep string) bool {
	mut text := digits
	if group_sep != '' {
		text = text.replace(group_sep, '')
	}
	if decimal_sep != '' {
		text = text.replace(decimal_sep, '')
	}
	for c in text {
		if c != `0` {
			return false
		}
	}
	return true
}

// format_number is the shared body of the decimal formatter. The sign is
// dropped when the rounded value is zero, so a padded zero never prints as -0.
// It groups through group_digits like format_integer, so wherever both paths
// are exact they must print the same digits. A maximum below the minimum is
// raised to the minimum, keeping the requested minimum.
fn format_number(x f64, format DecimalFormat, min_fd int, max_fd int) string {
	if math.is_nan(x) || math.is_inf(x, 0) {
		return x.str()
	}
	mut max := clamp_fraction_digits(max_fd)
	mut min := clamp_fraction_digits(min_fd)
	if max < min {
		max = min
	}
	negative := x < 0
	abs := math.abs(x)
	// A value this large has no exact integer digits and would saturate int.
	if abs >= number.max_abs_value {
		return x.str()
	}
	n := number.num_scaled(abs, max) or { return x.str() }
	f := n.f()
	i := n.i()
	mut frac := strings.pad_left(f.str(), max, '0')
	for frac.len > min && frac.ends_with('0') {
		frac = frac[..frac.len - 1]
	}
	mut out := if negative && (i != 0 || f != 0) { '-' } else { '' }
	int_text := i.str()
	if format.grouping {
		out += group_digits(int_text, format.pattern.group_size, format.pattern.secondary_group_size,
			format.group_sep, format.minimum_grouping_digits)
	} else {
		out += int_text
	}
	if frac != '' {
		out += format.decimal_sep + frac
	}
	return out
}

// significant_bounds converts significant-digit bounds into fraction bounds.
// When the maximum significant digit falls left of the decimal point, the value
// is rounded to that power of ten first. A negative option is unset.
fn significant_bounds(x f64, min_sig_opt int, max_sig_opt int) (f64, int, int) {
	mut min_sig := if min_sig_opt >= 0 { min_sig_opt } else { 1 }
	mut max_sig := if max_sig_opt >= 0 { max_sig_opt } else { 21 }
	min_sig = clamp_significant_digits(min_sig)
	max_sig = clamp_significant_digits(max_sig)
	if min_sig > max_sig {
		min_sig = max_sig
	}
	if math.is_nan(x) || math.is_inf(x, 0) {
		return x, 0, 0
	}
	abs := math.abs(x)
	if abs >= number.max_abs_value {
		return x, 0, 0
	}
	if abs == 0 {
		return x, min_sig - 1, max_sig - 1
	}
	e := decimal_exponent(abs)
	max_fd := max_sig - 1 - e
	if max_fd < 0 {
		factor := math.pow(10, f64(-max_fd))
		rounded := math.round(abs / factor) * factor
		return if x < 0 { -rounded } else { rounded }, 0, 0
	}
	min_fd := if min_sig - 1 - e > 0 { min_sig - 1 - e } else { 0 }
	return x, min_fd, max_fd
}

// decimal_exponent returns floor(log10(abs)) and corrects the rounding error of
// log10 at exact powers of ten, where it can land just below the integer.
fn decimal_exponent(abs f64) int {
	mut e := int(math.floor(math.log10(abs)))
	if math.pow(10, f64(e)) > abs {
		e--
	} else if math.pow(10, f64(e + 1)) <= abs {
		e++
	}
	return e
}

// clamp_significant_digits keeps a significant-digit count in the range Intl
// accepts, 1..21.
fn clamp_significant_digits(n int) int {
	if n < 1 {
		return 1
	}
	if n > 21 {
		return 21
	}
	return n
}

// int_text formats an integer with the locale's grouping and decimal
// separator, without the decimal pattern's affixes. It is the exact integer
// path spellout uses for its decimal tokens.
pub fn (l &Localizer) int_text(n i64) string {
	return format_integer(n, l.formatter().decimal_format())
}

// format_int formats an integer with the locale's decimal pattern. It keeps
// the integer path on purpose: above 2^53 an f64 round trip would print the
// wrong digits, so a placeable int is grouped without that round trip.
fn (f &Formatter) format_int(n i64) string {
	format := f.decimal_format()
	mut out := format_integer(n, format)
	if format.pattern.min_fd != 0 {
		out += format.decimal_sep + strings.pad_left('', format.pattern.min_fd, '0')
	}
	return affix_decimal(format, out)
}

// affix_decimal wraps formatted digits in the pattern's affixes, choosing the
// negative ones when the digits carry a sign.
fn affix_decimal(format DecimalFormat, digits string) string {
	if digits.starts_with('-') {
		return affix_number(format.negative_prefix, format.negative_suffix, digits[1..])
	}
	return affix_number(format.prefix, format.suffix, digits)
}

// format_integer formats an integer with the locale's decimal grouping. It
// bypasses the f64 model on purpose: spellout takes an int, and above 2^53 an
// f64 round trip would print the wrong digits. Below that bound it must stay in
// step with format_number, which owns the fraction digits.
fn format_integer(n i64, format DecimalFormat) string {
	text := n.str()
	sign := if text.starts_with('-') { '-' } else { '' }
	digits := group_digits(text[sign.len..], format.pattern.group_size,
		format.pattern.secondary_group_size, format.group_sep, format.minimum_grouping_digits)
	return sign + digits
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
// never prints a bare number. An empty code is the ISO "no currency" code XXX,
// so the currency pattern still has a symbol. A code is a word, so it also takes
// the space the generated entries of a letter symbol take.
fn (f &Formatter) currency_info_for(code string) CurrencyInfo {
	if code == '' {
		return CurrencyInfo{
			symbol:          'XXX'
			fraction_digits: default_currency_fraction_digits
			spacing:         true
		}
	}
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
		spacing:         uppercase.len > 0
	}
}

// currency_info_for_display applies the currencyDisplay option to the currency
// data. Only the ISO code needs a different symbol; its spacing is always on.
fn (f &Formatter) currency_info_for_display(opts NumberOptions) CurrencyInfo {
	mut info := f.currency_info_for(opts.currency)
	if opts.currency_display == .code {
		code := if opts.currency == '' { 'XXX' } else { opts.currency.to_upper_ascii() }
		info = CurrencyInfo{
			symbol:          code
			fraction_digits: info.fraction_digits
			spacing:         true
		}
	}
	return info
}

// style_format resolves a number style: percent scales the value by 100, and
// currency replaces the placeholder with the symbol or ISO code. The digit
// bounds are the style's own; a compact call only reads the affixes and value.
fn (f &Formatter) style_format(x f64, opts NumberOptions) StyleFormat {
	base := f.decimal_format()
	match opts.style {
		.decimal {
			return StyleFormat{
				value:           x
				pattern:         base.pattern
				prefix:          base.prefix
				suffix:          base.suffix
				negative_prefix: base.negative_prefix
				negative_suffix: base.negative_suffix
				min_fd:          base.pattern.min_fd
				max_fd:          base.pattern.max_fd
			}
		}
		.percent {
			p := f.percent_pattern()
			return StyleFormat{
				value:           x * 100
				pattern:         p.digits
				prefix:          p.prefix
				suffix:          p.suffix
				negative_prefix: p.negative_prefix
				negative_suffix: p.negative_suffix
				min_fd:          p.digits.min_fd
				max_fd:          p.digits.max_fd
			}
		}
		.currency {
			info := f.currency_info_for_display(opts)
			p := f.currency_pattern()
			mut prefix := p.prefix.replace('¤', info.symbol)
			mut suffix := p.suffix.replace('¤', info.symbol)
			mut negative_prefix := p.negative_prefix.replace('¤', info.symbol)
			mut negative_suffix := p.negative_suffix.replace('¤', info.symbol)
			// spacing only fills a gap the pattern left, so a pattern with its own
			// space (or a non-breaking space) is never doubled.
			if info.spacing {
				if p.prefix.ends_with('¤') {
					prefix += ' '
				}
				if p.suffix.starts_with('¤') {
					suffix = ' ' + suffix
				}
				if p.negative_prefix.ends_with('¤') {
					negative_prefix += ' '
				}
				if p.negative_suffix.starts_with('¤') {
					negative_suffix = ' ' + negative_suffix
				}
			}
			return StyleFormat{
				value:           x
				pattern:         p.digits
				prefix:          prefix
				suffix:          suffix
				negative_prefix: negative_prefix
				negative_suffix: negative_suffix
				min_fd:          info.fraction_digits
				max_fd:          info.fraction_digits
			}
		}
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

// number_format_of returns the number data of a locale; a locale without data
// formats with the root defaults.
fn number_format_of(data ?&LocaleData) NumberFormat {
	d := data or { return NumberFormat{} }
	return d.number
}

// decimal_format_of parses one locale's decimal pattern and separators.
fn decimal_format_of(format NumberFormat) DecimalFormat {
	mut pattern := if format.decimal == '' { default_decimal_pattern } else { format.decimal }
	parsed := parse_decimal_pattern(pattern) or {
		pattern = default_decimal_pattern
		parse_decimal_pattern(pattern) or { DecimalPattern{} }
	}
	affixes := parse_pattern_affixes(pattern, '')
	group_sep := if format.group_sep == '' { default_group_sep } else { format.group_sep }
	decimal_sep := if format.decimal_sep == '' { default_decimal_sep } else { format.decimal_sep }
	return DecimalFormat{
		group_sep:               group_sep
		decimal_sep:             decimal_sep
		prefix:                  affixes.prefix
		suffix:                  affixes.suffix
		negative_prefix:         affixes.negative_prefix
		negative_suffix:         affixes.negative_suffix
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
// digit placeholder is not a pattern of that kind and returns none. A negative
// subpattern without the placeholder is malformed and keeps the default minus.
fn parse_affix_pattern(pattern string, placeholder string) ?AffixPattern {
	positive := pattern.all_before(';')
	if !positive.contains(placeholder) {
		return none
	}
	digits := parse_decimal_pattern(positive) or { return none }
	affixes := parse_pattern_affixes(pattern, placeholder)
	return AffixPattern{
		prefix:          affixes.prefix
		suffix:          affixes.suffix
		negative_prefix: affixes.negative_prefix
		negative_suffix: affixes.negative_suffix
		digits:          digits
	}
}

// parse_pattern_affixes splits a CLDR pattern around its digit placeholders.
// The negative affixes come from the second subpattern, which must contain the
// placeholder when one is required, and otherwise default to a minus before the
// positive prefix. A pattern without digit placeholders has no affixes.
fn parse_pattern_affixes(pattern string, placeholder string) PatternAffixes {
	parts := pattern.split(';')
	positive := split_digit_affixes(parts[0]) or { return PatternAffixes{} }
	mut negative_prefix := '-' + positive.prefix
	mut negative_suffix := positive.suffix
	if parts.len > 1 && (placeholder == '' || parts[1].contains(placeholder)) {
		if negative := split_digit_affixes(parts[1]) {
			negative_prefix = negative.prefix
			negative_suffix = negative.suffix
		}
	}
	return PatternAffixes{
		prefix:          positive.prefix
		suffix:          positive.suffix
		negative_prefix: negative_prefix
		negative_suffix: negative_suffix
	}
}

// split_digit_affixes returns the literal text before the first digit
// placeholder and after the last one. A subpattern without placeholders has no
// affixes.
fn split_digit_affixes(text string) ?PatternAffixes {
	mut start := -1
	mut end := -1
	for i in 0 .. text.len {
		c := text[i]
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
	return PatternAffixes{
		prefix: text[..start]
		suffix: text[end..]
	}
}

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
