module cldr

import intl
import intl.cldr.en as cldr_en
import intl.spellout

// en returns the shipped English locale data. The data lives in `cldr/en` so a
// future shipped locale can be imported on its own without compiling every
// other locale into the binary.
pub fn en() intl.LocaleData {
	return cldr_en.data()
}

// spellout_en returns the shipped English spellout rules.
pub fn spellout_en() spellout.Rules {
	return cldr_en.spellout_data()
}

// tags returns the shipped locale tags, sorted, so a caller can pass them to
// negotiate before building any data.
pub fn tags() []string {
	return cldr_en.tags()
}
