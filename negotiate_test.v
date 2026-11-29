module intl

import intl.internal.testfix

struct NegotiateCase {
	name      string
	header    string
	available []string
	expected  []string
}

const negotiate_cases = [
	NegotiateCase{
		name:      'empty header'
		header:    ''
		available: ['en', 'ru']
		expected:  []string{}
	},
	NegotiateCase{
		name:      'no acceptable locale'
		header:    'de'
		available: ['en', 'ru']
		expected:  []string{}
	},
	NegotiateCase{
		name:      'empty available'
		header:    'en'
		available: []string{}
		expected:  []string{}
	},
	NegotiateCase{
		name:      'exact match'
		header:    'ru'
		available: ['en', 'ru']
		expected:  ['ru']
	},
	NegotiateCase{
		name:      'region falls back to the language'
		header:    'ru-RU'
		available: ['en', 'ru']
		expected:  ['ru']
	},
	NegotiateCase{
		name:      'lookup returns the most specific available locale'
		header:    'ru-RU'
		available: ['en', 'ru', 'ru-RU']
		expected:  ['ru-RU']
	},
	NegotiateCase{
		name:      'a bare language does not match a region'
		header:    'en'
		available: ['en-US', 'ru']
		expected:  []string{}
	},
	NegotiateCase{
		name:      'lookup truncates to the most specific available locale'
		header:    'zh-Hant-TW'
		available: ['zh', 'zh-Hant']
		expected:  ['zh-Hant']
	},
	NegotiateCase{
		name:      'q orders the result'
		header:    'ru;q=0.5, en;q=0.9'
		available: ['ru', 'en']
		expected:  ['en', 'ru']
	},
	NegotiateCase{
		name:      'a missing q is 1'
		header:    'ru, en;q=0.9'
		available: ['en', 'ru']
		expected:  ['ru', 'en']
	},
	NegotiateCase{
		name:      'equal q keeps the header order'
		header:    'en;q=0.5, ru;q=0.5'
		available: ['ru', 'en']
		expected:  ['en', 'ru']
	},
	NegotiateCase{
		name:      'q=0 excludes a tag'
		header:    'ru;q=0, en'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'a wildcard takes the caller order'
		header:    '*'
		available: ['ru', 'en']
		expected:  ['ru', 'en']
	},
	NegotiateCase{
		name:      'a wildcard fills in after a specific range'
		header:    'ru;q=0.5, *;q=0.1'
		available: ['en', 'ru']
		expected:  ['ru', 'en']
	},
	NegotiateCase{
		name:      'q=0 excludes a tag a wildcard accepts'
		header:    'ru;q=0, *'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'a q=0 wildcard excludes everything'
		header:    '*;q=0'
		available: ['en', 'ru']
		expected:  []string{}
	},
	NegotiateCase{
		name:      'a specific range outranks a q=0 wildcard'
		header:    'en, *;q=0'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'q outranks a more specific range'
		header:    'en-US;q=0.5, en;q=0.9, ru;q=0.7'
		available: ['en', 'ru']
		expected:  ['en', 'ru']
	},
	NegotiateCase{
		name:      'a range does not outrank a higher q of its fallback'
		header:    'en-US;q=0.5, en;q=0.9'
		available: ['en-US', 'en']
		expected:  ['en', 'en-US']
	},
	NegotiateCase{
		name:      'a q=0 range keeps a tag a higher q accepts'
		header:    'ru-RU;q=0, ru;q=0.9'
		available: ['ru', 'ru-RU']
		expected:  ['ru']
	},
	NegotiateCase{
		name:      'a wildcard never outranks a range that names the tag'
		header:    '*;q=0.9, ru;q=0.5'
		available: ['en', 'ru']
		expected:  ['en', 'ru']
	},
	NegotiateCase{
		name:      'a q=0 range loses to a less specific wildcard for another tag'
		header:    'ru;q=0, *'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'malformed entries are ignored'
		header:    ';;;, ru, en!'
		available: ['en', 'ru']
		expected:  ['ru']
	},
	NegotiateCase{
		name:      'an invalid q drops the entry'
		header:    'ru;q=abc, en'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'a q above 1 drops the entry'
		header:    'ru;q=1.5, en'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'a negative q drops the entry'
		header:    'ru;q=-0.1, en'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'a NaN q drops the entry'
		header:    'ru;q=nan, en'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'an infinite q drops the entry'
		header:    'ru;q=inf, en'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'a negative infinite q drops the entry'
		header:    'ru;q=-inf, en'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'q is case-insensitive'
		header:    'ru;Q=0.5, en;q=0.9'
		available: ['en', 'ru']
		expected:  ['en', 'ru']
	},
	NegotiateCase{
		name:      'spaces are ignored'
		header:    ' ru ; q=0.8 , en;q=0.9 '
		available: ['en', 'ru']
		expected:  ['en', 'ru']
	},
	NegotiateCase{
		name:      'unknown parameters are ignored'
		header:    'ru;level=1, en;q=0.9'
		available: ['en', 'ru']
		expected:  ['ru', 'en']
	},
	NegotiateCase{
		name:      'available tags are normalized'
		header:    'en'
		available: ['EN']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'duplicate available tags collapse'
		header:    'en'
		available: ['EN', 'en']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'invalid available tags are skipped'
		header:    'ru'
		available: ['bad!', 'ru']
		expected:  ['ru']
	},
	NegotiateCase{
		name:      'a tag is listed once'
		header:    'en, en-US'
		available: ['en']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'lookup truncates a region to the language'
		header:    'en-US'
		available: ['en']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'lookup truncates a script and region to the language'
		header:    'zh-Hant-TW'
		available: ['zh']
		expected:  ['zh']
	},
	NegotiateCase{
		name:      'lookup keeps the exact match when it exists'
		header:    'zh-Hant-TW'
		available: ['zh', 'zh-Hant', 'zh-Hant-TW']
		expected:  ['zh-Hant-TW']
	},
	NegotiateCase{
		name:      'q=0 excludes only the lookup match'
		header:    'ru-RU;q=0, *'
		available: ['ru', 'ru-RU']
		expected:  ['ru']
	},
]

@[assert_continues]
fn test_negotiate() {
	for c in negotiate_cases {
		got := negotiate(c.header, c.available)
		assert got == c.expected, '${c.name}: expected ${c.expected}, got ${got}'
	}
}

// test_negotiate_rejects_an_oversized_header pins the resource limits: an
// untrusted Accept-Language header must not drive an unbounded number of tag
// parses or comparisons, and the answer must stay deterministic.
fn test_negotiate_rejects_an_oversized_header() {
	available := ['en', 'ru']

	// One entry past the range limit rejects the whole header.
	over_ranges := 'de;q=0.1,'.repeat(32) + 'en'
	assert negotiate(over_ranges, available) == []string{}

	// Exactly at the limit the header is still honoured.
	at_limit := 'de;q=0.1,'.repeat(31) + 'en'
	assert negotiate(at_limit, available) == ['en']

	// A header past the byte limit is rejected without parsing its entries.
	over_bytes := 'en;q=0.9,'.repeat(10_000) + 'ru;q=0.5'
	assert negotiate(over_bytes, available) == []string{}
	assert negotiate(over_bytes, available) == negotiate(over_bytes, available)
}

// test_negotiate_agrees_with_localizer pins the contract a caller relies on:
// the first ranked tag is exactly the locale localizer would resolve for the
// most preferred range, and an empty result means "use the default".
fn test_negotiate_agrees_with_localizer() {
	b := testfix.load_files({
		'en.ftl': 'hello = Hello'
		'ru.ftl': 'hello = Привет'
	}) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	for header in ['ru-RU', 'en-GB', 'de'] {
		ranked := negotiate(header, b.locales())
		l := b.localizer(header, default_locale: 'en') or {
			assert false, "localizer('${header}'): ${err.msg()}"
			continue
		}
		want := if ranked.len > 0 { ranked[0] } else { 'en' }
		assert l.locale() == want, '${header}: localizer "${l.locale()}", negotiate "${want}"'
	}
}

// malformed_header_cases are Accept-Language headers a client or an attacker
// can send: empty entries, junk parameters, a NUL byte, a wildcard, a repeated
// q and an overlong tag. None may panic, and each must keep the documented
// meaning of "an empty result means use the default".
const malformed_header_cases = [
	NegotiateCase{
		name:      'empty entries'
		header:    ',,,'
		available: ['en', 'ru']
		expected:  []string{}
	},
	NegotiateCase{
		name:      'wildcard keeps the caller order'
		header:    '*'
		available: ['en', 'ru']
		expected:  ['en', 'ru']
	},
	NegotiateCase{
		name:      'q without a value'
		header:    'en;q='
		available: ['en', 'ru']
		expected:  []string{}
	},
	NegotiateCase{
		name:      'unknown parameter'
		header:    'en;q=0.9;foo=bar'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'nul byte in a range'
		header:    'en\x00,ru'
		available: ['en', 'ru']
		expected:  ['ru']
	},
	NegotiateCase{
		name:      'padded entries'
		header:    '  en  ,  ru  '
		available: ['en', 'ru']
		expected:  ['en', 'ru']
	},
	NegotiateCase{
		name:      'repeated q'
		header:    'en;q=0.5;q=0.9'
		available: ['en', 'ru']
		expected:  ['en']
	},
	NegotiateCase{
		name:      'case and subtag normalization'
		header:    'EN-us'
		available: ['en-US', 'en']
		expected:  ['en-US']
	},
	NegotiateCase{
		name:      'q overflowing to infinity'
		header:    'en;q=1e999'
		available: ['en', 'ru']
		expected:  []string{}
	},
	NegotiateCase{
		name:      'overlong subtag'
		header:    'en-US-x-' + 'a'.repeat(5000)
		available: ['en']
		expected:  []string{}
	},
]

@[assert_continues]
fn test_negotiate_survives_malformed_headers() {
	for c in malformed_header_cases {
		got := negotiate(c.header, c.available)
		assert got == c.expected, '${c.name}: expected ${c.expected}, got ${got}'
		assert negotiate(c.header, c.available) == got, '${c.name}: the result must be deterministic'
	}
}
