module cldr

import intl

// all returns the locale data shipped with the module.
pub fn all() []intl.LocaleData {
	return [locale_ar(), locale_de(), locale_en(), locale_es(), locale_fr(), locale_hi(), locale_ja(),
		locale_ko(), locale_pl(), locale_pt(), locale_ru(), locale_zh()]
}
