module cldr

import intl

// all returns the locale data shipped with the module, in tag order. It builds
// every locale on each call, so call it once at startup and reuse the slice; a
// runtime that serves one locale uses locale instead.
pub fn all() []intl.LocaleData {
	return [locale_ar(), locale_de(), locale_en(), locale_es(), locale_fr(), locale_hi(), locale_ja(),
		locale_ko(), locale_pl(), locale_pt(), locale_ru(), locale_zh()]
}

// tags returns the supported locale tags in tag order, so a caller can pass them
// to negotiate before any locale data is built.
pub fn tags() []string {
	return ['ar', 'de', 'en', 'es', 'fr', 'hi', 'ja', 'ko', 'pl', 'pt', 'ru', 'zh']
}

// locale returns the data of one shipped locale, constructed on its own, so a
// runtime that serves a single locale does not build the other eleven. tag is
// normalized like a loader path is, so 'EN' and 'en' are the same request, and
// an unsupported tag returns none.
pub fn locale(tag string) ?intl.LocaleData {
	parsed := intl.parse_locale(tag) or { return none }
	return match parsed.str() {
		'ar' { locale_ar() }
		'de' { locale_de() }
		'en' { locale_en() }
		'es' { locale_es() }
		'fr' { locale_fr() }
		'hi' { locale_hi() }
		'ja' { locale_ja() }
		'ko' { locale_ko() }
		'pl' { locale_pl() }
		'pt' { locale_pt() }
		'ru' { locale_ru() }
		'zh' { locale_zh() }
		else { return none }
	}
}
