module intl

import parser
import intl.internal.testfix
import time

// RenderCase is one rendering case: the Fluent source, the message to render,
// the arguments, the locale whose data the renderer gets, the isolation mode
// and the expected output. An empty locale means no locale data at all, and an
// omitted bidi means the library default .off.
struct RenderCase {
	name     string
	input    string
	message  string
	args     map[string]Value
	locale   string
	bidi     BidiIsolation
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
		bidi:     .on
		expected: 'Hi, ${fsi}Анна${pdi}!'
	},
	RenderCase{
		name:     'int argument'
		input:    'm = { $count } items'
		message:  'm'
		args:     {
			'count': 5
		}
		bidi:     .on
		expected: '${fsi}5${pdi} items'
	},
	RenderCase{
		name:     'float argument'
		input:    'm = { $ratio }'
		message:  'm'
		args:     {
			'ratio': 1.5
		}
		bidi:     .on
		expected: '${fsi}1.5${pdi}'
	},
	RenderCase{
		name:     'int argument is grouped by the locale'
		input:    'm = { $count }'
		message:  'm'
		args:     {
			'count': 1234567
		}
		locale:   'en'
		bidi:     .on
		expected: '${fsi}1,234,567${pdi}'
	},
	RenderCase{
		name:     'int argument above 2^53 keeps every digit'
		input:    'm = { $count }'
		message:  'm'
		args:     {
			'count': 9223372036854775807
		}
		locale:   'en'
		bidi:     .on
		expected: '${fsi}9,223,372,036,854,775,807${pdi}'
	},
	RenderCase{
		name:     'float argument uses the locale separators'
		input:    'm = { $ratio }'
		message:  'm'
		args:     {
			'ratio': 1234.5
		}
		locale:   'ru'
		bidi:     .on
		expected: '${fsi}1\u00a0234,5${pdi}'
	},
	RenderCase{
		name:     'Number argument keeps its scale with grouping'
		input:    'm = { $amount }'
		message:  'm'
		args:     {
			'amount': Value(num_str('1234.50')!)
		}
		locale:   'ru'
		bidi:     .on
		expected: '${fsi}1\u00a0234,50${pdi}'
	},
	RenderCase{
		name:     'string argument is not localized'
		input:    'm = { $text }'
		message:  'm'
		args:     {
			'text': '1,234.5'
		}
		locale:   'ru'
		bidi:     .on
		expected: '${fsi}1,234.5${pdi}'
	},
	RenderCase{
		name:     'bool argument'
		input:    'm = { $flag }'
		message:  'm'
		args:     {
			'flag': true
		}
		bidi:     .on
		expected: '${fsi}true${pdi}'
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
		locale:   'en'
		bidi:     .on
		expected: '${fsi}\u20bd 1,234.50${pdi}'
	},
	RenderCase{
		name:     'string literal'
		input:    'm = { "text" }'
		message:  'm'
		bidi:     .on
		expected: '${fsi}text${pdi}'
	},
	RenderCase{
		name:     'numeric literal'
		input:    'm = { 42 }'
		message:  'm'
		bidi:     .on
		expected: '${fsi}42${pdi}'
	},
	RenderCase{
		name:     'numeric literal keeps its scale'
		input:    'm = { 1.50 }'
		message:  'm'
		bidi:     .on
		expected: '${fsi}1.50${pdi}'
	},
	RenderCase{
		name:     'negative numeric literal'
		input:    'm = { -7 }'
		message:  'm'
		bidi:     .on
		expected: '${fsi}-7${pdi}'
	},
	RenderCase{
		name:     'message reference'
		input:    'brand = Acme\nm = © { brand }'
		message:  'm'
		bidi:     .on
		expected: '© ${fsi}Acme${pdi}'
	},
	RenderCase{
		name:     'term reference'
		input:    '-brand = Acme\nm = © { -brand }'
		message:  'm'
		bidi:     .on
		expected: '© ${fsi}Acme${pdi}'
	},
	RenderCase{
		name:     'nested references'
		input:    'm = A{ b }\nb = B{ c }\nc = C'
		message:  'm'
		bidi:     .on
		expected: 'A${fsi}B${fsi}C${pdi}${pdi}'
	},
	RenderCase{
		name:     'arguments reach nested references'
		input:    'm = { $x }{ other }\nother = -{ $x }-'
		message:  'm'
		args:     {
			'x': 'y'
		}
		bidi:     .on
		expected: '${fsi}y${pdi}${fsi}-${fsi}y${pdi}-${pdi}'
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
	RenderCase{
		name:     'numeric select exact match'
		input:    'm = { $n ->\n    [1] one item\n   *[other] many items\n}'
		message:  'm'
		args:     {
			'n': 1
		}
		locale:   'en'
		expected: 'one item'
	},
	RenderCase{
		name:     'numeric select exact match beats the category'
		input:    'm = { $n ->\n    [one] category\n    [1] exact\n   *[other] other\n}'
		message:  'm'
		args:     {
			'n': 1
		}
		locale:   'en'
		expected: 'exact'
	},
	RenderCase{
		name:     'numeric select exact match compares the value, not the scale'
		input:    'm = { $n ->\n    [1] exact\n   *[other] other\n}'
		message:  'm'
		args:     {
			'n': Value(num_str('1.0')!)
		}
		locale:   'en'
		expected: 'exact'
	},
	RenderCase{
		name:     'numeric select float exact match'
		input:    'm = { $n ->\n    [1.5] one and a half\n   *[other] other\n}'
		message:  'm'
		args:     {
			'n': 1.5
		}
		locale:   'en'
		expected: 'one and a half'
	},
	RenderCase{
		name:     'numeric select en category one'
		input:    'm = { $n ->\n    [one] one\n   *[other] other\n}'
		message:  'm'
		args:     {
			'n': 1
		}
		locale:   'en'
		expected: 'one'
	},
	RenderCase{
		name:     'numeric select en category other'
		input:    'm = { $n ->\n    [one] one\n   *[other] other\n}'
		message:  'm'
		args:     {
			'n': 2
		}
		locale:   'en'
		expected: 'other'
	},
	RenderCase{
		name:     'numeric select en reads the operands, so 1.0 is other'
		input:    'm = { $n ->\n    [one] one\n   *[other] other\n}'
		message:  'm'
		args:     {
			'n': Value(num_str('1.0')!)
		}
		locale:   'en'
		expected: 'other'
	},
	RenderCase{
		name:     'numeric select ru category few'
		input:    'm = { $n ->\n    [one] товар\n    [few] товара\n   *[other] прочее\n}'
		message:  'm'
		args:     {
			'n': 2
		}
		locale:   'ru'
		expected: 'товара'
	},
	RenderCase{
		name:     'numeric select ru category many'
		input:    'm = { $n ->\n    [many] товаров\n   *[other] прочее\n}'
		message:  'm'
		args:     {
			'n': 5
		}
		locale:   'ru'
		expected: 'товаров'
	},
	RenderCase{
		name:     'numeric select falls back to the default'
		input:    'm = { $n ->\n    [one] one\n   *[other] other\n}'
		message:  'm'
		args:     {
			'n': 2
		}
		locale:   'ru'
		expected: 'other'
	},
	RenderCase{
		name:     'numeric select without locale data skips the category'
		input:    'm = { $n ->\n    [one] one\n   *[other] other\n}'
		message:  'm'
		args:     {
			'n': 1
		}
		expected: 'other'
	},
	RenderCase{
		name:     'numeric select renders a variant with arguments'
		input:    'm = { $n ->\n    [one] { $n } item\n   *[other] { $n } items\n}'
		message:  'm'
		args:     {
			'n': 3
		}
		locale:   'en'
		bidi:     .on
		expected: '${fsi}3${pdi} items'
	},
	RenderCase{
		name:     'string select exact match'
		input:    'm = { $g ->\n    [male] he\n    [female] she\n   *[other] they\n}'
		message:  'm'
		args:     {
			'g': 'female'
		}
		locale:   'en'
		expected: 'she'
	},
	RenderCase{
		name:     'string select falls back to the default'
		input:    'm = { $g ->\n    [male] he\n   *[other] they\n}'
		message:  'm'
		args:     {
			'g': 'unknown'
		}
		locale:   'en'
		expected: 'they'
	},
	RenderCase{
		name:     'string select compares keys as text'
		input:    'm = { $g ->\n    [1] numeric key\n   *[other] other\n}'
		message:  'm'
		args:     {
			'g': '1'
		}
		locale:   'en'
		expected: 'other'
	},
	RenderCase{
		name:     'string select keys are case-sensitive'
		input:    'm = { $g ->\n    [male] he\n   *[other] they\n}'
		message:  'm'
		args:     {
			'g': 'Male'
		}
		locale:   'en'
		expected: 'they'
	},
	RenderCase{
		name:     'string select never reads the plural category'
		input:    'm = { $g ->\n    [one] one\n   *[other] other\n}'
		message:  'm'
		args:     {
			'g': '1'
		}
		locale:   'en'
		expected: 'other'
	},
	RenderCase{
		name:     'string literal as a select selector'
		input:    'm = { "male" ->\n    [male] he\n   *[other] they\n}'
		message:  'm'
		locale:   'en'
		expected: 'he'
	},
	RenderCase{
		name:     'string select renders a variant with arguments'
		input:    'm = { $g ->\n    [male] { $name } is a man\n   *[other] { $name }\n}'
		message:  'm'
		args:     {
			'g':    'male'
			'name': 'Анна'
		}
		locale:   'en'
		bidi:     .on
		expected: '${fsi}Анна${pdi} is a man'
	},
	RenderCase{
		name:     'bidi isolation can be disabled'
		input:    'm = Hi, { $name }!'
		message:  'm'
		args:     {
			'name': 'Анна'
		}
		bidi:     .off
		expected: 'Hi, Анна!'
	},
	RenderCase{
		name:     'bidi isolation off leaves nested references plain'
		input:    'm = A{ b }\nb = B{ c }\nc = C'
		message:  'm'
		bidi:     .off
		expected: 'ABC'
	},
]

@[assert_continues]
fn test_render_pattern() {
	for c in render_cases {
		resource := parse_render_resource(c.input)
		pattern := render_message_pattern(resource, c.message)
		got := render_pattern(pattern, &resource, c.args,
			data: render_locale_data(c.locale)
			bidi: c.bidi
		) or {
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
		name:    'unknown variable in a select'
		input:   'm = { $missing ->\n    [one] a\n   *[other] b\n}'
		message: 'render: unknown variable "$missing"'
	},
	RenderErrorCase{
		name:    'unsupported select selector value'
		input:   'm = { $flag ->\n    [one] a\n   *[other] b\n}'
		args:    {
			'flag': true
		}
		message: 'render: select selector must be a number or a string'
	},
	RenderErrorCase{
		name:    'reference as a select selector'
		input:   'm = { other ->\n    [one] a\n   *[other] b\n}\nother = x'
		message: 'render: select selector must be a variable or a literal'
	},
	RenderErrorCase{
		name:    'unknown function'
		input:   'm = { NOPE($count) }'
		args:    {
			'count': 1
		}
		message: 'render: unknown function "NOPE"'
	},
]

@[assert_continues]
fn test_render_pattern_reports_missing_data() {
	for c in render_error_cases {
		resource := parse_render_resource(c.input)
		pattern := render_message_pattern(resource, 'm')
		render_pattern(pattern, &resource, c.args, data: render_locale_data('en'), bidi: .on) or {
			assert err.msg() == c.message, '${c.name}: expected "${c.message}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected error "${c.message}", got a result'
	}
}

fn test_bidi_isolation_wraps_a_value_in_fsi_and_pdi() {
	resource := parse_render_resource('m = { $x }')
	pattern := render_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		'x': 'y'
	}, data: none, bidi: .on) or {
		assert false, 'bidi isolation: ${err.msg()}'
		return
	}
	assert got == '\u2068y\u2069', 'bidi isolation: expected U+2068 y U+2069, got "${got}"'
}

fn test_bidi_isolation_is_off_by_default() {
	r := Renderer{
		budget: &RenderBudget{}
	}
	assert r.bidi == .off, 'bidi isolation: expected the zero value to be .off, got ${r.bidi}'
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
	}, data: none, bidi: .off) or {
		assert false, 'number argument: ${err.msg()}'
		return
	}
	assert got == '1.50', 'number argument: expected "1.50", got "${got}"'
}

fn test_render_argument_rounding_to_zero_drops_the_sign() {
	resource := parse_render_resource('m = { $n }')
	pattern := render_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		'n': Value(num(-0.0001))
	}, data: none, bidi: .off) or {
		assert false, 'negative zero: ${err.msg()}'
		return
	}
	assert got == '0', 'negative zero: expected "0", got "${got}"'
}

fn test_render_time_argument_uses_the_medium_datetime() {
	t := time.unix(1700000000)
	resource := parse_render_resource('m = { $t }')
	pattern := render_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		't': Value(t)
	}, data: none, bidi: .off) or {
		assert false, 'time argument: ${err.msg()}'
		return
	}
	assert got == '2023 Nov 14, 22:13:20', 'time argument: expected the root medium date and time, got "${got}"'
}

// render_locale_data returns the locale data for a render case, or none when
// the case names no locale.
fn render_locale_data(tag string) ?&LocaleData {
	return match tag {
		'en' {
			&LocaleData{
				tag:         'en'
				plural_rule: testfix.plural_en
				number:      NumberFormat{
					group_sep:   ','
					decimal_sep: '.'
					decimal:     '#,##0.###'
				}
				currencies:  {
					'RUB': CurrencyInfo{
						symbol:          '\u20bd'
						fraction_digits: 2
						spacing:         true
					}
				}
			}
		}
		'ru' {
			&LocaleData{
				tag:         'ru'
				plural_rule: testfix.plural_ru
				number:      NumberFormat{
					group_sep:   '\u00a0'
					decimal_sep: ','
					decimal:     '#,##0.###'
				}
			}
		}
		else { none }
	}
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

fn test_render_long_pattern_keeps_every_part() {
	mut source := 'm ='
	for _ in 0 .. 100 {
		source += ' word{ $n }'
	}
	resource := parse_render_resource(source)
	pattern := render_message_pattern(resource, 'm')
	got := render_pattern(pattern, &resource, {
		'n': 1
	}, bidi: .on) or {
		assert false, 'render: ${err.msg()}'
		return
	}
	assert got.count('word') == 100
	assert got.count(fsi) == 100
}
