module testfix

import intl

// plural_en is the CLDR "en" shape, not a shipping rule: the rules that ship are
// generated into cldr/gen_*.v and checked against the CLDR samples in
// cldr/plural_conformance_test.v.
//
// The fixtures live in their own package because `v test` compiles every _test.v
// file as a separate program, so a helper in one test file is not visible to
// another, and a runtime package must not carry test-only code.
pub fn plural_en(n intl.Number, _ intl.PluralKind) intl.PluralCategory {
	if n.i() == 1 && n.v() == 0 {
		return .one
	}
	return .other
}

// plural_ru is the same kind of fixture with the CLDR "ru" shape: "one", "few"
// and "many" for whole numbers, "other" for any visible fraction digit.
pub fn plural_ru(n intl.Number, _ intl.PluralKind) intl.PluralCategory {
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

// plural_es is the Spanish shape: "one", "many" at the million scale and
// "other" for everything else. It keeps the magnitude probe testable without
// shipping Spanish data.
pub fn plural_es(n intl.Number, _ intl.PluralKind) intl.PluralCategory {
	if n.i() == 1 && n.v() == 0 {
		return .one
	}
	if n.i() >= 1000000 && n.v() == 0 {
		return .many
	}
	return .other
}
