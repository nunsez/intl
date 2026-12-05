module intl

import errors
import intl.datefields
import number

// IntlError is the module's generic error type. It lives in the leaf package
// `intl/errors` so that `intl/number` and `intl/parser` can use it without
// importing `intl`.
pub type IntlError = errors.IntlError

// IntlErrorKind classifies an IntlError; the alias keeps the name public while
// the type stays in the leaf package.
pub type IntlErrorKind = errors.IntlErrorKind

// ParseError is a syntax error with a file, a line and a rune column. It lives
// in the leaf package `intl/errors` together with `IntlError`.
pub type ParseError = errors.ParseError

// Number is a decimal quantity together with its visible fraction digits. It
// lives in the leaf package `intl/number`; the alias keeps `intl.Number` as the
// public name, including its methods and the `@[noinit]` attribute.
pub type Number = number.Number

// Operands holds every CLDR plural operand of one Number. The alias keeps the
// return type of `Number.operands()` nameable through `intl` alone.
pub type Operands = number.Operands

// NumConfig carries what a Number constructor cannot derive from the value
// alone. The alias keeps the type nameable through `intl` alone.
pub type NumConfig = number.NumConfig

// DateFieldsOptions is the field selection of `Localizer.date_fields`. It lives
// in `intl/datefields`; the alias keeps the type nameable through `intl` alone.
pub type DateFieldsOptions = datefields.Options

// DateFieldsData is the date names and skeletons `Localizer.date_data` returns.
pub type DateFieldsData = datefields.Data

// NumericWidth is the width of a numeric date or time field.
pub type NumericWidth = datefields.NumericWidth

// MonthWidth is the width of a month field.
pub type MonthWidth = datefields.MonthWidth

// WeekdayWidth is the width of a weekday name.
pub type WeekdayWidth = datefields.WeekdayWidth

// num returns a Number from a finite integer or float value, with the scale set
// to 0. NaN and the infinities are rejected.
pub fn num(x f64) !Number {
	return number.num(x)
}

// num_str parses a decimal literal and keeps its visible fraction digit count
// as the scale.
pub fn num_str(s string) !Number {
	return number.num_str(s)
}

// num_scaled returns a Number with an explicit visible fraction digit count.
// The trailing config is optional, so `num_scaled(1.5, 2)` and
// `num_scaled(2, 0, exponent: 6)` both compile.
pub fn num_scaled(x f64, scale int, config NumConfig) !Number {
	return number.num_scaled(x, scale, config)
}
