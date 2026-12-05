module vsrc

import encoding.utf8
import os
import strings

// literal renders s as a V string literal. v fmt prefers the quote that needs
// no escaping, so a string with an apostrophe uses double quotes. Control
// characters, non-ASCII spaces and `${` sequences are escaped so the generated
// source stays printable and cannot interpolate.
pub fn literal(s string) string {
	quote := if s.contains("'") && !s.contains('"') { `"` } else { `'` }
	mut out := strings.Builder{}
	out.write_u8(quote)
	runes := s.runes()
	for i, r in runes {
		if r == quote {
			out.write_u8(`\\`)
			out.write_rune(r)
			continue
		}
		if r == `$` && i + 1 < runes.len && runes[i + 1] == `{` {
			out.write_string('\\$')
			continue
		}
		match r {
			`\\` { out.write_string('\\\\') }
			`\n` { out.write_string('\\n') }
			`\r` { out.write_string('\\r') }
			`\t` { out.write_string('\\t') }
			else {
				if r < 0x20 || r == 0x7f || (r > 0x7f && utf8.is_space(r)) {
					out.write_string(escaped_rune(r))
				} else {
					out.write_rune(r)
				}
			}
		}
	}
	out.write_u8(quote)
	return out.str()
}

// escaped_rune renders r as a V unicode escape.
fn escaped_rune(r rune) string {
	if r > 0xFFFF {
		return '\\U${r:08x}'
	}
	return '\\u${r:04x}'
}

// max_len returns the byte length of the longest value, or zero for an empty
// slice. It sets the value column of an aligned struct or map literal.
pub fn max_len(values []string) int {
	mut width := 0
	for value in values {
		if value.len > width {
			width = value.len
		}
	}
	return width
}

// v_keywords are the V keywords an identifier can collide with: a generated
// method, field or package name that matches one gets a trailing underscore.
pub const v_keywords = [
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

// identifier turns a Fluent name into a V identifier: a dash becomes an
// underscore, a leading uppercase rune is lowered, and a V keyword gets a
// trailing underscore so the generated code compiles.
pub fn identifier(name string) string {
	mut out := name.replace('-', '_')
	if out.len > 0 && out[0].is_capital() {
		out = out[..1].to_lower() + out[1..]
	}
	if out in v_keywords {
		out += '_'
	}
	return out
}

// package_name picks the V package of the generated file: the module its
// siblings declare, else the output directory name, else `main`.
pub fn package_name(output string) !string {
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
	if is_identifier(base) {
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
			return if is_identifier(name) { name } else { none }
		}
		return none
	}
	return none
}

// is_identifier reports whether name is a V package name.
fn is_identifier(name string) bool {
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
