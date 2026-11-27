module intl

// fixture_plural_en is a test fixture with the CLDR "en" shape, not a shipping
// rule: the rules that ship are generated into cldr/gen_*.v and checked against
// the CLDR samples in cldr/plural_conformance_test.v.
//
// The fixtures cannot live in a _test.v file: `v test` compiles each test file as
// its own program, so a helper in one test file is not visible to another.
fn fixture_plural_en(n Number, _ PluralKind) PluralCategory {
	if n.i() == 1 && n.v() == 0 {
		return .one
	}
	return .other
}

// fixture_plural_ru is the same kind of fixture with the CLDR "ru" shape: "one",
// "few" and "many" for whole numbers, "other" for any visible fraction digit.
fn fixture_plural_ru(n Number, _ PluralKind) PluralCategory {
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
