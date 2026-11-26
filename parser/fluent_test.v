module parser

// value_text flattens a pattern into text. The patterns of this step hold text
// only, so a non-text part would be a bug in the parser.
fn value_text(pattern Pattern) string {
	mut out := ''
	for part in pattern {
		match part {
			string {
				out += part
			}
			else {
				out += '<non-text part>'
			}
		}
	}
	return out
}

struct ParseCase {
	name   string
	input  string
	ids    []string
	values []string
}

const parse_cases = [
	ParseCase{
		name:   'single line'
		input:  'foo = bar'
		ids:    ['foo']
		values: ['bar']
	},
	ParseCase{
		name:   'no spaces around the equal sign'
		input:  'foo=bar'
		ids:    ['foo']
		values: ['bar']
	},
	ParseCase{
		name:   'spaces after the equal sign are not text'
		input:  'foo =   bar'
		ids:    ['foo']
		values: ['bar']
	},
	ParseCase{
		name:   'inline continuation'
		input:  'foo = bar\n    baz'
		ids:    ['foo']
		values: ['bar\nbaz']
	},
	ParseCase{
		name:   'block value'
		input:  'foo =\n    bar'
		ids:    ['foo']
		values: ['bar']
	},
	ParseCase{
		name:   'block value keeps the extra indent of its first line'
		input:  'foo =\n      bar\n  baz'
		ids:    ['foo']
		values: ['    bar\nbaz']
	},
	ParseCase{
		name:   'block value strips the indent of its first line'
		input:  'foo =\n  bar\n      baz'
		ids:    ['foo']
		values: ['bar\n    baz']
	},
	ParseCase{
		name:   'common indent is the smallest line indent'
		input:  'foo =\n    a\n      b\n  c'
		ids:    ['foo']
		values: ['  a\n    b\nc']
	},
	ParseCase{
		name:   'blank line inside a value'
		input:  'foo = a\n\n    b'
		ids:    ['foo']
		values: ['a\n\nb']
	},
	ParseCase{
		name:   'blank lines between entries'
		input:  'a = 1\n\n\nb = 2'
		ids:    ['a', 'b']
		values: ['1', '2']
	},
	ParseCase{
		name:   'comments are skipped'
		input:  '# top\nfoo = bar\n## there\nbaz = qux'
		ids:    ['foo', 'baz']
		values: ['bar', 'qux']
	},
	ParseCase{
		name:   'unicode text'
		input:  'app-title = Мой магазин'
		ids:    ['app-title']
		values: ['Мой магазин']
	},
	ParseCase{
		name:   'quotes are text outside a placeable'
		input:  'foo = "x"'
		ids:    ['foo']
		values: ['"x"']
	},
	ParseCase{
		name:   'escaped braces are text'
		input:  'foo = a\\{b\\}'
		ids:    ['foo']
		values: ['a{b}']
	},
	ParseCase{
		name:   'escaped backslash is text'
		input:  'foo = a\\\\b'
		ids:    ['foo']
		values: ['a\\b']
	},
	ParseCase{
		name:   'unknown escape keeps the backslash'
		input:  'foo = a\\nb'
		ids:    ['foo']
		values: ['a\\nb']
	},
	ParseCase{
		name:   'unicode escape is not a text escape'
		input:  'foo = \\u0436'
		ids:    ['foo']
		values: ['\\u0436']
	},
	ParseCase{
		name:   'an escaped brace does not start a placeable'
		input:  'foo = \\{ $x \\}'
		ids:    ['foo']
		values: ['{ $x }']
	},
	ParseCase{
		name:   'escaped backslash before an escaped brace'
		input:  'foo = a\\\\\\{b\\}'
		ids:    ['foo']
		values: ['a\\{b}']
	},
	ParseCase{
		name:   'a backslash at the end of a line is literal'
		input:  'foo = a\\\n    b'
		ids:    ['foo']
		values: ['a\\\nb']
	},
	ParseCase{
		name:   'escapes in a block value'
		input:  'foo =\n    a\\{b\\}'
		ids:    ['foo']
		values: ['a{b}']
	},
	ParseCase{
		name:   'trailing spaces are trimmed'
		input:  'foo = bar  '
		ids:    ['foo']
		values: ['bar']
	},
	ParseCase{
		name:   'trailing tab is kept'
		input:  'foo = bar\t'
		ids:    ['foo']
		values: ['bar\t']
	},
	ParseCase{
		name:   'trailing spaces inside a value are kept'
		input:  'foo = bar  \n    baz'
		ids:    ['foo']
		values: ['bar  \nbaz']
	},
	ParseCase{
		name:   'trailing blank lines are dropped'
		input:  'foo = a\n    \n'
		ids:    ['foo']
		values: ['a']
	},
	ParseCase{
		name:   'spaces on a blank line are dropped'
		input:  'foo = a\n   \n   b'
		ids:    ['foo']
		values: ['a\n\nb']
	},
	ParseCase{
		name:   'an indented hash is text'
		input:  'foo = a\n    # b'
		ids:    ['foo']
		values: ['a\n# b']
	},
	ParseCase{
		name:   'crlf line breaks'
		input:  'foo = bar\r\n    baz'
		ids:    ['foo']
		values: ['bar\nbaz']
	},
	ParseCase{
		name:   'pattern ends at an unindented line'
		input:  'foo = a\nbar = b'
		ids:    ['foo', 'bar']
		values: ['a', 'b']
	},
]

@[assert_continues]
fn test_parse_values() {
	for c in parse_cases {
		resource := parse(c.input) or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		mut ids := []string{cap: resource.messages.len}
		mut values := []string{cap: resource.messages.len}
		for message in resource.messages {
			ids << message.id
			values << value_text(message.value)
		}
		assert ids == c.ids, '${c.name}: expected ids ${c.ids}, got ${ids}'
		assert values == c.values, '${c.name}: expected values ${c.values}, got ${values}'
		assert resource.terms.len == 0, '${c.name}: expected no terms, got ${resource.terms.len}'
	}
}

fn test_parse_empty_resource() {
	resource := parse('')!
	assert resource.messages.len == 0, 'expected no messages, got ${resource.messages.len}'
}

struct AttributeCase {
	name   string
	input  string
	value  string
	names  []string
	values []string
}

const attribute_cases = [
	AttributeCase{
		name:   'value and one attribute'
		input:  'foo = bar\n    .title = Baz'
		value:  'bar'
		names:  ['title']
		values: ['Baz']
	},
	AttributeCase{
		name:   'only attributes'
		input:  'foo =\n    .title = Baz'
		value:  ''
		names:  ['title']
		values: ['Baz']
	},
	AttributeCase{
		name:   'attribute at column zero'
		input:  'foo = bar\n.title = Baz'
		value:  'bar'
		names:  ['title']
		values: ['Baz']
	},
	AttributeCase{
		name:   'attributes keep source order'
		input:  'foo = bar\n    .title = T\n    .aria-label = L'
		value:  'bar'
		names:  ['title', 'aria-label']
		values: ['T', 'L']
	},
	AttributeCase{
		name:   'blank lines before an attribute'
		input:  'foo = bar\n\n\n    .title = T'
		value:  'bar'
		names:  ['title']
		values: ['T']
	},
	AttributeCase{
		name:   'attribute value continues on the next line'
		input:  'foo =\n    .title = a\n        b'
		value:  ''
		names:  ['title']
		values: ['a\nb']
	},
	AttributeCase{
		name:   'attribute value is dedented on its own'
		input:  'foo =\n    .title = a\n      b\n    c'
		value:  ''
		names:  ['title']
		values: ['a\n  b\nc']
	},
]

@[assert_continues]
fn test_parse_attributes() {
	for c in attribute_cases {
		resource := parse(c.input) or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		assert resource.messages.len == 1, '${c.name}: expected 1 message, got ${resource.messages.len}'
		message := resource.messages[0]
		assert message.id == 'foo', '${c.name}: expected id `foo`, got `${message.id}`'
		assert value_text(message.value) == c.value, '${c.name}: expected value `${c.value}`, got `${value_text(message.value)}`'
		mut names := []string{cap: message.attributes.len}
		mut values := []string{cap: message.attributes.len}
		for attribute in message.attributes {
			names << attribute.name
			values << value_text(attribute.value)
		}
		assert names == c.names, '${c.name}: expected names ${c.names}, got ${names}'
		assert values == c.values, '${c.name}: expected values ${c.values}, got ${values}'
	}
}

fn test_parse_empty_value_with_attributes() {
	message := parse('foo =\n    .title = T')!.messages[0]
	assert message.value.len == 0, 'expected an empty value, got ${message.value.len} parts'
}

fn test_parse_attribute_ends_the_message() {
	resource := parse('foo = bar\n    .title = T\nbaz = qux')!
	assert resource.messages.len == 2, 'expected 2 messages, got ${resource.messages.len}'
	assert resource.messages[1].id == 'baz', 'expected id `baz`, got `${resource.messages[1].id}`'
	assert value_text(resource.messages[1].value) == 'qux', 'expected value `qux`, got `${value_text(resource.messages[1].value)}`'
}

fn test_parse_attribute_after_an_empty_value_keeps_the_next_message() {
	resource := parse('foo =\n    .title = T\nbaz = qux')!
	assert resource.messages.len == 2, 'expected 2 messages, got ${resource.messages.len}'
	assert resource.messages[1].id == 'baz', 'expected id `baz`, got `${resource.messages[1].id}`'
}

fn test_parse_message_fields() {
	resource := parse('foo = bar')!
	message := resource.messages[0]
	assert message.id == 'foo', 'expected id `foo`, got `${message.id}`'
	assert message.attributes.len == 0, 'expected no attributes, got ${message.attributes.len}'
}

fn test_parse_value_is_one_text_part() {
	resource := parse('foo = a\n    b')!
	message := resource.messages[0]
	assert message.value.len == 1, 'expected 1 part, got ${message.value.len}'
	assert message.value[0] is string, 'expected a text part, got ${message.value[0]}'
}

struct ParseErrCase {
	name     string
	input    string
	expected string
}

const parse_err_cases = [
	ParseErrCase{
		name:     'message without a value'
		input:    'foo ='
		expected: 'parser: message `foo` has no value at 1:1'
	},
	ParseErrCase{
		name:     'message without a value, trailing spaces'
		input:    'foo =   '
		expected: 'parser: message `foo` has no value at 1:1'
	},
	ParseErrCase{
		name:     'message without an equal sign'
		input:    'foo'
		expected: 'parser: expected `=` after `foo` at 1:4'
	},
	ParseErrCase{
		name:     'equal sign on the next line'
		input:    'foo\n= bar'
		expected: 'parser: `=` must be on the same line as `foo` at 2:1'
	},
	ParseErrCase{
		name:     'block value without indent'
		input:    'foo =\nbar = b'
		expected: 'parser: message `foo` has no value at 1:1'
	},
	ParseErrCase{
		name:     'unbalanced closing brace'
		input:    'foo = a }'
		expected: 'parser: unbalanced `}` at 1:9'
	},
	ParseErrCase{
		name:     'escaped backslash does not escape the next brace'
		input:    'foo = a\\\\{ $x }'
		expected: 'parser: placeables are not supported yet at 1:10'
	},
	ParseErrCase{
		name:     'placeable'
		input:    'foo = { $x }'
		expected: 'parser: placeables are not supported yet at 1:7'
	},
	ParseErrCase{
		name:     'attribute line at the top level'
		input:    '.title = b'
		expected: 'parser: expected a message id at 1:1'
	},
	ParseErrCase{
		name:     'attribute without a name'
		input:    'foo = a\n    . = b'
		expected: 'parser: expected an attribute name after `.` at 2:7'
	},
	ParseErrCase{
		name:     'attribute name on the next line'
		input:    'foo = a\n    .\n    title = b'
		expected: 'parser: `.` and the attribute name must be on the same line at 3:5'
	},
	ParseErrCase{
		name:     'attribute without an equal sign'
		input:    'foo = a\n    .title b'
		expected: 'parser: expected `=` after `.title` at 2:12'
	},
	ParseErrCase{
		name:     'attribute equal sign on the next line'
		input:    'foo = a\n    .title\n    = b'
		expected: 'parser: `=` must be on the same line as `.title` at 3:5'
	},
	ParseErrCase{
		name:     'attribute without a value'
		input:    'foo = a\n    .title ='
		expected: 'parser: attribute `.title` has no value at 2:5'
	},
	ParseErrCase{
		name:     'top-level token is not an id'
		input:    '"x" = y'
		expected: 'parser: expected a message id at 1:1'
	},
]

@[assert_continues]
fn test_parse_errors() {
	for c in parse_err_cases {
		_ := parse(c.input) or {
			assert err.msg() == c.expected, '${c.name}: expected `${c.expected}`, got `${err.msg()}`'
			continue
		}
		assert false, '${c.name}: expected an error, got a resource'
	}
}
