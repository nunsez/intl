module intl

import intl.datefields

// PluralCategory is a CLDR plural category. other is the fallback: every
// locale has it, and a rule that matches nothing returns it.
pub enum PluralCategory {
	zero
	one
	two
	few
	many
	other
}

// PluralKind selects the plural rule family: cardinal for "1 item, 2 items",
// ordinal for "1st, 2nd".
pub enum PluralKind {
	cardinal
	ordinal
}

// PluralRuleFn returns the plural category of n for one locale. Generated rules
// answer both families; a hand-written cardinal-only rule ignores kind.
pub type PluralRuleFn = fn (n Number, kind PluralKind) PluralCategory

// CurrencyInfo describes one ISO 4217 currency in a locale.
pub struct CurrencyInfo {
pub:
	symbol          string
	fraction_digits int
	spacing         bool // space between the number and the symbol
}

// NumberFormat holds the locale's number patterns. Every pattern is a digit
// part built from `0` and `#`; in currency `¤` marks the currency symbol, in
// percent `%` marks the percent sign.
pub struct NumberFormat {
pub:
	group_sep               string
	decimal_sep             string
	decimal                 string // pattern
	percent                 string // pattern
	currency                string // pattern, ¤ = currency symbol
	minimum_grouping_digits int    // extra digits before grouping starts; 0 = root default
}

// MonthNames holds month names, indexed 0..11 (January is 0); a complete locale
// has 12 entries.
pub struct MonthNames {
pub:
	wide        []string
	abbreviated []string
	narrow      []string
}

// WeekdayNames holds weekday names, indexed 0..6 (Monday is 0); a complete
// locale has 7 entries.
pub struct WeekdayNames {
pub:
	wide        []string
	abbreviated []string
	narrow      []string
}

// DayPeriods holds the AM/PM names the `a` date pattern field uses. An empty
// name falls back to the root AM/PM.
pub struct DayPeriods {
pub:
	am string
	pm string
}

// RelativePatterns holds one unit's relative time patterns. {0} is the number;
// past and future are keyed by CLDR plural category, and now is the zero form
// ('now', 'today', 'this week').
pub struct RelativePatterns {
pub:
	past   map[string]string
	future map[string]string
	now    string
}

// CompactPatterns holds the compact notation of one locale: magnitude (10^3,
// 10^4, ...) to CLDR plural category to pattern. The `1` key is the CLDR
// count-1 form, used when the value equals the magnitude exactly.
pub struct CompactPatterns {
pub:
	short map[i64]map[string]string
	long  map[i64]map[string]string
}

// ordinal_default_form is the key of the `%digits-ordinal` ruleset, the form
// every locale has and the one a caller gets without asking for a gender.
const ordinal_default_form = 'default'

// OrdinalForm is one CLDR ordinal ruleset: the text around the formatted
// number, either a literal suffix or one suffix per plural category. An empty
// form prints the plain number.
pub struct OrdinalForm {
pub:
	prefix   string
	suffix   string            // used when suffixes is empty
	suffixes map[string]string // CLDR ordinal category -> suffix
}

// OrdinalFormat holds the ordinal forms of one locale, keyed by the CLDR
// ruleset variant: 'default', 'masculine', 'feminine' and 'neuter'. A variant a
// locale does not have falls back to 'default', and an empty format prints the
// plain number, which is the CLDR root behaviour.
pub struct OrdinalFormat {
pub:
	forms map[string]OrdinalForm
}

// ListPatterns holds the conjunction patterns. `and`/`or` join two items;
// `and_start`, `and_middle` and `and_end` (and the `or` variants) compose a
// longer list; `*_many` is the legacy three-item form, kept for old data.
pub struct ListPatterns {
pub:
	and        string // '{0} and {1}'
	and_many   string // legacy three-item form: '{0}, {1}, and {2}'
	or         string // '{0} or {1}'
	or_many    string // legacy three-item form: '{0}, {1}, or {2}'
	and_start  string // '{0}, {1}'
	and_middle string // '{0}, {1}'
	and_end    string // '{0}, and {1}'
	or_start   string // '{0}, {1}'
	or_middle  string // '{0}, {1}'
	or_end     string // '{0}, or {1}'
}

// LocaleData is everything the runtime knows about one locale: plural category
// selection and number, date, relative and list formatting. It is a data-only
// API — the runtime never mutates it, and generated and hand-written data are
// the same value — so the fields are append-only: one is never removed, renamed
// or repurposed, because a literal in a consumer's code is part of the contract.
pub struct LocaleData {
pub:
	tag               string
	plural_rule       PluralRuleFn @[required]
	number            NumberFormat
	currencies        map[string]CurrencyInfo
	months            MonthNames
	weekdays          WeekdayNames
	day_periods       DayPeriods
	date_patterns     map[string]string // short/medium/long/full
	time_patterns     map[string]string
	datetime_patterns map[string]string           // short/medium/long/full; {1} is the date, {0} the time
	skeletons         map[string]string           // CLDR availableFormats: field set -> pattern
	relative          map[string]RelativePatterns // keys: second/minute/...
	list              ListPatterns
	compact           CompactPatterns
	ordinal           OrdinalFormat
	// plural_categories lists the cardinal categories plural_rule can return,
	// in CLDR order. Generated data always fills it; an empty list means the
	// caller did not declare them and tools fall back to probing the rule.
	plural_categories []PluralCategory
}

// locale_data_map indexes locale data by tag normalized through parse_locale;
// an invalid or duplicate tag, or a date pattern field the formatter would
// print literally, is an error. Entries are deep heap copies, so the map shares
// no map or slice with the caller's data.
fn locale_data_map(all []LocaleData) !map[string]&LocaleData {
	mut data := map[string]&LocaleData{}
	for d in all {
		locale := parse_locale(d.tag) or {
			return IntlError{
				kind:    .invalid_locale
				message: 'invalid locale data tag "${d.tag}": ${err.msg()}'
			}
		}
		tag := locale.str()
		if tag in data {
			return IntlError{
				kind:    .duplicate_id
				message: 'duplicate locale data tag "${tag}"'
			}
		}
		validate_locale_data(d, tag)!
		validate_locale_patterns(d, tag)!
		data[tag] = &LocaleData{ ...locale_data_clone(d), tag: tag }
	}
	return data
}

// validate_locale_data rejects the data a loader cannot use safely: a missing
// plural rule would panic on the first render, and a broken compact table would
// silently print the plain number. Incomplete month and weekday names are not
// an error — the date formatter falls back to the root names.
fn validate_locale_data(d LocaleData, tag string) ! {
	if isnil(d.plural_rule) {
		return IntlError{
			kind:    .invalid_data
			message: 'locale "${tag}": plural_rule is required'
		}
	}
	validate_compact(d.compact, tag)!
}

// validate_compact checks the magnitude keys of both compact styles: a
// magnitude is 10^n by definition, and a non-positive key would divide by zero
// in the formatter.
fn validate_compact(compact CompactPatterns, tag string) ! {
	validate_compact_magnitudes(compact.short, 'short', tag)!
	validate_compact_magnitudes(compact.long, 'long', tag)!
}

// validate_compact_magnitudes rejects a magnitude that is not a positive power
// of ten.
fn validate_compact_magnitudes(forms map[i64]map[string]string, style string, tag string) ! {
	for magnitude, _ in forms {
		if !is_power_of_ten(magnitude) {
			return IntlError{
				kind:    .invalid_data
				message: 'locale "${tag}": compact ${style} magnitude ${magnitude} is not a positive power of ten'
			}
		}
	}
}

// is_power_of_ten reports whether n is 10^k for k >= 0.
fn is_power_of_ten(n i64) bool {
	if n <= 0 {
		return false
	}
	mut rest := n
	for rest % 10 == 0 {
		rest /= 10
	}
	return rest == 1
}

// validate_locale_patterns rejects date and time patterns with a field the
// formatter does not render: a literal letter in a formatted date is a data
// error, not a locale fallback.
fn validate_locale_patterns(d LocaleData, tag string) ! {
	for key, pattern in d.date_patterns {
		datefields.validate_pattern(pattern, 'locale "${tag}" date pattern "${key}"')!
	}
	for key, pattern in d.time_patterns {
		datefields.validate_pattern(pattern, 'locale "${tag}" time pattern "${key}"')!
	}
	for key, pattern in d.skeletons {
		datefields.validate_pattern(pattern, 'locale "${tag}" skeleton "${key}"')!
	}
	for key, pattern in d.datetime_patterns {
		label := 'locale "${tag}" datetime pattern "${key}"'
		datefields.validate_pattern(pattern, label)!
		datefields.validate_datetime_pattern(pattern, label)!
	}
}

// locale_data_clone copies every map and slice of d, so a bundle never aliases
// the caller's data: mutating the input after a load cannot change the bundle.
// Scalars and the plural rule are immutable and are copied by value.
fn locale_data_clone(d LocaleData) LocaleData {
	mut relative := map[string]RelativePatterns{}
	for unit, patterns in d.relative {
		relative[unit] = RelativePatterns{
			...patterns
			past:   patterns.past.clone()
			future: patterns.future.clone()
		}
	}
	mut compact := CompactPatterns{
		short: compact_forms_clone(d.compact.short)
		long:  compact_forms_clone(d.compact.long)
	}
	mut ordinal_forms := map[string]OrdinalForm{}
	for name, form in d.ordinal.forms {
		ordinal_forms[name] = OrdinalForm{
			...form
			suffixes: form.suffixes.clone()
		}
	}
	return LocaleData{
		...d
		currencies:        d.currencies.clone()
		months:            MonthNames{
			wide:        d.months.wide.clone()
			abbreviated: d.months.abbreviated.clone()
			narrow:      d.months.narrow.clone()
		}
		weekdays:          WeekdayNames{
			wide:        d.weekdays.wide.clone()
			abbreviated: d.weekdays.abbreviated.clone()
			narrow:      d.weekdays.narrow.clone()
		}
		date_patterns:     d.date_patterns.clone()
		time_patterns:     d.time_patterns.clone()
		datetime_patterns: d.datetime_patterns.clone()
		skeletons:         d.skeletons.clone()
		relative:          relative
		compact:           compact
		ordinal:           OrdinalFormat{
			forms: ordinal_forms
		}
		plural_categories: d.plural_categories.clone()
	}
}

// compact_forms_clone copies the magnitude table of one compact notation, one
// plural-category map per magnitude.
fn compact_forms_clone(forms map[i64]map[string]string) map[i64]map[string]string {
	mut cloned := map[i64]map[string]string{}
	for magnitude, by_category in forms {
		cloned[magnitude] = by_category.clone()
	}
	return cloned
}

// locale_data_get returns the data stored for tag, which must already be
// normalized; missing data is not an error.
fn locale_data_get(data map[string]&LocaleData, tag string) ?&LocaleData {
	d := data[tag] or { return none }
	return d
}

// locale_data_for_tag returns the data of tag or, when the tag has none, of the
// closest locale in its chain (de-AT -> de, zh-Hant-TW -> zh-Hant -> zh). A
// regional locale therefore formats with its language's data. The chain does
// not include the Localizer default: a language without data has none and is
// rejected by the loader.
fn locale_data_for_tag(data map[string]&LocaleData, tag string) ?&LocaleData {
	if d := locale_data_get(data, tag) {
		return d
	}
	locale := parse_locale(tag) or { return none }
	for candidate in locale.fallbacks() {
		if d := locale_data_get(data, candidate.str()) {
			return d
		}
	}
	return none
}
