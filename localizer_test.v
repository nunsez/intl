module intl

// localizer_bundle loads the given files, so a test body only describes the
// locale layout it negotiates against.
fn localizer_bundle(files map[string]string, default_locale string) &Bundle {
	return load_files(files, default_locale: default_locale) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return &Bundle{}
	}
}

struct LocalizerCase {
	name            string
	files           map[string]string
	default_locale  string
	tag             string
	expected_locale string
	expected_chain  []string
}

@[assert_continues]
fn test_localizer_builds_the_fallback_chain() {
	cases := [
		LocalizerCase{
			name:            'exact locale'
			files:           {
				'en.ftl':    'a = A'
				'ru-RU.ftl': 'a = A'
			}
			default_locale:  'en'
			tag:             'ru-RU'
			expected_locale: 'ru-RU'
			expected_chain:  ['ru-RU', 'en']
		},
		LocalizerCase{
			name:            'region falls back to the language'
			files:           {
				'en.ftl': 'a = A'
				'ru.ftl': 'a = A'
			}
			default_locale:  'en'
			tag:             'ru-RU'
			expected_locale: 'ru'
			expected_chain:  ['ru', 'en']
		},
		LocalizerCase{
			name:            'script falls back before the language'
			files:           {
				'en.ftl':      'a = A'
				'zh-Hant.ftl': 'a = A'
			}
			default_locale:  'en'
			tag:             'zh-Hant-TW'
			expected_locale: 'zh-Hant'
			expected_chain:  ['zh-Hant', 'en']
		},
		LocalizerCase{
			name:            'language is the last language step'
			files:           {
				'en.ftl': 'a = A'
				'zh.ftl': 'a = A'
			}
			default_locale:  'en'
			tag:             'zh-Hant-TW'
			expected_locale: 'zh'
			expected_chain:  ['zh', 'en']
		},
		LocalizerCase{
			name:            'unknown locale uses the default'
			files:           {
				'en.ftl': 'a = A'
				'ru.ftl': 'a = A'
			}
			default_locale:  'en'
			tag:             'de'
			expected_locale: 'en'
			expected_chain:  ['en']
		},
		LocalizerCase{
			name:            'the default is appended even after a match'
			files:           {
				'en.ftl': 'a = A'
				'ru.ftl': 'a = A'
			}
			default_locale:  'ru'
			tag:             'en'
			expected_locale: 'en'
			expected_chain:  ['en', 'ru']
		},
		LocalizerCase{
			name:            'the default is not repeated'
			files:           {
				'en.ftl': 'a = A'
				'ru.ftl': 'a = A'
			}
			default_locale:  'ru'
			tag:             'ru-RU'
			expected_locale: 'ru'
			expected_chain:  ['ru']
		},
		LocalizerCase{
			name:            'the requested tag is normalized'
			files:           {
				'en.ftl':    'a = A'
				'ru-RU.ftl': 'a = A'
			}
			default_locale:  'en'
			tag:             'RU-ru'
			expected_locale: 'ru-RU'
			expected_chain:  ['ru-RU', 'en']
		},
	]
	for c in cases {
		b := localizer_bundle(c.files, c.default_locale)
		l := b.localizer(c.tag) or {
			assert false, '${c.name}: unexpected error "${err.msg()}"'
			continue
		}
		assert l.locale() == c.expected_locale, '${c.name}: expected locale "${c.expected_locale}", got "${l.locale()}"'
		assert l.fallbacks == c.expected_chain, '${c.name}: expected chain ${c.expected_chain}, got ${l.fallbacks}'
	}
}

fn test_localizer_override_changes_the_default() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
	}, 'en')
	l := b.localizer('de', default_locale: 'ru') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.locale() == 'ru', 'locale: expected "ru", got "${l.locale()}"'
	assert l.fallbacks == ['ru'], 'chain: expected ["ru"], got ${l.fallbacks}'
}

fn test_localizer_rejects_a_missing_override() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
	}, 'en')
	b.localizer('en', default_locale: 'de') or {
		assert err is IntlError, 'localizer: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('default locale "de" is not loaded'), 'localizer: got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error for an unloaded default locale'
}

fn test_localizer_rejects_an_invalid_tag() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	}, 'en')
	b.localizer('ru-RU-x') or {
		assert err is IntlError, 'localizer: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('invalid locale tag ru-RU-x'), 'localizer: got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error for an unsupported tag'
}

fn test_localizer_rejects_an_empty_tag() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	}, 'en')
	b.localizer('') or {
		assert err.msg().contains('invalid locale tag'), 'localizer: got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error for an empty tag'
}

fn test_localizer_keeps_the_config() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	}, 'en')
	default := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	// The zero value of both enums is the default: an ID is returned as is and
	// placeable values are isolated.
	assert default.missing_key_behavior == .key, 'missing_key_behavior: expected .key, got ${default.missing_key_behavior}'
	assert default.bidi == .on, 'bidi: expected .on, got ${default.bidi}'

	custom := b.localizer('en', missing_key_behavior: .empty, bidi_isolation: .off) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert custom.missing_key_behavior == .empty, 'missing_key_behavior: expected .empty, got ${custom.missing_key_behavior}'
	assert custom.bidi == .off, 'bidi: expected .off, got ${custom.bidi}'
}
