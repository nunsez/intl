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
	tag         string
	group_sep   string
	decimal_sep string
	decimal     string
	percent     string
	currency    string
	currencies  []CurrencyEntry
}

// read_number_data parses the number and currency data of every requested
// locale. A locale missing from the vendored data is an error, not an empty
// record: a silent fallback would ship a locale that formats like the root one.
fn read_number_data(root string, tags []string) ![]NumberData {
	fractions := read_currency_fractions(root)!
	mut all := []NumberData{cap: tags.len}
	for tag in tags {
		numbers := read_numbers(root, tag)!
		texts := read_currencies(root, tag)!
		all << NumberData{
			tag:         tag
			group_sep:   numbers.symbols.group
			decimal_sep: numbers.symbols.decimal
			decimal:     numbers.decimal_formats.standard
			percent:     numbers.percent_formats.standard
			currency:    numbers.currency_formats.standard
			currencies:  currency_entries(texts, fractions, numbers.currency_formats.standard)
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
	return data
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
