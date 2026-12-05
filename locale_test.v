module intl

// assert_locale parses tag and asserts that the normalized Locale equals expected.
fn assert_locale(tag string, expected Locale) {
	actual := parse_locale(tag) or {
		assert false, "parse_locale('${tag}') failed: ${err.msg()}"
	}
	assert actual == expected, "parse_locale('${tag}') = '${actual.str()}', want '${expected.str()}'"
}

// refute_locale asserts that tag is rejected with a non-empty message.
fn refute_locale(tag string) {
	actual := parse_locale(tag) or {
		assert err.msg() != '', "parse_locale('${tag}') returned an empty error message"
		return
	}
	assert false, "parse_locale('${tag}') must fail, got '${actual.str()}'"
}

// locale_error returns the parse error message for tag, or '' if tag parsed.
fn locale_error(tag string) string {
	parse_locale(tag) or { return err.msg() }
	return ''
}

// locale_tags renders a fallback chain as normalized tags for easy comparison.
fn locale_tags(locales []Locale) []string {
	mut tags := []string{cap: locales.len}
	for l in locales {
		tags << l.str()
	}
	return tags
}

fn test_parse_language_only() {
	// two-letter language is the minimal valid tag
	assert_locale('en', Locale{ language: 'en' })
	// three-letter language is valid
	assert_locale('yue', Locale{ language: 'yue' })
	// language is lowercased
	assert_locale('RU', Locale{ language: 'ru' })
}

fn test_from_parts_normalizes_each_part() {
	full := Locale.from_parts('SR', 'latn', 'rs')!
	assert full.str() == 'sr-Latn-RS', 'from_parts full: got "${full.str()}"'
	language := Locale.from_parts('RU', '', '')!
	assert language.str() == 'ru', 'from_parts language: got "${language.str()}"'
	script := Locale.from_parts('zh', 'hant', '')!
	assert script.str() == 'zh-Hant', 'from_parts script: got "${script.str()}"'
}

fn test_from_parts_rejects_a_multi_subtag_part() {
	Locale.from_parts('en-US', '', '') or {
		assert err.msg().contains('one subtag'), 'from_parts language: got "${err.msg()}"'
		return
	}
	assert false, 'from_parts: expected a multi-subtag language error'
}

fn test_parse_language_and_region() {
	// two-letter region is uppercased
	assert_locale('en-US', Locale{ language: 'en', region: 'US' })
	// three-digit region is kept as is
	assert_locale('es-419', Locale{ language: 'es', region: '419' })
	// three-letter language with a region
	assert_locale('yue-HK', Locale{ language: 'yue', region: 'HK' })
	// region without a script
	assert_locale('ru-RU', Locale{ language: 'ru', region: 'RU' })
}

fn test_parse_language_and_script() {
	// four-letter script is titlecased
	assert_locale('en-Latn', Locale{ language: 'en', script: 'Latn' })
	// uppercase script is normalized to titlecase
	assert_locale('zh-HANT', Locale{ language: 'zh', script: 'Hant' })
	// private-use script keeps its titlecase form
	assert_locale('de-Qaaa', Locale{ language: 'de', script: 'Qaaa' })
}

fn test_parse_language_script_and_region() {
	// language + script + two-letter region
	assert_locale('zh-Hant-TW', Locale{ language: 'zh', script: 'Hant', region: 'TW' })
	// language + script + three-digit region
	assert_locale('en-Latn-419', Locale{ language: 'en', script: 'Latn', region: '419' })
	// language + script + region with mixed case
	assert_locale('sr-Latn-RS', Locale{ language: 'sr', script: 'Latn', region: 'RS' })
}

fn test_parse_normalizes_case() {
	// fully lowercase tag is normalized
	assert_locale('zh-hant-tw', Locale{ language: 'zh', script: 'Hant', region: 'TW' })
	// mixed case: language lowercased, script titlecased, region uppercased
	assert_locale('MN-cYRL-mn', Locale{ language: 'mn', script: 'Cyrl', region: 'MN' })
	// uppercase language with lowercase region
	assert_locale('EN-us', Locale{ language: 'en', region: 'US' })
}

fn test_parse_rejects_empty_tag() {
	// empty string is not a valid tag
	refute_locale('')
	// separator only is not a valid tag
	refute_locale('-')
	// two separators only
	refute_locale('--')
}

fn test_parse_rejects_bad_separators() {
	// leading separator
	refute_locale('-ru')
	// trailing separator after the language
	refute_locale('ru-')
	// trailing separator after the region
	refute_locale('ru-RU-')
	// empty subtag in the middle
	refute_locale('ru--RU')
	// empty subtag after the script
	refute_locale('en-Latn--US')
}

fn test_parse_rejects_bad_language() {
	// one-letter language
	refute_locale('x')
	// four-letter language
	refute_locale('engl')
	// language longer than three letters
	refute_locale('abcdefghi')
	// digits are not allowed in the language subtag
	refute_locale('e1')
	// mixed letters and digits in the language subtag
	refute_locale('e1n')
	// digits only in the language subtag
	refute_locale('123')
}

fn test_parse_rejects_bad_script_and_region() {
	// one-letter subtag after the language is neither script nor region
	refute_locale('en-a')
	// three-letter subtag after the language
	refute_locale('en-Lat')
	// five-letter subtag after the language
	refute_locale('en-Latnx')
	// one-digit region
	refute_locale('en-1')
	// two-digit region
	refute_locale('en-12')
	// four-digit region
	refute_locale('en-1234')
	// mixed letters and digits are neither script nor region
	refute_locale('en-U5')
	// digits inside a script subtag
	refute_locale('en-Lat1')
}

fn test_parse_rejects_unsupported_subtags() {
	// script is not allowed after the region
	refute_locale('en-US-Latn')
	// variant subtags are out of scope for v1
	refute_locale('de-DE-1901')
	// extension subtags are out of scope for v1
	refute_locale('en-US-u-ca-gregory')
	// private-use subtags are out of scope for v1
	refute_locale('ru-RU-x-foo')
	// a language is required before a private-use subtag
	refute_locale('x-whatever')
	// repeated extension singletons
	refute_locale('en-a-bbb-a-ccc')
	// extra subtag after a complete tag
	refute_locale('en-Latn-US-extra')
}

fn test_parse_rejects_invalid_characters() {
	// underscore is not a BCP-47 separator
	refute_locale('ru_RU')
	// space is not allowed
	refute_locale('ru RU')
	// dot is not allowed
	refute_locale('ru.RU')
	// non-ASCII letters are not allowed
	refute_locale('ru-Ж')
	// trailing whitespace is not trimmed silently
	refute_locale('ru ')
}

fn test_parse_error_mentions_tag() {
	for tag in ['ru-RU-x-foo', 'en-US-Latn', 'ru_RU'] {
		msg := locale_error(tag)
		// a rejected tag must carry a non-empty message
		assert msg != '', '${tag}: accepted, want an error'
		// the message must contain the offending tag for diagnostics
		assert msg.contains(tag), '${tag}: message does not mention the tag: ${msg}'
	}
	// an empty tag cannot be echoed, but the message must not be empty
	assert locale_error('') != '', 'empty tag must produce a message'
}

fn test_str() {
	// language only
	assert Locale{ language: 'en' }.str() == 'en'
	// language and script, no region
	assert Locale{ language: 'en', script: 'Latn' }.str() == 'en-Latn'
	// language and region, no script: no double separator
	assert Locale{ language: 'ru', region: 'RU' }.str() == 'ru-RU'
	// language, script and region
	assert Locale{ language: 'zh', script: 'Hant', region: 'TW' }.str() == 'zh-Hant-TW'
}

fn test_str_normalizes_parsed_input() {
	// str() always prints the normalized form of a parsed tag
	l := parse_locale('ZH-hant-tw')!
	assert l.str() == 'zh-Hant-TW', 'got "${l.str()}"'
}

fn test_str_roundtrip() {
	// every normalized tag must survive parse -> str -> parse unchanged
	for tag in ['en', 'ru-RU', 'es-419', 'yue-HK', 'en-Latn', 'zh-Hant-TW', 'sr-Latn-RS', 'de-Qaaa',
		'en-Latn-419'] {
		l := parse_locale(tag)!
		assert l.str() == tag, 'round trip of "${tag}" gave "${l.str()}"'
		again := parse_locale(l.str())!
		assert again == l, 're-parse of "${l.str()}" gave a different Locale'
	}
}

fn test_fallbacks_language_only() {
	// a bare language has a single-element chain
	assert locale_tags(Locale{ language: 'en' }.fallbacks()) == ['en']
}

fn test_fallbacks_language_region() {
	// the region is dropped first: ru-RU -> ru
	assert locale_tags(Locale{ language: 'ru', region: 'RU' }.fallbacks()) == ['ru-RU', 'ru']
}

fn test_fallbacks_language_script() {
	// the script is dropped last: zh-Hant -> zh
	assert locale_tags(Locale{ language: 'zh', script: 'Hant' }.fallbacks()) == [
		'zh-Hant',
		'zh',
	]
}

fn test_fallbacks_full_tag() {
	// script is dropped before the region: zh-Hant-TW -> zh-Hant -> zh
	assert locale_tags(Locale{ language: 'zh', script: 'Hant', region: 'TW' }.fallbacks()) == [
		'zh-Hant-TW',
		'zh-Hant',
		'zh',
	]
}

fn test_fallbacks_from_parsed_tag() {
	// parsed tags produce the same chain as hand-built ones
	l := parse_locale('sr-latn-rs')!
	tags := locale_tags(l.fallbacks())
	assert tags == ['sr-Latn-RS', 'sr-Latn', 'sr'], 'got ${tags}'
	// the most specific locale is always the first element
	assert l.fallbacks()[0] == l, 'the first chain element must be the locale itself'
	// the chain never contains duplicates
	for i in 0 .. tags.len {
		for j in i + 1 .. tags.len {
			assert tags[i] != tags[j], 'duplicate "${tags[i]}" in ${tags}'
		}
	}
}
