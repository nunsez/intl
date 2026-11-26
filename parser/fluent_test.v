module parser

import number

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
		resource := parse(c.input) or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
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
	resource := parse('foo = bar\n-brand = Acme')!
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
	message := parse('footer = © { -brand }')!.messages[0]
	assert message.value.len == 2, 'expected 2 parts, got ${message.value.len}'
	assert message.value[0] is string, 'part 0: expected text, got ${message.value[0]}'
	assert (message.value[0] as string) == '© ', 'part 0: expected `© `, got `${message.value[0]}`'
	assert term_reference_of(message.value[1]) == 'brand', 'part 1: expected the term `brand`, got `${term_reference_of(message.value[1])}`'
}

fn test_parse_term_reference_at_the_start_of_a_value() {
	message := parse('foo = { -brand } x')!.messages[0]
	assert message.value.len == 2, 'expected 2 parts, got ${message.value.len}'
	assert term_reference_of(message.value[0]) == 'brand', 'part 0: expected the term `brand`, got `${term_reference_of(message.value[0])}`'
	assert message.value[1] is string, 'part 1: expected text, got ${message.value[1]}'
	assert (message.value[1] as string) == ' x', 'part 1: expected ` x`, got `${message.value[1]}`'
}

fn test_parse_term_reference_alone_keeps_no_trailing_text() {
	message := parse('foo = { -brand }')!.messages[0]
	assert message.value.len == 1, 'expected 1 part, got ${message.value.len}'
	assert term_reference_of(message.value[0]) == 'brand', 'part 0: expected the term `brand`, got `${term_reference_of(message.value[0])}`'
}

fn test_parse_term_reference_in_a_block_value() {
	message := parse('foo =\n    © { -brand }')!.messages[0]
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
		resource := parse(c.input) or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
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
	message := parse('foo = a { $x } b')!.messages[0]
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
	message := parse('foo =\n    .title = { $x }')!.messages[0]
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
		resource := parse(c.input) or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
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
		resource := parse(c.input) or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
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
	message := parse('foo = { $x ->\n    [one] a\n   *[other] b\n}\n    .title = t')!.messages[0]
	assert message.attributes.len == 1, 'expected 1 attribute, got ${message.attributes.len}'
	assert message.attributes[0].name == 'title', 'expected attribute `title`, got `${message.attributes[0].name}`'
	assert value_text(message.attributes[0].value) == 't', 'expected attribute value `t`, got `${value_text(message.attributes[0].value)}`'
	assert select_of(message.value).variants.len == 2, 'expected 2 variants, got ${select_of(message.value).variants.len}'
}

fn test_select_variant_holds_placeables() {
	message := parse('foo = { $count ->\n    [one] { $count } товар\n   *[other] { $count } товаров\n}')!.messages[0]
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
		name:     'empty placeable'
		input:    'foo = { }'
		expected: 'parser: expected an expression at 1:9'
	},
	ParseErrCase{
		name:     'placeable over two lines'
		input:    'foo = { -brand\n    }'
		expected: 'parser: a placeable must stay on one line at 2:5'
	},
	ParseErrCase{
		name:     'unclosed placeable'
		input:    'foo = { -brand'
		expected: 'parser: expected `}` at 1:15'
	},
	ParseErrCase{
		name:     'placeable with an attribute reference'
		input:    'foo = { -brand.title }'
		expected: 'parser: expected `}` at 1:15'
	},
	ParseErrCase{
		name:     'placeable with two expressions'
		input:    'foo = { $x $y }'
		expected: 'parser: expected `}` at 1:12'
	},
	ParseErrCase{
		name:     'message reference with an attribute'
		input:    'foo = { app-title.title }'
		expected: 'parser: expected `}` at 1:18'
	},
	ParseErrCase{
		name:     'variable name with a space'
		input:    'foo = { $ x }'
		expected: 'parser: expected a variable name after `$` at 1:9'
	},
	ParseErrCase{
		name:     'number with too many fraction digits'
		input:    'foo = { 1.0000000000000000 }'
		expected: 'parser: invalid number `1.0000000000000000` at 1:9'
	},
	ParseErrCase{
		name:     'placeable without a term id'
		input:    'foo = { - }'
		expected: 'parser: expected a term id after `-` at 1:11'
	},
	ParseErrCase{
		name:     'term without a value'
		input:    '-brand ='
		expected: 'parser: term `-brand` has no value at 1:1'
	},
	ParseErrCase{
		name:     'term without a value but with an attribute'
		input:    '-brand =\n    .gender = neuter'
		expected: 'parser: term `-brand` has no value at 1:1'
	},
	ParseErrCase{
		name:     'term without an equal sign'
		input:    '-brand Acme'
		expected: 'parser: expected `=` after `-brand` at 1:8'
	},
	ParseErrCase{
		name:     'term id on the next line'
		input:    '-\nbrand = x'
		expected: 'parser: `-` and the term id must be on the same line at 2:1'
	},
	ParseErrCase{
		name:     'dash without a term id'
		input:    '-'
		expected: 'parser: expected a term id after `-` at 1:2'
	},
	ParseErrCase{
		name:     'dash before a number'
		input:    '-1 = x'
		expected: 'parser: expected a message or a term id at 1:1'
	},
	ParseErrCase{
		name:     'attribute line at the top level'
		input:    '.title = b'
		expected: 'parser: expected a message or a term id at 1:1'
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
		expected: 'parser: expected a message or a term id at 1:1'
	},
	ParseErrCase{
		name:     'select without a default'
		input:    'foo = { $count ->\n    [one] a\n}'
		expected: 'parser: a select needs a default variant at 3:1'
	},
	ParseErrCase{
		name:     'select with two defaults'
		input:    'foo = { $count ->\n   *[one] a\n   *[other] b\n}'
		expected: 'parser: a select must have exactly one default variant at 3:4'
	},
	ParseErrCase{
		name:     'select without variants'
		input:    'foo = { $count ->\n}'
		expected: 'parser: a select needs at least one variant at 2:1'
	},
	ParseErrCase{
		name:     'select default without a key'
		input:    'foo = { $count ->\n    *\n}'
		expected: 'parser: expected `[` after `*` at 3:1'
	},
	ParseErrCase{
		name:     'select variant without an opening bracket'
		input:    'foo = { $count ->\n    one\n}'
		expected: 'parser: expected a variant or `}` at 2:5'
	},
	ParseErrCase{
		name:     'select variant without a closing bracket'
		input:    'foo = { $count ->\n    [one a\n}'
		expected: 'parser: expected `]` at 2:10'
	},
	ParseErrCase{
		name:     'select variant with a string key'
		input:    'foo = { $count ->\n    ["one"] a\n}'
		expected: 'parser: expected a variant key at 2:6'
	},
	ParseErrCase{
		name:     'select arrow on the next line'
		input:    'foo = { $count\n    -> [one] a\n}'
		expected: 'parser: `->` must be on the same line as the selector at 2:5'
	},
	ParseErrCase{
		name:     'select without a closing brace'
		input:    'foo = { $count ->\n    [one] a'
		expected: 'parser: expected a variant or `}` at 2:12'
	},
	ParseErrCase{
		name:     'select closing brace after variant text'
		input:    'foo = { $count ->\n    [one] a\n   *[other] b }'
		expected: 'parser: unbalanced `}` at 3:15'
	},
	ParseErrCase{
		name:     'variant key over two lines'
		input:    'foo = { $count ->\n    [one\n    ] a\n}'
		expected: 'parser: a variant key must stay on one line at 3:5'
	},
	ParseErrCase{
		name:     'function call without a closing parenthesis'
		input:    'foo = { NUMBER($x }'
		expected: 'parser: expected `,` or `)` at 1:19'
	},
	ParseErrCase{
		name:     'function call at the end of the input'
		input:    'foo = { NUMBER($x'
		expected: 'parser: expected `,` or `)` at 1:18'
	},
	ParseErrCase{
		name:     'missing comma between call arguments'
		input:    'foo = { NUMBER($x $y) }'
		expected: 'parser: expected `,` or `)` at 1:19'
	},
	ParseErrCase{
		name:     'trailing comma in a call'
		input:    'foo = { NUMBER($x,) }'
		expected: 'parser: expected an expression at 1:19'
	},
	ParseErrCase{
		name:     'named argument value is not a literal'
		input:    'foo = { NUMBER($x, style: $y) }'
		expected: 'parser: expected a string or a number as the value of `style` at 1:27'
	},
	ParseErrCase{
		name:     'named argument without a value'
		input:    'foo = { NUMBER($x, style:) }'
		expected: 'parser: expected a string or a number as the value of `style` at 1:26'
	},
	ParseErrCase{
		name:     'named argument name is not an identifier'
		input:    'foo = { NUMBER($x: "y") }'
		expected: 'parser: expected an argument name before `:` at 1:18'
	},
	ParseErrCase{
		name:     'function call over two lines'
		input:    'foo = { NUMBER(\n    $x) }'
		expected: 'parser: a placeable must stay on one line at 2:9'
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
		_ := parse(c.input) or {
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
fn test_parse_accepts_acyclic_references() {
	for c in acyclic_cases {
		resource := parse(c.input) or {
			assert false, '${c.name}: expected a resource, got error: ${err.msg()}'
			continue
		}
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
	_ := parse('a = { NUMBER(-count) }\n-count = { a }') or {
		expected := 'parser: reference cycle: a -> -count -> a'
		assert err.msg() == expected, 'parsed call: expected `${expected}`, got `${err.msg()}`'
		return
	}
	assert false, 'parsed call: expected a reference cycle error'
}
