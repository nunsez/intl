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

// plural_ru returns the CLDR cardinal plural category for Russian. The rule is
// "one: v = 0 and i % 10 = 1 and i % 100 != 11", "few: v = 0 and i % 10 = 2..4
// and i % 100 != 12..14", "many: v = 0 and (i % 10 = 0 or i % 10 = 5..9 or
// i % 100 = 11..14)", everything else is "other". A visible fraction digit
// (v != 0) always means "other", so "1.0" is "other" while "1" is "one".
fn plural_ru(n Number, _ PluralKind) PluralCategory {
	if n.v() != 0 {
		return .other
	}
	i := n.i()
	if i % 10 == 1 && i % 100 != 11 {
		return .one
	}
	if i % 10 in [2, 3, 4] && i % 100 !in [12, 13, 14] {
		return .few
	}
	if i % 10 == 0 || i % 10 in [5, 6, 7, 8, 9] || i % 100 in [11, 12, 13, 14] {
		return .many
	}
	return .other
}
