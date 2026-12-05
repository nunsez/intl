module parser

import number

// part_kind names the sumtype variant a Part holds. The match has no else
// branch on purpose: adding a variant to Part breaks the build here, which is
// the reminder we want.
fn part_kind(p Part) string {
	return match p {
		Placeable { 'placeable' }
		string { 'text' }
	}
}

// expression_kind names the variant of an Expression. A select is a separate
// branch because Expression nests InlineExpression; both matches are
// exhaustive on purpose.
fn expression_kind(e Expression) string {
	return match e {
		SelectExpression { 'select' }
		InlineExpression {
			match e {
				FunctionCall { 'function' }
				MessageReference { 'message' }
				number.Number { 'number' }
				TermReference { 'term' }
				VariableReference { 'variable' }
				string { 'string' }
			}
		}
	}
}

// variant_key_kind names the variant of a VariantKey, again without an else.
fn variant_key_kind(k VariantKey) string {
	return match k {
		number.Number { 'number' }
		string { 'identifier' }
	}
}

fn text_of(p Pattern) string {
	mut out := ''
	for part in p {
		match part {
			string { out += part }
			Placeable { out += '{}' }
		}
	}
	return out
}

struct PartCase {
	name     string
	part     Part
	expected string
}

@[assert_continues]
fn test_part_variants() {
	cases := [
		PartCase{'text', Part('Привет'), 'text'},
		PartCase{'placeable', Part(Placeable{
			expr: InlineExpression(VariableReference{ name: 'name' })
		}), 'placeable'},
	]
	for c in cases {
		got := part_kind(c.part)
		assert got == c.expected, '${c.name}: expected ${c.expected}, got ${got}'
	}
}

struct ExpressionCase {
	name     string
	expr     Expression
	expected string
}

@[assert_continues]
fn test_expression_kinds() {
	cases := [
		ExpressionCase{'string', InlineExpression('текст'), 'string'},
		ExpressionCase{'number', InlineExpression(number.num(42)!), 'number'},
		ExpressionCase{'variable', InlineExpression(VariableReference{ name: 'count' }), 'variable'},
		ExpressionCase{'message', InlineExpression(MessageReference{ id: 'app-title' }), 'message'},
		ExpressionCase{'term', InlineExpression(TermReference{ id: 'brand' }), 'term'},
		ExpressionCase{'function', InlineExpression(FunctionCall{ callee: 'NUMBER' }), 'function'},
		ExpressionCase{'select', SelectExpression{
			selector: InlineExpression(VariableReference{ name: 'count' })
			variants: [
				Variant{
					key:     VariantKey('other')
					value:   [Part('items')]
					default: true
				},
			]
		}, 'select'},
	]
	for c in cases {
		got := expression_kind(c.expr)
		assert got == c.expected, '${c.name}: expected ${c.expected}, got ${got}'
	}
}

// test_number_literal_keeps_visible_fraction_digits pins the reason a numeric
// literal is a Number and not an f64: the scale survives into the AST, so
// `{ 1.50 }` can still be rendered and pluralised with two fraction digits.
fn test_number_literal_keeps_visible_fraction_digits() {
	expr := Expression(InlineExpression(number.num_str('1.50')!))
	assert expression_kind(expr) == 'number', 'kind: expected number, got ${expression_kind(expr)}'
	match expr {
		InlineExpression {
			match expr {
				number.Number {
					assert expr.value == 1.5, 'value: expected 1.5, got ${expr.value}'
					assert expr.scale == 2, 'scale: expected 2, got ${expr.scale}'
				}
				else {
					assert false, 'expected a Number variant'
				}
			}
		}
		else {
			assert false, 'expected an InlineExpression variant'
		}
	}
}

// test_references_store_bare_ids pins the AST contract the parser relies on:
// sigils are syntax, so `$`, `-` and braces never reach the AST. The renderer
// and the bundle look ids up verbatim.
fn test_references_store_bare_ids() {
	variable := VariableReference{ name: 'count' }
	assert variable.name == 'count', 'variable: expected count, got ${variable.name}'

	message := MessageReference{ id: 'app-title' }
	assert message.id == 'app-title', 'message: expected app-title, got ${message.id}'

	term := TermReference{ id: 'brand' }
	assert term.id == 'brand', 'term: expected brand, got ${term.id}'

	t := Term{
		id:    'brand'
		value: [Part('Acme')]
	}
	assert t.id == 'brand', 'term value: expected brand, got ${t.id}'
}

fn test_message_keeps_value_order_and_attributes() {
	m := Message{
		id:         'cart-items'
		value:      [
			Part('В корзине '),
			Placeable{
				expr: InlineExpression(VariableReference{ name: 'count' })
			},
			Part(' товара'),
		]
		attributes: [
			Attribute{
				name:  'title'
				value: [Part('Корзина')]
			},
			Attribute{
				name:  'aria-label'
				value: [Part('Кнопка корзины')]
			},
		]
	}

	assert m.value.len == 3, 'value: expected 3 parts, got ${m.value.len}'
	assert text_of(m.value) == 'В корзине {} товара', 'text: expected "В корзине {} товара", got "${text_of(m.value)}"'

	assert m.attributes.len == 2, 'attributes: expected 2, got ${m.attributes.len}'
	assert m.attributes[0].name == 'title', 'first attribute: expected title, got ${m.attributes[0].name}'
	assert m.attributes[1].name == 'aria-label', 'second attribute: expected aria-label, got ${m.attributes[1].name}'
	assert text_of(m.attributes[1].value) == 'Кнопка корзины', 'attribute text: expected "Кнопка корзины", got "${text_of(m.attributes[1].value)}"'
}

// test_empty_value_with_attributes_is_representable pins that a message may
// have no value at all when it has attributes. The AST expresses that as an
// empty Pattern; telling it apart from a deliberately empty value is the
// parser's problem, not the AST's.
fn test_empty_value_with_attributes_is_representable() {
	m := Message{
		id:         'login'
		attributes: [
			Attribute{
				name:  'title'
				value: [Part('Войти')]
			},
		]
	}
	assert m.value.len == 0, 'value: expected an empty pattern, got ${m.value.len} parts'
	assert m.attributes.len == 1, 'attributes: expected 1, got ${m.attributes.len}'
}

struct VariantKeyCase {
	name     string
	key      VariantKey
	expected string
}

@[assert_continues]
fn test_variant_key_variants() {
	cases := [
		VariantKeyCase{'number', VariantKey(number.num(0)!), 'number'},
		VariantKeyCase{'identifier', VariantKey('other'), 'identifier'},
	]
	for c in cases {
		got := variant_key_kind(c.key)
		assert got == c.expected, '${c.name}: expected ${c.expected}, got ${got}'
	}
}

fn test_select_keeps_selector_variants_and_default() {
	expr := SelectExpression{
		selector: InlineExpression(VariableReference{ name: 'count' })
		variants: [
			Variant{
				key:   VariantKey(number.num(0)!)
				value: [Part('нет товаров')]
			},
			Variant{
				key:   VariantKey('one')
				value: [Part('один товар')]
			},
			Variant{
				key:     VariantKey('other')
				value:   [Part('товара')]
				default: true
			},
		]
	}

	assert expression_kind(expr) == 'select', 'kind: expected select, got ${expression_kind(expr)}'
	assert expression_kind(InlineExpression(expr.selector)) == 'variable', 'selector: expected variable, got ${expression_kind(InlineExpression(expr.selector))}'

	assert expr.variants.len == 3, 'variants: expected 3, got ${expr.variants.len}'
	assert variant_key_kind(expr.variants[0].key) == 'number', 'first key: expected number, got ${variant_key_kind(expr.variants[0].key)}'
	assert variant_key_kind(expr.variants[1].key) == 'identifier', 'second key: expected identifier, got ${variant_key_kind(expr.variants[1].key)}'

	mut defaults := 0
	for v in expr.variants {
		if v.default {
			defaults++
		}
	}
	assert defaults == 1, 'default variants: expected exactly 1, got ${defaults}'
	assert expr.variants[2].default, 'third variant: expected it to be the default one'
}

// test_function_call_keeps_argument_order pins that positional and named
// arguments are stored in source order: duplicates are reported by scanning the
// slice, and FormatArgs is built from it later.
fn test_function_call_keeps_argument_order() {
	call := FunctionCall{
		callee:     'NUMBER'
		positional: [
			InlineExpression(VariableReference{ name: 'total' }),
		]
		named:      [
			NamedArgument{
				name:  'style'
				value: InlineExpression('currency')
			},
			NamedArgument{
				name:  'currency'
				value: InlineExpression('RUB')
			},
		]
	}

	assert call.callee == 'NUMBER', 'callee: expected NUMBER, got ${call.callee}'
	assert call.positional.len == 1, 'positional: expected 1, got ${call.positional.len}'
	assert expression_kind(Expression(call.positional[0])) == 'variable', 'positional kind: expected variable, got ${expression_kind(Expression(call.positional[0]))}'

	assert call.named.len == 2, 'named: expected 2, got ${call.named.len}'
	assert call.named[0].name == 'style', 'first named: expected style, got ${call.named[0].name}'
	assert call.named[1].name == 'currency', 'second named: expected currency, got ${call.named[1].name}'
	assert expression_kind(Expression(call.named[0].value)) == 'string', 'named value kind: expected string, got ${expression_kind(Expression(call.named[0].value))}'
}

// test_zero_pattern_is_usable pins that a Pattern needs no initialisation: a
// zero value has len 0 and can be appended to, which is what the parser builds
// before it has seen any text.
fn test_zero_pattern_is_usable() {
	mut p := Pattern([]Part{})
	assert p.len == 0, 'empty pattern: expected 0 parts, got ${p.len}'
	p << Part('x')
	assert p.len == 1, 'after append: expected 1 part, got ${p.len}'
	assert text_of(p) == 'x', 'text: expected x, got "${text_of(p)}"'
}
