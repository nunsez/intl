module intl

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

// SpelloutTokenKind is what a piece of a spellout rule body produces: literal
// text, a formatted part of the number, a plural-category word or the plain
// decimal form of the number.
pub enum SpelloutTokenKind {
	text
	substitution
	plural
	decimal
}

// SpelloutValueKind is which part of the number a spellout substitution formats:
// the number itself, the quotient of the rule's divisor, or the remainder.
pub enum SpelloutValueKind {
	number
	quotient
	remainder
}

// SpelloutToken is one piece of a spellout rule body. text belongs to .text,
// value and ruleset to .substitution, and categories to .plural. An empty
// ruleset means the ruleset that contains the rule.
pub struct SpelloutToken {
pub:
	kind       SpelloutTokenKind
	text       string
	value      SpelloutValueKind
	ruleset    string
	categories map[string]string
}

// SpelloutRule is one selectable spellout rule. divisor is the highest power of
// the rule's radix that is not greater than base, and base plus one is the rule
// that carries an optional tail.
pub struct SpelloutRule {
pub:
	base    i64
	divisor i64
	tokens  []SpelloutToken
}

// SpelloutRuleset is one named ruleset: the negative-number rule and the
// base-value rules in the order they are tried.
pub struct SpelloutRuleset {
pub:
	negative []SpelloutToken
	rules    []SpelloutRule
}

// SpelloutRules holds the rulesets a locale's spellout needs, keyed by their
// CLDR name. entry names the ruleset a lookup starts from; a locale without
// rulesets prints the plain number.
pub struct SpelloutRules {
pub:
	entry    string
	rulesets map[string]SpelloutRuleset
}

// ListPatterns holds the conjunction patterns. In a *_many pattern {0} is the
// already joined head, {1} the penultimate item and {2} the last one.
pub struct ListPatterns {
pub:
	and      string // '{0} and {1}'
	and_many string // '{0}, {1}, and {2}'
	or       string // '{0} or {1}'
	or_many  string // '{0}, {1}, or {2}'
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
	relative          map[string]RelativePatterns // keys: second/minute/...
	list              ListPatterns
	compact           CompactPatterns
	ordinal           OrdinalFormat
	spellout          SpelloutRules
}

// locale_data_map indexes locale data by tag normalized through parse_locale;
// an invalid or duplicate tag is an error. Entries are heap copies, so the map
// never aliases the caller's slice.
fn locale_data_map(all []LocaleData) !map[string]&LocaleData {
	mut data := map[string]&LocaleData{}
	for d in all {
		locale := parse_locale(d.tag) or {
			return IntlError{ message: 'invalid locale data tag "${d.tag}": ${err.msg()}' }
		}
		tag := locale.str()
		if tag in data {
			return IntlError{ message: 'duplicate locale data tag "${tag}"' }
		}
		data[tag] = &LocaleData{ ...d, tag: tag }
	}
	return data
}

// locale_data_get returns the data stored for tag, which must already be
// normalized; missing data is not an error.
fn locale_data_get(data map[string]&LocaleData, tag string) ?&LocaleData {
	d := data[tag] or { return none }
	return d
}
