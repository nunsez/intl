module intl

import parser
import time

// RenderCase is one rendering case: the Fluent source, the message to render,
// the arguments and the expected output.
struct RenderCase {
	name     string
	input    string
	message  string
	args     map[string]Value
	expected string
}

const render_cases = [
	RenderCase{
		name:     'plain text'
		input:    'm = Hello, world'
		message:  'm'
		expected: 'Hello, world'
	},
	RenderCase{
		name:     'escaped braces'
		input:    'm = a \\{ b \\}'
		message:  'm'
		expected: 'a { b }'
	},
	RenderCase{
		name:     'string argument'
		input:    'm = Hi, { $name }!'
		message:  'm'
		args:     {
			'name': 'Анна'
		}
		expected: 'Hi, Анна!'
	},
	RenderCase{
		name:     'int argument'
		input:    'm = { $count } items'
		message:  'm'
		args:     {
			'count': 5
		}
		expected: '5 items'
	},
	RenderCase{
		name:     'float argument'
		input:    'm = { $ratio }'
		message:  'm'
		args:     {
			'ratio': 1.5
		}
		expected: '1.5'
	},
	RenderCase{
		name:     'bool argument'
		input:    'm = { $flag }'
		message:  'm'
		args:     {
			'flag': true
		}
		expected: 'true'
	},
	RenderCase{
		name:     'money argument'
		input:    'm = { $price }'
		message:  'm'
		args:     {
			'price': Money{
				amount: 1234.5
				code:   'RUB'
			}
		}
		expected: '1234.5 RUB'
	},
	RenderCase{
		name:     'string literal'
		input:    'm = { "text" }'
		message:  'm'
		expected: 'text'
	},
	RenderCase{
		name:     'numeric literal'
		input:    'm = { 42 }'
		message:  'm'
		expected: '42'
	},
	RenderCase{
		name:     'numeric literal keeps its scale'
		input:    'm = { 1.50 }'
		message:  'm'
		expected: '1.50'
	},
	RenderCase{
		name:     'negative numeric literal'
		input:    'm = { -7 }'
		message:  'm'
		expected: '-7'
	},
	RenderCase{
		name:     'message reference'
		input:    'brand = Acme\nm = © { brand }'
		message:  'm'
		expected: '© Acme'
	},
	RenderCase{
		name:     'term reference'
		input:    '-brand = Acme\nm = © { -brand }'
		message:  'm'
		expected: '© Acme'
	},
	RenderCase{
		name:     'nested references'
		input:    'm = A{ b }\nb = B{ c }\nc = C'
		message:  'm'
		expected: 'ABC'
	},
	RenderCase{
		name:     'arguments reach nested references'
		input:    'm = { $x }{ other }\nother = -{ $x }-'
		message:  'm'
		args:     {
			'x': 'y'
		}
		expected: 'y-y-'
	},
	RenderCase{
		name:     'empty value with attributes'
		input:    'm =\n    .title = T'
		message:  'm'
		expected: ''
	},
	RenderCase{
		name:     'multi-line value'
		input:    'm =\n    first\n    second'
		message:  'm'
		expected: 'first\nsecond'
	},
]

@[assert_continues]
fn test_render_pattern() {
	for c in render_cases {
		resource := parse_render_resource(c.input)
		pattern := render_message_pattern(resource, c.message)
		got := render_pattern(pattern, &resource, c.args) or {
			assert false, '${c.name}: expected "${c.expected}", got error "${err.msg()}"'
			continue
		}
		assert got == c.expected, '${c.name}: expected "${c.expected}", got "${got}"'
	}
}

// RenderErrorCase is one failing rendering case: the source, the arguments and
// the exact error the renderer must report.
struct RenderErrorCase {
	name    string
	input   string
	args    map[string]Value
	message string
}

const render_error_cases = [
	RenderErrorCase{
		name:    'unknown variable'
		input:   'm = { $missing }'
		message: 'render: unknown variable "$missing"'
	},
	RenderErrorCase{
		name:    'unknown message reference'
		input:   'm = { nope }'
		message: 'render: unknown message "nope"'
	},
	RenderErrorCase{
		name:    'unknown term reference'
		input:   'm = { -nope }'
		message: 'render: unknown term "-nope"'
	},
	RenderErrorCase{
		name:    'select is not rendered yet'
		input:   'm = { $count ->\n    [one] a\n   *[other] b\n}'
		args:    {
			'count': 1
		}
		message: 'render: select expressions are not supported yet'
	},
	RenderErrorCase{
		name:    'function call is not rendered yet'
		input:   'm = { NUMBER($count) }'
		args:    {
			'count': 1
		}
		message: 'render: function calls are not supported yet'
	},
]

@[assert_continues]
fn test_render_pattern_reports_missing_data() {
	for c in render_error_cases {
		resource := parse_render_resource(c.input)
		pattern := render_message_pattern(resource, 'm')
		render_pattern(pattern, &resource, c.args) or {
			assert err.msg() == c.message, '${c.name}: expected "${c.message}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected error "${c.message}", got a result'
	}
}

fn test_render_number_argument_keeps_its_scale() {
	n := num_str('1.50') or {
		assert false, 'num_str: ${err.msg()}'
		return
	}
	resource := parse_render_resource('m = { $n }')
	pattern := render_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		'n': Value(n)
	}) or {
		assert false, 'number argument: ${err.msg()}'
		return
	}
	assert got == '1.50', 'number argument: expected "1.50", got "${got}"'
}

fn test_render_argument_rounding_to_zero_drops_the_sign() {
	resource := parse_render_resource('m = { $n }')
	pattern := render_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		'n': Value(num(-0.4))
	}) or {
		assert false, 'negative zero: ${err.msg()}'
		return
	}
	assert got == '0', 'negative zero: expected "0", got "${got}"'
}

fn test_render_time_argument_uses_time_str() {
	t := time.unix(1700000000)
	resource := parse_render_resource('m = { $t }')
	pattern := render_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		't': Value(t)
	}) or {
		assert false, 'time argument: ${err.msg()}'
		return
	}
	assert got == t.str(), 'time argument: expected "${t.str()}", got "${got}"'
}

// parse_render_resource parses a test source and asserts it has no diagnostics.
fn parse_render_resource(source string) parser.Resource {
	resource, diagnostics := parser.parse(source, 'render.ftl') or {
		assert false, 'parse: ${err.msg()}'
		return parser.Resource{}
	}
	assert diagnostics.len == 0, 'parse: expected no diagnostics, got ${diagnostics}'
	return resource
}

// render_message_pattern returns the value of the named message.
fn render_message_pattern(resource parser.Resource, id string) parser.Pattern {
	for message in resource.messages {
		if message.id == id {
			return message.value
		}
	}
	assert false, 'message "${id}" not found'
	return parser.Pattern{}
}
