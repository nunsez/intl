module intl

import time

// Value is a message argument: any value a Fluent placeable can receive.
// V casts a plain literal to the matching variant:
//
// ```v
// l.tr('cart-items', {'count': 5, 'name': 'Анна'})
// ```
//
// int and f64 are separate variants (5 vs 5.0). Use Number when the visible
// fraction digits matter: the plural operands v/w/f/t need them.
pub type Value = bool | f64 | int | string | time.Time | Number | Money

// Money is a currency amount in integer minor units and an ISO 4217 code.
// Minor units are the currency's smallest unit: cents for USD, yen for JPY,
// fils for KWD. The amount is exact; the code is stored as is and an unknown
// code formats as its uppercase code with two fraction digits.
//
// scale is the number of fraction digits to print. The zero value is -1, which
// means "use the locale's currency data" (two digits for an unknown code). Use
// money_scaled for a currency whose minor unit the locale data does not know.
pub struct Money {
pub:
	minor i64
	code  string // ISO 4217
	scale int = -1
}

// FormatArgs is the argument list a custom formatting function receives:
// positional arguments in call order and named arguments keyed by name.
pub struct FormatArgs {
pub:
	positional []Value
	named      map[string]Value
}

// FormatFunction is a custom formatting function a Fluent placeable calls by
// name. It returns the rendered text, or an error that degrades the message.
pub type FormatFunction = fn (args FormatArgs) !string

// money returns a Money from integer minor units and an ISO 4217 currency code.
// The fraction digit count comes from the locale's currency data at format
// time; money_scaled sets it explicitly.
pub fn money(minor i64, code string) Money {
	return Money{ minor: minor, code: code }
}

// money_scaled returns a Money with an explicit fraction digit count. Use it
// for a currency the locale data does not carry, or for a non-standard display
// width. The formatter clamps scale to 0..4.
pub fn money_scaled(minor i64, code string, scale int) Money {
	return Money{ minor: minor, code: code, scale: scale }
}
