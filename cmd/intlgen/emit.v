module main

import encoding.utf8
import strings

// generated_locales are the locales the module ships generated data for; the
// list is sorted so that the file order is stable.
const generated_locales = ['en', 'ru']

// small_range is the widest value range emitted as an `in [...]` list. Wider
// ranges become bounds checks, so a rule with a 19001-value range stays
// readable instead of becoming a list of 19001 elements.
const small_range = 10

// max_generated_line is the longest line the emitter may produce. v fmt rewrites
// longer constructs in ways the emitter cannot predict, and the fmt gate would
// then fail on generated code, so an overlong line is a generator error.
const max_generated_line = 100

// GeneratedFile is one generated source file and its exact content.
struct GeneratedFile {
	path    string
	content string
}

// generated returns every file the generator owns, in a stable order.
fn generated(version string, locales []LocaleRules, numbers []NumberData) ![]GeneratedFile {
	mut number_data := map[string]NumberData{}
	for data in numbers {
		if data.tag in number_data {
			return error('duplicate number data for "${data.tag}"')
		}
		number_data[data.tag] = data
	}
	mut files := []GeneratedFile{cap: locales.len + 1}
	files << GeneratedFile{
		path:    'cldr/version.v'
		content: render_version(version)
	}
	for locale in locales {
		data := number_data[locale.tag] or {
			return error('no number data for "${locale.tag}"')
		}
		files << GeneratedFile{
			path:    'cldr/gen_${locale.tag}.v'
			content: render_locale_file(version, locale, data)
		}
	}
	for file in files {
		check_generated_width(file)!
	}
	return files
}

// check_generated_width fails on a line longer than max_generated_line.
fn check_generated_width(file GeneratedFile) ! {
	for line in file.content.split_into_lines() {
		if line.len > max_generated_line {
			return error('${file.path}: generated line is ${line.len} characters, max ${max_generated_line}: ${line.trim_space()}')
		}
	}
}

// render_version returns the source of `cldr/version.v`.
fn render_version(version string) string {
	return [
		generated_header(version)
		'module cldr'
		''
		'// cldr_version is the Unicode CLDR data release the locale data is generated from.'
		"pub const cldr_version = '${version}'"
		'',
	].join('\n')
}

// render_locale_file returns the source of `cldr/gen_<tag>.v`.
fn render_locale_file(version string, locale LocaleRules, numbers NumberData) string {
	tag := locale.tag
	mut lines := [
		generated_header(version)
		'module cldr'
		''
		'import intl'
		''
		'// plural_${tag} returns the CLDR cardinal plural category for "${tag}".'
		'fn plural_${tag}(n intl.Number, _ intl.PluralKind) intl.PluralCategory {',
	]
	for rule in locale.rules {
		for group in rule.groups {
			lines << '\tif ${group_expr(group)} {'
			lines << '\t\treturn .${rule.category}'
			lines << '\t}'
		}
	}
	lines << '\treturn .other'
	lines << '}'
	lines << ''
	lines << '// locale_${tag} returns the generated locale data for "${tag}".'
	lines << 'pub fn locale_${tag}() intl.LocaleData {'
	lines << '\treturn intl.LocaleData{'
	lines << "\t\ttag:         '${tag}'"
	lines << '\t\tplural_rule: plural_${tag}'
	lines << '\t\tnumber:      intl.NumberFormat{'
	lines << '\t\t\tgroup_sep:   ${v_literal(numbers.group_sep)}'
	lines << '\t\t\tdecimal_sep: ${v_literal(numbers.decimal_sep)}'
	lines << '\t\t\tdecimal:     ${v_literal(numbers.decimal)}'
	lines << '\t\t\tpercent:     ${v_literal(numbers.percent)}'
	lines << '\t\t\tcurrency:    ${v_literal(numbers.currency)}'
	lines << '\t\t}'
	if numbers.currencies.len == 0 {
		lines << '\t\tcurrencies:  {}'
	} else {
		lines << '\t\tcurrencies:  {'
		for entry in numbers.currencies {
			lines << "\t\t\t'${entry.code}': intl.CurrencyInfo{"
			lines << '\t\t\t\tsymbol:          ${v_literal(entry.symbol)}'
			lines << '\t\t\t\tfraction_digits: ${entry.fraction_digits}'
			if entry.spacing {
				lines << '\t\t\t\tspacing:         true'
			}
			lines << '\t\t\t}'
		}
		lines << '\t\t}'
	}
	lines << '\t}'
	lines << '}'
	return lines.join('\n') + '\n'
}

// v_literal renders s as a single-quoted V string literal. Control characters
// and non-ASCII spaces are escaped so the generated source stays printable.
fn v_literal(s string) string {
	mut out := strings.Builder{}
	out.write_u8(`'`)
	for r in s.runes() {
		match r {
			`\\` { out.write_string('\\\\') }
			`'` { out.write_string("\\'") }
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
	out.write_u8(`'`)
	return out.str()
}

// escaped_rune renders r as a V unicode escape.
fn escaped_rune(r rune) string {
	if r > 0xFFFF {
		return '\\U${r:08x}'
	}
	return '\\u${r:04x}'
}

// group_expr renders one and-chain.
fn group_expr(group RuleGroup) string {
	return group.conditions.map(condition_expr(it)).join(' && ')
}

// condition_expr renders one relation. A value list is or-ed, or and-ed when
// negated: `i != 1, 3` means neither 1 nor 3.
fn condition_expr(cond Condition) string {
	mut base := 'n.${cond.operand}()'
	if cond.mod != 0 {
		base += ' % ${cond.mod}'
	}
	parts := cond.values.map(value_expr(base, it, cond.negated))
	if parts.len == 1 {
		return parts[0]
	}
	if cond.negated {
		return parts.join(' && ')
	}
	return '(${parts.join(' || ')})'
}

// value_expr renders one value or range. A negated range is a complement, so
// the two bounds are or-ed; a plain range of at most small_range values becomes
// an `in [...]` list.
fn value_expr(base string, value ValueRange, negated bool) string {
	width := value.to - value.from + 1
	if value.from == value.to {
		op := if negated { '!=' } else { '==' }
		return '${base} ${op} ${value.from}'
	}
	if width <= small_range {
		mut items := []string{cap: int(width)}
		for v in value.from .. value.to + 1 {
			items << '${v}'
		}
		op := if negated { '!in' } else { 'in' }
		return '${base} ${op} [${items.join(', ')}]'
	}
	if negated {
		return '(${base} < ${value.from} || ${base} > ${value.to})'
	}
	return '${base} >= ${value.from} && ${base} <= ${value.to}'
}

// generated_header is the first line of every generated file.
fn generated_header(version string) string {
	return '// Code generated by cmd/intlgen from CLDR ${version}. DO NOT EDIT.'
}
