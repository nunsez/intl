module number

import errors
import math
import strconv

// Number is a decimal quantity together with its visible fraction digits and its
// compact exponent. It is backed by an f64, so scale is limited to 0..15, the
// exponent is non-negative and the integer part needs |value| < 2^63; num_str
// and num_scaled reject a value outside that range, while num accepts it and
// lets i() saturate.
// Build it with one of those constructors: the literal is closed outside the
// module, so their checks cannot be bypassed.
@[noinit]
pub struct Number {
pub:
	value    f64 // numeric value
	scale    int // number of visible fraction digits (CLDR operand v)
	exponent int // power of ten the value was compacted by (CLDR operand e)
}

// Operands holds every CLDR plural operand of one Number. A rule reads several
// of them, so computing the rounding once here keeps the rule from paying for
// it on every accessor call.
pub struct Operands {
pub:
	n f64 // absolute value (CLDR operand n)
	i int // integer digits (CLDR operand i)
	v int // visible fraction digit count, trailing zeros included (CLDR operand v)
	w int // visible fraction digit count, trailing zeros excluded (CLDR operand w)
	f int // visible fraction digits (CLDR operand f)
	t int // visible fraction digits, trailing zeros excluded (CLDR operand t)
	e int // compact decimal exponent (CLDR operand e)
}

// max_scale is the largest fraction digit count f64 can still represent exactly.
const max_scale = 15

// max_abs_value is 2^63 as f64: at or above it the integer part does not fit an
// int, so i() saturates and the checked constructors reject the value. It is the
// single definition of the bound; the `intl` formatters compare against it too.
// max_i64 is not representable in f64 and rounds up to exactly 2^63.
pub const max_abs_value = f64(max_i64)

// num returns a Number from a finite integer or float value, with the scale set
// to 0. NaN and the infinities are rejected, so a Number is always a number. A
// finite magnitude at or above 2^63 is accepted and i() saturates to the largest
// int; untrusted input still goes through num_scaled or num_str.
//
// ```v
// num(5)!   // Number{value: 5.0, scale: 0}
// num(1.5)! // Number{value: 1.5, scale: 0}
// num(strconv.atof64('nan')!) // error: value must be finite
// ```
pub fn num(x f64) !Number {
	if math.is_nan(x) || math.is_inf(x, 0) {
		return errors.IntlError{
			kind:    .invalid_number
			message: 'num: value must be finite, got ${x}'
		}
	}
	return Number{ value: x, scale: 0 }
}

// num_str parses a decimal literal and keeps its visible fraction digit count as the scale.
//
// ```v
// num_str('1.50')! // Number{value: 1.5, scale: 2}
// num_str('7')!    // Number{value: 7.0, scale: 0}
// num_str('1e3')   // error: an exponent leaves the scale undefined
// num_str('9223372036854775808') // error: |value| must stay below 2^63
// ```
pub fn num_str(s string) !Number {
	mut pos := 0
	mut dot := -1

	for pos < s.len {
		match s[pos] {
			`0`...`9` {}
			`.` {
				if dot != -1 {
					return errors.IntlError{
						kind:    .invalid_number
						message: 'num_str: second dot at ${pos}'
					}
				}
				dot = pos
			}
			`e`, `E` {
				return errors.IntlError{
					kind:    .invalid_number
					message: 'num_str: exponent is not supported'
				}
			}
			`-`, `+` {
				if pos != 0 {
					return errors.IntlError{
						kind:    .invalid_number
						message: 'num_str: sign is only allowed at the start, got `${s[pos].ascii_str()}` at ${pos}'
					}
				}
			}
			else {
				return errors.IntlError{
					kind:    .invalid_number
					message: 'num_str: unexpected character `${s[pos].ascii_str()}` at ${pos}'
				}
			}
		}
		pos++
	}

	scale := if dot == -1 { 0 } else { s.len - 1 - dot }
	if scale > max_scale {
		return errors.IntlError{
			kind:    .invalid_number
			message: 'num_str: too many fraction digits: ${scale}, max ${max_scale}'
		}
	}

	// The grammar is already checked, so atof64 can only fail on an f64 overflow
	// here. Its own message echoes the whole literal, which is useless for long
	// input, so the literal is shortened and the reason is spelled out.
	value := strconv.atof64(s) or {
		return errors.IntlError{
			kind:    .invalid_number
			message: 'num_str: invalid literal "${s.limit(32)}": out of f64 range'
		}
	}
	if math.abs(value) >= max_abs_value {
		return errors.IntlError{
			kind:    .invalid_number
			message: 'num_str: value must stay below 2^63 in magnitude, got "${s.limit(32)}"'
		}
	}

	return Number{ value: value, scale: scale }
}

// NumConfig carries what a constructor cannot derive from the value alone. It is
// a trailing @[params] parameter, so a plain call stays num_scaled(x, scale).
@[params]
pub struct NumConfig {
pub:
	// exponent is the compact decimal exponent (CLDR operand e): the power of ten
	// the value was compacted by. A number that is not compact keeps 0.
	exponent int
}

// num_scaled returns a Number with an explicit visible fraction digit count.
// The constructor does not round; the operands round to scale digits.
//
// ```v
// num_scaled(1.5, 2)!            // Number{value: 1.5, scale: 2}
// num_scaled(2.675, 2)!          // Number{value: 2.675, scale: 2}, not 2.68
// num_scaled(2, 0, exponent: 6)! // Number{value: 2, scale: 0, exponent: 6}
// num_scaled(1.5, 20)            // error: scale must be 0..15
// num_scaled(1e20, 0)            // error: |value| must stay below 2^63
// ```
pub fn num_scaled(x f64, scale int, config NumConfig) !Number {
	if scale < 0 || scale > max_scale {
		return errors.IntlError{
			kind:    .invalid_number
			message: 'num_scaled: scale must be 0..${max_scale}, got ${scale}'
		}
	}
	if config.exponent < 0 {
		return errors.IntlError{
			kind:    .invalid_number
			message: 'num_scaled: exponent must be non-negative, got ${config.exponent}'
		}
	}
	if math.is_nan(x) || math.is_inf(x, 0) || math.abs(x) >= max_abs_value {
		return errors.IntlError{
			kind:    .invalid_number
			message: 'num_scaled: value must be finite and stay below 2^63 in magnitude, got ${x}'
		}
	}
	return Number{ value: x, scale: scale, exponent: config.exponent }
}

// n returns the absolute value of the number (CLDR operand n).
//
// ```v
// num_str('-1.50')!.n() // 1.5
// num(0).n()            // 0.0
// ```
pub fn (n &Number) n() f64 {
	return math.abs(n.value)
}

// i returns the integer digits of the number (CLDR operand i). A Number built by
// num with a magnitude at or above 2^63 saturates to the largest int.
//
// ```v
// num_str('1.50')!.i()         // 1
// num_scaled(1.999999, 2)!.i() // 2, the rounded fraction carries into i
// ```
pub fn (n &Number) i() int {
	i, _ := n.rounded_digits()
	return i
}

// v returns the number of visible fraction digits, including trailing zeros (CLDR operand v).
//
// ```v
// num_str('1.50')!.v() // 2
// num(1.5).v()         // 0, a f64 has no visible digits
// ```
pub fn (n &Number) v() int {
	return n.scale
}

// w returns the number of visible fraction digits, excluding trailing zeros (CLDR operand w).
//
// ```v
// num_str('1.05')!.w() // 2
// num_str('1.50')!.w() // 1
// num_str('1.00')!.w() // 0
// ```
pub fn (n &Number) w() int {
	_, w := strip_trailing_zeros(n.f(), n.scale)
	return w
}

// f returns the visible fraction digits as an integer, including trailing zeros (CLDR operand f).
//
// ```v
// num_str('1.50')!.f()         // 50
// num_scaled(1.999999, 2)!.f() // 0, the 100 carried one into i
// ```
pub fn (n &Number) f() int {
	_, f := n.rounded_digits()
	return f
}

// t returns the visible fraction digits as an integer, excluding trailing zeros (CLDR operand t).
//
// ```v
// num_str('1.50')!.t() // 5
// num_str('1.00')!.t() // 0
// ```
pub fn (n &Number) t() int {
	t, _ := strip_trailing_zeros(n.f(), n.scale)
	return t
}

// operands returns every CLDR plural operand of the number at once. Reading
// i(), v(), w(), f() and t() separately rounds the value on each call, so a
// plural rule goes through this instead.
//
// ```v
// o := num_str('1.50')!.operands()
// o.i // 1
// o.v // 2
// o.w // 1
// o.f // 50
// o.t // 5
// ```
pub fn (n &Number) operands() Operands {
	i, f := n.rounded_digits()
	t, w := strip_trailing_zeros(f, n.scale)
	return Operands{
		n: math.abs(n.value)
		i: i
		v: n.scale
		w: w
		f: f
		t: t
		e: n.exponent
	}
}

// strip_trailing_zeros returns the fraction digits without their trailing zeros
// and the number of digits that stay, so t = 5 and w = 1 for f = 50.
fn strip_trailing_zeros(frac int, scale int) (int, int) {
	mut t := frac
	mut w := scale
	for t > 0 && t % 10 == 0 {
		t /= 10
		w--
	}
	if t == 0 {
		w = 0
	}
	return t, w
}

// e returns the compact decimal exponent (CLDR operand e): the power of ten the
// value was compacted by, so 2 printed as "2 M" has e = 6.
//
// ```v
// num(1.5).e()                   // 0, a plain number is not compacted
// num_scaled(2, 0, exponent: 6)!.e() // 6
// ```
pub fn (n &Number) e() int {
	return n.exponent
}

// rounded_digits returns the integer and fraction digits of the number rounded
// to scale fraction digits, half away from zero, with the carry applied. A value
// at or above 2^63 saturates to the largest int, because converting an
// out-of-range f64 to int is undefined and yields INT_MIN on x86-64.
fn (n &Number) rounded_digits() (int, int) {
	abs := math.abs(n.value)
	if abs >= max_abs_value {
		return max_int, 0
	}
	frac := abs - math.floor(abs)
	limit := math.pow10(n.scale)
	mut f := int(math.round(frac * limit))
	mut i := int(abs)
	if f64(f) >= limit {
		f = 0
		i++
	}
	return i, f
}
