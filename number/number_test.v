module number

import errors
import math

// NumStrCase is one num_str input with the Number it must produce.
struct NumStrCase {
	input    string
	expected Number
}

// num_str accepts: [+-]? ( digit+ ( '.' digit* )? | '.' digit+ ).
const num_str_ok_cases = [
	// Integers, with and without a sign or leading zeros.
	NumStrCase{'0', Number{ value: 0, scale: 0 }},
	NumStrCase{'7', Number{ value: 7, scale: 0 }},
	NumStrCase{'000', Number{ value: 0, scale: 0 }},
	NumStrCase{'007', Number{ value: 7, scale: 0 }},
	NumStrCase{'-5', Number{ value: -5, scale: 0 }},
	NumStrCase{'+1', Number{ value: 1, scale: 0 }},
	NumStrCase{'123456789', Number{ value: 123456789, scale: 0 }},
	// Fractions: the digit count after the dot is the scale, trailing zeros included.
	NumStrCase{'1.50', Number{ value: 1.5, scale: 2 }},
	NumStrCase{'-1.50', Number{ value: -1.5, scale: 2 }},
	NumStrCase{'+1.50', Number{ value: 1.5, scale: 2 }},
	NumStrCase{'001.50', Number{ value: 1.5, scale: 2 }},
	NumStrCase{'0.125', Number{ value: 0.125, scale: 3 }},
	NumStrCase{'1.000', Number{ value: 1, scale: 3 }},
	NumStrCase{'1.0', Number{ value: 1, scale: 1 }},
	NumStrCase{'0.0', Number{ value: 0, scale: 1 }},
	// A trailing dot means zero visible fraction digits.
	NumStrCase{'1.', Number{ value: 1, scale: 0 }},
	NumStrCase{'-1.', Number{ value: -1, scale: 0 }},
	// A leading dot is accepted, the fraction digit count is still the scale.
	NumStrCase{'.5', Number{ value: 0.5, scale: 1 }},
	NumStrCase{'-.5', Number{ value: -0.5, scale: 1 }},
	NumStrCase{'+0.5', Number{ value: 0.5, scale: 1 }},
]

// num_str_err_cases must be rejected, with a reason in the comment.
const num_str_err_cases = [
	// Empty or sign-only input.
	'',
	'-',
	'+',
	// Dot-only input.
	'.',
	'-.',
	'+.',
	// An exponent leaves the visible fraction digit count undefined.
	'1e3',
	'1E3',
	'e3',
	'E3',
	'1.5e3',
	'1e+3',
	'1e-3',
	// Non-decimal specials.
	'inf',
	'nan',
	'Infinity',
	'NaN',
	'0x10',
	// Several dots.
	'1.2.3',
	'..5',
	'1..5',
	// Wrong sign position or repetition.
	'--1',
	'++1',
	'+-1',
	'-+1',
	// Non-digit characters, including ASCII-adjacent separators and V literals.
	'abc',
	'a1',
	'1a',
	'1,5',
	'1_000',
	'1 2',
	' 1',
	'1 ',
	'1\t',
	'1\n',
	// Non-ASCII digits are not part of the accepted grammar.
	'١٢',
]

fn test_num() {
	assert num(0)! == Number{ value: 0, scale: 0 }
	assert num(5)! == Number{ value: 5, scale: 0 }
	assert num(-5)! == Number{ value: -5, scale: 0 }
	assert num(1.5)! == Number{ value: 1.5, scale: 0 }
	assert num(1e3)! == Number{ value: 1000, scale: 0 }
	// A f64 carries no visible digits, so num never invents a scale.
	assert num(1.50)! == Number{ value: 1.5, scale: 0 }
	// An int variable must be accepted without an explicit cast.
	count := 3
	assert num(count)! == Number{ value: 3, scale: 0 }
}

fn test_num_scaled() {
	assert num_scaled(1.5, 0)! == Number{ value: 1.5, scale: 0 }
	assert num_scaled(2, 3)! == Number{ value: 2, scale: 3 }
	assert num_scaled(-0.5, 1)! == Number{ value: -0.5, scale: 1 }
	// Construction only records the scale; rounding belongs to formatting.
	assert num_scaled(1.2345, 2)! == Number{ value: 1.2345, scale: 2 }
	assert num_scaled(2.675, 2)!.value == 2.675
	// The f64 exact range is 0..15 fraction digits.
	assert num_scaled(1.5, 15)!.scale == 15
	// The largest f64 below 2^63 is still inside the contract.
	assert num_scaled(9223372036854774784.0, 0)!.i() == 9223372036854774784
}

@[assert_continues]
fn test_num_rejects_non_finite() {
	for value in [math.inf(1), math.inf(-1), math.nan()] {
		num(value) or {
			assert err is errors.IntlError, 'value ${value}: expected IntlError, got ${err.type_name()}'
			assert err.msg().contains('finite'), 'value ${value}: expected a finite message, got "${err.msg()}"'
			continue
		}
		assert false, 'value ${value}: expected an error, got a Number'
	}
}

fn test_num_saturates_above_the_int_range() {
	// num is the unchecked constructor: the documented outcome is saturation.
	assert num(1e20)!.i() == int(9223372036854775807)
	assert num(-1e20)!.i() == int(9223372036854775807)
	assert num(1e20)!.n() == 1e20
}

@[assert_continues]
fn test_num_scaled_err_on_value_out_of_range() {
	// At 2^63 the integer part no longer fits an int, so the checked constructor
	// rejects it instead of producing operands that would saturate.
	for value in [max_abs_value, -max_abs_value, 1e20, -1e20, math.inf(1), math.inf(-1), math.nan()] {
		num_scaled(value, 0) or {
			assert err is errors.IntlError, 'value ${value}: expected IntlError, got ${err.type_name()}'
			assert err.msg().contains('2^63'), 'value ${value}: expected 2^63 in message, got "${err.msg()}"'
			continue
		}
		assert false, 'value ${value}: expected an error, got a Number'
	}
}

@[assert_continues]
fn test_num_scaled_err_on_scale_out_of_range() {
	// Beyond 15 digits f64 has no digits left, so f() would overflow.
	for scale in [-1, 16, 20, 100] {
		num_scaled(1.5, scale) or {
			assert err is errors.IntlError, 'scale ${scale}: expected IntlError, got ${err.type_name()}'
			assert err.msg().contains('0..15'), 'scale ${scale}: expected 0..15 in message, got "${err.msg()}"'
			continue
		}
		assert false, 'scale ${scale}: expected an error, got a Number'
	}
}

@[assert_continues]
fn test_num_scaled_err_on_negative_exponent() {
	// The compact exponent is a power of ten, so a negative one is meaningless.
	for exponent in [-1, -6] {
		num_scaled(2, 0, exponent: exponent) or {
			assert err is errors.IntlError, 'exponent ${exponent}: expected IntlError, got ${err.type_name()}'
			assert err.msg().contains('exponent'), 'exponent ${exponent}: expected the operand in message, got "${err.msg()}"'
			continue
		}
		assert false, 'exponent ${exponent}: expected an error, got a Number'
	}
}

fn test_e_is_the_compact_exponent() {
	// A plain number is not compacted, so the operand stays 0.
	assert num(1.5)!.e() == 0
	assert num_str('1.50')!.e() == 0
	assert num_scaled(2, 0)!.e() == 0
	assert num_scaled(2, 0, exponent: 6)!.e() == 6
}

@[assert_continues]
fn test_num_str_ok() {
	for c in num_str_ok_cases {
		got := num_str(c.input) or {
			assert false, "num_str('${c.input}'): expected a Number, got error '${err.msg()}'"
			continue
		}
		assert got == c.expected, "num_str('${c.input}'): expected ${c.expected}, got ${got}"
	}
}

@[assert_continues]
fn test_num_str_err() {
	for input in num_str_err_cases {
		_ := num_str(input) or { continue }
		assert false, "num_str('${input}'): expected an error, got a Number"
	}
}

fn test_num_str_err_is_intl_error() {
	num_str('abc') or {
		assert err is errors.IntlError, 'num_str: expected IntlError, got ${err.type_name()}'
		assert err.msg() != ''
		return
	}
	assert false, "num_str('abc'): expected an error, got a Number"
}

@[assert_continues]
fn test_num_str_rejects_values_at_or_above_2_63() {
	// 2^63 is not representable as an int, and i64::MAX rounds up to it in f64.
	for input in ['9223372036854775808', '-9223372036854775808', '9223372036854775807',
		'1' + '0'.repeat(19), '1' + '0'.repeat(40)] {
		num_str(input) or {
			assert err is errors.IntlError, "num_str('${input}'): expected IntlError, got ${err.type_name()}"
			assert err.msg().contains('2^63'), "num_str('${input}'): expected 2^63 in message, got '${err.msg()}'"
			continue
		}
		assert false, "num_str('${input}'): expected an error, got a Number"
	}
	// The largest f64 below 2^63 still parses.
	assert num_str('9223372036854774784')!.i() == 9223372036854774784
}

fn test_num_str_scale_counts_digits() {
	// The scale is the literal digit count, up to the f64 exact limit.
	digits := '123456789012345'
	n := num_str('1.${digits}')!
	assert n.scale == digits.len, 'num_str: expected scale ${digits.len}, got ${n.scale}'
}

@[assert_continues]
fn test_num_str_rejects_too_many_fraction_digits() {
	for digits in ['1234567890123456', '1234567890123456789012345', '0'.repeat(40)] {
		num_str('1.${digits}') or {
			assert err is errors.IntlError, 'digits ${digits.len}: expected IntlError, got ${err.type_name()}'
			assert err.msg().contains('too many fraction digits'), 'digits ${digits.len}: expected "too many fraction digits", got "${err.msg()}"'
			continue
		}
		assert false, 'digits ${digits.len}: expected an error, got a Number'
	}
}

// FractionCase is a Number built with an explicit scale, used for operand invariants.
struct FractionCase {
	value f64
	scale int
}

// fraction_cases must all keep their fraction operands inside the scale.
const fraction_cases = [
	// The fraction must not be rounded up to 100 when only two digits are visible.
	FractionCase{1.999999, 2},
	FractionCase{-1.999999, 2},
	// A scale of 0 has no visible fraction digits at all.
	FractionCase{0.5, 0},
	FractionCase{0.999, 0},
	// Well-behaved cases.
	FractionCase{1.05, 2},
	FractionCase{1.005, 2},
	FractionCase{1.5, 1},
	FractionCase{1.0, 3},
]

@[assert_continues]
fn test_fraction_operands_fit_scale() {
	for c in fraction_cases {
		n := num_scaled(c.value, c.scale)!
		limit := int(math.pow10(c.scale))
		assert n.f() >= 0 && n.f() < limit, '${c.value}/${c.scale}: expected 0 <= f < ${limit}, got ${n.f()}'
		assert n.t() >= 0 && n.t() < limit, '${c.value}/${c.scale}: expected 0 <= t < ${limit}, got ${n.t()}'
		assert n.w() >= 0 && n.w() <= c.scale, '${c.value}/${c.scale}: expected 0 <= w <= ${c.scale}, got ${n.w()}'
	}
}

// WCase is a decimal literal and the CLDR operand w it must produce.
struct WCase {
	literal string
	w       int
}

@[assert_continues]
fn test_w_excludes_trailing_zeros() {
	// w counts the fraction digits left after the trailing zeros are stripped,
	// so inner zeros stay in the count: 1.05 has two visible digits.
	cases := [
		WCase{'1.05', 2},
		WCase{'1.005', 3},
		WCase{'1.50', 1},
		WCase{'1.500', 1},
		WCase{'1.0', 0},
		WCase{'0.0', 0},
		WCase{'7', 0},
	]
	for c in cases {
		n := num_str(c.literal)!
		assert n.w() == c.w, '${c.literal}: expected w ${c.w}, got ${n.w()}'
	}
}

// DigitsCase is a Number plus the exact digits that number formatting must
// print.
struct DigitsCase {
	value  f64
	scale  int
	digits string
}

// digits_cases pin f() and i() to the digits number_with has to produce: the
// operands describe the number the user sees, so both must agree.
// V's own `${x:.Nf}` is not an oracle here: it prints 1.2 for 1.15 but 2.67 for
// 2.675, while both binary values sit below the tie.
const digits_cases = [
	// Rounding up across the integer part.
	DigitsCase{1.999999, 2, '2.00'},
	DigitsCase{0.999, 0, '1'},
	DigitsCase{9.999, 1, '10.0'},
	DigitsCase{99.99, 1, '100.0'},
	// Exact ties round half away from zero, as math.round does.
	DigitsCase{0.5, 0, '1'},
	DigitsCase{2.5, 0, '3'},
	DigitsCase{1.25, 1, '1.3'},
	DigitsCase{0.125, 2, '0.13'},
	// Rounding, not truncation: 1.29 -> 1.3, not 1.2.
	DigitsCase{1.29, 1, '1.3'},
	DigitsCase{1.2345, 2, '1.23'},
	DigitsCase{123.456, 2, '123.46'},
	// A number that is already exact: no rounding involved at all.
	DigitsCase{1.99, 2, '1.99'},
	DigitsCase{1.99, 3, '1.990'},
	// Trailing zeros are visible, so they stay in the digits.
	DigitsCase{1.0, 3, '1.000'},
	DigitsCase{1.05, 2, '1.05'},
	DigitsCase{0.0, 2, '0.00'},
	// f64 limitation: 1.15 and 2.675 are stored slightly below the tie, so the
	// binary value rounds down. A human writing 1.15 expects 1.2; getting that
	// needs decimal digits stored in Number, not f64 arithmetic.
	DigitsCase{1.15, 1, '1.1'},
	DigitsCase{2.675, 2, '2.67'},
	// 0.15 lands on the other side by accident: 0.14999999999999999 * 10 is
	// exactly 1.5 in f64 (the error is below half an ulp after scaling), so it
	// rounds up. This inconsistency is the limitation, not a rule.
	DigitsCase{0.15, 1, '0.2'},
]

// digits renders the digits of n the way number formatting must print them.
// It stands in for the formatting code that does not exist yet; keep the table
// with it.
fn digits(n Number) string {
	if n.scale == 0 {
		return n.i().str()
	}
	mut frac := n.f().str()
	for frac.len < n.scale {
		frac = '0' + frac
	}
	return '${n.i()}.${frac}'
}

@[assert_continues]
fn test_digits_round_half_away_from_zero() {
	for c in digits_cases {
		n := num_scaled(c.value, c.scale)!
		assert digits(n) == c.digits, '${c.value}/${c.scale}: expected ${c.digits}, got ${digits(n)}'
	}
}

@[assert_continues]
fn test_digits_use_absolute_value() {
	// The operands are defined on the absolute value; the sign belongs to the
	// formatter, not to i() or f().
	for c in digits_cases {
		if c.value == 0 {
			continue
		}
		negative := num_scaled(-c.value, c.scale)!
		assert digits(negative) == c.digits, '-${c.value}/${c.scale}: expected ${c.digits}, got ${digits(negative)}'
	}
}

@[assert_continues]
fn test_operands_match_the_individual_accessors() {
	// operands() rounds once for every operand, so it must agree with the
	// accessors that round per call; a plural rule reads it instead of them.
	for c in digits_cases {
		n := num_scaled(c.value, c.scale)!
		o := n.operands()
		assert o.n == n.n(), '${c.value}/${c.scale}: expected n ${n.n()}, got ${o.n}'
		assert o.i == n.i(), '${c.value}/${c.scale}: expected i ${n.i()}, got ${o.i}'
		assert o.v == n.v(), '${c.value}/${c.scale}: expected v ${n.v()}, got ${o.v}'
		assert o.w == n.w(), '${c.value}/${c.scale}: expected w ${n.w()}, got ${o.w}'
		assert o.f == n.f(), '${c.value}/${c.scale}: expected f ${n.f()}, got ${o.f}'
		assert o.t == n.t(), '${c.value}/${c.scale}: expected t ${n.t()}, got ${o.t}'
		assert o.e == n.e(), '${c.value}/${c.scale}: expected e ${n.e()}, got ${o.e}'
	}
	// The sign belongs to the formatter, so n stays the absolute value.
	assert num_str('-1.50')!.operands().n == 1.5, 'operands: expected the absolute value'
	// The compact exponent is carried over untouched.
	assert num_scaled(2, 0, exponent: 6)!.operands().e == 6, 'operands: expected the compact exponent'
}

@[assert_continues]
fn test_f_rounding_does_not_leak_float_noise() {
	// 1.05 - 1.0 is 0.05000000000000004 and 1.005 - 1.0 is 0.00499999999999989:
	// a bare int(frac * 10^scale) turns these into 5 and 0 by luck, a bare
	// math.round without the scale gives 0 and 0. The digits must be exact.
	for c in [DigitsCase{1.05, 2, '1.05'}, DigitsCase{1.005, 2, '1.00'}, DigitsCase{2.05, 2, '2.05'},
		DigitsCase{4.35, 1, '4.3'}] {
		n := num_scaled(c.value, c.scale)!
		assert digits(n) == c.digits, '${c.value}/${c.scale}: expected ${c.digits}, got ${digits(n)}'
	}
}
