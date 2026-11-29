module intl

import intl.internal.testfix

// localizer_bundle loads the given files, so a test body only describes the
// locale layout it negotiates against.
fn localizer_bundle(files map[string]string) &Bundle {
	return testfix.load_files(files) or {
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
		b := localizer_bundle(c.files)
		l := b.localizer(c.tag, default_locale: c.default_locale) or {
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
	})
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
	})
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
	})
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
	})
	b.localizer('') or {
		assert err.msg().contains('invalid locale tag'), 'localizer: got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error for an empty tag'
}

fn test_localizer_keeps_the_config() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	default := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	// The zero value is the default: placeable values are not isolated.
	assert default.bidi == .off, 'bidi: expected .off, got ${default.bidi}'

	custom := b.localizer('en', bidi_isolation: .on) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert custom.bidi == .on, 'bidi: expected .on, got ${custom.bidi}'
}

// TrCase is one lookup case: the loaded files, the requested tag and the
// message ID with its arguments.
struct TrCase {
	name           string
	files          map[string]string
	default_locale string
	tag            string
	id             string
	args           map[string]Value
	bidi           BidiIsolation
	expected       string
}

const tr_cases = [
	TrCase{
		name:           'exact locale'
		files:          {
			'en.ftl': 'greeting = Hello'
			'ru.ftl': 'greeting = Привет'
		}
		default_locale: 'en'
		tag:            'ru'
		id:             'greeting'
		expected:       'Привет'
	},
	TrCase{
		name:           'language fallback'
		files:          {
			'en.ftl': 'greeting = Hello'
			'ru.ftl': 'greeting = Привет'
		}
		default_locale: 'en'
		tag:            'ru-RU'
		id:             'greeting'
		expected:       'Привет'
	},
	TrCase{
		name:           'default fallback'
		files:          {
			'en.ftl': 'greeting = Hello'
			'ru.ftl': 'greeting = Привет'
		}
		default_locale: 'en'
		tag:            'de'
		id:             'greeting'
		expected:       'Hello'
	},
	TrCase{
		name:           'the most specific locale wins'
		files:          {
			'en.ftl':    'greeting = Hello'
			'ru.ftl':    'greeting = Привет'
			'ru-RU.ftl': 'greeting = Здравствуйте'
		}
		default_locale: 'en'
		tag:            'ru-RU'
		id:             'greeting'
		expected:       'Здравствуйте'
	},
	TrCase{
		name:           'arguments are isolated'
		files:          {
			'en.ftl': 'm = Hi, { $name }!'
		}
		default_locale: 'en'
		tag:            'en'
		id:             'm'
		args:           {
			'name': 'Анна'
		}
		bidi:           .on
		expected:       'Hi, ${fsi}Анна${pdi}!'
	},
]

@[assert_continues]
fn test_tr_renders_from_the_chain() {
	for c in tr_cases {
		b := localizer_bundle(c.files)
		l := b.localizer(c.tag, default_locale: c.default_locale, bidi_isolation: c.bidi) or {
			assert false, '${c.name}: unexpected error "${err.msg()}"'
			continue
		}
		got := l.tr(c.id, c.args)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_tr_degrades_a_missing_id_to_the_id() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('nope', {}) == 'nope', 'tr: expected the ID for a missing message'
}

fn test_tr_degrades_a_broken_message_to_its_id() {
	b := localizer_bundle({
		'en.ftl': 'm = Hi, { $name }!'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	// A render error still must not panic or throw away the whole call.
	assert l.tr('m', {}) == 'm', 'tr: expected the ID for a missing argument'
}

fn test_tr_or_returns_the_text_for_a_missing_id() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr_or('nope', 'Unknown option', {}) == 'Unknown option', 'tr_or: expected the text for a missing message'
	assert l.tr_or('a', 'Unknown option', {}) == 'A', 'tr_or: expected the message to win over the text'
	// An empty text is unset, so a miss still degrades to the ID.
	assert l.tr_or('nope', '', {}) == 'nope', 'tr_or: expected the ID for an empty text'
}

fn test_tr_or_text_does_not_hide_a_broken_message() {
	b := localizer_bundle({
		'en.ftl': 'm = Hi, { $name }!'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	// The message exists, so the text is not used: the ID still reports the
	// breakage instead of hiding it behind the text.
	assert l.tr_or('m', 'Fallback', {}) == 'm', 'tr_or: expected the ID for a broken message'
	assert l.tr_or('m', 'Fallback', {
		'name': 'Anna'
	}) == 'Hi, Anna!', 'tr_or: expected the rendered message'
}

fn test_tr_or_text_is_returned_verbatim() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	// The text is not a pattern: a placeable in it stays literal, so a fallback
	// that needs data is a message, not a text.
	assert l.tr_or('nope', '{ $name }', {}) == '{ $name }', 'tr_or: expected the text verbatim'
}

fn test_tr_opt_renders_a_found_message() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := l.tr_opt('a', {}) or {
		assert false, 'tr_opt: unexpected error "${err.msg()}"'
		return
	}
	assert got == 'A', 'tr_opt: expected "A", got "${got}"'

	// A found message with an empty value is a translation, not a missing ID.
	empty := localizer_bundle({
		'en.ftl': 'a =\n    .title = T'
	})
	empty_l := empty.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	empty_value := empty_l.tr_opt('a', {}) or {
		assert false, 'tr_opt: unexpected error "${err.msg()}"'
		return
	}
	assert empty_value == '', 'tr_opt: expected an empty translation, got "${empty_value}"'
}

fn test_tr_opt_reports_a_missing_id() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	l.tr_opt('nope', {}) or {
		assert err is IntlError, 'tr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == .missing_key, 'tr_opt: expected kind missing_key, got ${err.kind}'
		assert err.msg().contains('message "nope" is not defined'), 'tr_opt: got "${err.msg()}"'
		return
	}
	assert false, 'tr_opt: expected an error for a missing ID'
}

fn test_tr_opt_reports_a_render_error() {
	b := localizer_bundle({
		'en.ftl': 'm = Hi, { $name }!'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	l.tr_opt('m', {}) or {
		assert err is IntlError, 'tr_opt: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('unknown variable "$name"'), 'tr_opt: got "${err.msg()}"'
		return
	}
	assert false, 'tr_opt: expected an error for a missing argument'
}

fn test_has_covers_the_chain() {
	b := localizer_bundle({
		'en.ftl': 'only_en = E\n-b = B'
		'ru.ftl': 'only_ru = R'
	})
	ru := b.localizer('ru', default_locale: 'en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert ru.has('only_ru'), 'has: expected the requested locale message'
	assert ru.has('only_en'), 'has: expected a message the default locale provides'
	assert !ru.has('nope'), 'has: expected false for an unknown ID'
	// A term is reachable only through a reference, so it is not a message.
	assert !ru.has('-b'), 'has: expected false for a term'
}

// localizer_bundle_with_data loads files together with locale data, so a test
// can check which locale's plural rules render a message.
fn localizer_bundle_with_data(files map[string]string, data []LocaleData) &Bundle {
	return testfix.load_files(files, locale_data: data) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return &Bundle{}
	}
}

fn test_tr_pluralizes_by_the_hit_locale() {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: testfix.plural_en
		},
		LocaleData{
			tag:         'ru'
			plural_rule: testfix.plural_ru
		},
	]
	b := localizer_bundle_with_data({
		'en.ftl': 'items = { $count ->\n    [one] one item\n   *[other] { $count } items\n}\nonly_en = { $count ->\n    [one] one thing\n   *[other] many things\n}'
		'ru.ftl': 'items = { $count ->\n    [one] { $count } предмет\n    [few] { $count } предмета\n    [many] { $count } предметов\n   *[other] { $count } предмета\n}'
	}, data)
	ru := b.localizer('ru', default_locale: 'en', bidi_isolation: .on) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	one := ru.tr('items', {
		'count': 1
	})
	assert one == '${fsi}1${pdi} предмет', 'ru one: got "${one}"'
	few := ru.tr('items', {
		'count': 2
	})
	assert few == '${fsi}2${pdi} предмета', 'ru few: got "${few}"'
	many := ru.tr('items', {
		'count': 5
	})
	assert many == '${fsi}5${pdi} предметов', 'ru many: got "${many}"'
	// A message that only the default locale has is rendered with the default's
	// rules: 21 is "one" in Russian but "other" in English.
	got := ru.tr('only_en', {
		'count': 21
	})
	assert got == 'many things', 'fallback data: expected "many things", got "${got}"'
}

fn test_tr_honours_bidi_isolation() {
	b := localizer_bundle({
		'en.ftl': 'm = Hi, { $name }!'
	})
	l := b.localizer('en', bidi_isolation: .off) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('m', {
		'name': 'Анна'
	}) == 'Hi, Анна!', 'tr: expected no isolation marks'
}

// TrAttrCase is one attribute lookup: the loaded files, the requested tag and
// the message ID with the attribute name.
struct TrAttrCase {
	name           string
	files          map[string]string
	default_locale string
	tag            string
	id             string
	attr           string
	args           map[string]Value
	bidi           BidiIsolation
	expected       string
}

const tr_attr_cases = [
	TrAttrCase{
		name:           'attribute of the exact locale'
		files:          {
			'en.ftl':    'login = Sign in\n    .title = Sign in to your account'
			'ru.ftl':    'login = Войти\n    .title = Войти в аккаунт'
			'ru-RU.ftl': 'login = Вход\n    .title = Вход в учётную запись'
		}
		default_locale: 'en'
		tag:            'ru-RU'
		id:             'login'
		attr:           'title'
		expected:       'Вход в учётную запись'
	},
	TrAttrCase{
		name:           'a fallback message brings its attributes'
		files:          {
			'en.ftl': 'login = Sign in\n    .title = Sign in to your account'
		}
		default_locale: 'en'
		tag:            'ru'
		id:             'login'
		attr:           'title'
		expected:       'Sign in to your account'
	},
	TrAttrCase{
		name:           'an attribute does not fall through on its own'
		files:          {
			'en.ftl': 'login = Sign in\n    .title = Sign in to your account'
			'ru.ftl': 'login = Войти'
		}
		default_locale: 'en'
		tag:            'ru'
		id:             'login'
		attr:           'title'
		expected:       'login'
	},
	TrAttrCase{
		name:           'the attribute value is rendered'
		files:          {
			'en.ftl': 'login = Sign in\n    .title = Hi, { $name }!'
		}
		default_locale: 'en'
		tag:            'en'
		id:             'login'
		attr:           'title'
		args:           {
			'name': 'Анна'
		}
		bidi:           .on
		expected:       'Hi, ${fsi}Анна${pdi}!'
	},
	TrAttrCase{
		name:           'the attribute name carries no dot'
		files:          {
			'en.ftl': 'login = Sign in\n    .title = Sign in to your account'
		}
		default_locale: 'en'
		tag:            'en'
		id:             'login'
		attr:           '.title'
		expected:       'login'
	},
	TrAttrCase{
		name:           'a message without attributes has none'
		files:          {
			'en.ftl': 'login = Sign in'
		}
		default_locale: 'en'
		tag:            'en'
		id:             'login'
		attr:           'title'
		expected:       'login'
	},
]

@[assert_continues]
fn test_tr_attr_renders_an_attribute() {
	for c in tr_attr_cases {
		b := localizer_bundle(c.files)
		l := b.localizer(c.tag, default_locale: c.default_locale, bidi_isolation: c.bidi) or {
			assert false, '${c.name}: unexpected error "${err.msg()}"'
			continue
		}
		got := l.tr_attr(c.id, c.attr, c.args)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_tr_attr_leaves_the_message_value_alone() {
	b := localizer_bundle({
		'en.ftl': 'login = Sign in\n    .title = Sign in to your account'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('login', {}) == 'Sign in', 'tr: expected the message value'
	assert l.tr_attr('login', 'title', {}) == 'Sign in to your account', 'tr_attr: expected the attribute'
}

fn test_tr_attr_degrades_a_miss_to_the_id() {
	b := localizer_bundle({
		'en.ftl': 'login = Sign in\n    .title = Sign in to your account'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	// A missing message and a missing attribute are the same kind of miss.
	assert l.tr_attr('nope', 'title', {}) == 'nope', 'tr_attr: expected the ID for a missing message'
	assert l.tr_attr('login', 'nope', {}) == 'login', 'tr_attr: expected the ID for a missing attribute'
}

fn test_tr_attr_opt_reports_a_missing_message() {
	b := localizer_bundle({
		'en.ftl': 'login = Sign in\n    .title = Sign in to your account'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	l.tr_attr_opt('nope', 'title', {}) or {
		assert err is IntlError, 'tr_attr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == .missing_key, 'tr_attr_opt: expected kind missing_key, got ${err.kind}'
		assert err.msg().contains('is not defined'), 'tr_attr_opt: got "${err.msg()}"'
		return
	}
	assert false, 'tr_attr_opt: expected an error for a missing message'
}

fn test_tr_attr_opt_reports_a_missing_attribute() {
	b := localizer_bundle({
		'en.ftl': 'login = Sign in\n    .title = Sign in to your account'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	l.tr_attr_opt('login', 'nope', {}) or {
		assert err is IntlError, 'tr_attr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == .missing_key, 'tr_attr_opt: expected kind missing_key, got ${err.kind}'
		assert err.msg().contains('has no attribute'), 'tr_attr_opt: got "${err.msg()}"'
		return
	}
	assert false, 'tr_attr_opt: expected an error for a missing attribute'
}

fn test_tr_attr_opt_reports_a_render_error() {
	b := localizer_bundle({
		'en.ftl': 'login = Sign in\n    .title = Hi, { $name }!'
	})
	// tr_attr_opt is the reporting variant, so a failed render is an error.
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	l.tr_attr_opt('login', 'title', {}) or {
		assert err is IntlError, 'tr_attr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == .render, 'tr_attr_opt: expected kind render, got ${err.kind}'
		return
	}
	assert false, 'tr_attr_opt: expected a render error'
}

fn test_has_attr_mirrors_tr_attr() {
	b := localizer_bundle({
		'en.ftl': 'login = Sign in\n    .title = Sign in to your account\nplain = Plain'
		'ru.ftl': 'login = Войти'
	})
	ru := b.localizer('ru') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	// A fallback message brings its attributes.
	en := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert en.has_attr('login', 'title'), 'has_attr: expected true for an attribute'
	assert !en.has_attr('login', 'nope'), 'has_attr: expected false for an unknown attribute'
	assert !en.has_attr('plain', 'title'), 'has_attr: expected false for a message without attributes'
	assert !en.has_attr('nope', 'title'), 'has_attr: expected false for an unknown ID'
	// The hit locale shadows the message, so its attributes do not fall
	// through to the default locale.
	assert !ru.has_attr('login', 'title'), 'has_attr: expected false when the hit locale lacks the attribute'
}

fn test_tr_attr_degrades_a_broken_attribute_to_the_id() {
	b := localizer_bundle({
		'en.ftl': 'login = Sign in\n    .title = Hi, { $name }!'
	})
	l := b.localizer('en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr_attr('login', 'title', {}) == 'login', 'tr_attr: expected the ID for a missing argument'
}

fn test_tr_attr_honours_bidi_isolation() {
	b := localizer_bundle({
		'en.ftl': 'login = Sign in\n    .title = Hi, { $name }!'
	})
	l := b.localizer('en', bidi_isolation: .off) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr_attr('login', 'title', {
		'name': 'Анна'
	}) == 'Hi, Анна!', 'tr_attr: expected no isolation marks'
}

fn test_tr_attr_pluralizes_by_the_hit_locale() {
	data := [
		LocaleData{
			tag:         'en'
			plural_rule: testfix.plural_en
		},
		LocaleData{
			tag:         'ru'
			plural_rule: testfix.plural_ru
		},
	]
	b := localizer_bundle_with_data({
		'en.ftl': 'cart = Cart\n    .summary = { $count ->\n        [one] one item\n       *[other] { $count } items\n    }'
		'ru.ftl': 'cart = Корзина\n    .summary = { $count ->\n        [one] { $count } предмет\n        [few] { $count } предмета\n        [many] { $count } предметов\n       *[other] { $count } предмета\n    }'
	}, data)
	ru := b.localizer('ru', bidi_isolation: .on) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	got := ru.tr_attr('cart', 'summary', {
		'count': 2
	})
	assert got == '${fsi}2${pdi} предмета', 'tr_attr ru few: got "${got}"'
}

fn test_tr_finds_entries_in_a_large_catalog() {
	mut lines := []string{cap: 10_000}
	for i in 0 .. 10_000 {
		lines << 'm${i} = value ${i}'
	}
	// The target entry is last, and the reference points at the first one, so
	// both ends of the catalog are resolved through the id index.
	lines << 'tail = { m0 }'
	b := localizer_bundle({
		'en.ftl': lines.join('\n')
	})
	l := b.localizer('en', bidi_isolation: .off) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('m9999', {}) == 'value 9999', 'large catalog: expected the last entry'
	assert l.tr('tail', {}) == 'value 0', 'large catalog: expected the reference to resolve'
}

fn test_message_locale_and_has_local() {
	b := testfix.load_files({
		'en.ftl': 'hello = Hello'
		'ru.ftl': 'ru = Ru'
	}) or {
		assert false, 'load_files: unexpected error "${err.msg()}"'
		return
	}
	l := b.localizer('ru', default_locale: 'en') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	ru_locale := l.message_locale('ru') or { '' }
	hello_locale := l.message_locale('hello') or { '' }
	assert ru_locale == 'ru', 'message_locale("ru"): expected "ru", got "${ru_locale}"'
	assert hello_locale == 'en', 'message_locale("hello"): expected "en", got "${hello_locale}"'
	assert l.has_local('ru'), 'has_local("ru"): expected true'
	assert !l.has_local('hello'), 'has_local("hello"): expected false'
	if _ := l.message_locale('missing') {
		assert false, 'message_locale("missing"): expected none'
	}
}

fn test_localizer_without_default_ends_at_the_language() {
	b := localizer_bundle({
		'de.ftl': 'a = A'
	})
	l := b.localizer('de-AT') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.locale() == 'de', 'locale: expected "de", got "${l.locale()}"'
	assert l.fallbacks == ['de'], 'chain: expected ["de"], got ${l.fallbacks}'
}

fn test_localizer_without_default_degrades_a_missing_message_to_its_id() {
	b := localizer_bundle({
		'en.ftl': 'only_en = English'
		'ru.ftl': 'only_ru = Русский'
	})
	l := b.localizer('ru') or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('only_en', {}) == 'only_en', 'tr: expected the ID without a default fallback'
	l.tr_opt('only_en', {}) or {
		assert err is IntlError, 'tr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == .missing_key, 'tr_opt: expected kind missing_key, got ${err.kind}'
		return
	}
	assert false, 'tr_opt: expected an error for a missing message without a default'
}

fn test_localizer_without_default_rejects_an_unloaded_tag() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	b.localizer('de') or {
		assert err is IntlError, 'localizer: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_locale, 'localizer: expected kind invalid_locale, got ${err.kind}'
		assert err.msg().contains('no default fallback is configured'), 'localizer: got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error for an unloaded tag without a default'
}

fn test_localizer_rejects_an_empty_default() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	b.localizer('en', default_locale: '') or {
		assert err is IntlError, 'localizer: expected IntlError, got "${err.msg()}"'
		assert err.msg().contains('must not be empty'), 'localizer: got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error for an empty default locale'
}

fn test_localizer_enforces_the_output_budget() {
	b := localizer_bundle({
		'en.ftl': 'big = ' + 'x'.repeat(64)
	})
	l := b.localizer('en', max_output_bytes: 32) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('big', {}) == 'big', 'tr: an oversized render must degrade to the id'
	l.tr_opt('big', {}) or {
		assert err is IntlError, 'tr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == .render, 'tr_opt: expected kind render, got ${err.kind}'
		assert err.msg().contains('output exceeds 32 bytes'), 'tr_opt: got "${err.msg()}"'
		return
	}
	assert false, 'tr_opt: expected an output budget error'
}

fn test_localizer_enforces_the_expansion_budget() {
	mut lines := []string{cap: 21}
	lines << 'm0 = x'
	for i in 1 .. 21 {
		lines << 'm${i} = { m${i - 1} }{ m${i - 1} }'
	}
	b := localizer_bundle({
		'en.ftl': lines.join('\n')
	})
	l := b.localizer('en', max_expansions: 10) or {
		assert false, 'localizer: unexpected error "${err.msg()}"'
		return
	}
	assert l.tr('m20', {}) == 'm20', 'tr: an over-expanded render must degrade to the id'
	l.tr_opt('m20', {}) or {
		assert err is IntlError, 'tr_opt: expected IntlError, got "${err.msg()}"'
		assert err.kind == .render, 'tr_opt: expected kind render, got ${err.kind}'
		assert err.msg().contains('more than 10 references'), 'tr_opt: got "${err.msg()}"'
		return
	}
	assert false, 'tr_opt: expected an expansion budget error'
}

fn test_localizer_rejects_non_positive_limits() {
	b := localizer_bundle({
		'en.ftl': 'a = A'
	})
	b.localizer('en', max_output_bytes: 0) or {
		assert err is IntlError, 'localizer: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'localizer: expected kind invalid_data, got ${err.kind}'
		assert err.msg().contains('max_output_bytes must be positive'), 'localizer: got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error for max_output_bytes = 0'
	b.localizer('en', max_expansions: 0) or {
		assert err is IntlError, 'localizer: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'localizer: expected kind invalid_data, got ${err.kind}'
		assert err.msg().contains('max_expansions must be positive'), 'localizer: got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error for max_expansions = 0'
}
