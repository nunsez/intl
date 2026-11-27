module cldr

// all must not ship two entries for one tag: Bundle rejects duplicate tags at
// load time, so a duplicate here would make every load fail.
fn test_all_has_unique_tags() {
	data := all()
	for i, d in data {
		for other in data[i + 1..] {
			assert d.tag != other.tag, 'all(): duplicate tag "${d.tag}"'
		}
	}
}

// tags must list exactly the shipped locales, sorted: a caller uses it as the
// available list for negotiate before any data is built.
fn test_tags_lists_the_shipped_locales_in_order() {
	assert tags() == ['ar', 'de', 'en', 'es', 'fr', 'hi', 'ja', 'ko', 'pl', 'pt', 'ru', 'zh']
	assert tags() == all().map(it.tag), 'tags(): does not match all()'
}

// locale must return exactly the entry all() ships for the same tag, so a
// runtime that builds one locale formats the same way as a loader that got the
// whole set.
fn test_locale_matches_all() {
	for data in all() {
		got := locale(data.tag) or { panic('locale("${data.tag}"): missing data') }
		assert got.tag == data.tag, 'locale("${data.tag}"): got tag "${got.tag}"'
		assert got.number.decimal == data.number.decimal, 'locale("${data.tag}"): decimal pattern differs'
		assert got.number.currency == data.number.currency, 'locale("${data.tag}"): currency pattern differs'
		assert got.datetime_patterns == data.datetime_patterns, 'locale("${data.tag}"): date-time patterns differ'
	}
}

// Tags are normalized the way loaders normalize them, so a caller can pass the
// raw header value and still get the shipped data.
fn test_locale_normalizes_tag() {
	for raw in ['EN', 'eN', 'ZH'] {
		got := locale(raw) or { panic('locale("${raw}"): missing data') }
		assert got.tag == raw.to_lower_ascii(), 'locale("${raw}"): got tag "${got.tag}"'
	}
}

// A tag without shipped data is a normal lookup miss, not an error path: the
// caller's fallback chain decides what to do next.
fn test_locale_returns_none_for_unknown_tags() {
	for tag in ['', 'xx', 'en-US', 'ru-RU-x-foo', 'ru_RU'] {
		if _ := locale(tag) {
			assert false, 'locale("${tag}"): expected none'
		}
	}
}
