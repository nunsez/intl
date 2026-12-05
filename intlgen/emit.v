module intlgen

import encoding.utf8
import strings

// small_range is the widest value range emitted as an `in [...]` list. Wider
// ranges become bounds checks, so a rule with a 19001-value range stays
// readable instead of becoming a list of 19001 elements.
const small_range = 10

// max_generated_line is the longest line the emitter may produce. v fmt rewrites
// longer constructs in ways the emitter cannot predict, and the fmt gate would
// then fail on generated code, so an overlong line is a generator error.
const max_generated_line = 100

// locale_data_fields are the fields of the generated LocaleData literal. The
// emitter aligns their values the way v fmt does.
const locale_data_fields = ['tag', 'plural_rule', 'plural_categories', 'number', 'compact', 'ordinal',
	'currencies', 'months', 'weekdays', 'day_periods', 'date_patterns', 'time_patterns',
	'datetime_patterns', 'skeletons', 'relative', 'list']

// number_fields are the fields of the generated NumberFormat literal.
const number_fields = ['group_sep', 'decimal_sep', 'decimal', 'percent', 'currency',
	'minimum_grouping_digits']

// currency_fields are the fields of one generated CurrencyInfo literal.
const currency_fields = ['symbol', 'fraction_digits', 'spacing']

// name_fields are the fields of a generated MonthNames or WeekdayNames literal.
const name_fields = ['wide', 'abbreviated', 'narrow']

// day_period_fields are the fields of a generated DayPeriods literal.
const day_period_fields = ['am', 'pm']

// relative_pattern_fields are the fields of a generated RelativePatterns
// literal.
const relative_pattern_fields = ['past', 'future', 'now']

// ordinal_fields are the fields of a generated OrdinalForm literal.
const ordinal_fields = ['prefix', 'suffix', 'suffixes']

// list_pattern_fields are the fields of a generated ListPatterns literal.
const list_pattern_fields = ['and', 'and_many', 'or', 'or_many', 'and_start', 'and_middle', 'and_end',
	'or_start', 'or_middle', 'or_end']

// GeneratedFile is one generated source file and its exact content.
struct GeneratedFile {
	path    string
	content string
}

// generated returns every file the generator owns, in a stable order.
fn generated(version string, locales []LocaleRules, numbers []NumberData, dates []DateData, ordinals []OrdinalData, spellouts []SpelloutData, package_name string) ![]GeneratedFile {
	mut number_data := map[string]NumberData{}
	for data in numbers {
		if data.tag in number_data {
			return error('duplicate number data for "${data.tag}"')
		}
		number_data[data.tag] = data
	}
	mut date_data := map[string]DateData{}
	for data in dates {
		if data.tag in date_data {
			return error('duplicate date data for "${data.tag}"')
		}
		date_data[data.tag] = data
	}
	mut ordinal_data := map[string]OrdinalData{}
	for data in ordinals {
		if data.tag in ordinal_data {
			return error('duplicate ordinal data for "${data.tag}"')
		}
		ordinal_data[data.tag] = data
	}
	mut spellout_data := map[string]SpelloutData{}
	for data in spellouts {
		if data.tag in spellout_data {
			return error('duplicate spellout data for "${data.tag}"')
		}
		spellout_data[data.tag] = data
	}
	mut files := []GeneratedFile{cap: locales.len + 1}
	files << GeneratedFile{
		path:    'version.v'
		content: render_version(version, package_name)
	}
	for locale in locales {
		numbers_for := number_data[locale.tag] or {
			return error('no number data for "${locale.tag}"')
		}
		dates_for := date_data[locale.tag] or {
			return error('no date data for "${locale.tag}"')
		}
		ordinal_for := ordinal_data[locale.tag] or {
			return error('no ordinal data for "${locale.tag}"')
		}
		spellout_for := spellout_data[locale.tag] or {
			return error('no spellout data for "${locale.tag}"')
		}
		files << GeneratedFile{
			path:    'gen_${identifier_tag(locale.tag)}.v'
			content: render_locale_file(version, locale, numbers_for, dates_for, ordinal_for,
				spellout_for, package_name)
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
fn render_version(version string, package_name string) string {
	return [
		generated_header(version)
		'module ${package_name}'
		''
		'// cldr_version is the Unicode CLDR data release the locale data is generated from.'
		"pub const cldr_version = '${version}'"
		''
	].join('\n')
}

// identifier_tag turns a locale tag into a V identifier: a dash becomes an
// underscore and the result is lowercased, because V function names are
// snake_case (`pt-PT` emits `locale_pt_pt` and `plural_pt_pt`). The tag field
// keeps the original spelling.
fn identifier_tag(tag string) string {
	return tag.replace('-', '_').to_lower()
}

// render_locale_file returns the source of `cldr/gen_<tag>.v`.
fn render_locale_file(version string, locale LocaleRules, numbers NumberData, dates DateData, ordinal OrdinalData, spellout SpelloutData, package_name string) string {
	tag := locale.tag
	ident := identifier_tag(tag)
	data_width := field_width(locale_data_fields)
	mut lines := [
		generated_header(version)
		'module ${package_name}'
		''
		'import intl'
		'import intl.spellout'
	]
	if uses_n_modulo(locale) {
		lines << 'import math'
	}
	lines << ''
	lines << render_plural_function(locale)
	lines << ''
	lines << '// locale_${ident} returns the generated locale data for "${tag}".'
	lines << 'pub fn locale_${ident}() intl.LocaleData {'
	lines << '\treturn intl.LocaleData{'
	lines << '\t\t' + field('tag', v_literal(tag), data_width)
	lines << '\t\t' + field('plural_rule', 'plural_${ident}', data_width)
	lines << '\t\t' + field('plural_categories', render_plural_categories(locale.rules), data_width)
	lines << '\t\t' + field('number', 'intl.NumberFormat{', data_width)
	number_width := field_width(number_fields)
	lines << '\t\t\t' + field('group_sep', v_literal(numbers.group_sep), number_width)
	lines << '\t\t\t' + field('decimal_sep', v_literal(numbers.decimal_sep), number_width)
	lines << '\t\t\t' + field('decimal', v_literal(numbers.decimal), number_width)
	lines << '\t\t\t' + field('percent', v_literal(numbers.percent), number_width)
	lines << '\t\t\t' + field('currency', v_literal(numbers.currency), number_width)
	lines << '\t\t\t' + field('minimum_grouping_digits', numbers.minimum_grouping_digits.str(), number_width)
	lines << '\t\t}'
	lines << '\t\t' + field('compact', render_compact(numbers.compact_short, numbers.compact_long), data_width)
	lines << '\t\t' + field('ordinal', render_ordinal(ordinal), data_width)
	lines << '\t\t' + field('currencies', render_currencies(numbers.currencies), data_width)
	lines << '\t\t' + field('months', 'intl.MonthNames{', data_width)
	lines << render_names(dates.months.wide, dates.months.abbreviated, dates.months.narrow)
	lines << '\t\t}'
	lines << '\t\t' + field('weekdays', 'intl.WeekdayNames{', data_width)
	lines << render_names(dates.weekdays.wide, dates.weekdays.abbreviated, dates.weekdays.narrow)
	lines << '\t\t}'
	period_width := field_width(day_period_fields)
	lines << '\t\t' + field('day_periods', 'intl.DayPeriods{', data_width)
	lines << '\t\t\t' + field('am', v_literal(dates.day_periods.am), period_width)
	lines << '\t\t\t' + field('pm', v_literal(dates.day_periods.pm), period_width)
	lines << '\t\t}'
	lines << '\t\t' + field('date_patterns', render_pattern_map(dates.date_patterns), data_width)
	lines << '\t\t' + field('time_patterns', render_pattern_map(dates.time_patterns), data_width)
	lines << '\t\t' + field('datetime_patterns', render_pattern_map(dates.datetime_patterns), data_width)
	lines << '\t\t' + field('skeletons', render_pattern_map(dates.skeletons), data_width)
	lines << '\t\t' + field('relative', render_relative(dates.relative), data_width)
	lines << '\t\t' + field('list', render_list(dates.list), data_width)
	lines << '\t}'
	lines << '}'
	lines << ''
	lines << render_spellout_function(spellout, ident, tag)
	return lines.join('\n') + '\n'
}

// render_plural_categories returns the literal of the cardinal categories the
// rule can return. parse_locale_rules yields them in CLDR order and `other` is
// the fallback, so it is appended rather than read from the rules.
fn render_plural_categories(rules []PluralRule) string {
	mut categories := rules.map('.${it.category}')
	categories << '.other'
	return '[${categories.join(', ')}]'
}

// render_currencies returns the currencies map literal.
fn render_currencies(entries []CurrencyEntry) string {
	if entries.len == 0 {
		return '{}'
	}
	keys := entries.map(v_literal(it.code))
	width := key_width(keys)
	currency_width := field_width(currency_fields)
	mut lines := ['{']
	for i, entry in entries {
		lines << '\t\t\t' + map_entry(keys[i], 'intl.CurrencyInfo{', width)
		lines << '\t\t\t\t' + field('symbol', v_literal(entry.symbol), currency_width)
		lines << '\t\t\t\t' + field('fraction_digits', entry.fraction_digits.str(), currency_width)
		if entry.spacing {
			lines << '\t\t\t\t' + field('spacing', 'true', currency_width)
		}
		lines << '\t\t\t}'
	}
	lines << '\t\t}'
	return lines.join('\n')
}

// render_ordinal returns the ordinal forms literal. A locale without an RBNF
// ruleset gets the zero value, which prints the plain number.
fn render_ordinal(data OrdinalData) string {
	if data.forms.len == 0 {
		return 'intl.OrdinalFormat{}'
	}
	keys := data.forms.map(v_literal(it.name))
	width := key_width(keys)
	mut lines := ['intl.OrdinalFormat{', '\t\t\tforms: {']
	for i, form in data.forms {
		lines << '\t\t\t\t' + map_entry(keys[i], render_ordinal_form(form, '\t\t\t\t'), width)
	}
	lines << '\t\t\t}'
	lines << '\t\t}'
	return lines.join('\n')
}

// render_ordinal_form returns one OrdinalForm literal. The first line continues
// the map key, the fields sit one level below indent and the closing brace is at
// indent.
fn render_ordinal_form(form OrdinalFormData, indent string) string {
	mut fields := []string{cap: ordinal_fields.len}
	if form.prefix != '' {
		fields << 'prefix'
	}
	if form.suffix != '' {
		fields << 'suffix'
	}
	if form.suffixes.len > 0 {
		fields << 'suffixes'
	}
	if fields.len == 0 {
		return 'intl.OrdinalForm{}'
	}
	field_indent := indent + '\t'
	width := field_width(fields)
	mut lines := ['intl.OrdinalForm{']
	if form.prefix != '' {
		lines << field_indent + field('prefix', v_literal(form.prefix), width)
	}
	if form.suffix != '' {
		lines << field_indent + field('suffix', v_literal(form.suffix), width)
	}
	if form.suffixes.len > 0 {
		keys := form.suffixes.map(v_literal(it.category))
		key_column := key_width(keys)
		lines << field_indent + field('suffixes', '{', width)
		for i, entry in form.suffixes {
			lines << field_indent + '\t' + map_entry(keys[i], v_literal(entry.suffix), key_column)
		}
		lines << field_indent + '}'
	}
	lines << indent + '}'
	return lines.join('\n')
}

// render_compact returns the compact notation literal with both styles.
fn render_compact(short []CompactEntry, long []CompactEntry) string {
	style_width := field_width(['short', 'long'])
	mut lines := ['intl.CompactPatterns{']
	lines << '\t\t\t' + field('short', render_compact_style(short), style_width)
	lines << '\t\t\t' + field('long', render_compact_style(long), style_width)
	lines << '\t\t}'
	return lines.join('\n')
}

// render_compact_style returns one compact style's map literal: magnitude to a
// map of plural category to pattern.
fn render_compact_style(entries []CompactEntry) string {
	if entries.len == 0 {
		return '{}'
	}
	mut magnitudes := []i64{}
	mut groups := map[i64][]CompactEntry{}
	for entry in entries {
		if entry.magnitude !in groups {
			magnitudes << entry.magnitude
		}
		groups[entry.magnitude] << entry
	}
	mut lines := ['{']
	magnitude_keys := magnitudes.map(it.str())
	magnitude_width := key_width(magnitude_keys)
	for i, magnitude in magnitudes {
		lines << '\t\t\t\t' + map_entry(magnitude_keys[i], '{', magnitude_width)
		keys := groups[magnitude].map(v_literal(it.category))
		width := key_width(keys)
		for j, entry in groups[magnitude] {
			lines << '\t\t\t\t\t' + map_entry(keys[j], v_literal(entry.pattern), width)
		}
		lines << '\t\t\t\t}'
	}
	lines << '\t\t\t}'
	return lines.join('\n')
}

// render_names returns the three name-width arrays of a MonthNames or
// WeekdayNames literal, one element per line.
fn render_names(wide []string, abbreviated []string, narrow []string) string {
	name_width := field_width(name_fields)
	mut lines := []string{}
	lines << render_string_list('wide', wide, name_width)
	lines << render_string_list('abbreviated', abbreviated, name_width)
	lines << render_string_list('narrow', narrow, name_width)
	return lines.join('\n')
}

// render_string_list returns one struct field with a multiline string array.
fn render_string_list(name string, values []string, width int) string {
	mut lines := ['\t\t\t' + field(name, '[', width)]
	for value in values {
		lines << '\t\t\t\t' + v_literal(value) + ','
	}
	lines << '\t\t\t]'
	return lines.join('\n')
}

// render_pattern_map returns a map literal keyed by style or category.
fn render_pattern_map(entries []PatternEntry) string {
	if entries.len == 0 {
		return '{}'
	}
	keys := entries.map(v_literal(it.key))
	width := key_width(keys)
	mut lines := ['{']
	for i, entry in entries {
		lines << '\t\t\t' + map_entry(keys[i], v_literal(entry.pattern), width)
	}
	lines << '\t\t}'
	return lines.join('\n')
}

// render_relative returns the relative time map literal.
fn render_relative(entries []RelativeEntry) string {
	if entries.len == 0 {
		return '{}'
	}
	keys := entries.map(v_literal(it.unit))
	width := key_width(keys)
	pattern_width := field_width(relative_pattern_fields)
	mut lines := ['{']
	for i, entry in entries {
		lines << '\t\t\t' + map_entry(keys[i], 'intl.RelativePatterns{', width)
		lines << '\t\t\t\t' + field('past', render_nested_pattern_map(entry.past), pattern_width)
		lines << '\t\t\t\t' + field('future', render_nested_pattern_map(entry.future), pattern_width)
		lines << '\t\t\t\t' + field('now', v_literal(entry.now), pattern_width)
		lines << '\t\t\t}'
	}
	lines << '\t\t}'
	return lines.join('\n')
}

// render_nested_pattern_map returns a pattern map nested one level deeper than
// render_pattern_map.
fn render_nested_pattern_map(entries []PatternEntry) string {
	if entries.len == 0 {
		return '{}'
	}
	keys := entries.map(v_literal(it.key))
	width := key_width(keys)
	mut lines := ['{']
	for i, entry in entries {
		lines << '\t\t\t\t\t' + map_entry(keys[i], v_literal(entry.pattern), width)
	}
	lines << '\t\t\t\t}'
	return lines.join('\n')
}

// render_list returns the list pattern literal.
fn render_list(list ListData) string {
	width := field_width(list_pattern_fields)
	mut lines := ['intl.ListPatterns{']
	lines << '\t\t\t' + field('and', v_literal(list.and), width)
	lines << '\t\t\t' + field('and_many', v_literal(list.and_many), width)
	lines << '\t\t\t' + field('or', v_literal(list.or), width)
	lines << '\t\t\t' + field('or_many', v_literal(list.or_many), width)
	lines << '\t\t\t' + field('and_start', v_literal(list.and_start), width)
	lines << '\t\t\t' + field('and_middle', v_literal(list.and_middle), width)
	lines << '\t\t\t' + field('and_end', v_literal(list.and_end), width)
	lines << '\t\t\t' + field('or_start', v_literal(list.or_start), width)
	lines << '\t\t\t' + field('or_middle', v_literal(list.or_middle), width)
	lines << '\t\t\t' + field('or_end', v_literal(list.or_end), width)
	lines << '\t\t}'
	return lines.join('\n')
}

// field_width returns the longest field name, which sets the value column of a
// struct literal.
fn field_width(fields []string) int {
	mut width := 0
	for field in fields {
		if field.len > width {
			width = field.len
		}
	}
	return width
}

// key_width returns the longest quoted map key, which sets the value column of
// a map literal.
fn key_width(keys []string) int {
	mut width := 0
	for key in keys {
		if key.len > width {
			width = key.len
		}
	}
	return width
}

// field returns one aligned struct field line, without its indentation.
fn field(name string, value string, width int) string {
	return '${name}:${' '.repeat(width - name.len + 1)}${value}'
}

// map_entry returns one aligned map entry, without its indentation.
fn map_entry(key string, value string, width int) string {
	return '${key}:${' '.repeat(width - key.len + 1)}${value}'
}

// v_literal renders s as a V string literal. v fmt prefers the quote that
// needs no escaping, so a string with an apostrophe uses double quotes. Control
// characters, non-ASCII spaces and `${` sequences are escaped so the generated
// source stays printable and cannot interpolate.
fn v_literal(s string) string {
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

// group_expr renders one and-chain. A single condition needs no parentheses:
// they only separate an or-list from the surrounding and-chain.
fn group_expr(group RuleGroup, use_operands bool) string {
	if group.conditions.len == 1 {
		expr := condition_expr(group.conditions[0], use_operands)
		if expr.starts_with('(') && expr.ends_with(')') {
			return expr[1..expr.len - 1]
		}
		return expr
	}
	return group.conditions.map(condition_expr(it, use_operands)).join(' && ')
}

// condition_expr renders one relation. A value list is or-ed, or and-ed when
// negated: `i != 1, 3` means neither 1 nor 3. With use_operands the rounding is
// already done once in `o`, otherwise each operand reads the number directly.
fn condition_expr(cond Condition, use_operands bool) string {
	mut base := if use_operands { 'o.${cond.operand}' } else { 'n.${cond.operand}()' }
	if cond.mod != 0 {
		if cond.operand == .n {
			base = 'math.fmod(${base}, ${cond.mod})'
		} else {
			base += ' % ${cond.mod}'
		}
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

// render_plural_function returns the generated plural rule function: the
// cardinal family and, when CLDR has one, the ordinal family, selected by kind.
fn render_plural_function(locale LocaleRules) []string {
	tag := locale.tag
	ident := identifier_tag(tag)
	has_rules := locale.rules.len > 0 || locale.ordinal_rules.len > 0
	// A locale without rules never reads its number, so the parameter is blank
	// instead of an unused name, which the vet gate rejects.
	number_param := if has_rules { 'n intl.Number' } else { '_ intl.Number' }
	kind_param := if has_rules { 'kind intl.PluralKind' } else { '_ intl.PluralKind' }
	family := if has_rules { 'cardinal and ordinal plural' } else { 'plural' }
	mut lines := [
		'// plural_${ident} returns the CLDR ${family} category for "${tag}".',
		'fn plural_${ident}(${number_param}, ${kind_param}) intl.PluralCategory {',
	]
	if has_rules {
		ordinal_operands := uses_rounding_operands(locale.ordinal_rules)
		lines << '\tif kind == .ordinal {'
		if ordinal_operands {
			lines << '\t\to := n.operands()'
		}
		lines << render_rule_branches(locale.ordinal_rules, 2, ordinal_operands)
		// The cardinal rules must not leak into an ordinal request: a locale
		// without ordinal data answers `other`.
		lines << '\t\treturn .other'
		lines << '\t}'
	}
	cardinal_operands := uses_rounding_operands(locale.rules)
	if cardinal_operands {
		// One rounding feeds every operand the cardinal rules read.
		lines << '\to := n.operands()'
	}
	lines << render_rule_branches(locale.rules, 1, cardinal_operands)
	lines << '\treturn .other'
	lines << '}'
	return lines
}

// render_rule_branches returns one `if` block per rule group, indented with
// `depth` tabs.
fn render_rule_branches(rules []PluralRule, depth int, use_operands bool) []string {
	mut lines := []string{}
	indent := '\t'.repeat(depth)
	for rule in rules {
		for group in rule.groups {
			lines << '${indent}if ${group_expr(group, use_operands)} {'
			lines << '${indent}\treturn .${rule.category}'
			lines << '${indent}}'
		}
	}
	return lines
}

// uses_rounding_operands reports whether a rule family reads an operand that
// costs a rounding: i, f, t and w. The n, v and e operands are a cheap field
// read, so a family that uses only those skips operands() entirely.
fn uses_rounding_operands(rules []PluralRule) bool {
	for rule in rules {
		for group in rule.groups {
			for cond in group.conditions {
				if cond.operand in [.i, .f, .t, .w] {
					return true
				}
			}
		}
	}
	return false
}

// uses_n_modulo reports whether a rule needs math.fmod: the numeric operand `n`
// is an f64, and V has no float `%`.
fn uses_n_modulo(locale LocaleRules) bool {
	return uses_n_modulo_in(locale.rules) || uses_n_modulo_in(locale.ordinal_rules)
}

// uses_n_modulo_in reports whether one rule family uses `n` with a modulus.
fn uses_n_modulo_in(rules []PluralRule) bool {
	for rule in rules {
		for group in rule.groups {
			for cond in group.conditions {
				if cond.operand == .n && cond.mod != 0 {
					return true
				}
			}
		}
	}
	return false
}

// generated_header is the first line of every generated file.
fn generated_header(version string) string {
	return '// Code generated by intl data-gen from CLDR ${version}. DO NOT EDIT.'
}

// spellout_rules_fields are the fields of a generated spellout.Rules literal.
const spellout_rules_fields = ['entry', 'rulesets']

// spellout_rule_fields are the fields of a generated spellout.Rule literal.
const spellout_rule_fields = ['base', 'divisor', 'tokens']

// render_spellout_function returns the generated rules constant and the
// `spellout_<tag>` accessor. The constant keeps a call from rebuilding the map
// on every use, and it stays immutable, so a caller cannot mutate the shipped
// data.
fn render_spellout_function(data SpelloutData, ident string, tag string) string {
	body := render_spellout(data)
	body_lines := body.split_into_lines()
	mut lines := ['const spellout_${ident}_rules = ' + body_lines[0]]
	for line in body_lines[1..] {
		lines << line
	}
	lines << ''
	lines << '// spellout_${ident} returns the generated spellout rules for "${tag}".'
	lines << 'pub fn spellout_${ident}() spellout.Rules {'
	lines << '\treturn spellout_${ident}_rules'
	lines << '}'
	return lines.join('\n')
}

// render_spellout returns the spellout rules literal at base indentation.
fn render_spellout(data SpelloutData) string {
	if data.rulesets.len == 0 {
		return 'spellout.Rules{}'
	}
	keys := data.rulesets.map(v_literal(it.name))
	width := key_width(keys)
	rules_width := field_width(spellout_rules_fields)
	mut lines := ['spellout.Rules{']
	lines << '\t' + field('entry', v_literal(spellout_entry), rules_width)
	lines << '\t' + field('rulesets', '{', rules_width)
	for i, ruleset in data.rulesets {
		lines << '\t\t' + map_entry(keys[i], 'spellout.Ruleset{', width)
		lines << render_spellout_ruleset(ruleset)
		lines << '\t\t}'
	}
	lines << '\t}'
	lines << '}'
	return lines.join('\n')
}

// render_spellout_ruleset returns the body of one spellout.Ruleset literal,
// from its first field to its closing brace.
fn render_spellout_ruleset(ruleset SpelloutRulesetData) string {
	mut names := []string{}
	if ruleset.negative.len > 0 {
		names << 'negative'
	}
	if ruleset.rules.len > 0 {
		names << 'rules'
	}
	width := field_width(names)
	mut lines := []string{}
	if ruleset.negative.len > 0 {
		lines << '\t\t\t' + field('negative', '[', width)
		for token in ruleset.negative {
			lines << render_spellout_token(token, '\t\t\t\t', ',')
		}
		lines << '\t\t\t]'
	}
	if ruleset.rules.len > 0 {
		lines << '\t\t\t' + field('rules', '[', width)
		for rule in ruleset.rules {
			lines << render_spellout_rule(rule)
		}
		lines << '\t\t\t]'
	}
	return lines.join('\n')
}

// render_spellout_rule returns one spellout.Rule literal, closing brace
// included.
fn render_spellout_rule(rule SpelloutRuleData) string {
	width := field_width(spellout_rule_fields)
	mut lines := ['\t\t\t\tspellout.Rule{']
	lines << '\t\t\t\t\t' + field('base', rule.base.str(), width)
	lines << '\t\t\t\t\t' + field('divisor', rule.divisor.str(), width)
	if rule.tokens.len == 0 {
		lines << '\t\t\t\t\t' + field('tokens', '[]spellout.Token{}', width)
	} else {
		lines << '\t\t\t\t\t' + field('tokens', '[', width)
		for token in rule.tokens {
			lines << render_spellout_token(token, '\t\t\t\t\t\t', ',')
		}
		lines << '\t\t\t\t\t]'
	}
	lines << '\t\t\t\t},'
	return lines.join('\n')
}

// render_spellout_token returns one spellout.Token literal. A token that fits
// on one line is written the way v fmt keeps it; a plural token and any token
// with a long ruleset name go one field per line, because v fmt expands a
// multi-entry map and the width gate rejects an overlong line.
fn render_spellout_token(token SpelloutTokenData, indent string, suffix string) string {
	mut fields := ['kind']
	if token.text != '' {
		fields << 'text'
	}
	if token.kind == .substitution {
		fields << 'value'
	}
	if token.ruleset != '' {
		fields << 'ruleset'
	}
	if token.categories.len > 0 {
		fields << 'categories'
	}
	if token.categories.len == 0 {
		inline := 'spellout.Token{ ' + spellout_token_parts(token).join(', ') + ' }'
		if indent.len + inline.len + suffix.len <= max_generated_line {
			return indent + inline + suffix
		}
	}
	width := field_width(fields)
	mut lines := [indent + 'spellout.Token{']
	lines << indent + '\t' + field('kind', '.${token.kind.str()}', width)
	if token.text != '' {
		lines << indent + '\t' + field('text', v_literal(token.text), width)
	}
	if token.kind == .substitution {
		lines << indent + '\t' + field('value', '.${token.value.str()}', width)
	}
	if token.ruleset != '' {
		lines << indent + '\t' + field('ruleset', v_literal(token.ruleset), width)
	}
	if token.categories.len > 0 {
		keys := token.categories.map(v_literal(it.category))
		key_column := key_width(keys)
		lines << indent + '\t' + field('categories', '{', width)
		for i, entry in token.categories {
			lines << indent + '\t\t' + map_entry(keys[i], v_literal(entry.text), key_column)
		}
		lines << indent + '\t}'
	}
	lines << indent + '}' + suffix
	return lines.join('\n')
}

// spellout_token_parts returns the fields of a token that fits on one line.
fn spellout_token_parts(token SpelloutTokenData) []string {
	mut parts := ['kind: .${token.kind.str()}']
	if token.text != '' {
		parts << 'text: ${v_literal(token.text)}'
	}
	if token.kind == .substitution {
		parts << 'value: .${token.value.str()}'
	}
	if token.ruleset != '' {
		parts << 'ruleset: ${v_literal(token.ruleset)}'
	}
	return parts
}
