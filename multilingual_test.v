module intl

import intl.internal.testfix

// multilingual_dir holds a three-locale tree: a default `en`, a `ru` split
// across two files and a `ru-RU` override that defines only one message.
const multilingual_dir = 'testdata/multilingual'

// multilingual_locale_data is the data the fixtures render with: `ru-RU` has no
// entry on purpose, so its messages must fall back to the `ru` rules.
fn multilingual_locale_data() []LocaleData {
	return [
		LocaleData{
			tag:         'en'
			plural_rule: testfix.plural_en
		},
		LocaleData{
			tag:         'ru'
			plural_rule: testfix.plural_ru
		},
	]
}

fn multilingual_bundle() &Bundle {
	return load_dir(multilingual_dir, default_locale: 'en', locale_data: multilingual_locale_data()) or {
		assert false, 'load_dir: unexpected error "${err.msg()}"'
		return &Bundle{}
	}
}

// multilingual_localizer resolves a tag against the fixture bundle. Isolation
// is off so the expectations stay readable; marks are checked elsewhere.
fn multilingual_localizer(b &Bundle, tag string) &Localizer {
	return b.localizer(tag, bidi_isolation: .off) or {
		panic('localizer "${tag}": unexpected error "${err.msg()}"')
	}
}

fn test_multilingual_bundle_merges_the_locale_tree() {
	b := multilingual_bundle()
	assert b.locales() == ['en', 'ru', 'ru-RU'], 'locales: expected ["en", "ru", "ru-RU"], got ${b.locales()}'
	assert b.default_locale == 'en', 'default_locale: expected "en", got "${b.default_locale}"'
	assert b.has_locale('RU-ru'), 'has_locale: expected "RU-ru" to resolve to "ru-RU"'
}

// MultilingualTrCase is one end-to-end lookup: the requested tag, the message
// ID with its arguments and the text the whole bundle must produce.
struct MultilingualTrCase {
	name     string
	tag      string
	id       string
	args     map[string]Value
	expected string
}

const multilingual_tr_cases = [
	MultilingualTrCase{
		name:     'region override with its own term'
		tag:      'ru-RU'
		id:       'welcome'
		expected: 'Здравствуйте, Aurora'
	},
	MultilingualTrCase{
		name:     'language term for the language message'
		tag:      'ru'
		id:       'welcome'
		expected: 'Добро пожаловать в Аврора'
	},
	MultilingualTrCase{
		name:     'default locale term for a fallback message'
		tag:      'de'
		id:       'welcome'
		expected: 'Welcome to Aurora'
	},
	MultilingualTrCase{
		name:     'string select falls back to the language'
		tag:      'ru-RU'
		id:       'nav'
		args:     {
			'section': 'home'
		}
		expected: 'Главная'
	},
	MultilingualTrCase{
		name:     'string select default variant'
		tag:      'ru-RU'
		id:       'nav'
		args:     {
			'section': 'profile'
		}
		expected: 'Меню'
	},
	MultilingualTrCase{
		name:     'string select in the default locale'
		tag:      'en'
		id:       'nav'
		args:     {
			'section': 'cart'
		}
		expected: 'Cart'
	},
	MultilingualTrCase{
		name:     'ru few'
		tag:      'ru'
		id:       'items'
		args:     {
			'count': 2
		}
		expected: '2 предмета'
	},
	MultilingualTrCase{
		name:     'ru many'
		tag:      'ru'
		id:       'items'
		args:     {
			'count': 5
		}
		expected: '5 предметов'
	},
	MultilingualTrCase{
		name:     'ru one'
		tag:      'ru-RU'
		id:       'items'
		args:     {
			'count': 21
		}
		expected: '21 предмет'
	},
	MultilingualTrCase{
		name:     'en plural for a default-only message'
		tag:      'en'
		id:       'items'
		args:     {
			'count': 1
		}
		expected: '1 item'
	},
	MultilingualTrCase{
		name:     'fallback message keeps the default rules'
		tag:      'ru'
		id:       'legacy'
		args:     {
			'count': 21
		}
		expected: '21 legacy items'
	},
	MultilingualTrCase{
		name:     'merged file of a language'
		tag:      'ru-RU'
		id:       'footer'
		expected: 'Русский подвал'
	},
	MultilingualTrCase{
		name:     'default footer'
		tag:      'de'
		id:       'footer'
		expected: 'English footer'
	},
]

@[assert_continues]
fn test_multilingual_tr_covers_fallback_terms_select_and_plural() {
	b := multilingual_bundle()
	for c in multilingual_tr_cases {
		l := multilingual_localizer(b, c.tag)
		got := l.tr(c.id, c.args)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

// MultilingualAttrCase is one attribute lookup against the same bundle.
struct MultilingualAttrCase {
	name     string
	tag      string
	id       string
	attr     string
	args     map[string]Value
	expected string
}

const multilingual_attr_cases = [
	MultilingualAttrCase{
		name:     'attribute of the exact locale'
		tag:      'en'
		id:       'cart'
		attr:     'summary'
		args:     {
			'count': 1
		}
		expected: '1 item in the cart'
	},
	MultilingualAttrCase{
		name:     'attribute of the language'
		tag:      'ru-RU'
		id:       'cart'
		attr:     'summary'
		args:     {
			'count': 2
		}
		expected: '2 предмета в корзине'
	},
	MultilingualAttrCase{
		name:     'attribute pluralizes by the hit locale'
		tag:      'ru-RU'
		id:       'cart'
		attr:     'summary'
		args:     {
			'count': 5
		}
		expected: '5 предметов в корзине'
	},
	MultilingualAttrCase{
		name:     'attribute of a default-only message'
		tag:      'de'
		id:       'cart'
		attr:     'summary'
		args:     {
			'count': 2
		}
		expected: '2 items in the cart'
	},
]

@[assert_continues]
fn test_multilingual_tr_attr_renders_through_the_chain() {
	b := multilingual_bundle()
	for c in multilingual_attr_cases {
		l := multilingual_localizer(b, c.tag)
		got := l.tr_attr(c.id, c.attr, c.args)
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_multilingual_value_and_attribute_are_independent() {
	b := multilingual_bundle()
	l := multilingual_localizer(b, 'ru-RU')
	assert l.tr('cart', {}) == 'Корзина', 'tr: expected the ru value, got "${l.tr('cart', {})}"'
	assert l.tr_attr('cart', 'summary', {
		'count': 1
	}) == '1 предмет в корзине', 'tr_attr: expected the ru attribute'
}
