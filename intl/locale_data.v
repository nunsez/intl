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

// PluralRuleFn returns the plural category of n for one locale. Cardinal rules
// ignore kind; it exists so that ordinal rules share the same signature.
pub type PluralRuleFn = fn (n Number, kind PluralKind) PluralCategory

// CurrencyInfo describes one ISO 4217 currency in a locale.
pub struct CurrencyInfo {
pub:
	symbol          string
	fraction_digits int
	spacing         bool // space between the number and the symbol
}

// NumberFormat holds the locale's number patterns. In currency, ¤ stands for
// the currency symbol; in decimal and percent, {0} stands for the number.
pub struct NumberFormat {
pub:
	group_sep   string
	decimal_sep string
	decimal     string // pattern
	percent     string // pattern
	currency    string // pattern, ¤ = currency symbol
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
	first_day   int // 0 = Monday
}

// RelativePatterns holds the patterns of one relative unit. {0} is the number.
pub struct RelativePatterns {
pub:
	past   string // e.g. '{0} ago'
	future string // e.g. 'in {0}'
	other  string
}

// ListPatterns holds the conjunction patterns. {0}, {1}, ... are the items.
pub struct ListPatterns {
pub:
	and      string // '{0} and {1}'
	and_many string // '{0}, {1} and {2}'
	or       string // '{0} or {1}'
	or_many  string // '{0}, {1} or {2}'
}

// LocaleData is everything the runtime knows about one locale: how to select a
// plural category and how to format numbers, dates, relative values and lists.
// Generated (cldr) and hand-written data produce the same value; the runtime
// does not know where it came from.
pub struct LocaleData {
pub:
	tag           string
	plural_rule   PluralRuleFn @[required]
	number        NumberFormat
	currencies    map[string]CurrencyInfo
	months        MonthNames
	weekdays      WeekdayNames
	date_patterns map[string]string // short/medium/long/full
	time_patterns map[string]string
	relative      map[string]RelativePatterns // keys: second/minute/...
	list          ListPatterns
}
