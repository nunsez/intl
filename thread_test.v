module intl

import sync
import intl.internal.testfix

// thread_dir is the three-locale fixture tree: a default locale, a language
// split across two files and a region override, so one bundle exercises
// fallback, terms, attributes, select and plural at once.
const thread_dir = 'testdata/multilingual'

const thread_workers = 8
const thread_rounds = 40

// thread_locale_data supplies plural rules for the fixture locales. ru-RU has
// no entry on purpose, so its messages pluralize by the ru rules of the chain.
fn thread_locale_data() []LocaleData {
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

// thread_bundle loads the fixture tree once and shares it between all workers.
fn thread_bundle() &Bundle {
	return load_dir(thread_dir, default_locale: 'en', locale_data: thread_locale_data()) or {
		panic('thread fixture: unexpected load error "${err.msg()}"')
	}
}

// ThreadCase is one lookup a worker repeats against the shared bundle. An empty
// attr selects tr, otherwise the attribute is rendered through tr_attr.
struct ThreadCase {
	name     string
	tag      string
	id       string
	attr     string
	args     map[string]Value
	expected string
}

const thread_cases = [
	ThreadCase{
		name:     'default locale message'
		tag:      'en'
		id:       'welcome'
		expected: 'Welcome to Aurora'
	},
	ThreadCase{
		name:     'language message and term'
		tag:      'ru'
		id:       'welcome'
		expected: 'Добро пожаловать в Аврора'
	},
	ThreadCase{
		name:     'region override with its own term'
		tag:      'ru-RU'
		id:       'welcome'
		expected: 'Здравствуйте, Aurora'
	},
	ThreadCase{
		name:     'unavailable locale falls back to the default'
		tag:      'de'
		id:       'welcome'
		expected: 'Welcome to Aurora'
	},
	ThreadCase{
		name:     'string select of the language'
		tag:      'ru-RU'
		id:       'nav'
		args:     {
			'section': 'home'
		}
		expected: 'Главная'
	},
	ThreadCase{
		name:     'string select of the default locale'
		tag:      'en'
		id:       'nav'
		args:     {
			'section': 'cart'
		}
		expected: 'Cart'
	},
	ThreadCase{
		name:     'ru few'
		tag:      'ru'
		id:       'items'
		args:     {
			'count': 2
		}
		expected: '2 предмета'
	},
	ThreadCase{
		name:     'ru many'
		tag:      'ru'
		id:       'items'
		args:     {
			'count': 5
		}
		expected: '5 предметов'
	},
	ThreadCase{
		name:     'ru one through the region fallback'
		tag:      'ru-RU'
		id:       'items'
		args:     {
			'count': 21
		}
		expected: '21 предмет'
	},
	ThreadCase{
		name:     'en one'
		tag:      'en'
		id:       'items'
		args:     {
			'count': 1
		}
		expected: '1 item'
	},
	ThreadCase{
		name:     'fallback message keeps the default rules'
		tag:      'ru'
		id:       'legacy'
		args:     {
			'count': 21
		}
		expected: '21 legacy items'
	},
	ThreadCase{
		name:     'merged file of the language'
		tag:      'ru-RU'
		id:       'footer'
		expected: 'Русский подвал'
	},
	ThreadCase{
		name:     'default footer for an unavailable locale'
		tag:      'de'
		id:       'footer'
		expected: 'English footer'
	},
	ThreadCase{
		name:     'attribute of the language'
		tag:      'ru-RU'
		id:       'cart'
		attr:     'summary'
		args:     {
			'count': 3
		}
		expected: '3 предмета в корзине'
	},
	ThreadCase{
		name:     'attribute of the default locale'
		tag:      'en'
		id:       'cart'
		attr:     'summary'
		args:     {
			'count': 1
		}
		expected: '1 item in the cart'
	},
]

// thread_render_all renders every case rounds times, each with a Localizer of
// its own, and returns the mismatches. The bundle is shared, the Localizers are
// not: this is the per-request shape the bundle must support.
fn thread_render_all(b &Bundle, rounds int) []string {
	mut failures := []string{}
	for _ in 0 .. rounds {
		for c in thread_cases {
			l := b.localizer(c.tag, bidi_isolation: .off) or {
				failures << '${c.name}: localizer error "${err.msg()}"'
				continue
			}
			if !l.has(c.id) {
				failures << '${c.name}: expected has("${c.id}") to be true'
			}
			got := if c.attr == '' {
				l.tr(c.id, c.args)
			} else {
				l.tr_attr(c.id, c.attr, c.args)
			}
			if got != c.expected {
				failures << '${c.name}: expected "${c.expected}", got "${got}"'
			}
		}
	}
	return failures
}

fn test_concurrent_tr_on_a_shared_bundle() {
	b := thread_bundle()
	results := chan []string{cap: thread_workers}
	mut wg := sync.new_waitgroup()
	for _ in 0 .. thread_workers {
		wg.go(fn [b, results] () {
			results <- thread_render_all(b, thread_rounds)
		})
	}
	wg.wait()
	results.close()
	mut failures := []string{}
	for _ in 0 .. thread_workers {
		failures << <-results
	}
	assert failures.len == 0, 'concurrent tr:\n${failures.join('\n')}'
	// A concurrent reader must not leave the bundle in another state: the same
	// cases still render and the load-time fields still hold their values.
	leftovers := thread_render_all(b, 1)
	assert leftovers.len == 0, 'bundle after concurrent reads:\n${leftovers.join('\n')}'
	assert b.locales() == ['en', 'ru', 'ru-RU'], 'locales after concurrent reads: expected ["en", "ru", "ru-RU"], got ${b.locales()}'
	assert b.default_locale == 'en', 'default_locale after concurrent reads: expected "en", got "${b.default_locale}"'
}

// thread_render_isolated renders one message with the isolation of the given
// Localizer. Two Localizers of one bundle must not share that setting.
fn thread_render_isolated(b &Bundle, bidi BidiIsolation) string {
	l := b.localizer('ru', bidi_isolation: bidi) or {
		return 'localizer error "${err.msg()}"'
	}
	return l.tr('items', {
		'count': 2
	})
}

fn test_concurrent_localizers_keep_their_own_bidi_setting() {
	b := thread_bundle()
	results := chan string{cap: thread_workers}
	mut wg := sync.new_waitgroup()
	for i in 0 .. thread_workers {
		on := i % 2 == 0
		wg.go(fn [b, results, on] () {
			bidi := if on { BidiIsolation.on } else { BidiIsolation.off }
			expected := if on { '${fsi}2${pdi} предмета' } else { '2 предмета' }
			got := thread_render_isolated(b, bidi)
			if got != expected {
				results <- 'isolation ${on}: expected "${expected}", got "${got}"'
			} else {
				results <- ''
			}
		})
	}
	wg.wait()
	results.close()
	mut failures := []string{}
	for _ in 0 .. thread_workers {
		part := <-results
		if part != '' {
			failures << part
		}
	}
	assert failures.len == 0, 'concurrent bidi isolation:\n${failures.join('\n')}'
}
