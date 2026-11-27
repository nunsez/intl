module parser

// DuplicateStrCase is a resource with one duplicate and the text it must
// produce. The expected strings are the ones the loader and the checker print.
struct DuplicateStrCase {
	name     string
	text     string
	expected string
}

const duplicate_str_cases = [
	DuplicateStrCase{'message id', 'a = One\na = Two\n', 'duplicate message id "a"'},
	DuplicateStrCase{'term id', '-brand = One\n-brand = Two\n', 'duplicate term id "-brand"'},
	DuplicateStrCase{'message attribute', 'a = One\n    .title = A\n    .title = B\n', 'duplicate attribute ".title" on message "a"'},
	DuplicateStrCase{'term attribute', '-brand = One\n    .title = A\n    .title = B\n', 'duplicate attribute ".title" on term "-brand"'},
]

@[assert_continues]
fn test_duplicates_formats_each_kind() {
	for case in duplicate_str_cases {
		found := duplicates(parse_ok(case.text))
		assert found.len == 1, '${case.name}: expected 1 duplicate, got ${found.len}'
		assert found[0].str() == case.expected, '${case.name}: expected "${case.expected}", got "${found[0]}"'
	}
}

fn test_duplicates_of_an_empty_resource() {
	found := duplicates(parse_ok(''))
	assert found.len == 0, 'empty: expected no duplicates, got ${found.len}'
}

fn test_duplicates_reports_every_repeat() {
	found := duplicates(parse_ok('a = One\na = Two\na = Three\n'))
	assert found.len == 2, 'repeats: expected 2 duplicates, got ${found.len}'
	assert found[0].first == 0 && found[0].second == 1, 'repeats: expected 0 -> 1, got ${found[0].first} -> ${found[0].second}'
	assert found[1].first == 0 && found[1].second == 2, 'repeats: expected 0 -> 2, got ${found[1].first} -> ${found[1].second}'
}

fn test_duplicates_keeps_namespaces_apart() {
	found := duplicates(parse_ok('a = One\n-a = Two\n'))
	assert found.len == 0, 'namespaces: expected no duplicates, got ${found.len}'
	// One attribute name on two entries is not a duplicate either: attributes
	// only repeat within their own entry.
	found_attributes := duplicates(parse_ok('a = One\n    .title = A\nb = Two\n    .title = B\n'))
	assert found_attributes.len == 0, 'attributes: expected no duplicates, got ${found_attributes.len}'
}

fn test_duplicates_follows_entry_order() {
	text := 'a = One\n    .title = A\n    .title = B\na = Two\n-brand = One\n-brand = Two\n'
	found := duplicates(parse_ok(text))
	assert found.len == 3, 'order: expected 3 duplicates, got ${found.len}'
	assert found[0].attribute == 'title', 'order: expected the attribute first, got "${found[0]}"'
	assert found[1].kind == .message && found[1].second == 1, 'order: expected the second message, got "${found[1]}"'
	assert found[2].kind == .term && found[2].second == 1, 'order: expected the second term, got "${found[2]}"'
}
