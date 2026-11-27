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

// Money is a currency amount: an amount in major units and an ISO 4217 code.
// It is for display only: the amount is an f64, so keep arithmetic in integer
// minor units and convert at the edge. The code is stored as is; the fallback
// for an unknown code belongs to currency formatting.
pub struct Money {
pub:
	amount f64
	code   string // ISO 4217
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

// money returns a Money from an amount and an ISO 4217 currency code. The code
// is stored as is: neither validated nor case-normalised.
pub fn money(amount f64, code string) Money {
	return Money{ amount: amount, code: code }
}
