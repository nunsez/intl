module intl

// max_fraction_digits is the largest fraction digit count a Number can carry;
// beyond it f64 digits stop being exact, so a longer pattern is clamped.
const max_fraction_digits = 15

// max_int_value is 2^63 as f64: above it the integer part does not fit an int,
// and the value is printed with its own notation instead.
const max_int_value = 9223372036854775808.0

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

// affix_number puts a formatted number between the pattern's affixes. A sign
// still inside the digits is moved before the whole pattern, which is what a
// compact pattern without a negative subpattern relies on.
fn affix_number(prefix string, suffix string, digits string) string {
	if digits.starts_with('-') {
		return '-' + prefix + digits[1..] + suffix
	}
	return prefix + digits + suffix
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

// locale_formats_map parses the patterns of every locale in tags that has data.
// Only tags with resources are reachable through a Localizer, so this covers
// exactly the locales a request can resolve to; parsing stays eager because a
// lazy cache would make an immutable bundle mutable.
fn locale_formats_map(data map[string]&LocaleData, tags []string) map[string]&LocaleFormats {
	mut formats := map[string]&LocaleFormats{}
	for tag in tags {
		if d := locale_data_get(data, tag) {
			formats[tag] = build_locale_formats(d)
		}
	}
	return formats
}
