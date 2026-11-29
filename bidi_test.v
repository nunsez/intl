module intl

import parser

// The isolation tests spell the marks out as code points, so the library
// constants are not their own oracle.
const fsi_rune = rune(0x2068)
const pdi_rune = rune(0x2069)

// BidiCase is one isolation case: the Fluent source, the arguments, the
// isolation mode and the exact expected text.
struct BidiCase {
	name     string
	input    string
	args     map[string]Value
	bidi     BidiIsolation
	expected string
}

const bidi_cases = [
	BidiCase{
		name:     'text around a placeable stays unmarked'
		input:    'm = a{ $x }b'
		args:     {
			'x': 'y'
		}
		bidi:     .on
		expected: 'a\u2068y\u2069b'
	},
	BidiCase{
		name:     'adjacent placeables are isolated one by one'
		input:    'm = { $x }{ $y }'
		args:     {
			'x': 'a'
			'y': 'b'
		}
		bidi:     .on
		expected: '\u2068a\u2069\u2068b\u2069'
	},
	BidiCase{
		name:     'a select itself is not isolated'
		input:    'm = pre { $n ->\n    [one] one\n   *[other] many\n}'
		args:     {
			'n': 3
		}
		expected: 'pre many'
	},
	BidiCase{
		name:     'a select variant isolates its own placeables'
		input:    'm = pre { $n ->\n    [one] one\n   *[other] { $n } many\n}'
		args:     {
			'n': 3
		}
		bidi:     .on
		expected: 'pre \u20683\u2069 many'
	},
	BidiCase{
		name:     'a reference is isolated as a whole and its placeables again'
		input:    'm = { b }\nb = x{ $y }z'
		args:     {
			'y': 'v'
		}
		bidi:     .on
		expected: '\u2068x\u2068v\u2069z\u2069'
	},
	BidiCase{
		name:     'isolation off removes every mark'
		input:    'm = { b }\nb = x{ $y }z'
		args:     {
			'y': 'v'
		}
		bidi:     .off
		expected: 'xvz'
	},
	BidiCase{
		name:     'a value cannot close its own isolate'
		input:    'm = { $x }'
		args:     {
			'x': 'a\u2069b'
		}
		bidi:     .on
		expected: '\u2068ab\u2069'
	},
	BidiCase{
		name:     'embeddings and overrides are stripped from a value'
		input:    'm = { $x }'
		args:     {
			'x': '\u202Ea\u202C\u2066b'
		}
		bidi:     .on
		expected: '\u2068ab\u2069'
	},
	BidiCase{
		name:     'isolation off still strips the controls of a value'
		input:    'm = { $x }'
		args:     {
			'x': 'a\u2069b'
		}
		bidi:     .off
		expected: 'ab'
	},
]

@[assert_continues]
fn test_bidi_isolation_wraps_inline_expressions_only() {
	for c in bidi_cases {
		resource := parse_bidi_resource(c.input)
		pattern := bidi_message_pattern(resource, 'm')
		got := render_pattern(pattern, &resource, c.args, data: none, bidi: c.bidi) or {
			assert false, '${c.name}: unexpected error "${err.msg()}"'
			continue
		}
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

fn test_bidi_marks_are_the_unicode_isolates() {
	assert fsi.runes() == [fsi_rune], 'fsi: expected U+2068, got ${fsi.runes()}'
	assert pdi.runes() == [pdi_rune], 'pdi: expected U+2069, got ${pdi.runes()}'
}

// A custom function returns a placeable value too, so its output is sanitized
// like an argument value.
fn test_bidi_strips_controls_from_a_function_result() {
	resource := parse_bidi_resource('m = { FOO($x) }')
	pattern := bidi_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		'x': 'v'
	},
		data:      none
		functions: {
			'FOO': bidi_leaky_function
		}
		bidi:      .on
	) or {
		assert false, 'render: unexpected error "${err.msg()}"'
		return
	}
	assert got == '\u2068ab\u2069', 'function result: expected "\u2068ab\u2069", got "${got}"'
}

fn bidi_leaky_function(_ FormatArgs) !string {
	return 'a\u2069b'
}

// Every code point that can reorder text or close an isolate is stripped, not
// only the isolates and overrides the first implementation handled.
fn test_bidi_strips_every_control_codepoint() {
	controls := [
		'\u061C', // Arabic letter mark
		'\u200E', // left-to-right mark
		'\u200F', // right-to-left mark
		'\u202A', // left-to-right embedding
		'\u202B', // right-to-left embedding
		'\u202C', // pop directional formatting
		'\u202D', // left-to-right override
		'\u202E', // right-to-left override
		'\u2066', // left-to-right isolate
		'\u2067', // right-to-left isolate
		'\u2068', // first strong isolate
		'\u2069', // pop directional isolate
	]
	value := 'a' + controls.join('') + 'b'
	resource := parse_bidi_resource('m = { $x }')
	pattern := bidi_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		'x': value
	}, data: none, bidi: .off) or {
		assert false, 'render: unexpected error "${err.msg()}"'
		return
	}
	assert got == 'ab', 'all controls: expected "ab", got "${got}"'
}

// parse_bidi_resource parses a test source and asserts it has no diagnostics.
fn parse_bidi_resource(source string) parser.Resource {
	resource, diagnostics := parser.parse(source, 'bidi.ftl') or {
		assert false, 'parse: ${err.msg()}'
		return parser.Resource{}
	}
	assert diagnostics.len == 0, 'parse: expected no diagnostics, got ${diagnostics}'
	return resource
}

// bidi_message_pattern returns the value of the named message.
fn bidi_message_pattern(resource parser.Resource, id string) parser.Pattern {
	for message in resource.messages {
		if message.id == id {
			return message.value
		}
	}
	assert false, 'message "${id}" not found'
	return parser.Pattern{}
}
