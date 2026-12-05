module datefields

// NumericWidth is the width of a numeric date or time field: numeric or
// 2-digit.
pub enum NumericWidth {
	numeric
	two_digit
}

// MonthWidth is the width of a month field: a number or a name.
pub enum MonthWidth {
	numeric
	two_digit
	long
	short
	narrow
}

// WeekdayWidth is the width of a weekday name.
pub enum WeekdayWidth {
	long
	short
	narrow
}

// Options selects the date and time fields a call renders. An unset field is
// not printed; the locale's CLDR skeleton supplies the field order and the
// separators.
@[params]
pub struct Options {
pub mut:
	year    ?NumericWidth
	month   ?MonthWidth
	day     ?NumericWidth
	weekday ?WeekdayWidth
	hour    ?NumericWidth
	minute  ?NumericWidth
	second  ?NumericWidth
}

// MonthNames holds month names, indexed 0..11 (January is 0); a complete
// locale has 12 entries.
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

// DayPeriods holds the AM/PM names the `a` pattern field uses. An empty name
// falls back to the root AM/PM.
pub struct DayPeriods {
pub:
	am string
	pm string
}

// Names holds the locale names a pattern renders.
pub struct Names {
pub:
	months      MonthNames
	weekdays    WeekdayNames
	day_periods DayPeriods
}

// Data holds the locale data a field request reads: the names, the CLDR
// skeletons, whether the locale uses a 12-hour clock, and the date-time join
// pattern.
pub struct Data {
pub:
	names            Names
	skeletons        map[string]string
	twelve_hour      bool
	datetime_pattern string
}
