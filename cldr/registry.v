module cldr

import intl

// all returns the locale data shipped with the module.
pub fn all() []intl.LocaleData {
	return [locale_en(), locale_ru()]
}
