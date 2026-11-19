module intl

// plural_en returns the CLDR cardinal plural category for English. The rule is
// "one: i = 1 and v = 0", everything else is "other". It reads the operands, not
// the raw value, so "1.0" (v = 1) is "other" while "1" is "one".
fn plural_en(n Number, _ PluralKind) PluralCategory {
	if n.i() == 1 && n.v() == 0 {
		return .one
	}
	return .other
}
