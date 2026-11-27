module intlgen

import encoding.utf8
import json2
import os
import strconv

// numbers_dir is the vendored CLDR numbers data, laid out as in the upstream
// repository.
const numbers_dir = 'cldr-numbers-full'

// numbering_system is the only numbering system the runtime formats: the digits
// are ASCII, only the separators and the patterns vary between locales.
const numbering_system = 'latn'

// NumbersFile is the root of a vendored `numbers.json`.
struct NumbersFile {
	main map[string]NumbersLocale
}

struct NumbersLocale {
	numbers NumbersData
}

// NumbersData is the part of a locale's `numbers.json` the generator reads.
struct NumbersData {
	default_numbering_system string         @[json: 'defaultNumberingSystem']
	minimum_grouping_digits  string         @[json: 'minimumGroupingDigits']
	symbols                  NumberSymbols  @[json: 'symbols-numberSystem-latn']
	decimal_formats          NumberPatterns @[json: 'decimalFormats-numberSystem-latn']
	percent_formats          NumberPatterns @[json: 'percentFormats-numberSystem-latn']
	currency_formats         NumberPatterns @[json: 'currencyFormats-numberSystem-latn']
}

struct NumberSymbols {
	decimal string
	group   string
}

struct NumberPatterns {
	standard string
	short    CompactFormats
	long     CompactFormats
}

// CompactFormats is one compact style: the CLDR pattern map keyed by
// "<magnitude>-count-<category>".
struct CompactFormats {
	decimal_format map[string]string @[json: 'decimalFormat']
}

// CurrenciesFile is the root of a vendored `currencies.json`.
struct CurrenciesFile {
	main map[string]CurrenciesLocale
}

struct CurrenciesLocale {
	numbers CurrenciesNumbers
}

struct CurrenciesNumbers {
	currencies map[string]CurrencyText
}

struct CurrencyText {
	symbol string
}

// CurrencyDataFile is the root of the vendored `currencyData.json`.
struct CurrencyDataFile {
	supplemental CurrencySupplemental
}

struct CurrencySupplemental {
	currency_data CurrencyData @[json: 'currencyData']
}

struct CurrencyData {
	fractions map[string]CurrencyFraction
}

struct CurrencyFraction {
	digits string @[json: '_digits']
}

// CurrencyEntry is one currency of the generated locale data.
struct CurrencyEntry {
	code            string
	symbol          string
	fraction_digits int
	spacing         bool
}

// NumberData is the parsed number and currency data of one locale.
struct NumberData {
	tag                     string
	group_sep               string
	decimal_sep             string
	decimal                 string
	percent                 string
	currency                string
	minimum_grouping_digits int
	currencies              []CurrencyEntry
	compact_short           []CompactEntry
	compact_long            []CompactEntry
}

// CompactEntry is one compact pattern of the generated locale data.
struct CompactEntry {
	magnitude i64
	category  string
	pattern   string
}

// compact_category_order is the emitted category order. The CLDR count-1 form
// comes first because it is a special case, not a plural category.
const compact_category_order = ['1', 'zero', 'one', 'two', 'few', 'many', 'other']

// max_compact_magnitude is the largest magnitude an i64 map key can hold. The
// CLDR data has keys up to 10^19 (ja), which cannot be an i64, so they are
// skipped and such values use the decimal format.
const max_compact_magnitude = u64(1000000000000000000)

// read_number_data parses the number and currency data of every requested
// locale. A locale missing from the vendored data is an error, not an empty
// record: a silent fallback would ship a locale that formats like the root one.
fn read_number_data(root string, tags []string) ![]NumberData {
	fractions := read_currency_fractions(root)!
	mut all := []NumberData{cap: tags.len}
	for tag in tags {
		numbers := read_numbers(root, tag)!
		texts := read_currencies(root, tag)!
		minimum_grouping_digits := strconv.atoi(numbers.minimum_grouping_digits) or {
			return error('${tag}: minimumGroupingDigits "${numbers.minimum_grouping_digits}" is not an integer')
		}
		if minimum_grouping_digits < 1 {
			return error('${tag}: minimumGroupingDigits ${minimum_grouping_digits} must be positive')
		}
		all << NumberData{
			tag:                     tag
			group_sep:               numbers.symbols.group
			decimal_sep:             numbers.symbols.decimal
			decimal:                 numbers.decimal_formats.standard
			percent:                 numbers.percent_formats.standard
			currency:                numbers.currency_formats.standard
			minimum_grouping_digits: minimum_grouping_digits
			currencies:              currency_entries(texts, fractions, numbers.currency_formats.standard)
			compact_short:           compact_entries(numbers.decimal_formats.short.decimal_format)!
			compact_long:            compact_entries(numbers.decimal_formats.long.decimal_format)!
		}
	}
	return all
}

// read_numbers reads the number formats of one locale and rejects data the
// runtime cannot format: another numbering system or an empty field.
fn read_numbers(root string, tag string) !NumbersData {
	path := os.join_path(root, vendor_dir, numbers_dir, 'main', tag, 'numbers.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	file := json2.decode[NumbersFile](text) or { return error('cannot decode ${path}: ${err}') }
	locale := file.main[tag] or { return error('${path}: no number data for "${tag}"') }
	data := locale.numbers
	if data.default_numbering_system != numbering_system {
		return error('${path}: unsupported numbering system "${data.default_numbering_system}", only "${numbering_system}" is supported')
	}
	if data.minimum_grouping_digits == '' {
		return error('${path}: minimumGroupingDigits is empty')
	}
	if data.symbols.group == '' {
		return error('${path}: the group separator is empty')
	}
	if data.symbols.decimal == '' {
		return error('${path}: the decimal separator is empty')
	}
	if data.decimal_formats.standard == '' {
		return error('${path}: the decimal pattern is empty')
	}
	if data.percent_formats.standard == '' {
		return error('${path}: the percent pattern is empty')
	}
	if data.currency_formats.standard == '' {
		return error('${path}: the currency pattern is empty')
	}
	if !data.currency_formats.standard.contains('¤') {
		return error('${path}: the currency pattern "${data.currency_formats.standard}" has no ¤ placeholder')
	}
	if data.decimal_formats.short.decimal_format.len == 0 {
		return error('${path}: the short compact patterns are empty')
	}
	if data.decimal_formats.long.decimal_format.len == 0 {
		return error('${path}: the long compact patterns are empty')
	}
	return data
}

// compact_entries parses one compact style's pattern map into sorted entries.
// A magnitude without an "other" pattern is an error: the runtime needs it as
// the shape of the magnitude and as the fallback category.
fn compact_entries(formats map[string]string) ![]CompactEntry {
	mut entries := []CompactEntry{cap: formats.len}
	for key, pattern in formats {
		where := 'compact pattern "${key}"'
		separator := key.index('-count-') or {
			return error('${where}: expected "<magnitude>-count-<category>"')
		}
		magnitude_text := key[..separator]
		category := key[separator + '-count-'.len..]
		magnitude := strconv.parse_uint(magnitude_text, 10, 64) or {
			return error('${where}: "${magnitude_text}" is not a magnitude')
		}
		if magnitude == 0 {
			return error('${where}: the magnitude must be positive')
		}
		if magnitude > max_compact_magnitude {
			continue
		}
		if category !in compact_category_order {
			return error('${where}: unknown category "${category}"')
		}
		if pattern == '' {
			return error('${where}: the pattern is empty')
		}
		entries << CompactEntry{
			magnitude: i64(magnitude)
			category:  category
			pattern:   pattern
		}
	}
	if entries.len == 0 {
		return entries
	}
	mut with_other := map[i64]bool{}
	for entry in entries {
		if entry.category == 'other' {
			with_other[entry.magnitude] = true
		}
	}
	for entry in entries {
		if entry.magnitude !in with_other {
			return error('compact patterns: magnitude ${entry.magnitude} has no "other" pattern')
		}
	}
	entries.sort_with_compare(fn (a &CompactEntry, b &CompactEntry) int {
		if a.magnitude != b.magnitude {
			return if a.magnitude < b.magnitude { -1 } else { 1 }
		}
		return compact_category_order.index(a.category) - compact_category_order.index(b.category)
	})
	return entries
}

// read_currencies reads the currency symbols of one locale.
fn read_currencies(root string, tag string) !map[string]CurrencyText {
	path := os.join_path(root, vendor_dir, numbers_dir, 'main', tag, 'currencies.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	file := json2.decode[CurrenciesFile](text) or { return error('cannot decode ${path}: ${err}') }
	locale := file.main[tag] or { return error('${path}: no currency data for "${tag}"') }
	return locale.numbers.currencies
}

// read_currency_fractions reads the fraction digit count of every currency from
// the supplemental data. A code without its own entry uses DEFAULT.
fn read_currency_fractions(root string) !map[string]int {
	path := os.join_path(root, vendor_dir, 'cldr-core', 'supplemental', 'currencyData.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	file := json2.decode[CurrencyDataFile](text) or { return error('cannot decode ${path}: ${err}') }
	fractions := file.supplemental.currency_data.fractions
	if 'DEFAULT' !in fractions {
		return error('${path}: no DEFAULT fraction entry')
	}
	mut digits := map[string]int{}
	for code, fraction in fractions {
		count := strconv.atoi(fraction.digits) or {
			return error('${path}: "${code}" has non-numeric fraction digits "${fraction.digits}"')
		}
		if count < 0 {
			return error('${path}: "${code}" has negative fraction digits "${fraction.digits}"')
		}
		digits[code] = count
	}
	return digits
}

// currency_entries returns one entry per currency, sorted by code. A currency
// without a localized symbol falls back to its code, as CLDR does, so the
// fraction digits still apply.
fn currency_entries(texts map[string]CurrencyText, fractions map[string]int, pattern string) []CurrencyEntry {
	mut codes := texts.keys()
	codes.sort()
	mut entries := []CurrencyEntry{cap: codes.len}
	for code in codes {
		symbol := if texts[code].symbol == '' { code } else { texts[code].symbol }
		entries << CurrencyEntry{
			code:            code
			symbol:          symbol
			fraction_digits: fractions[code] or { fractions['DEFAULT'] }
			spacing:         currency_spacing(symbol, pattern)
		}
	}
	return entries
}

// currency_spacing reports whether the symbol needs a space at the number
// boundary. CLDR inserts one when the adjacent character is a letter or digit,
// so "RUB 1.00" but "$1.00"; a pattern that already leaves a gap gets none.
fn currency_spacing(symbol string, pattern string) bool {
	positive := pattern.all_before(';')
	symbol_at := positive.index('¤') or { return false }
	mut start := -1
	mut end := -1
	for i, c in positive.bytes() {
		if c == `#` || c == `0` {
			if start < 0 {
				start = i
			}
			end = i + 1
		}
	}
	if start < 0 {
		return false
	}
	runes := symbol.runes()
	if runes.len == 0 {
		return false
	}
	if symbol_at < start {
		if symbol_at + '¤'.len != start {
			return false
		}
		return is_word_rune(runes.last())
	}
	if symbol_at != end {
		return false
	}
	return is_word_rune(runes.first())
}

// is_word_rune reports whether r is a letter or a digit: a currency sign does
// not need a separating space, a word next to the number does.
fn is_word_rune(r rune) bool {
	return utf8.is_letter(r) || utf8.is_number(r)
}
