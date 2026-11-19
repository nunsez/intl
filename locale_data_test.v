module intl

// PluralCategoryCase is one enum value with the name V must generate for it.
struct PluralCategoryCase {
	input    PluralCategory
	expected string
}

// The list follows the enum order; other is the fallback category.
const plural_category_cases = [
	PluralCategoryCase{.zero, 'zero'},
	PluralCategoryCase{.one, 'one'},
	PluralCategoryCase{.two, 'two'},
	PluralCategoryCase{.few, 'few'},
	PluralCategoryCase{.many, 'many'},
	PluralCategoryCase{.other, 'other'},
]

// rule_stub stands in for a generated plural rule: it uses both arguments, so a
// test fails if the field is not callable or the kind is not passed through.
fn rule_stub(n Number, kind PluralKind) PluralCategory {
	if kind == .ordinal {
		return .two
	}
	return if n.i() == 1 { .one } else { .other }
}

@[assert_continues]
fn test_plural_category_str() {
	for c in plural_category_cases {
		assert c.input.str() == c.expected, '${c.input.str()}: expected ${c.expected}, got ${c.input.str()}'
	}
}

fn test_plural_rule_field_is_callable() {
	d := LocaleData{
		tag:         'xx'
		plural_rule: rule_stub
	}
	assert d.plural_rule(num(1), .cardinal) == .one, 'cardinal 1: expected one, got ${d.plural_rule(num(1), .cardinal)}'
	assert d.plural_rule(num(5), .cardinal) == .other, 'cardinal 5: expected other, got ${d.plural_rule(num(5), .cardinal)}'
	assert d.plural_rule(num(1), .ordinal) == .two, 'ordinal 1: expected two, got ${d.plural_rule(num(1), .ordinal)}'
}

fn test_zero_value_maps_and_slices_are_usable() {
	// A locale may have no currency, date or relative data at all: the generated
	// literal then leaves those fields at their zero value.
	d := LocaleData{
		tag:         'xx'
		plural_rule: rule_stub
	}
	_ := d.currencies['RUB'] or {
		assert d.months.wide.len == 0, 'months: expected no names, got ${d.months.wide.len}'
		return
	}
	assert false, 'currencies: expected no data in a zero-value map, got a CurrencyInfo'
}
