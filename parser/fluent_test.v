module parser

import errors
import number

// parse_ok parses text that must be valid: a fatal error or a diagnostic fails
// the test.
fn parse_ok(text string) Resource {
	resource, diagnostics := parse(text, 'test.ftl') or {
		assert false, 'unexpected parse error: ${err.msg()}'
		return Resource{}
	}
	assert diagnostics.len == 0, 'expected no diagnostics, got ${diagnostics.len}'
	return resource
}

// diagnostics_of parses text that must fail per entry and returns the
// diagnostics. A fatal error would mean the parser gave up on the resource.
fn diagnostics_of(text string) []errors.ParseError {
	_, diagnostics := parse(text, 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return []errors.ParseError{}
	}
	return diagnostics
}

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
		resource, diagnostics := parse(c.input, 'test.ftl') or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		assert diagnostics.len == 0, '${c.name}: expected no diagnostics, got ${diagnostics.len}'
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
	resource := parse_ok('')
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
		resource, diagnostics := parse(c.input, 'test.ftl') or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		assert diagnostics.len == 0, '${c.name}: expected no diagnostics, got ${diagnostics.len}'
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
	message := parse_ok('foo =\n    .title = T').messages[0]
	assert message.value.len == 0, 'expected an empty value, got ${message.value.len} parts'
}

fn test_parse_attribute_ends_the_message() {
	resource := parse_ok('foo = bar\n    .title = T\nbaz = qux')
	assert resource.messages.len == 2, 'expected 2 messages, got ${resource.messages.len}'
	assert resource.messages[1].id == 'baz', 'expected id `baz`, got `${resource.messages[1].id}`'
	assert value_text(resource.messages[1].value) == 'qux', 'expected value `qux`, got `${value_text(resource.messages[1].value)}`'
}

fn test_parse_attribute_after_an_empty_value_keeps_the_next_message() {
	resource := parse_ok('foo =\n    .title = T\nbaz = qux')
	assert resource.messages.len == 2, 'expected 2 messages, got ${resource.messages.len}'
	assert resource.messages[1].id == 'baz', 'expected id `baz`, got `${resource.messages[1].id}`'
}

fn test_parse_message_fields() {
	resource := parse_ok('foo = bar')
	message := resource.messages[0]
	assert message.id == 'foo', 'expected id `foo`, got `${message.id}`'
	assert message.attributes.len == 0, 'expected no attributes, got ${message.attributes.len}'
}

fn test_parse_value_is_one_text_part() {
	resource := parse_ok('foo = a\n    b')
	message := resource.messages[0]
	assert message.value.len == 1, 'expected 1 part, got ${message.value.len}'
	assert message.value[0] is string, 'expected a text part, got ${message.value[0]}'
}

struct TermCase {
	name   string
	input  string
	id     string
	value  string
	names  []string
	values []string
}

const term_cases = [
	TermCase{
		name:  'term'
		input: '-brand = Acme'
		id:    'brand'
		value: 'Acme'
	},
	TermCase{
		name:   'term with an attribute'
		input:  '-brand = Acme\n    .gender = neuter'
		id:     'brand'
		value:  'Acme'
		names:  ['gender']
		values: ['neuter']
	},
	TermCase{
		name:  'term with a block value'
		input: '-brand =\n    Acme'
		id:    'brand'
		value: 'Acme'
	},
	TermCase{
		name:  'term id keeps its dashes and digits'
		input: '-a-b_1 = x'
		id:    'a-b_1'
		value: 'x'
	},
]

@[assert_continues]
fn test_parse_terms() {
	for c in term_cases {
		resource, diagnostics := parse(c.input, 'test.ftl') or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		assert diagnostics.len == 0, '${c.name}: expected no diagnostics, got ${diagnostics.len}'
		assert resource.messages.len == 0, '${c.name}: expected no messages, got ${resource.messages.len}'
		assert resource.terms.len == 1, '${c.name}: expected 1 term, got ${resource.terms.len}'
		term := resource.terms[0]
		assert term.id == c.id, '${c.name}: expected id `${c.id}`, got `${term.id}`'
		assert value_text(term.value) == c.value, '${c.name}: expected value `${c.value}`, got `${value_text(term.value)}`'
		mut names := []string{cap: term.attributes.len}
		mut values := []string{cap: term.attributes.len}
		for attribute in term.attributes {
			names << attribute.name
			values << value_text(attribute.value)
		}
		assert names == c.names, '${c.name}: expected names ${c.names}, got ${names}'
		assert values == c.values, '${c.name}: expected values ${c.values}, got ${values}'
	}
}

fn test_parse_term_and_message() {
	resource := parse_ok('foo = bar\n-brand = Acme')
	assert resource.messages.len == 1, 'expected 1 message, got ${resource.messages.len}'
	assert resource.terms.len == 1, 'expected 1 term, got ${resource.terms.len}'
	assert resource.messages[0].id == 'foo', 'expected id `foo`, got `${resource.messages[0].id}`'
	assert resource.terms[0].id == 'brand', 'expected id `brand`, got `${resource.terms[0].id}`'
}

// term_reference_of returns the term reference held by part, or '' when part is
// not a placeable with a term reference.
fn term_reference_of(part Part) string {
	if part is Placeable && part.expr is TermReference {
		return (part.expr as TermReference).id
	}
	return ''
}

fn test_parse_term_reference_keeps_the_text_around_it() {
	message := parse_ok('footer = © { -brand }').messages[0]
	assert message.value.len == 2, 'expected 2 parts, got ${message.value.len}'
	assert message.value[0] is string, 'part 0: expected text, got ${message.value[0]}'
	assert (message.value[0] as string) == '© ', 'part 0: expected `© `, got `${message.value[0]}`'
	assert term_reference_of(message.value[1]) == 'brand', 'part 1: expected the term `brand`, got `${term_reference_of(message.value[1])}`'
}

fn test_parse_term_reference_at_the_start_of_a_value() {
	message := parse_ok('foo = { -brand } x').messages[0]
	assert message.value.len == 2, 'expected 2 parts, got ${message.value.len}'
	assert term_reference_of(message.value[0]) == 'brand', 'part 0: expected the term `brand`, got `${term_reference_of(message.value[0])}`'
	assert message.value[1] is string, 'part 1: expected text, got ${message.value[1]}'
	assert (message.value[1] as string) == ' x', 'part 1: expected ` x`, got `${message.value[1]}`'
}

fn test_parse_term_reference_alone_keeps_no_trailing_text() {
	message := parse_ok('foo = { -brand }').messages[0]
	assert message.value.len == 1, 'expected 1 part, got ${message.value.len}'
	assert term_reference_of(message.value[0]) == 'brand', 'part 0: expected the term `brand`, got `${term_reference_of(message.value[0])}`'
}

fn test_parse_term_reference_in_a_block_value() {
	message := parse_ok('foo =\n    © { -brand }').messages[0]
	assert message.value.len == 2, 'expected 2 parts, got ${message.value.len}'
	assert (message.value[0] as string) == '© ', 'part 0: expected `© `, got `${message.value[0]}`'
	assert term_reference_of(message.value[1]) == 'brand', 'part 1: expected the term `brand`, got `${term_reference_of(message.value[1])}`'
}

// placeable_expression returns the expression held by a placeable part.
fn placeable_expression(part Part) Expression {
	if part is Placeable {
		return (part as Placeable).expr
	}
	assert false, 'expected a placeable, got `${part}`'
	return Expression(InlineExpression(''))
}

// ExprInfo is what describe_expression reports about an expression: its
// variant, the name or literal it carries, and the scale of a number literal.
struct ExprInfo {
	kind  string
	value string
	scale int
}

// describe_expression names the variant of an expression and its payload: a
// variable or reference name, a literal string or the value of a number
// literal. The number scale is reported separately.
fn describe_expression(expr Expression) ExprInfo {
	return match expr {
		InlineExpression {
			match expr {
				FunctionCall { ExprInfo{'function', expr.callee, 0} }
				MessageReference { ExprInfo{'message', expr.id, 0} }
				number.Number { ExprInfo{'number', '${expr.value}', expr.scale} }
				TermReference { ExprInfo{'term', expr.id, 0} }
				VariableReference { ExprInfo{'variable', expr.name, 0} }
				string { ExprInfo{'string', expr, 0} }
			}
		}
		SelectExpression { ExprInfo{'select', '', 0} }
	}
}

struct PlaceableCase {
	name  string
	input string
	kind  string
	value string
	scale int
}

const placeable_cases = [
	PlaceableCase{
		name:  'variable reference'
		input: 'foo = { $count }'
		kind:  'variable'
		value: 'count'
	},
	PlaceableCase{
		name:  'variable name with dashes, digits and underscores'
		input: 'foo = { $a-1_B2 }'
		kind:  'variable'
		value: 'a-1_B2'
	},
	PlaceableCase{
		name:  'string literal'
		input: 'foo = { "text" }'
		kind:  'string'
		value: 'text'
	},
	PlaceableCase{
		name:  'empty string literal'
		input: 'foo = { "" }'
		kind:  'string'
		value: ''
	},
	PlaceableCase{
		name:  'string literal escapes'
		input: 'foo = { "a\\"b" }'
		kind:  'string'
		value: 'a"b'
	},
	PlaceableCase{
		name:  'integer literal'
		input: 'foo = { 42 }'
		kind:  'number'
		value: '42.0'
	},
	PlaceableCase{
		name:  'negative literal'
		input: 'foo = { -7 }'
		kind:  'number'
		value: '-7.0'
	},
	PlaceableCase{
		name:  'fraction literal keeps its scale'
		input: 'foo = { 1.50 }'
		kind:  'number'
		value: '1.5'
		scale: 2
	},
	PlaceableCase{
		name:  'message reference'
		input: 'foo = { app-title }'
		kind:  'message'
		value: 'app-title'
	},
	PlaceableCase{
		name:  'term reference'
		input: 'foo = { -brand }'
		kind:  'term'
		value: 'brand'
	},
]

@[assert_continues]
fn test_parse_placeable_expressions() {
	for c in placeable_cases {
		resource, diagnostics := parse(c.input, 'test.ftl') or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		assert diagnostics.len == 0, '${c.name}: expected no diagnostics, got ${diagnostics.len}'
		assert resource.messages.len == 1, '${c.name}: expected 1 message, got ${resource.messages.len}'
		message := resource.messages[0]
		assert message.value.len == 1, '${c.name}: expected 1 part, got ${message.value.len}'
		info := describe_expression(placeable_expression(message.value[0]))
		assert info.kind == c.kind, '${c.name}: expected kind `${c.kind}`, got `${info.kind}`'
		assert info.value == c.value, '${c.name}: expected value `${c.value}`, got `${info.value}`'
		assert info.scale == c.scale, '${c.name}: expected scale ${c.scale}, got ${info.scale}'
	}
}

fn test_parse_placeable_between_text() {
	message := parse_ok('foo = a { $x } b').messages[0]
	assert message.value.len == 3, 'expected 3 parts, got ${message.value.len}'
	assert message.value[0] is string, 'part 0: expected text, got ${message.value[0]}'
	assert (message.value[0] as string) == 'a ', 'part 0: expected `a `, got `${message.value[0]}`'
	assert message.value[2] is string, 'part 2: expected text, got ${message.value[2]}'
	assert (message.value[2] as string) == ' b', 'part 2: expected ` b`, got `${message.value[2]}`'
	info := describe_expression(placeable_expression(message.value[1]))
	assert info.kind == 'variable', 'part 1: expected a variable, got `${info.kind}`'
	assert info.value == 'x', 'part 1: expected `x`, got `${info.value}`'
}

fn test_parse_placeable_in_an_attribute() {
	message := parse_ok('foo =\n    .title = { $x }').messages[0]
	assert message.value.len == 0, 'expected an empty value, got ${message.value.len} parts'
	assert message.attributes.len == 1, 'expected 1 attribute, got ${message.attributes.len}'
	attribute := message.attributes[0]
	assert attribute.value.len == 1, 'expected 1 part, got ${attribute.value.len}'
	info := describe_expression(placeable_expression(attribute.value[0]))
	assert info.kind == 'variable', 'expected a variable, got `${info.kind}`'
	assert info.value == 'x', 'expected `x`, got `${info.value}`'
}

// render_inline renders an inline expression close to its source form, so a
// parsed call can be compared with the input it came from.
fn render_inline(expr InlineExpression) string {
	return match expr {
		FunctionCall { render_call(expr) }
		MessageReference { expr.id }
		number.Number {
			if expr.scale == 0 { '${i64(expr.value)}' } else { '${expr.value}' }
		}
		TermReference { '-${expr.id}' }
		VariableReference { '$' + expr.name }
		string { '"${expr}"' }
	}
}

// render_call renders a call as `CALLEE(arg, name=value)`, positional arguments
// before named ones.
fn render_call(call FunctionCall) string {
	mut args := []string{cap: call.positional.len + call.named.len}
	for argument in call.positional {
		args << render_inline(argument)
	}
	for argument in call.named {
		args << '${argument.name}=${render_inline(argument.value)}'
	}
	return '${call.callee}(${args.join(', ')})'
}

// call_of returns the function call held by the single placeable of a pattern.
fn call_of(pattern Pattern) FunctionCall {
	expr := placeable_expression(pattern[0])
	match expr {
		InlineExpression {
			match expr {
				FunctionCall {
					return expr
				}
				else {}
			}
		}
		SelectExpression {}
	}
	assert false, 'expected a function call, got `${describe_expression(expr).kind}`'
	return FunctionCall{}
}

struct CallCase {
	name  string
	input string
	call  string
}

const call_cases = [
	CallCase{
		name:  'no arguments'
		input: 'foo = { NUMBER() }'
		call:  'NUMBER()'
	},
	CallCase{
		name:  'positional argument'
		input: 'foo = { DATETIME($date) }'
		call:  'DATETIME($date)'
	},
	CallCase{
		name:  'named arguments'
		input: 'foo = { NUMBER($total, style: "currency", currency: "RUB") }'
		call:  'NUMBER($total, style="currency", currency="RUB")'
	},
	CallCase{
		name:  'one named argument'
		input: 'foo = { DATETIME($date, dateStyle: "medium") }'
		call:  'DATETIME($date, dateStyle="medium")'
	},
	CallCase{
		name:  'number literal arguments'
		input: 'foo = { NUMBER(42, minimumFractionDigits: 2) }'
		call:  'NUMBER(42, minimumFractionDigits=2)'
	},
	CallCase{
		name:  'message and term references as arguments'
		input: 'foo = { FOO(app-title, -brand) }'
		call:  'FOO(app-title, -brand)'
	},
	CallCase{
		name:  'nested call'
		input: 'foo = { FOO(BAR($x)) }'
		call:  'FOO(BAR($x))'
	},
	CallCase{
		name:  'no spaces around the punctuation'
		input: 'foo = { NUMBER($x,style:"percent") }'
		call:  'NUMBER($x, style="percent")'
	},
	CallCase{
		name:  'call in an attribute'
		input: 'foo =\n    .title = { NUMBER($x) }'
		call:  'NUMBER($x)'
	},
]

@[assert_continues]
fn test_parse_function_calls() {
	for c in call_cases {
		resource, diagnostics := parse(c.input, 'test.ftl') or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		assert diagnostics.len == 0, '${c.name}: expected no diagnostics, got ${diagnostics.len}'
		assert resource.messages.len == 1, '${c.name}: expected 1 message, got ${resource.messages.len}'
		message := resource.messages[0]
		pattern := if message.value.len > 0 { message.value } else { message.attributes[0].value }
		assert pattern.len == 1, '${c.name}: expected 1 part, got ${pattern.len}'
		got := render_call(call_of(pattern))
		assert got == c.call, '${c.name}: expected `${c.call}`, got `${got}`'
	}
}

// variant_key_text renders a variant key as written: a number by its value, an
// identifier by itself.
fn variant_key_text(key VariantKey) string {
	return match key {
		number.Number { '${key.value}' }
		string { key }
	}
}

// describe_variant renders one variant as `key=text`, with a leading `*` for the
// default one.
fn describe_variant(variant Variant) string {
	marker := if variant.default { '*' } else { '' }
	return '${marker}${variant_key_text(variant.key)}=${value_text(variant.value)}'
}

// select_of returns the select held by the single placeable of a pattern.
fn select_of(pattern Pattern) SelectExpression {
	expr := placeable_expression(pattern[0])
	if expr is SelectExpression {
		return expr
	}
	assert false, 'expected a select, got `${describe_expression(expr).kind}`'
	return SelectExpression{}
}

struct SelectCase {
	name     string
	input    string
	selector string
	variants []string
}

const select_cases = [
	SelectCase{
		name:     'identifier keys with a default'
		input:    'foo = { $count ->\n    [one] один\n   *[other] много\n}'
		selector: 'count'
		variants: ['one=один', '*other=много']
	},
	SelectCase{
		name:     'number keys keep their order and scale'
		input:    'foo = { $n ->\n    [0] нет\n    [1.5] полтора\n   *[other] много\n}'
		selector: 'n'
		variants: ['0.0=нет', '1.5=полтора', '*other=много']
	},
	SelectCase{
		name:     'first variant on the arrow line'
		input:    'foo = { $count -> [one] один\n   *[other] много\n}'
		selector: 'count'
		variants: ['one=один', '*other=много']
	},
	SelectCase{
		name:     'empty variant value'
		input:    'foo = { $count ->\n    [one]\n   *[other] много\n}'
		selector: 'count'
		variants: ['one=', '*other=много']
	},
	SelectCase{
		name:     'default in the middle'
		input:    'foo = { $count ->\n    [one] один\n   *[other] много\n    [few] мало\n}'
		selector: 'count'
		variants: ['one=один', '*other=много', 'few=мало']
	},
	SelectCase{
		name:     'block message value'
		input:    'foo =\n    { $count ->\n        [one] один\n       *[other] много\n    }'
		selector: 'count'
		variants: ['one=один', '*other=много']
	},
	SelectCase{
		name:     'attribute value'
		input:    'foo =\n    .title = { $count ->\n        [one] один\n       *[other] много\n    }'
		selector: 'count'
		variants: ['one=один', '*other=много']
	},
	SelectCase{
		name:     'multiline variant value'
		input:    'foo = { $count ->\n    [one]\n        один товар\n   *[other] много\n}'
		selector: 'count'
		variants: ['one=один товар', '*other=много']
	},
]

@[assert_continues]
fn test_parse_selects() {
	for c in select_cases {
		resource, diagnostics := parse(c.input, 'test.ftl') or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		assert diagnostics.len == 0, '${c.name}: expected no diagnostics, got ${diagnostics.len}'
		assert resource.messages.len == 1, '${c.name}: expected 1 message, got ${resource.messages.len}'
		message := resource.messages[0]
		pattern := if message.value.len > 0 { message.value } else { message.attributes[0].value }
		assert pattern.len == 1, '${c.name}: expected 1 part, got ${pattern.len}'
		select_expr := select_of(pattern)
		info := describe_expression(Expression(select_expr.selector))
		assert info.kind == 'variable', '${c.name}: expected a variable selector, got `${info.kind}`'
		assert info.value == c.selector, '${c.name}: expected selector `${c.selector}`, got `${info.value}`'
		mut got := []string{cap: select_expr.variants.len}
		for variant in select_expr.variants {
			got << describe_variant(variant)
		}
		assert got == c.variants, '${c.name}: expected ${c.variants}, got ${got}'
	}
}

fn test_select_value_followed_by_an_attribute() {
	message := parse_ok('foo = { $x ->\n    [one] a\n   *[other] b\n}\n    .title = t').messages[0]
	assert message.attributes.len == 1, 'expected 1 attribute, got ${message.attributes.len}'
	assert message.attributes[0].name == 'title', 'expected attribute `title`, got `${message.attributes[0].name}`'
	assert value_text(message.attributes[0].value) == 't', 'expected attribute value `t`, got `${value_text(message.attributes[0].value)}`'
	assert select_of(message.value).variants.len == 2, 'expected 2 variants, got ${select_of(message.value).variants.len}'
}

fn test_select_variant_holds_placeables() {
	message := parse_ok('foo = { $count ->\n    [one] { $count } товар\n   *[other] { $count } товаров\n}').messages[0]
	select_expr := select_of(message.value)
	assert select_expr.variants.len == 2, 'expected 2 variants, got ${select_expr.variants.len}'
	one := select_expr.variants[0].value
	assert one.len == 2, 'expected 2 parts in the `one` variant, got ${one.len}'
	assert one[0] is Placeable, 'part 0: expected a placeable, got `${one[0]}`'
	assert (one[1] as string) == ' товар', 'part 1: expected ` товар`, got `${one[1]}`'
	info := describe_expression(placeable_expression(one[0]))
	assert info.kind == 'variable', 'part 0: expected a variable, got `${info.kind}`'
	assert info.value == 'count', 'part 0: expected `count`, got `${info.value}`'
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
		expected: 'test.ftl:1:1: message `foo` has no value'
	},
	ParseErrCase{
		name:     'message without a value, trailing spaces'
		input:    'foo =   '
		expected: 'test.ftl:1:1: message `foo` has no value'
	},
	ParseErrCase{
		name:     'message without an equal sign'
		input:    'foo'
		expected: 'test.ftl:1:4: expected `=` after `foo`'
	},
	ParseErrCase{
		name:     'equal sign on the next line'
		input:    'foo\n= bar'
		expected: 'test.ftl:2:1: `=` must be on the same line as `foo`'
	},
	ParseErrCase{
		name:     'block value without indent'
		input:    'foo =\nbar = b'
		expected: 'test.ftl:1:1: message `foo` has no value'
	},
	ParseErrCase{
		name:     'unbalanced closing brace'
		input:    'foo = a }'
		expected: 'test.ftl:1:9: unbalanced `}`'
	},
	ParseErrCase{
		name:     'empty placeable'
		input:    'foo = { }'
		expected: 'test.ftl:1:9: expected an expression'
	},
	ParseErrCase{
		name:     'placeable over two lines'
		input:    'foo = { -brand\n    }'
		expected: 'test.ftl:2:5: a placeable must stay on one line'
	},
	ParseErrCase{
		name:     'unclosed placeable'
		input:    'foo = { -brand'
		expected: 'test.ftl:1:15: expected `}`'
	},
	ParseErrCase{
		name:     'placeable with an attribute reference'
		input:    'foo = { -brand.title }'
		expected: 'test.ftl:1:15: attribute references are not supported'
	},
	ParseErrCase{
		name:     'placeable with two expressions'
		input:    'foo = { $x $y }'
		expected: 'test.ftl:1:12: expected `}`'
	},
	ParseErrCase{
		name:     'message reference with an attribute'
		input:    'foo = { app-title.title }'
		expected: 'test.ftl:1:18: attribute references are not supported'
	},
	ParseErrCase{
		name:     'term reference with arguments'
		input:    'foo = { -term(case: "genitive") }'
		expected: 'test.ftl:1:14: term references with arguments are not supported'
	},
	ParseErrCase{
		name:     'message reference with arguments'
		input:    'foo = { app-title(arg: 1) }'
		expected: 'test.ftl:1:9: message references with arguments are not supported'
	},
	ParseErrCase{
		name:     'variable name with a space'
		input:    'foo = { $ x }'
		expected: 'test.ftl:1:9: expected a variable name after `$`'
	},
	ParseErrCase{
		name:     'number with too many fraction digits'
		input:    'foo = { 1.0000000000000000 }'
		expected: 'test.ftl:1:9: invalid number `1.0000000000000000`'
	},
	ParseErrCase{
		name:     'placeable without a term id'
		input:    'foo = { - }'
		expected: 'test.ftl:1:11: expected a term id after `-`'
	},
	ParseErrCase{
		name:     'term without a value'
		input:    '-brand ='
		expected: 'test.ftl:1:1: term `-brand` has no value'
	},
	ParseErrCase{
		name:     'term without a value but with an attribute'
		input:    '-brand =\n    .gender = neuter'
		expected: 'test.ftl:1:1: term `-brand` has no value'
	},
	ParseErrCase{
		name:     'term without an equal sign'
		input:    '-brand Acme'
		expected: 'test.ftl:1:8: expected `=` after `-brand`'
	},
	ParseErrCase{
		name:     'term id on the next line'
		input:    '-\nbrand = x'
		expected: 'test.ftl:2:1: `-` and the term id must be on the same line'
	},
	ParseErrCase{
		name:     'dash without a term id'
		input:    '-'
		expected: 'test.ftl:1:2: expected a term id after `-`'
	},
	ParseErrCase{
		name:     'dash before a number'
		input:    '-1 = x'
		expected: 'test.ftl:1:1: expected a message or a term id'
	},
	ParseErrCase{
		name:     'attribute line at the top level'
		input:    '.title = b'
		expected: 'test.ftl:1:1: expected a message or a term id'
	},
	ParseErrCase{
		name:     'attribute without a name'
		input:    'foo = a\n    . = b'
		expected: 'test.ftl:2:7: expected an attribute name after `.`'
	},
	ParseErrCase{
		name:     'attribute name on the next line'
		input:    'foo = a\n    .\n    title = b'
		expected: 'test.ftl:3:5: `.` and the attribute name must be on the same line'
	},
	ParseErrCase{
		name:     'attribute without an equal sign'
		input:    'foo = a\n    .title b'
		expected: 'test.ftl:2:12: expected `=` after `.title`'
	},
	ParseErrCase{
		name:     'attribute equal sign on the next line'
		input:    'foo = a\n    .title\n    = b'
		expected: 'test.ftl:3:5: `=` must be on the same line as `.title`'
	},
	ParseErrCase{
		name:     'attribute without a value'
		input:    'foo = a\n    .title ='
		expected: 'test.ftl:2:5: attribute `.title` has no value'
	},
	ParseErrCase{
		name:     'top-level token is not an id'
		input:    '"x" = y'
		expected: 'test.ftl:1:1: expected a message or a term id'
	},
	ParseErrCase{
		name:     'select without a default'
		input:    'foo = { $count ->\n    [one] a\n}'
		expected: 'test.ftl:3:1: a select needs a default variant'
	},
	ParseErrCase{
		name:     'select with two defaults'
		input:    'foo = { $count ->\n   *[one] a\n   *[other] b\n}'
		expected: 'test.ftl:3:4: a select must have exactly one default variant'
	},
	ParseErrCase{
		name:     'select without variants'
		input:    'foo = { $count ->\n}'
		expected: 'test.ftl:2:1: a select needs at least one variant'
	},
	ParseErrCase{
		name:     'select default without a key'
		input:    'foo = { $count ->\n    *\n}'
		expected: 'test.ftl:3:1: expected `[` after `*`'
	},
	ParseErrCase{
		name:     'select variant without an opening bracket'
		input:    'foo = { $count ->\n    one\n}'
		expected: 'test.ftl:2:5: expected a variant or `}`'
	},
	ParseErrCase{
		name:     'select variant without a closing bracket'
		input:    'foo = { $count ->\n    [one a\n}'
		expected: 'test.ftl:2:10: expected `]`'
	},
	ParseErrCase{
		name:     'select variant with a string key'
		input:    'foo = { $count ->\n    ["one"] a\n}'
		expected: 'test.ftl:2:6: expected a variant key'
	},
	ParseErrCase{
		name:     'select arrow on the next line'
		input:    'foo = { $count\n    -> [one] a\n}'
		expected: 'test.ftl:2:5: `->` must be on the same line as the selector'
	},
	ParseErrCase{
		name:     'select without a closing brace'
		input:    'foo = { $count ->\n    [one] a'
		expected: 'test.ftl:2:12: expected a variant or `}`'
	},
	ParseErrCase{
		name:     'select closing brace after variant text'
		input:    'foo = { $count ->\n    [one] a\n   *[other] b }'
		expected: 'test.ftl:3:15: unbalanced `}`'
	},
	ParseErrCase{
		name:     'variant key over two lines'
		input:    'foo = { $count ->\n    [one\n    ] a\n}'
		expected: 'test.ftl:3:5: a variant key must stay on one line'
	},
	ParseErrCase{
		name:     'function call without a closing parenthesis'
		input:    'foo = { NUMBER($x }'
		expected: 'test.ftl:1:19: expected `,` or `)`'
	},
	ParseErrCase{
		name:     'function call at the end of the input'
		input:    'foo = { NUMBER($x'
		expected: 'test.ftl:1:18: expected `,` or `)`'
	},
	ParseErrCase{
		name:     'missing comma between call arguments'
		input:    'foo = { NUMBER($x $y) }'
		expected: 'test.ftl:1:19: expected `,` or `)`'
	},
	ParseErrCase{
		name:     'trailing comma in a call'
		input:    'foo = { NUMBER($x,) }'
		expected: 'test.ftl:1:19: expected an expression'
	},
	ParseErrCase{
		name:     'named argument value is not a literal'
		input:    'foo = { NUMBER($x, style: $y) }'
		expected: 'test.ftl:1:27: variable references in named arguments are not supported'
	},
	ParseErrCase{
		name:     'named argument without a value'
		input:    'foo = { NUMBER($x, style:) }'
		expected: 'test.ftl:1:26: expected a string or a number as the value of `style`'
	},
	ParseErrCase{
		name:     'named argument name is not an identifier'
		input:    'foo = { NUMBER($x: "y") }'
		expected: 'test.ftl:1:18: expected an argument name before `:`'
	},
	ParseErrCase{
		name:     'function call over two lines'
		input:    'foo = { NUMBER(\n    $x) }'
		expected: 'test.ftl:2:9: a placeable must stay on one line'
	},
	ParseErrCase{
		name:     'function call as a select selector'
		input:    'foo = { NUMBER($x) ->\n    [one] a\n   *[other] b\n}'
		expected: 'test.ftl:1:20: function calls as select selectors are not supported'
	},
	ParseErrCase{
		name:     'duplicate string variant key'
		input:    'foo = { $x ->\n    [a] first\n    [a] second\n   *[other] other\n}'
		expected: 'test.ftl:3:5: duplicate variant key "[a]"'
	},
	ParseErrCase{
		name:     'duplicate numeric variant key'
		input:    'foo = { $x ->\n    [1] one\n    [1.0] one\n   *[other] other\n}'
		expected: 'test.ftl:3:5: duplicate variant key "[1.0]"'
	},
	ParseErrCase{
		name:     'message reference as a select selector'
		input:    'foo = { other ->\n    [one] a\n   *[other] b\n}'
		expected: 'test.ftl:1:15: message references as select selectors are not supported'
	},
	ParseErrCase{
		name:     'term reference as a select selector'
		input:    'foo = { -brand ->\n    [one] a\n   *[other] b\n}'
		expected: 'test.ftl:1:16: term references as select selectors are not supported'
	},
]

@[assert_continues]
fn test_parse_errors() {
	for c in parse_err_cases {
		diagnostics := diagnostics_of(c.input)
		assert diagnostics.len == 1, '${c.name}: expected 1 diagnostic, got ${diagnostics.len}'
		if diagnostics.len == 1 {
			assert diagnostics[0].msg() == c.expected, '${c.name}: expected `${c.expected}`, got `${diagnostics[0].msg()}`'
		}
	}
}

fn test_parse_rejects_deep_placeable_nesting() {
	mut value := 'x'
	for _ in 0 .. max_nesting_depth + 1 {
		value = '{ $x ->\n    *[other] ${value}\n}'
	}
	resource, diagnostics := parse('a = ${value}', 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	assert resource.messages.len == 0, 'expected the entry to be skipped'
	assert diagnostics.len == 1, 'expected 1 diagnostic, got ${diagnostics.len}'
	if diagnostics.len == 1 {
		assert diagnostics[0].message.contains('nesting is too deep'), 'got `${diagnostics[0].msg()}`'
	}
}

fn test_parse_rejects_deep_call_nesting() {
	mut value := '$x'
	for _ in 0 .. max_nesting_depth + 1 {
		value = 'NUMBER(${value})'
	}
	resource, diagnostics := parse('a = { ${value} }', 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	assert resource.messages.len == 0, 'expected the entry to be skipped'
	assert diagnostics.len == 1, 'expected 1 diagnostic, got ${diagnostics.len}'
	if diagnostics.len == 1 {
		assert diagnostics[0].message.contains('nesting is too deep'), 'got `${diagnostics[0].msg()}`'
	}
}

fn test_parse_rejects_an_overlong_resource() {
	// A comment costs no AST, so the size check is the only limit in the way.
	head := '# '
	at_limit := head + 'x'.repeat(max_resource_bytes - head.len)
	resource, diagnostics := parse(at_limit, 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	assert diagnostics.len == 0, 'expected no diagnostics, got ${diagnostics.len}'
	assert resource.messages.len == 0, 'expected no messages, got ${resource.messages.len}'
	parse(at_limit + 'x', 'test.ftl') or {
		assert err.msg().contains('resource is too large'), 'expected a size error, got `${err.msg()}`'
		return
	}
	assert false, 'expected a resource of ${max_resource_bytes + 1} bytes to be rejected'
}

fn test_parse_rejects_too_many_entries() {
	// Messages and terms share the budget: half of each fills it exactly.
	messages := max_entries / 2
	mut lines := []string{cap: max_entries + 1}
	for i in 0 .. messages {
		lines << 'm${i} = x'
	}
	for i in 0 .. max_entries - messages {
		lines << '-t${i} = x'
	}
	resource, diagnostics := parse(lines.join('\n'), 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	assert diagnostics.len == 0, 'expected no diagnostics, got ${diagnostics.len}'
	entries := resource.messages.len + resource.terms.len
	assert entries == max_entries, 'expected ${max_entries} entries, got ${entries}'
	lines << '-extra = x'
	parse(lines.join('\n'), 'test.ftl') or {
		assert err.msg().contains('too many entries'), 'expected an entry-count error, got `${err.msg()}`'
		return
	}
	assert false, 'expected ${max_entries + 1} entries to be rejected'
}

fn test_parse_bounds_malformed_entries() {
	// Every line is an entry attempt that fails without consuming the next line.
	// Without the attempt bound, each line would also allocate a diagnostic.
	text := 'a =\n'.repeat(max_entries + 1)
	parse(text, 'test.ftl') or {
		assert err.msg().contains('too many entries'), 'expected an entry-attempt error, got `${err.msg()}`'
		return
	}
	assert false, 'expected ${max_entries + 1} malformed entries to be rejected'
}

fn test_parse_bounds_entry_attempts_after_a_tokenizer_error() {
	// The valid entries fill the budget; the bad token is the attempt that goes
	// over it, even though it never becomes a message or a term.
	text := 'a = x\n'.repeat(max_entries) + '@\n' + 'b = y\n'
	parse(text, 'test.ftl') or {
		assert err.msg().contains('too many entries'), 'expected an entry-attempt error, got `${err.msg()}`'
		return
	}
	assert false, 'expected the attempt bound to reject the extra entry'
}

fn test_parse_accepts_nesting_within_the_limit() {
	mut value := 'x'
	for _ in 0 .. max_nesting_depth - 1 {
		value = '{ $x ->\n    *[other] ${value}\n}'
	}
	resource, diagnostics := parse('a = ${value}', 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	assert diagnostics.len == 0, 'expected no diagnostics, got ${diagnostics.len}'
	assert resource.messages.len == 1, 'expected the entry to load'
}

fn test_broken_entry_is_skipped_and_the_rest_loads() {
	resource, diagnostics := parse('good = a\nbad = { $ }\nalso = b', 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	ids := resource.messages.map(it.id)
	assert ids == ['good', 'also'], "expected ['good', 'also'], got ${ids}"
	assert diagnostics.len == 1, 'expected 1 diagnostic, got ${diagnostics.len}'
	if diagnostics.len == 1 {
		assert diagnostics[0].file == 'test.ftl', 'file: expected `test.ftl`, got `${diagnostics[0].file}`'
		assert diagnostics[0].line == 2, 'line: expected 2, got ${diagnostics[0].line}'
		assert diagnostics[0].column == 9, 'column: expected 9, got ${diagnostics[0].column}'
		assert diagnostics[0].msg() == 'test.ftl:2:9: expected a variable name after `$`', 'msg: got `${diagnostics[0].msg()}`'
	}
}

fn test_recovery_skips_the_tail_of_a_broken_placeable() {
	input := 'a = { $n ->\n    [one] { $ }\n   *[other] x\n}\nb = ok'
	resource, diagnostics := parse(input, 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	ids := resource.messages.map(it.id)
	assert ids == ['b'], "expected ['b'], got ${ids}"
	assert diagnostics.len == 1, 'expected 1 diagnostic, got ${diagnostics.len}'
	if diagnostics.len == 1 {
		assert diagnostics[0].line == 2, 'line: expected 2, got ${diagnostics[0].line}'
	}
}

fn test_recovery_reports_each_broken_entry_once() {
	resource, diagnostics := parse('a = { $ }\nb = ok\nc = { $ }\nd = ok', 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	ids := resource.messages.map(it.id)
	assert ids == ['b', 'd'], "expected ['b', 'd'], got ${ids}"
	assert diagnostics.len == 2, 'expected 2 diagnostics, got ${diagnostics.len}'
	if diagnostics.len == 2 {
		assert diagnostics[0].line == 1, 'first: expected line 1, got ${diagnostics[0].line}'
		assert diagnostics[1].line == 3, 'second: expected line 3, got ${diagnostics[1].line}'
	}
}

fn test_recovery_does_not_swallow_the_next_entry() {
	// The error is detected on the line after the broken one, so recovery must
	// resume from the entry that failed, not from the cursor.
	resource, diagnostics := parse('-bad =\n-brand = Acme\ngood = x', 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	terms := resource.terms.map(it.id)
	assert terms == ['brand'], "expected ['brand'], got ${terms}"
	ids := resource.messages.map(it.id)
	assert ids == ['good'], "expected ['good'], got ${ids}"
	assert diagnostics.len == 1, 'expected 1 diagnostic, got ${diagnostics.len}'
	if diagnostics.len == 1 {
		assert diagnostics[0].line == 1, 'line: expected 1, got ${diagnostics[0].line}'
	}
}

fn test_recovery_at_the_end_of_the_input() {
	resource, diagnostics := parse('good = a\nbad = { $ }', 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	ids := resource.messages.map(it.id)
	assert ids == ['good'], "expected ['good'], got ${ids}"
	assert diagnostics.len == 1, 'expected 1 diagnostic, got ${diagnostics.len}'
}

fn test_cycle_of_parsed_entries_still_aborts() {
	// A diagnostic is recoverable, a cycle is not: parse returns an error
	// instead of a resource, because a cyclic reference never terminates.
	_, _ := parse('good = a\na = { b }\nb = { a }', 'test.ftl') or {
		assert err.msg() == 'parser: reference cycle: a -> b -> a', 'expected a cycle error, got `${err.msg()}`'
		return
	}
	assert false, 'expected a reference cycle error'
}

fn test_parse_can_skip_the_cycle_check() {
	// A loader that checks the merged resource must be able to skip the
	// per-file pass, otherwise every reference graph is walked twice.
	resource, _ := parse('good = a\na = { b }\nb = { a }', 'test.ftl', skip_cycle_check: true) or {
		assert false, 'unexpected parse error: ${err.msg()}'
		return
	}
	assert resource.messages.len == 3, 'expected 3 messages, got ${resource.messages.len}'
	assert cycle_of(resource) == 'parser: reference cycle: a -> b -> a', 'expected the cycle to remain in the resource'
}

// cycle_of runs the reference cycle check on a resource and returns the error
// message, or '' when the references are acyclic.
fn cycle_of(resource Resource) string {
	check_reference_cycles(resource) or { return err.msg() }
	return ''
}

// placeable_of wraps an expression into a one-placeable pattern, for AST shapes
// the parser does not produce.
fn placeable_of(expr Expression) Pattern {
	return [Part(Placeable{
		expr: expr
	})]
}

struct MissingReferenceCase {
	name     string
	input    string
	expected []string
}

const missing_reference_cases = [
	MissingReferenceCase{
		name:     'all targets are defined'
		input:    'a = { b } { -t }\nb = x\n-t = y'
		expected: []
	},
	MissingReferenceCase{
		name:     'message target is missing'
		input:    'a = { missing }'
		expected: ['a -> missing']
	},
	MissingReferenceCase{
		name:     'term target is missing'
		input:    'a = { -missing }'
		expected: ['a -> -missing']
	},
	MissingReferenceCase{
		name:     'message and term namespaces are separate'
		input:    'foo = { -foo }'
		expected: ['foo -> -foo']
	},
	MissingReferenceCase{
		name:     'term and message namespaces are separate'
		input:    'a = { -b }\nb = x'
		expected: ['a -> -b']
	},
	MissingReferenceCase{
		name:     'attribute reference is checked'
		input:    'a = x\n    .title = { b }'
		expected: ['a -> b']
	},
	MissingReferenceCase{
		name:     'term entry is checked'
		input:    '-t = { m }'
		expected: ['-t -> m']
	},
	MissingReferenceCase{
		name:     'select variant is checked'
		input:    'a = { $x ->\n    [one] { b }\n   *[other] x\n}'
		expected: ['a -> b']
	},
	MissingReferenceCase{
		name:     'a repeated target is reported once'
		input:    'a = { b } { b }'
		expected: ['a -> b']
	},
	MissingReferenceCase{
		name:     'both namespaces are reported in source order'
		input:    'a = { b } { -c }'
		expected: ['a -> b', 'a -> -c']
	},
]

// missing_reference_strings formats the result as `entry -> target`, which
// keeps the assertion readable.
fn missing_reference_strings(missing []MissingReference) []string {
	mut out := []string{}
	for reference in missing {
		out << '${reference.entry} -> ${reference.target}'
	}
	return out
}

@[assert_continues]
fn test_missing_references() {
	for c in missing_reference_cases {
		resource, _ := parse(c.input, 'test.ftl', skip_cycle_check: true) or {
			assert false, '${c.name}: unexpected parse error "${err.msg()}"'
			continue
		}
		got := missing_reference_strings(missing_references(resource))
		assert got == c.expected, '${c.name}: expected ${c.expected}, got ${got}'
	}
}

struct CycleCase {
	name     string
	input    string
	expected string
}

const cycle_cases = [
	CycleCase{
		name:     'message references itself'
		input:    'foo = { foo }'
		expected: 'parser: reference cycle: foo -> foo'
	},
	CycleCase{
		name:     'two messages reference each other'
		input:    'a = { b }\nb = { a }'
		expected: 'parser: reference cycle: a -> b -> a'
	},
	CycleCase{
		name:     'message and term reference each other'
		input:    'footer = © { -brand }\n-brand = { footer }'
		expected: 'parser: reference cycle: footer -> -brand -> footer'
	},
	CycleCase{
		name:     'term references itself'
		input:    '-a = { -a }'
		expected: 'parser: reference cycle: -a -> -a'
	},
	CycleCase{
		name:     'three messages in a ring'
		input:    'a = { b }\nb = { c }\nc = { a }'
		expected: 'parser: reference cycle: a -> b -> c -> a'
	},
	CycleCase{
		name:     'cycle through an attribute value'
		input:    'a = x\n    .title = { b }\nb = { a }'
		expected: 'parser: reference cycle: a -> b -> a'
	},
	CycleCase{
		name:     'cycle through a term attribute'
		input:    '-a = x\n    .title = { -b }\n-b = { -a }'
		expected: 'parser: reference cycle: -a -> -b -> -a'
	},
	CycleCase{
		name:     'entries before the cycle are not part of the path'
		input:    'x = { a }\na = { b }\nb = { a }'
		expected: 'parser: reference cycle: a -> b -> a'
	},
	CycleCase{
		name:     'the cycle starts at the first entry in source order'
		input:    'b = { a }\na = { b }'
		expected: 'parser: reference cycle: b -> a -> b'
	},
	CycleCase{
		name:     'non-default variant references a message'
		input:    'a = { $x ->\n    [one] { b }\n   *[other] other\n}\nb = { a }'
		expected: 'parser: reference cycle: a -> b -> a'
	},
]

@[assert_continues]
fn test_parse_rejects_reference_cycles() {
	for c in cycle_cases {
		_, _ := parse(c.input, 'test.ftl') or {
			assert err.msg() == c.expected, '${c.name}: expected `${c.expected}`, got `${err.msg()}`'
			continue
		}
		assert false, '${c.name}: expected an error, got a resource'
	}
}

struct AcyclicCase {
	name     string
	input    string
	messages int
	terms    int
}

const acyclic_cases = [
	AcyclicCase{
		name:     'message references another message'
		input:    'a = { b }\nb = x'
		messages: 2
	},
	AcyclicCase{
		name:     'message references a term'
		input:    'footer = © { -brand }\n-brand = Acme'
		messages: 1
		terms:    1
	},
	AcyclicCase{
		name:     'term references a message'
		input:    '-brand = { name }\nname = Acme'
		messages: 1
		terms:    1
	},
	AcyclicCase{
		name:     'a message and a term share an id'
		input:    'foo = { -foo }\n-foo = x'
		messages: 1
		terms:    1
	},
	AcyclicCase{
		name:     'two paths to the same message'
		input:    'a = { b } { c }\nb = { d }\nc = { d }\nd = x'
		messages: 4
	},
	AcyclicCase{
		name:     'reference to an undefined message'
		input:    'a = { missing }'
		messages: 1
	},
	AcyclicCase{
		name:     'reference to an undefined term'
		input:    'a = { -missing }'
		messages: 1
	},
	AcyclicCase{
		name:     'reference from an attribute'
		input:    'a = x\n    .title = { b }\nb = y'
		messages: 2
	},
	AcyclicCase{
		name:     'variables and literals are not references'
		input:    'a = { $x } { "b" } { 1 }'
		messages: 1
	},
	AcyclicCase{
		name:     'select variants reference messages'
		input:    'a = { $x ->\n    [one] { b }\n   *[other] x\n}\nb = y'
		messages: 2
	},
]

@[assert_continues]
fn test_cycle_check_rejects_a_deep_reference_chain() {
	mut lines := []string{}
	for i in 0 .. max_reference_depth + 2 {
		lines << 'm${i} = { m${i + 1} }'
	}
	lines << 'm${max_reference_depth + 2} = x'
	_, _ := parse(lines.join('\n'), 'test.ftl') or {
		assert err.msg().contains('reference chain is too deep'), 'got `${err.msg()}`'
		return
	}
	assert false, 'expected a depth error'
}

fn test_cycle_check_accepts_a_chain_within_the_limit() {
	mut lines := []string{}
	for i in 0 .. max_reference_depth {
		lines << 'm${i} = { m${i + 1} }'
	}
	lines << 'm${max_reference_depth} = x'
	resource, diagnostics := parse(lines.join('\n'), 'test.ftl') or {
		assert false, 'unexpected fatal error: ${err.msg()}'
		return
	}
	assert diagnostics.len == 0, 'expected no diagnostics, got ${diagnostics.len}'
	assert resource.messages.len == max_reference_depth + 1, 'expected every entry to load'
}

fn test_parse_accepts_acyclic_references() {
	for c in acyclic_cases {
		resource, diagnostics := parse(c.input, 'test.ftl') or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
		assert diagnostics.len == 0, '${c.name}: expected no diagnostics, got ${diagnostics.len}'
		assert resource.messages.len == c.messages, '${c.name}: expected ${c.messages} messages, got ${resource.messages.len}'
		assert resource.terms.len == c.terms, '${c.name}: expected ${c.terms} terms, got ${resource.terms.len}'
	}
}

fn test_cycle_check_walks_select_variants() {
	resource := Resource{
		messages: [
			Message{
				id:    'a'
				value: placeable_of(Expression(SelectExpression{
					selector: InlineExpression(VariableReference{
						name: 'x'
					})
					variants: [
						Variant{
							key:     VariantKey('other')
							value:   placeable_of(Expression(InlineExpression(MessageReference{
								id: 'a'
							})))
							default: true
						},
					]
				}))
			},
		]
	}
	expected := 'parser: reference cycle: a -> a'
	assert cycle_of(resource) == expected, 'select variant: expected `${expected}`, got `${cycle_of(resource)}`'
}

fn test_cycle_check_walks_call_arguments() {
	positional := Resource{
		messages: [
			Message{
				id:    'a'
				value: placeable_of(Expression(InlineExpression(FunctionCall{
					callee:     'NUMBER'
					positional: [InlineExpression(TermReference{
						id: 'count'
					})]
				})))
			},
		]
		terms:    [
			Term{
				id:    'count'
				value: placeable_of(Expression(InlineExpression(MessageReference{
					id: 'a'
				})))
			},
		]
	}
	named := Resource{
		messages: [
			Message{
				id:    'a'
				value: placeable_of(Expression(InlineExpression(FunctionCall{
					callee: 'NUMBER'
					named:  [NamedArgument{
						name:  'style'
						value: InlineExpression(TermReference{
							id: 'style'
						})
					}]
				})))
			},
		]
		terms:    [
			Term{
				id:    'style'
				value: placeable_of(Expression(InlineExpression(MessageReference{
					id: 'a'
				})))
			},
		]
	}
	expected_positional := 'parser: reference cycle: a -> -count -> a'
	assert cycle_of(positional) == expected_positional, 'positional argument: expected `${expected_positional}`, got `${cycle_of(positional)}`'
	expected_named := 'parser: reference cycle: a -> -style -> a'
	assert cycle_of(named) == expected_named, 'named argument: expected `${expected_named}`, got `${cycle_of(named)}`'
}

fn test_cycle_check_walks_parsed_call_arguments() {
	_, _ := parse('a = { NUMBER(-count) }\n-count = { a }', 'test.ftl') or {
		expected := 'parser: reference cycle: a -> -count -> a'
		assert err.msg() == expected, 'parsed call: expected `${expected}`, got `${err.msg()}`'
		return
	}
	assert false, 'parsed call: expected a reference cycle error'
}

// AdversarialCase is one input a broken or hostile translation system can send:
// invalid UTF-8, CR-only endings, NUL bytes, a byte order mark, huge numbers and
// unbalanced braces. Each must degrade into a diagnostic or into literal text,
// never into a panic or a silently lost entry.
struct AdversarialCase {
	name       string
	input      string
	messages   int
	text       string
	diagnostic string
}

const adversarial_cases = [
	AdversarialCase{
		name:     'invalid utf-8 in a pattern keeps the next entry'
		input:    'a = x\xff\nb = y'
		messages: 2
		text:     'x\xff'
	},
	AdversarialCase{
		name:     'truncated utf-8 in a pattern keeps the next entry'
		input:    'a = x\xc3\nb = y'
		messages: 2
		text:     'x\xc3'
	},
	AdversarialCase{
		name:     'cr-only resource'
		input:    'a = one\rb = two\r'
		messages: 2
		text:     'one'
	},
	AdversarialCase{
		name:     'mixed line endings'
		input:    'a = one\r\nb = two\nc = three\r'
		messages: 3
	},
	AdversarialCase{
		name:     'nul byte in a pattern'
		input:    'a = x\x00y'
		messages: 1
		text:     'x\x00y'
	},
	AdversarialCase{
		name:       'byte order mark'
		input:      '\ufeffa = x'
		diagnostic: 'unexpected character'
	},
	AdversarialCase{
		name:       'huge number literal'
		input:      'a = { 999999999999999999999999999999999999 }'
		diagnostic: 'invalid number'
	},
	AdversarialCase{
		name:       'unbalanced close brace in a pattern'
		input:      'a = x} y'
		diagnostic: 'unbalanced `}`'
	},
	AdversarialCase{
		name:       'deeply nested opening braces'
		input:      'a = ' + '{'.repeat(1000)
		diagnostic: 'expected an expression'
	},
	AdversarialCase{
		name:     'nul escape in a string'
		input:    'a = { "\\u0000" }'
		messages: 1
	},
]

@[assert_continues]
fn test_parse_survives_adversarial_input() {
	for c in adversarial_cases {
		resource, diagnostics := parse(c.input, 'test.ftl') or {
			assert false, '${c.name}: unexpected fatal error: ${err.msg()}'
			continue
		}
		assert resource.messages.len == c.messages, '${c.name}: expected ${c.messages} messages, got ${resource.messages.len}'
		if c.diagnostic == '' {
			assert diagnostics.len == 0, '${c.name}: expected no diagnostics, got ${diagnostics}'
		} else {
			assert diagnostics.len == 1, '${c.name}: expected 1 diagnostic, got ${diagnostics}'
			if diagnostics.len == 1 {
				assert diagnostics[0].message.contains(c.diagnostic), '${c.name}: got `${diagnostics[0].message}`'
			}
		}
		if c.text != '' && resource.messages.len == 1 {
			got := value_text(resource.messages[0].value)
			assert got == c.text, '${c.name}: expected `${c.text}`, got `${got}`'
		}
	}
}

fn test_parse_reports_positions_in_a_cr_only_resource() {
	diagnostics := diagnostics_of('a = one\rb = { }\r')
	assert diagnostics.len == 1, 'expected 1 diagnostic, got ${diagnostics.len}'
	if diagnostics.len == 1 {
		assert diagnostics[0].msg() == 'test.ftl:2:7: expected an expression', 'got `${diagnostics[0].msg()}`'
	}
}

// A span is the entry as written: it starts at the id and ends after the last
// content byte, so the line breaks, the blank lines and the comments around the
// entry are outside it.
fn test_span_covers_the_entry_and_its_attributes() {
	text := 'a = x\n\n# note\nb = y  \n  .label = z\n\n-c = t\n'
	resource := parse_ok(text)
	assert resource.messages.len == 2, 'span: expected 2 messages, got ${resource.messages.len}'
	assert resource.terms.len == 1, 'span: expected 1 term, got ${resource.terms.len}'
	first := resource.messages[0].span
	assert text[first.start..first.end] == 'a = x', 'span: got "${text[first.start..first.end]}"'
	// The whitespace inside the entry is kept verbatim; only the trailing spaces
	// of the last line are outside the span.
	second := resource.messages[1].span
	assert text[second.start..second.end] == 'b = y  \n  .label = z', 'span: got "${text[second.start..second.end]}"'
	term := resource.terms[0].span
	assert text[term.start..term.end] == '-c = t', 'span: got "${text[term.start..term.end]}"'
}

// A select spans several lines, and the span covers all of them.
fn test_span_covers_a_select() {
	text := 'items = { $n ->\n    [one] one\n   *[other] other\n}\nnext = y\n'
	resource := parse_ok(text)
	select_entry := resource.messages[0].span
	expected := 'items = { $n ->\n    [one] one\n   *[other] other\n}'
	assert text[select_entry.start..select_entry.end] == expected, 'span select: got "${text[select_entry.start..select_entry.end]}"'
	next := resource.messages[1].span
	assert text[next.start..next.end] == 'next = y', 'span select: got "${text[next.start..next.end]}"'
}

// The last entry of a resource that ends without a line break still has a span,
// and one assembled by hand keeps the zero span.
fn test_span_of_the_last_entry_and_of_a_hand_built_resource() {
	resource := parse_ok('a = x')
	assert resource.messages[0].span.start == 0, 'span eof: expected start 0'
	assert resource.messages[0].span.end == 5, 'span eof: expected end 5, got ${resource.messages[0].span.end}'
	hand_built := Message{
		id:    'a'
		value: [Part('x')]
	}
	assert hand_built.span.start == 0 && hand_built.span.end == 0, 'span hand built: expected a zero span, got ${hand_built.span}'
}
