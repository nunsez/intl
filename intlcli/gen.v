module intlcli

import os
import parser

// v_keywords are the V keywords a Fluent name can collide with: a generated
// method, field or package name that matches one gets a trailing underscore.
const v_keywords = [
	'as',
	'asm',
	'assert',
	'atomic',
	'break',
	'const',
	'continue',
	'defer',
	'else',
	'enum',
	'false',
	'fn',
	'for',
	'go',
	'goto',
	'if',
	'import',
	'in',
	'interface',
	'is',
	'isreftype',
	'lock',
	'match',
	'module',
	'mut',
	'none',
	'or',
	'pub',
	'return',
	'rlock',
	'select',
	'shared',
	'sizeof',
	'spawn',
	'static',
	'struct',
	'true',
	'type',
	'typeof',
	'union',
	'unsafe',
	'volatile',
]

// ArgumentKind is the V type the generator infers for one message argument.
// value is the zero value: the argument is not used in a way that pins a type,
// so it stays the dynamic intl.Value.
enum ArgumentKind {
	value
	number
	integer
	text
}

// type_name returns the V type of the inferred kind.
fn (k ArgumentKind) type_name() string {
	return match k {
		.value { 'intl.Value' }
		.number { 'intl.Number' }
		.integer { 'int' }
		.text { 'string' }
	}
}

// Argument is one generated parameter: the Fluent argument name, the V field it
// becomes and the inferred type.
struct Argument {
	key   string
	field string
	kind  ArgumentKind
}

// ArgumentSet collects the uses of the arguments of one message in first-use
// order, so the generated struct reads like the message it renders.
struct ArgumentSet {
mut:
	order []string
	kinds map[string]ArgumentKind
}

// add records one use of an argument and merges it with the previous ones.
fn (mut s ArgumentSet) add(name string, kind ArgumentKind) ! {
	if name !in s.kinds {
		s.order << name
		s.kinds[name] = kind
		return
	}
	s.kinds[name] = merge_kinds(name, s.kinds[name], kind)!
}

// to_arguments materializes the collected uses in first-use order.
fn (s &ArgumentSet) to_arguments() []Argument {
	mut list := []Argument{}
	for name in s.order {
		list << Argument{
			key:   name
			field: v_identifier(name)
			kind:  s.kinds[name]
		}
	}
	return list
}

// merge_kinds combines two uses of one argument. A use that pins no type yields
// to a specific one, and a number formatted by NUMBER is still a valid selector,
// so only a numeric and a string use are incompatible.
fn merge_kinds(name string, first ArgumentKind, second ArgumentKind) !ArgumentKind {
	if first == .value {
		return second
	}
	if second == .value || first == second {
		return first
	}
	if (first == .number && second == .integer) || (first == .integer && second == .number) {
		return .number
	}
	return error('argument "\$${name}" is used both as a number and as a string selector')
}

// ResourceIndex finds the entries a reference can point at. Building it once
// keeps a resource with many references linear.
struct ResourceIndex {
mut:
	messages map[string]parser.Message
	terms    map[string]parser.Term
}

// index_resource maps every message and term of the resource by id.
fn index_resource(resource parser.Resource) ResourceIndex {
	mut index := ResourceIndex{
		messages: map[string]parser.Message{}
		terms:    map[string]parser.Term{}
	}
	for message in resource.messages {
		index.messages[message.id] = message
	}
	for term in resource.terms {
		index.terms[term.id] = term
	}
	return index
}

// GenReport is the result of one `intl gen` run: the number of generated
// messages and the problems that stopped or qualified the generation.
struct GenReport {
mut:
	messages int
	findings []Finding
	warnings []Finding
}

// exit_code maps the report to a process exit code.
fn (r &GenReport) exit_code() int {
	if r.findings.len > 0 {
		return 1
	}
	return 0
}

// GenSource is one parsed Fluent file the generator reads. A locale directory is
// generated from every file of its reference locale, so the generator works on a
// list of sources rather than on one resource.
struct GenSource {
	path     string
	text     string
	resource parser.Resource
}

// generate_file writes the typed API of the messages of source into output.
fn generate_file(source string, output string) !GenReport {
	if source == '' {
		return error('a source file is required')
	}
	if output == '' {
		return error('an output file is required (-o)')
	}
	mut report := GenReport{}
	gen_source := read_gen_source(source, mut report)!
	if report.findings.len > 0 {
		return report
	}
	return generate_sources([gen_source], output)
}

// generate_dir writes the typed API of the reference locale of a locale
// directory. The API is the reference's, because every locale renders the same
// messages and check reports the one that drifts. A reference spread over several
// files is generated from all of them.
fn generate_dir(dir string, output string, default_locale string) !GenReport {
	if output == '' {
		return error('an output file is required (-o)')
	}
	mut report := GenReport{}
	files := collect_files(dir, mut report.findings)!
	if report.findings.len > 0 {
		return report
	}
	if files.len == 0 {
		return error('no Fluent resources in "${dir}"')
	}
	mut tags := []string{}
	for file in files {
		if file.tag !in tags {
			tags << file.tag
		}
	}
	tags.sort()
	reference := reference_tag(tags, default_locale)!
	mut sources := []GenSource{}
	for file in files {
		if file.tag == reference {
			sources << read_gen_source(file.path, mut report)!
		}
	}
	if report.findings.len > 0 {
		return report
	}
	return generate_sources(sources, output)
}

// read_gen_source reads and parses one resource. A diagnostic becomes a finding,
// so a recoverable syntax error is reported instead of stopping the run.
fn read_gen_source(path string, mut report GenReport) !GenSource {
	text := os.read_file(path) or { return error('cannot read "${path}": ${err.msg()}') }
	resource, diagnostics := parser.parse(text, path, skip_cycle_check: true) or {
		return error('cannot parse "${path}": ${clean_parser_message(err.msg())}')
	}
	for diagnostic in diagnostics {
		report.findings << Finding{
			file:     diagnostic.file
			line:     diagnostic.line
			column:   diagnostic.column
			severity: .error
			code:     .syntax
			message:  diagnostic.message
		}
	}
	return GenSource{
		path:     path
		text:     text
		resource: resource
	}
}

// generate_sources writes the typed API of the messages of every source into
// output. The file is written only when the whole set can be generated, so a
// refused run never leaves a half-written package behind. References are resolved
// across the sources, because one locale may spread its entries over files; a
// reference whose target the reference locale does not define is an error.
fn generate_sources(sources []GenSource, output string) !GenReport {
	mut report := GenReport{}
	mut merged := parser.Resource{}
	for source in sources {
		merged.messages << source.resource.messages
		merged.terms << source.resource.terms
	}
	merged.build_index()
	duplicates := parser.duplicates(merged)
	if duplicates.len > 0 {
		return error('cannot generate from "${sources[0].path}": ${duplicates[0].str()}')
	}
	parser.check_reference_cycles(merged) or {
		return error('cannot generate from "${sources[0].path}": ${clean_parser_message(err.msg())}')
	}
	missing := parser.missing_references(merged)
	if missing.len > 0 {
		first := missing[0]
		kind := if first.entry.starts_with('-') { 'term' } else { 'message' }
		return error('cannot generate from "${sources[0].path}": ${kind} "${first.entry}" references "${first.target}", which is not defined in the reference locale')
	}
	index := index_resource(merged)
	mut blocks := []string{}
	mut methods := map[string]string{}
	mut structures := map[string]string{}
	for source in sources {
		for message in source.resource.messages {
			if message.value.len == 0 {
				report.warnings << Finding{
					file:     source.path
					line:     find_entry_line(source.text, message.id, false, 1)
					severity: .warning
					code:     .generation
					message:  'message "${message.id}" has no value, so it is not part of the typed API'
				}
				continue
			}
			if message.attributes.len > 0 {
				report.warnings << Finding{
					file:     source.path
					line:     find_entry_line(source.text, message.id, false, 1)
					severity: .warning
					code:     .generation
					message:  'message "${message.id}" has attributes, only its value is part of the typed API'
				}
			}
			method := v_identifier(message.id)
			if method in methods {
				report.findings << Finding{
					file:     source.path
					line:     find_entry_line(source.text, message.id, false, 1)
					severity: .error
					code:     .generation
					message:  'messages "${methods[method]}" and "${message.id}" both generate the method "${method}"'
				}
				continue
			}
			methods[method] = message.id
			structure := struct_name(message.id)
			if previous := structures[structure] {
				report.findings << Finding{
					file:     source.path
					line:     find_entry_line(source.text, message.id, false, 1)
					severity: .error
					code:     .generation
					message:  'messages "${previous}" and "${message.id}" both generate the struct "${structure}"'
				}
				continue
			}
			structures[structure] = message.id
			params := infer_arguments(message, index) or {
				report.findings << Finding{
					file:     source.path
					line:     find_entry_line(source.text, message.id, false, 1)
					severity: .error
					code:     .generation
					message:  'message "${message.id}": ${err.msg()}'
				}
				continue
			}
			if collision := colliding_fields(params) {
				report.findings << Finding{
					file:     source.path
					line:     find_entry_line(source.text, message.id, false, 1)
					severity: .error
					code:     .generation
					message:  'message "${message.id}": arguments "${collision.first}" and "${collision.second}" both generate the field "${collision.field}"'
				}
				continue
			}
			blocks << render_message(message, method, params)
		}
	}
	if report.findings.len > 0 {
		return report
	}
	package := package_name(output)!
	if package == 'intl' {
		return error('output cannot be in the intl module: "${output}" would declare "module intl" and import itself')
	}
	write_generated(output, render_file(package, blocks))!
	report.messages = blocks.len
	return report
}

// FieldCollision is two Fluent argument names that map to one V field.
struct FieldCollision {
	first  string
	second string
	field  string
}

// colliding_fields returns the first pair of arguments that map to one V field,
// or none when every field is distinct.
fn colliding_fields(arguments []Argument) ?FieldCollision {
	mut seen := map[string]string{}
	for argument in arguments {
		if argument.field in seen {
			return FieldCollision{
				first:  seen[argument.field]
				second: argument.key
				field:  argument.field
			}
		}
		seen[argument.field] = argument.key
	}
	return none
}

// infer_arguments collects the arguments of one message. References are
// followed, because Fluent passes the caller's arguments down to a referenced
// message, so a message that only delegates needs them too.
fn infer_arguments(message parser.Message, index ResourceIndex) ![]Argument {
	mut set := ArgumentSet{}
	mut visited := map[string]bool{}
	collect_pattern_args(message.value, index, mut visited, mut set)!
	return set.to_arguments()
}

// collect_pattern_args walks one pattern of the message being generated.
fn collect_pattern_args(pattern parser.Pattern, index ResourceIndex, mut visited map[string]bool, mut set ArgumentSet) ! {
	for part in pattern {
		if part is parser.Placeable {
			collect_expression_args(part.expr, index, mut visited, mut set)!
		}
	}
}

// collect_expression_args walks one placeable: a select pins its selector and
// walks its variants, anything else is an inline expression.
fn collect_expression_args(expr parser.Expression, index ResourceIndex, mut visited map[string]bool, mut set ArgumentSet) ! {
	if expr is parser.SelectExpression {
		match expr.selector {
			parser.VariableReference {
				set.add(expr.selector.name, select_kind(expr))!
			}
			else {
				collect_inline_args(expr.selector, index, mut visited, mut set)!
			}
		}
		for variant in expr.variants {
			collect_pattern_args(variant.value, index, mut visited, mut set)!
		}
		return
	}
	if expr is parser.InlineExpression {
		collect_inline_args(expr, index, mut visited, mut set)!
	}
}

// collect_inline_args walks an inline expression: a variable is recorded with
// the type its position pins, a call with the type of its first argument and a
// reference by descending into the entry it points at.
fn collect_inline_args(expr parser.InlineExpression, index ResourceIndex, mut visited map[string]bool, mut set ArgumentSet) ! {
	match expr {
		parser.VariableReference {
			set.add(expr.name, .value)!
		}
		parser.FunctionCall {
			for i, argument in expr.positional {
				if i == 0 && expr.callee == 'NUMBER' {
					if argument is parser.VariableReference {
						set.add(argument.name, .number)!
						continue
					}
				}
				collect_inline_args(argument, index, mut visited, mut set)!
			}
			for named in expr.named {
				collect_inline_args(named.value, index, mut visited, mut set)!
			}
		}
		parser.MessageReference {
			if target := index.messages[expr.id] {
				collect_reference_args(target.id, target.value, index, mut visited,
					mut set)!
			}
		}
		parser.TermReference {
			if target := index.terms[expr.id] {
				collect_reference_args('-${target.id}', target.value, index, mut visited,
					mut set)!
			}
		}
		else {}
	}
}

// collect_reference_args descends into a referenced entry once per message, so
// a resource with many shared references stays linear.
fn collect_reference_args(key string, value parser.Pattern, index ResourceIndex, mut visited map[string]bool, mut set ArgumentSet) ! {
	if key in visited {
		return
	}
	visited[key] = true
	collect_pattern_args(value, index, mut visited, mut set)!
}

// select_kind is the type a select pins on its argument: an int for a plural or
// numeric select, a string for a select on arbitrary keys.
fn select_kind(sel parser.SelectExpression) ArgumentKind {
	if is_plural_select(sel) {
		return .integer
	}
	for variant in sel.variants {
		if variant.key !is string {
			return .integer
		}
	}
	return .text
}

// render_file assembles the generated package: the header, the Msgs wrapper and
// one block per message.
fn render_file(package string, blocks []string) string {
	lines := [
		'// Code generated by `intl gen`. DO NOT EDIT.',
		'module ${package}',
		'',
		'import intl',
		'',
		'// Msgs is the typed API over the messages of one locale.',
		'pub struct Msgs {',
		'\tl &intl.Localizer',
		'}',
		'',
		'// new_msgs returns a typed API over one Localizer.',
		'pub fn new_msgs(l &intl.Localizer) Msgs {',
		'\treturn Msgs{',
		'\t\tl: l',
		'\t}',
		'}',
	]
	mut text := lines.join('\n')
	if blocks.len > 0 {
		text += '\n\n' + blocks.join('\n\n')
	}
	return text + '\n'
}

// render_message renders the @[params] struct and the Msgs method of one
// message. The layout is what `v fmt` keeps, so a generated file needs no
// formatting pass.
fn render_message(message parser.Message, method string, arguments []Argument) string {
	mut lines := []string{}
	if arguments.len == 0 {
		lines << '// ${method} renders the "${message.id}" message.'
		lines << 'pub fn (m Msgs) ${method}() string {'
	} else {
		lines << '// ${struct_name(message.id)} holds the arguments of the "${message.id}" message.'
		lines << '@[params]'
		lines << 'pub struct ${struct_name(message.id)} {'
		lines << 'pub:'
		width := field_width(arguments)
		for argument in arguments {
			padding := ' '.repeat(width - argument.field.len)
			lines << '\t${argument.field}${padding}${argument.kind.type_name()}'
		}
		lines << '}'
		lines << ''
		lines << '// ${method} renders the "${message.id}" message.'
		lines << 'pub fn (m Msgs) ${method}(a ${struct_name(message.id)}) string {'
	}
	lines << render_tr_call(message.id, arguments)
	lines << '}'
	return lines.join('\n')
}

// render_tr_call renders the `m.l.tr(...)` call, with the argument map on one
// line when the message takes none.
fn render_tr_call(id string, arguments []Argument) string {
	if arguments.len == 0 {
		return "\treturn m.l.tr('${id}', {})"
	}
	mut lines := ["\treturn m.l.tr('${id}', {"]
	width := key_width(arguments)
	for argument in arguments {
		key := "'${argument.key}':"
		padding := ' '.repeat(width - key.len)
		lines << '\t\t${key}${padding}a.${argument.field}'
	}
	lines << '\t})'
	return lines.join('\n')
}

// field_width returns the column the struct field types start at.
fn field_width(arguments []Argument) int {
	mut width := 0
	for argument in arguments {
		if argument.field.len > width {
			width = argument.field.len
		}
	}
	return width + 1
}

// key_width returns the column the map values start at: the quoted key, the
// colon and one space.
fn key_width(arguments []Argument) int {
	mut width := 0
	for argument in arguments {
		if argument.key.len + 4 > width {
			width = argument.key.len + 4
		}
	}
	return width
}

// v_identifier turns a Fluent name into a V identifier: a dash becomes an
// underscore, a leading uppercase rune is lowered, and a V keyword gets a
// trailing underscore so the generated code compiles.
fn v_identifier(name string) string {
	mut out := name.replace('-', '_')
	if out.len > 0 && out[0].is_capital() {
		out = out[..1].to_lower() + out[1..]
	}
	if out in v_keywords {
		out += '_'
	}
	return out
}

// struct_name returns the @[params] struct name of one message: the Fluent id
// with dashes dropped and every segment capitalized, plus the Args suffix.
// Underscores are kept, so `a_1` and `a1` stay apart.
fn struct_name(id string) string {
	mut out := ''
	for part in id.split('-') {
		if part.len == 0 {
			continue
		}
		out += part[..1].to_upper() + part[1..]
	}
	return out + 'Args'
}

// package_name picks the V package of the generated file: the module its
// siblings declare, else the output directory name, else `main`.
fn package_name(output string) !string {
	dir := os.dir(output)
	mut names := []string{}
	if os.is_dir(dir) {
		mut entries := os.ls(dir) or { return error('cannot list "${dir}": ${err.msg()}') }
		entries.sort()
		for entry in entries {
			if !entry.ends_with('.v') || entry == os.file_name(output) {
				continue
			}
			path := os.join_path(dir, entry)
			if os.is_dir(path) {
				continue
			}
			text := os.read_file(path) or { continue }
			if name := module_declaration(text) {
				if name !in names {
					names << name
				}
			}
		}
	}
	if names.len == 1 {
		return names[0]
	}
	if names.len > 1 {
		names.sort()
		return error('"${dir}" declares more than one module: ${names.join(', ')}')
	}
	base := os.base(dir)
	if is_v_identifier(base) {
		return base
	}
	return 'main'
}

// module_declaration returns the module name a V source declares, or none when
// the first statement is not a module clause.
fn module_declaration(text string) ?string {
	for line in text.split_into_lines() {
		trimmed := line.trim_space()
		if trimmed == '' || trimmed.starts_with('//') || trimmed.starts_with('/*') {
			continue
		}
		if trimmed.starts_with('module ') {
			name := trimmed[7..].trim_space()
			return if is_v_identifier(name) { name } else { none }
		}
		return none
	}
	return none
}

// is_v_identifier reports whether name is a V package name.
fn is_v_identifier(name string) bool {
	if name == '' || name in v_keywords {
		return false
	}
	for i, c in name {
		if c == `_` || (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) {
			continue
		}
		if i > 0 && c >= `0` && c <= `9` {
			continue
		}
		return false
	}
	return true
}

// write_generated writes the generated source, creating its directory.
fn write_generated(path string, text string) ! {
	dir := os.dir(path)
	if dir != '' && !os.is_dir(dir) {
		os.mkdir_all(dir) or { return error('cannot create "${dir}": ${err.msg()}') }
	}
	os.write_file(path, text) or { return error('cannot write "${path}": ${err.msg()}') }
}
