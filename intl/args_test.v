module intl

import time

// value_kind names the sumtype variant a Value holds. The match has no else
// branch on purpose: adding a variant to Value breaks the build here, which is
// the reminder we want.
fn value_kind(v Value) string {
	return match v {
		bool { 'bool' }
		f64 { 'f64' }
		int { 'int' }
		string { 'string' }
		time.Time { 'time.Time' }
		Number { 'Number' }
		Money { 'Money' }
	}
}

// value_at indexes a map[string]Value. V requires an `or` block for a map with
// a sumtype value, so a missing key fails the test instead of yielding a zero
// Value.
fn value_at(args map[string]Value, key string) Value {
	return args[key] or {
		assert false, 'args: expected the key ${key} to be present'
		Value(0)
	}
}

struct ValueCase {
	name     string
	value    Value
	expected string
}

fn test_value_holds_each_variant() {
	// Not a const array: time.now() is not a constant expression.
	cases := [
		ValueCase{'bool', true, 'bool'},
		ValueCase{'f64', 1.5, 'f64'},
		ValueCase{'int', 5, 'int'},
		ValueCase{'string', 'Анна', 'string'},
		ValueCase{'time.Time', time.now(), 'time.Time'},
		ValueCase{'Number', num(5), 'Number'},
		ValueCase{'Money', money(1234.5, 'RUB'), 'Money'},
	]
	for c in cases {
		got := value_kind(c.value)
		assert got == c.expected, '${c.name}: expected ${c.expected}, got ${got}'
	}
}

// test_map_literal_casts_implicitly pins the call shape promised by the spec:
// a map[string]Value literal accepts plain values without an explicit cast.
fn test_map_literal_casts_implicitly() {
	args := map[string]Value{
		'int':    5
		'f64':    1.5
		'string': 'Анна'
		'bool':   true
		'time':   time.now()
		'number': num(5)
		'money':  money(1234.5, 'RUB')
	}
	expected := {
		'int':    'int'
		'f64':    'f64'
		'string': 'string'
		'bool':   'bool'
		'time':   'time.Time'
		'number': 'Number'
		'money':  'Money'
	}
	assert args.len == expected.len, 'map literal: expected ${expected.len} keys, got ${args.len}'
	for key, kind in expected {
		got := value_kind(value_at(args, key))
		assert got == kind, '${key}: expected ${kind}, got ${got}'
	}
}

fn test_int_and_float_stay_distinct() {
	args := map[string]Value{
		'int':   5
		'float': 5.0
	}
	// `is` cannot be negated for a sumtype in V, so the variant is named first.
	int_kind := value_kind(value_at(args, 'int'))
	assert int_kind == 'int', 'int: expected the int variant, got ${int_kind}'
	float_kind := value_kind(value_at(args, 'float'))
	assert float_kind == 'f64', 'float: expected the f64 variant, got ${float_kind}'
	n := value_at(args, 'int') as int
	assert n == 5, 'int: expected 5, got ${n}'
	x := value_at(args, 'float') as f64
	assert x == 5.0, 'float: expected 5.0, got ${x}'
}

fn test_format_args() {
	fa := FormatArgs{
		positional: [Value(1), 'Анна', num(2.5)]
		named:      {
			'count': Value(3)
		}
	}
	assert fa.positional.len == 3, 'positional: expected 3 items, got ${fa.positional.len}'
	assert value_kind(fa.positional[0]) == 'int', 'positional[0]: expected int, got ${value_kind(fa.positional[0])}'
	name := fa.positional[1] as string
	assert name == 'Анна', "positional[1]: expected 'Анна', got '${name}'"
	assert value_kind(fa.positional[2]) == 'Number', 'positional[2]: expected Number, got ${value_kind(fa.positional[2])}'
	count := value_at(fa.named, 'count') as int
	assert count == 3, 'named[count]: expected 3, got ${count}'
}

fn test_money() {
	m := money(1234.5, 'RUB')
	assert m.amount == 1234.5, 'money: expected amount 1234.5, got ${m.amount}'
	assert m.code == 'RUB', "money: expected code 'RUB', got '${m.code}'"
	assert m == Money{ amount: 1234.5, code: 'RUB' }, 'money: expected Money{1234.5, RUB}, got ${m}'
}

// test_money_keeps_code_as_is records that the constructor does not validate or
// normalise the code; that decision belongs to currency formatting.
fn test_money_keeps_code_as_is() {
	m := money(1, 'rub')
	assert m.code == 'rub', "money: expected code 'rub' to be kept as is, got '${m.code}'"
}
