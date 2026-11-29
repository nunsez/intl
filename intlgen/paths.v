module intlgen

// cldr_release_url is the base of the upstream CLDR JSON repository. A release
// is one immutable tag, so the same tag always names the same bytes.
const cldr_release_url = 'https://raw.githubusercontent.com/unicode-org/cldr-json'

// shared_input_paths are the CLDR files every generated locale reads, whatever
// the tag.
const shared_input_paths = [
	'cldr-core/package.json',
	'cldr-core/supplemental/currencyData.json',
	'cldr-core/supplemental/ordinals.json',
	'cldr-core/supplemental/plurals.json',
]

// locale_input_paths are the per-locale CLDR files one generated locale needs;
// `{}` is the tag.
const locale_input_paths = [
	'cldr-dates-full/main/{}/ca-gregorian.json',
	'cldr-dates-full/main/{}/dateFields.json',
	'cldr-misc-full/main/{}/listPatterns.json',
	'cldr-numbers-full/main/{}/currencies.json',
	'cldr-numbers-full/main/{}/numbers.json',
]

// optional_locale_input_paths are the per-locale RBNF files; `{}` is the tag.
// CLDR omits them for a locale without ordinal or spellout rules, so a missing
// file is not an error.
const optional_locale_input_paths = [
	'cldr-rbnf/rbnf/{}-OrdinalRules.txt',
	'cldr-rbnf/rbnf/{}-SpelloutRules.txt',
]

// InputFile is one CLDR file the fetcher downloads. An optional file may be
// absent from the release.
struct InputFile {
	path     string
	optional bool
}

// input_files returns the CLDR files of every tag, sorted by path and free of
// duplicates, so one run downloads and records each file once.
fn input_files(tags []string) []InputFile {
	mut optional := map[string]bool{}
	for path in shared_input_paths {
		optional[path] = false
	}
	for tag in tags {
		for template in locale_input_paths {
			optional[template.replace('{}', tag)] = false
		}
		for template in optional_locale_input_paths {
			optional[template.replace('{}', tag)] = true
		}
	}
	mut paths := optional.keys()
	paths.sort()
	mut files := []InputFile{cap: paths.len}
	for path in paths {
		files << InputFile{
			path:     path
			optional: optional[path]
		}
	}
	return files
}

// release_url returns the URL of one CLDR file at one release tag.
fn release_url(release string, path string) string {
	return '${cldr_release_url}/${release}/cldr-json/${path}'
}
