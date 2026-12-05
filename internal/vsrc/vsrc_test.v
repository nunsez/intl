module vsrc

// LiteralCase is one string with its expected V source literal.
struct LiteralCase {
	input    string
	expected string
}

const literal_cases = [
	LiteralCase{'USD', "'USD'"},
	LiteralCase{'A$', "'A$'"},
	LiteralCase{'₽', "'₽'"},
	LiteralCase{"a'b", '"a\'b"'},
	LiteralCase{'a\'b"c', '\'a\\\'b"c\''},
	LiteralCase{'a\\b', "'a\\\\b'"},
	LiteralCase{'a\${x}b', "'a\\\${x}b'"},
	LiteralCase{'\u00a0', "'\\u00a0'"},
]

@[assert_continues]
fn test_literal() {
	for case in literal_cases {
		got := literal(case.input)
		assert got == case.expected, 'literal("${case.input}"): expected ${case.expected}, got ${got}'
	}
}

fn test_max_len() {
	assert max_len([]) == 0, 'max_len: expected 0 for an empty slice'
	assert max_len(['a', 'abc', 'ab']) == 3, 'max_len: expected the longest value'
}
