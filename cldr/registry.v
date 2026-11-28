module cldr

import intl

// en returns the shipped English locale data. English is the bundle fallback
// and the only locale data the module carries; every other locale is generated
// by the application and passed through LoaderConfig.locale_data. It returns a
// fresh value, not a shared pointer: the data holds maps and slices, so a
// caller that mutated a shared value would change every later load.
pub fn en() intl.LocaleData {
	return locale_en()
}

// tags returns the shipped locale tags, sorted, so a caller can pass them to
// negotiate before building any data.
pub fn tags() []string {
	return ['en']
}
