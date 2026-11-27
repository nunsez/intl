module main

import intl
import intl.cldr

// plural_ru is a minimal Russian rule for the fixture: the generated data
// ships only en, but the embedded resources include a Russian locale.
fn plural_ru(n intl.Number, _ intl.PluralKind) intl.PluralCategory {
	if n.v() > 0 {
		return .other
	}
	i := n.i()
	if i % 10 == 1 && i % 100 != 11 {
		return .one
	}
	if i % 10 >= 2 && i % 10 <= 4 && (i % 100 < 12 || i % 100 > 14) {
		return .few
	}
	return .other
}

// app loads the generated embed list and prints two messages of the merged
// Russian locale, so a test can check that both files were embedded.
fn main() {
	bundle := intl.must_embedded(locale_dir, locale_files,
		default_locale: 'en'
		locale_data:    [cldr.en(), intl.LocaleData{
			tag:               'ru'
			plural_rule:       plural_ru
			plural_categories: [.one, .few, .many, .other]
		}]
	)
	l := bundle.localizer('ru')!
	println(l.tr('hello', {}))
	println(l.tr('bye', {}))
}
