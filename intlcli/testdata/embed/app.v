module main

import intl
import intl.cldr

// app loads the generated embed list and prints two messages of the merged
// Russian locale, so a test can check that both files were embedded.
fn main() {
	bundle := intl.must_embedded(locale_dir, locale_files,
		default_locale: 'en'
		locale_data:    cldr.all()
	)
	l := bundle.localizer('ru')!
	println(l.tr('hello', {}))
	println(l.tr('bye', {}))
}
