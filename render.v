module intl

import encoding.utf8
import intl.datefields
import number
import parser
import strings
import time

// fsi and pdi are the Unicode first-strong isolate and pop directional isolate.
const fsi = '\u2068'
const pdi = '\u2069'

// part_reserve is the byte reservation per pattern part. Scanning the parts for
// their literal size measured slower than the regrowth it avoids, so the estimate
// uses the part count only.
const part_reserve = 16

// default_max_output_bytes bounds one rendered message. A message that expands
// past it is a render error, not a reason to allocate without limit.
const default_max_output_bytes = 4 * 1024 * 1024

// default_max_expansions bounds the number of message and term references one
// render may follow. The output budget is the primary guard; this one stops a
// chain that expands into many tiny references.
const default_max_expansions = 100_000

// number_function and datetime_function are the built-in formatting function
// names; the other names are looked up in the bundle's custom functions.
const number_function = 'NUMBER'
const datetime_function = 'DATETIME'

// BidiIsolation decides whether a rendered placeable value is wrapped in
// isolate marks. Isolation is off by default, so the output is plain text; .on
// keeps an RTL value's direction inside a text of the other direction.
pub enum BidiIsolation {
	off
	on
}

// render_error builds a classified render error, so a caller can tell a failed
// render from a data or locale problem without matching the message text.
fn render_error(message string) IntlError {
	return IntlError{
		kind:    .render
		message: message
	}
}

// Renderer renders parsed patterns against one argument set. It keeps a shallow
// copy of the resource, so a reference is an indexed lookup and the renderer
// does not borrow the caller's resource.
struct Renderer {
	resource         parser.Resource
	args             map[string]Value
	formatter        Formatter
	functions        map[string]FormatFunction
	bidi             BidiIsolation
	max_output_bytes int
	max_expansions   int
mut:
	budget &RenderBudget
}

// RenderBudget is the mutable part of one render. Nested references share it,
// so the expansion limit covers the whole message rather than each pattern.
struct RenderBudget {
mut:
	expansions int
}

// RenderConfig carries what a render needs besides its arguments: the locale
// data of the rendered locale, its parsed patterns, the bundle's custom
// functions and the isolation mode. The zero value renders without data or
// custom functions and with isolation off.
@[params]
struct RenderConfig {
	data             ?&LocaleData
	formats          ?&LocaleFormats
	functions        map[string]FormatFunction
	bidi             BidiIsolation
	max_output_bytes int
	max_expansions   int
}

// render_pattern renders a parsed pattern with the given arguments, resolving
// message and term references in resource. A missing argument or reference is
// returned as an error, so the caller decides how to degrade. config.data is
// the rendered locale's data: without it a numeric select has no plural rule
// and formatting falls back to the root locale. config.formats is the parsed
// form of that data, so a placeable formats without re-parsing; a caller that
// passes only config.data gets it parsed for the call. config.functions holds
// the custom functions a placeable may call, and config.bidi decides whether
// placeable values are wrapped in isolate marks.
fn render_pattern(pattern parser.Pattern, resource &parser.Resource, args map[string]Value, config RenderConfig) !string {
	max_output_bytes := if config.max_output_bytes > 0 {
		config.max_output_bytes
	} else {
		default_max_output_bytes
	}
	max_expansions := if config.max_expansions > 0 {
		config.max_expansions
	} else {
		default_max_expansions
	}
	mut budget := RenderBudget{}
	r := Renderer{
		resource:         *resource
		args:             args
		formatter:        Formatter{
			formats: config.formats or { build_locale_formats(config.data) }
		}
		functions:        config.functions
		bidi:             config.bidi
		max_output_bytes: max_output_bytes
		max_expansions:   max_expansions
		budget:           &budget
	}
	return r.render(pattern)
}

// render renders one pattern into a fresh string. The builder is shared by all
// nested patterns, so the output budget covers the whole message.
fn (r &Renderer) render(pattern parser.Pattern) !string {
	mut out := strings.new_builder(pattern.len * part_reserve)
	r.render_into(pattern, mut out)!
	return out.str()
}

// render_into appends every part of a pattern to out.
fn (r &Renderer) render_into(pattern parser.Pattern, mut out strings.Builder) ! {
	for part in pattern {
		match part {
			string {
				r.write(mut out, part)!
			}
			parser.Placeable {
				r.render_expression_into(part.expr, mut out)!
			}
		}
	}
}

// write appends value if the output budget allows it. Checking before the write
// keeps a single oversized value from being allocated first.
fn (r &Renderer) write(mut out strings.Builder, value string) ! {
	if out.len + value.len > r.max_output_bytes {
		return render_error('render: output exceeds ${r.max_output_bytes} bytes')
	}
	out.write_string(value)
}

// expand counts one followed reference and rejects a render that follows more
// than the configured number of them.
fn (r &Renderer) expand() ! {
	r.budget.expand(r.max_expansions)!
}

// expand counts one reference against the limit.
fn (mut b RenderBudget) expand(max int) ! {
	b.expansions++
	if b.expansions > max {
		return render_error('render: more than ${max} references')
	}
}

// render_expression_into dispatches between an inline expression and a select.
// Only an inline expression resolves to a value, so only it is isolated: a
// select renders the pattern of one variant, whose own placeables are isolated
// one by one.
fn (r &Renderer) render_expression_into(expr parser.Expression, mut out strings.Builder) ! {
	match expr {
		parser.InlineExpression {
			if r.bidi == .on {
				r.write(mut out, fsi)!
			}
			r.render_inline_into(expr, mut out)!
			if r.bidi == .on {
				r.write(mut out, pdi)!
			}
		}
		parser.SelectExpression {
			r.render_select_into(expr, mut out)!
		}
	}
}

// render_select_into picks one variant of a select: an exact key wins over the
// plural category, and the default variant catches the rest. A string selector
// has no category, so it only tries exact keys. The locale is only consulted
// for the category step.
fn (r &Renderer) render_select_into(sel parser.SelectExpression, mut out strings.Builder) ! {
	value := r.selector_value(sel.selector)!
	if value is string {
		return r.render_string_select_into(sel, value, mut out)
	}
	n := selector_number(value) or {
		return render_error('render: select selector must be a number or a string')
	}
	for variant in sel.variants {
		if key := variant_number_key(variant.key) {
			if key.value == n.value {
				return r.render_into(variant.value, mut out)
			}
		}
	}
	if category := r.plural_category(n) {
		name := category.str()
		for variant in sel.variants {
			key := variant.key
			match key {
				string {
					if key == name {
						return r.render_into(variant.value, mut out)
					}
				}
				else {}
			}
		}
	}
	return r.render_default_into(sel, mut out)
}

// render_string_select_into picks the variant whose key equals the string value.
// Keys are compared as text, so `[1]` never matches the string '1'.
fn (r &Renderer) render_string_select_into(sel parser.SelectExpression, value string, mut out strings.Builder) ! {
	for variant in sel.variants {
		key := variant.key
		match key {
			string {
				if key == value {
					return r.render_into(variant.value, mut out)
				}
			}
			else {}
		}
	}
	return r.render_default_into(sel, mut out)
}

// render_default_into renders the default variant of a select.
fn (r &Renderer) render_default_into(sel parser.SelectExpression, mut out strings.Builder) ! {
	for variant in sel.variants {
		if variant.default {
			return r.render_into(variant.value, mut out)
		}
	}
	return render_error('render: select has no default variant')
}

// selector_value resolves a select selector to an argument value. Only a
// variable or a literal is supported: a reference or a call would have to be
// rendered before it could be compared.
fn (r &Renderer) selector_value(expr parser.InlineExpression) !Value {
	match expr {
		number.Number {
			return expr
		}
		string {
			return expr
		}
		parser.VariableReference {
			return r.args[expr.name] or {
				return render_error('render: unknown variable "\$${expr.name}"')
			}
		}
		else {
			return render_error('render: select selector must be a variable or a literal')
		}
	}
}

// plural_category returns the cardinal category of n in the rendered locale.
// Without locale data there is no rule, so the category step is skipped and a
// select degrades to exact match plus the default variant.
fn (r &Renderer) plural_category(n Number) ?PluralCategory {
	data := r.formatter.locale_data() or { return none }
	return data.plural_rule(n, .cardinal)
}

// selector_number converts a numeric argument to the Number the plural rule
// reads. The scale is kept: it decides the operands, so '1.0' stays `other`.
fn selector_number(value Value) ?Number {
	match value {
		int {
			return num(value) or { return none }
		}
		f64 {
			return num(value) or { return none }
		}
		Number {
			return value
		}
		else {
			return none
		}
	}
}

// variant_number_key returns the key of a numeric variant. Exact matching
// compares the value only, so `[1]` matches both 1 and 1.0.
fn variant_number_key(key parser.VariantKey) ?Number {
	match key {
		number.Number {
			return key
		}
		string {
			return none
		}
	}
}

// render_inline renders one placeable body into a fresh string. It is the
// value-shaped form used for function arguments; a pattern renders through
// render_inline_into so the output budget is shared.
fn (r &Renderer) render_inline(expr parser.InlineExpression) !string {
	mut out := strings.new_builder(part_reserve)
	r.render_inline_into(expr, mut out)!
	return out.str()
}

// render_inline_into renders one placeable body: a literal, an argument, a
// reference or a function call. A reference is rendered recursively with the
// same arguments and the same output builder.
fn (r &Renderer) render_inline_into(expr parser.InlineExpression, mut out strings.Builder) ! {
	match expr {
		string {
			r.write(mut out, expr)!
		}
		number.Number {
			r.write(mut out, r.formatter.format_number_options(expr.value, NumberOptions{
				scale: expr.scale
			}))!
		}
		parser.VariableReference {
			value := r.args[expr.name] or {
				return render_error('render: unknown variable "\$${expr.name}"')
			}
			r.write(mut out, r.render_argument_value(value))!
		}
		parser.MessageReference {
			message := r.resource.message(expr.id) or {
				return render_error('render: unknown message "${expr.id}"')
			}
			r.expand()!
			r.render_into(message.value, mut out)!
		}
		parser.TermReference {
			term := r.resource.term(expr.id) or {
				return render_error('render: unknown term "-${expr.id}"')
			}
			r.expand()!
			r.render_into(term.value, mut out)!
		}
		parser.FunctionCall {
			r.write(mut out, r.render_call(expr)!)!
		}
	}
}

// render_call dispatches a function call: the built-in NUMBER and DATETIME use
// the locale formatters, any other name is looked up in the custom functions.
// A call has no default, so an unknown name is an error.
fn (r &Renderer) render_call(call parser.FunctionCall) !string {
	if call.callee == number_function {
		return r.render_number_call(call)
	}
	if call.callee == datetime_function {
		return r.render_datetime_call(call)
	}
	function := r.functions[call.callee] or {
		return render_error('render: unknown function "${call.callee}"')
	}
	args := r.call_args(call)!
	// A failing function is a render error like any other, whatever error type
	// the registered function returned.
	rendered := function(args) or { return render_error(err.msg()) }
	return strip_bidi_controls(rendered)
}

// render_number_call formats NUMBER's single positional argument with the
// locale's number patterns. style picks decimal, currency or percent; currency
// also needs the currency code; the fraction digit options override the
// pattern's range.
fn (r &Renderer) render_number_call(call parser.FunctionCall) !string {
	// With no options, an int stays an int: the f64 path would round a value
	// above 2^53 and print different digits than a bare placeable.
	if call.named.len == 0 {
		if value := r.integer_argument(call) {
			return r.formatter.format_int(value)
		}
	}
	x, scale := r.number_argument(call)!
	mut opts := NumberOptions{
		scale: scale
	}
	for arg in call.named {
		match arg.name {
			'style' {
				opts.style = named_number_style(arg)!
			}
			'currency' {
				opts.currency = named_string(arg)!
			}
			'minimumFractionDigits' {
				opts.min_fd = named_digit_count(arg)!
			}
			'maximumFractionDigits' {
				opts.max_fd = named_digit_count(arg)!
			}
			'useGrouping' {
				opts.grouping = named_use_grouping(arg)!
			}
			'minimumSignificantDigits' {
				opts.min_sig = named_digit_count(arg)!
			}
			'maximumSignificantDigits' {
				opts.max_sig = named_digit_count(arg)!
			}
			'signDisplay' {
				opts.sign_display = named_sign_display(arg)!
			}
			'currencyDisplay' {
				opts.currency_display = named_currency_display(arg)!
			}
			'notation' {
				opts.notation = named_notation(arg)!
			}
			'compactDisplay' {
				opts.compact_style = named_compact_style(arg)!
			}
			else {
				return render_error('render: unknown NUMBER option "${arg.name}"')
			}
		}
	}
	if opts.style == .currency && opts.currency == '' {
		return render_error('render: NUMBER(style: "currency") needs a "currency" option')
	}
	return r.formatter.format_number_options(x, opts)
}

// render_datetime_call formats DATETIME's single positional argument. Field
// options select individual date and time parts; otherwise a style prints the
// date, the time, or both, and no option prints the medium date and time.
fn (r &Renderer) render_datetime_call(call parser.FunctionCall) !string {
	t := r.datetime_argument(call)!
	mut date_style := DateStyle.medium
	mut time_style := DateStyle.medium
	mut has_date := false
	mut has_time := false
	mut opts := datefields.Options{}
	mut has_fields := false
	for arg in call.named {
		match arg.name {
			'dateStyle' {
				date_style = named_date_style(arg)!
				has_date = true
			}
			'timeStyle' {
				time_style = named_date_style(arg)!
				has_time = true
			}
			'year' {
				opts.year = named_numeric_width(arg)!
				has_fields = true
			}
			'month' {
				opts.month = named_month_width(arg)!
				has_fields = true
			}
			'day' {
				opts.day = named_numeric_width(arg)!
				has_fields = true
			}
			'weekday' {
				opts.weekday = named_weekday_width(arg)!
				has_fields = true
			}
			'hour' {
				opts.hour = named_numeric_width(arg)!
				has_fields = true
			}
			'minute' {
				opts.minute = named_numeric_width(arg)!
				has_fields = true
			}
			'second' {
				opts.second = named_numeric_width(arg)!
				has_fields = true
			}
			else {
				return render_error('render: unknown DATETIME option "${arg.name}"')
			}
		}
	}
	if has_fields {
		return datefields.format(t, opts, r.formatter.date_data())
	}
	if has_time && !has_date {
		return r.formatter.time(t, time_style)
	}
	if has_date && !has_time {
		return r.formatter.date(t, date_style)
	}
	return r.formatter.datetime_styles(t, date_style, time_style)
}

// integer_argument resolves NUMBER's single positional argument when it is an
// int variable, so the exact integer path can be used. Any other expression
// returns none and the f64 path reports the error; the lookup is direct so a
// custom function in the argument is not evaluated twice.
fn (r &Renderer) integer_argument(call parser.FunctionCall) ?i64 {
	if call.positional.len != 1 {
		return none
	}
	expr := call.positional[0]
	if expr is parser.VariableReference {
		value := r.args[expr.name] or { return none }
		if value is int {
			return i64(value)
		}
	}
	return none
}

// number_argument resolves NUMBER's positional argument and its visible scale.
// Only a number is accepted, and the scale is -1 for an int or an f64, which
// have no visible fraction digits.
fn (r &Renderer) number_argument(call parser.FunctionCall) !(f64, int) {
	if call.positional.len != 1 {
		return render_error('render: NUMBER takes exactly one positional argument')
	}
	value := r.argument_value(call.positional[0])!
	match value {
		int {
			return f64(value), -1
		}
		f64 {
			return value, -1
		}
		Number {
			return value.value, value.scale
		}
		else {
			return render_error('render: NUMBER expects a number, got ${value.type_name()}')
		}
	}
}

// datetime_argument resolves DATETIME's positional argument, which must be a
// time.
fn (r &Renderer) datetime_argument(call parser.FunctionCall) !time.Time {
	if call.positional.len != 1 {
		return render_error('render: DATETIME takes exactly one positional argument')
	}
	value := r.argument_value(call.positional[0])!
	match value {
		time.Time {
			return value
		}
		else {
			return render_error('render: DATETIME expects a time, got ${value.type_name()}')
		}
	}
}

// call_args builds the FormatArgs of a custom function call: positional
// arguments in call order and named ones keyed by name.
fn (r &Renderer) call_args(call parser.FunctionCall) !FormatArgs {
	mut positional := []Value{cap: call.positional.len}
	for expr in call.positional {
		positional << r.argument_value(expr)!
	}
	mut named := map[string]Value{}
	for arg in call.named {
		named[arg.name] = r.argument_value(arg.value)!
	}
	return FormatArgs{
		positional: positional
		named:      named
	}
}

// argument_value resolves one inline expression to an argument value. A
// variable keeps its dynamic type, so a custom function receives an int as an
// int; a literal, a reference or a nested call becomes text.
fn (r &Renderer) argument_value(expr parser.InlineExpression) !Value {
	match expr {
		string {
			return expr
		}
		number.Number {
			return expr
		}
		parser.VariableReference {
			return r.args[expr.name] or {
				return render_error('render: unknown variable "\$${expr.name}"')
			}
		}
		else {
			return r.render_inline(expr)!
		}
	}
}

// named_string returns the string literal of a named function argument.
fn named_string(arg parser.NamedArgument) !string {
	match arg.value {
		string {
			return arg.value
		}
		else {
			return render_error('render: option "${arg.name}" must be a string literal')
		}
	}
}

// named_use_grouping returns the useGrouping option of NUMBER as a boolean.
// The AST has no boolean literal, so Fluent's 0 and 1 are the only values.
fn named_use_grouping(arg parser.NamedArgument) !bool {
	match arg.value {
		number.Number {
			if arg.value.value == 0 {
				return false
			}
			if arg.value.value == 1 {
				return true
			}
			return render_error('render: option "useGrouping" must be 0 or 1')
		}
		else {
			return render_error('render: option "useGrouping" must be 0 or 1')
		}
	}
}

// named_digit_count returns a non-negative whole digit count. The formatter
// clamps the range, so only a negative or a fractional literal is rejected.
fn named_digit_count(arg parser.NamedArgument) !int {
	match arg.value {
		number.Number {
			value := arg.value.value
			if value < 0 || f64(int(value)) != value {
				return render_error('render: option "${arg.name}" must be a non-negative integer')
			}
			return int(value)
		}
		else {
			return render_error('render: option "${arg.name}" must be a number literal')
		}
	}
}

// named_number_style returns the style option of NUMBER.
fn named_number_style(arg parser.NamedArgument) !NumberStyle {
	style := named_string(arg)!
	match style {
		'decimal' {
			return .decimal
		}
		'currency' {
			return .currency
		}
		'percent' {
			return .percent
		}
		else {
			return render_error('render: unknown NUMBER style "${style}"')
		}
	}
}

// named_sign_display returns a signDisplay option.
fn named_sign_display(arg parser.NamedArgument) !SignDisplay {
	value := named_string(arg)!
	match value {
		'auto' { return .auto }
		'never' { return .never }
		'always' { return .always }
		'exceptZero' { return .except_zero }
		else { return render_error('render: unknown signDisplay "${value}"') }
	}
}

// named_currency_display returns a currencyDisplay option. Only the symbol and
// the ISO code are supported; the name and narrow symbol need CLDR display data.
fn named_currency_display(arg parser.NamedArgument) !CurrencyDisplay {
	value := named_string(arg)!
	match value {
		'symbol' { return .symbol }
		'code' { return .code }
		else { return render_error('render: unknown currencyDisplay "${value}"') }
	}
}

// named_notation returns a notation option.
fn named_notation(arg parser.NamedArgument) !Notation {
	value := named_string(arg)!
	match value {
		'standard' { return .standard }
		'compact' { return .compact }
		else { return render_error('render: unknown notation "${value}"') }
	}
}

// named_compact_style returns a compactDisplay option.
fn named_compact_style(arg parser.NamedArgument) !CompactStyle {
	value := named_string(arg)!
	match value {
		'short' { return .short }
		'long' { return .long }
		else { return render_error('render: unknown compactDisplay "${value}"') }
	}
}

// named_numeric_width returns a named numeric date or time field width.
fn named_numeric_width(arg parser.NamedArgument) !datefields.NumericWidth {
	return match named_string(arg)! {
		'numeric' { .numeric }
		'2-digit' { .two_digit }
		else { render_error('render: unknown ${arg.name} "${named_string(arg)!}"') }
	}
}

// named_month_width returns a named month width.
fn named_month_width(arg parser.NamedArgument) !datefields.MonthWidth {
	return match named_string(arg)! {
		'numeric' { .numeric }
		'2-digit' { .two_digit }
		'long' { .long }
		'short' { .short }
		'narrow' { .narrow }
		else { render_error('render: unknown ${arg.name} "${named_string(arg)!}"') }
	}
}

// named_weekday_width returns a named weekday width.
fn named_weekday_width(arg parser.NamedArgument) !datefields.WeekdayWidth {
	return match named_string(arg)! {
		'long' { .long }
		'short' { .short }
		'narrow' { .narrow }
		else { render_error('render: unknown ${arg.name} "${named_string(arg)!}"') }
	}
}

// named_date_style returns a dateStyle or timeStyle option.
fn named_date_style(arg parser.NamedArgument) !DateStyle {
	style := named_string(arg)!
	match style {
		'short' {
			return .short
		}
		'medium' {
			return .medium
		}
		'long' {
			return .long
		}
		'full' {
			return .full
		}
		else {
			return render_error('render: unknown ${arg.name} "${style}"')
		}
	}
}

// render_argument_value renders an argument value with the locale formatters
// and strips the bidi controls it could use to reorder the surrounding text or
// close its own isolate. Stripping is unconditional: the controls are invisible
// formatting characters, not part of a normal RTL value.
fn (r &Renderer) render_argument_value(value Value) string {
	return strip_bidi_controls(r.render_value(value))
}

// is_bidi_control reports whether a rune can reorder the text around it or
// close an isolate: the marks U+061C, U+200E and U+200F, the embeddings and
// overrides U+202A..U+202E and the isolates U+2066..U+2069.
fn is_bidi_control(r rune) bool {
	return r == 0x061C || r == 0x200E || r == 0x200F || (r >= 0x202A && r <= 0x202E)
		|| (r >= 0x2066 && r <= 0x2069)
}

// strip_bidi_controls removes the bidi controls from an untrusted value. A
// value can carry its own PDI and close the isolate that wraps it, or reorder
// the text around it when isolation is off.
fn strip_bidi_controls(value string) string {
	// Every bidi control is non-ASCII, so an ASCII byte needs no decoding and a
	// plain value returns without an allocation.
	mut out := strings.Builder{}
	mut start := 0
	mut i := 0
	mut stripped := false
	for i < value.len {
		if value[i] < 0x80 {
			i++
			continue
		}
		r, size := utf8.decode_rune_at(value, i)
		if is_bidi_control(r) {
			out.write_string(value[start..i])
			i += size
			start = i
			stripped = true
			continue
		}
		i += size
	}
	if !stripped {
		return value
	}
	out.write_string(value[start..])
	return out.str()
}

// render_value renders an argument value with the locale formatters: a number
// with the decimal pattern, a time with the medium date and time, money with the
// currency pattern. A string and a bool have no locale form and are text.
fn (r &Renderer) render_value(value Value) string {
	return match value {
		bool { value.str() }
		f64 { r.formatter.format_number_options(value, NumberOptions{}) }
		int { r.formatter.format_int(value) }
		string { value }
		time.Time { r.formatter.datetime(value, .medium) }
		Number {
			r.formatter.format_number_options(value.value, NumberOptions{
				scale: value.scale
			})
		}
		Money {
			r.formatter.format_money(value)
		}
	}
}
