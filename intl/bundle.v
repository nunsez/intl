module intl

// Bundle holds the loaded Fluent resources and the locale data of every
// available locale. It is immutable after loading, so one Bundle can be shared
// by concurrent requests.
pub struct Bundle {
pub:
	default_locale string
	// TODO: private storage — parsed resources per locale and
	// map[string]&LocaleData.
}

// LoaderConfig holds everything a loader needs except the source itself. It is
// a trailing @[params] parameter, so every value passed to a loader is named at
// the call site.
@[params]
pub struct LoaderConfig {
pub:
	default_locale string
	locale_data    []LocaleData
}

// load_files loads translations from an in-memory map of path -> Fluent text.
// Paths may use '/' or '\'; the locale tag is the file name without '.ftl'.
// config.default_locale is used when a requested locale is not available.
//
// TODO: path normalization, parsing, duplicate IDs, resource cache.
pub fn load_files(files map[string]string, config LoaderConfig) !&Bundle {
	return IntlError{ message: 'TODO: load_files is not implemented yet' }
}

// load_dir loads every 'locales/<tag>.ftl' and 'locales/<tag>/*.ftl' under
// path, merging the resources of one locale into one.
// config.default_locale is used when a requested locale is not available.
//
// TODO: directory walk, merge of several resources per locale.
pub fn load_dir(path string, config LoaderConfig) !&Bundle {
	return IntlError{ message: 'TODO: load_dir is not implemented yet' }
}

// localizer creates a Localizer for the requested tag. The tag is negotiated
// against the loaded locales and falls back to the default locale through the
// fallback chain (ru-RU -> ru -> default).
//
// TODO: negotiation, fallback chain, config validation.
pub fn (b &Bundle) localizer(tag string, config LocalizerConfig) !&Localizer {
	return IntlError{
		message: 'TODO: localizer is not implemented yet'
	}
}

// has_locale reports whether the bundle has translations for the tag.
pub fn (b &Bundle) has_locale(tag string) bool {
	return false
}

// locales returns the tags the bundle has translations for.
pub fn (b &Bundle) locales() []string {
	return []
}
