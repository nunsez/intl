module testfix

import intl

// tag_of_path returns the locale tag a loader path names: 'en.ftl' and
// 'en/main.ftl' both name en. Test fixtures use the same grammar as the loader.
fn tag_of_path(path string) ?string {
	parts := path.replace('\\', '/').split('/')
	name := parts[parts.len - 1]
	if !name.ends_with('.ftl') {
		return none
	}
	raw := if parts.len == 1 { name[..name.len - 4] } else { parts[0] }
	locale := intl.parse_locale(raw) or { return none }
	return locale.str()
}

// data_for_files builds synthetic data for every locale a fixture loads. Tests
// that are not about formatting use it so the loader's data requirement does
// not turn every fixture into a literal LocaleData.
pub fn data_for_files(files map[string]string) []intl.LocaleData {
	mut tags := []string{}
	for path in files.keys() {
		if tag := tag_of_path(path) {
			if tag !in tags {
				tags << tag
			}
		}
	}
	mut data := []intl.LocaleData{cap: tags.len}
	for tag in tags {
		data << intl.LocaleData{
			...test_locale()
			tag: tag
		}
	}
	return data
}

// empty_en_data is English data with only the plural rule filled. It lets a
// test exercise the formatter's field-level root fallback now that a loaded
// locale must have data at all.
pub fn empty_en_data() intl.LocaleData {
	return intl.LocaleData{
		tag:         'en'
		plural_rule: plural_en
	}
}

// load_files is intl.load_files with synthetic data for the fixture tags when
// the test does not pass its own data.
pub fn load_files(files map[string]string, config intl.LoaderConfig) !&intl.Bundle {
	if config.locale_data.len > 0 {
		return intl.load_files(files, config)
	}
	return intl.load_files(files, intl.LoaderConfig{
		locale_data:    data_for_files(files)
		on_diagnostics: config.on_diagnostics
		functions:      config.functions
	})
}
