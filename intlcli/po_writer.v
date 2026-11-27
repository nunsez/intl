module intlcli

import hash.crc32

// po_max_id is the longest derived message id, so a sentence-long msgid does not
// become a 200-character key.
const po_max_id = 64

// po_count_variable is the Fluent argument a plural message selects on. Gettext
// translations carry no placeables, so the count is not referenced by the text.
const po_count_variable = 'count'

// po_entry_id returns the Fluent id of one entry: the `#. id:` hint when asked
// for, otherwise a slug of the msgid.
fn po_entry_id(entry PoEntry, from_comment bool, file string, mut report ImportReport) ?string {
	if from_comment {
		if entry.has_id_hint {
			if is_message_id(entry.id_hint) {
				return entry.id_hint
			}
			report.warnings << Finding{
				file:     file
				line:     entry.line
				severity: .warning
				message:  'ignoring the id comment "${entry.id_hint}": not a Fluent id'
			}
		} else {
			report.warnings << Finding{
				file:     file
				line:     entry.line
				severity: .warning
				message:  'entry "${po_display(entry)}" has no `#. id:` comment; deriving the id from the msgid'
			}
		}
	}
	return slugify(entry.msgid)
}

// render_simple_entry renders one message without a plural. An untranslated
// message is skipped, because an empty Fluent value would render its id.
fn render_simple_entry(id string, entry PoEntry, file string, mut report ImportReport) ?string {
	text := entry.msgstr[0]
	if text.trim_space() == '' {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'skipping the untranslated message "${id}"'
		}
		report.skipped++
		return none
	}
	if entry.context != '' {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'dropping the context "${entry.context}" of "${id}": Fluent ids are flat'
		}
	}
	if contains_printf_placeholder(text) {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'the translation of "${id}" contains printf placeholders, which Fluent does not interpolate'
		}
	}
	lines := po_value_lines(text) or {
		report.findings << Finding{
			file:     file
			line:     entry.line
			severity: .error
			message:  'the translation of "${id}" cannot be a Fluent value: ${err.msg()}'
		}
		return none
	}
	return render_pattern(id, lines)
}

// render_plural_entry renders one plural message as a select over the CLDR
// categories of the locale.
fn render_plural_entry(id string, entry PoEntry, mapping PluralMapping, file string, mut report ImportReport) ?string {
	mut variants := []PoVariant{}
	for form in mapping.forms {
		if form.index >= entry.msgstr.len {
			continue
		}
		text := entry.msgstr[form.index]
		if text.trim_space() == '' {
			report.warnings << Finding{
				file:     file
				line:     entry.line
				severity: .warning
				message:  'plural form ${form.index} of "${id}" is untranslated, the "${form.category}" variant is skipped'
			}
			continue
		}
		lines := po_value_lines(text) or {
			report.findings << Finding{
				file:     file
				line:     entry.line
				severity: .error
				message:  'the translation of "${id}" cannot be a Fluent value: ${err.msg()}'
			}
			return none
		}
		variants << PoVariant{
			category: form.category
			lines:    lines
		}
	}
	if variants.len == 0 {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'skipping the untranslated message "${id}"'
		}
		report.skipped++
		return none
	}
	if entry.context != '' {
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'dropping the context "${entry.context}" of "${id}": Fluent ids are flat'
		}
	}
	for text in entry.msgstr {
		if contains_printf_placeholder(text) {
			report.warnings << Finding{
				file:     file
				line:     entry.line
				severity: .warning
				message:  'the translation of "${id}" contains printf placeholders, which Fluent does not interpolate'
			}
			break
		}
	}
	mut default := -1
	for i, variant in variants {
		if variant.category == 'other' {
			default = i
		}
	}
	if default < 0 {
		default = variants.len - 1
		report.warnings << Finding{
			file:     file
			line:     entry.line
			severity: .warning
			message:  'the plural of "${id}" has no "other" variant, so "${variants[default].category}" is the default'
		}
	}
	mut lines := []string{}
	lines << '${id} = { \$${po_count_variable} ->'
	for i, variant in variants {
		prefix := if i == default { '   *' } else { '    ' }
		lines << '${prefix}[${variant.category}] ${variant.lines[0]}'
		for line in variant.lines[1..] {
			lines << if line == '' { '' } else { '        ${line}' }
		}
	}
	lines << '}'
	return lines.join('\n')
}

// PoVariant is one rendered plural category.
struct PoVariant {
	category string
	lines    []string
}

// render_pattern renders a message whose value starts on the line of its id.
fn render_pattern(id string, lines []string) string {
	if lines.len == 1 {
		return '${id} = ${lines[0]}'
	}
	mut out := []string{cap: lines.len}
	out << '${id} = ${lines[0]}'
	for line in lines[1..] {
		out << if line == '' { '' } else { '    ${line}' }
	}
	return out.join('\n')
}

// po_value_lines normalizes a translation into the lines of a Fluent pattern and
// escapes them. Leading and trailing blank lines, the indentation of the first
// line and trailing spaces cannot survive in a pattern, so they are dropped.
fn po_value_lines(text string) ![]string {
	normalized := text.replace('\r\n', '\n').replace('\r', '\n')
	mut raw := normalized.split('\n')
	for i, line in raw {
		raw[i] = line.trim_right(' \t')
	}
	mut start := 0
	mut end := raw.len
	for start < end && raw[start].trim_space() == '' {
		start++
	}
	for end > start && raw[end - 1].trim_space() == '' {
		end--
	}
	lines := raw[start..end].clone()
	if lines.len == 0 {
		return error('the value is empty')
	}
	mut escaped := []string{cap: lines.len}
	for i, line in lines {
		if i == 0 {
			escaped << escape_fluent_text(line.trim_left(' \t'))
			continue
		}
		lead := line.trim_left(' \t')
		if lead.len > 0 && (lead[0] == `.` || lead[0] == `[` || lead[0] == `*`) {
			return error('line ${i + 1} starts with `${lead[0].ascii_str()}`, which Fluent reads as a new entry')
		}
		escaped << escape_fluent_text(line)
	}
	return escaped
}

// escape_fluent_text escapes the characters that Fluent reads as syntax in a
// pattern: a backslash and both braces.
fn escape_fluent_text(text string) string {
	return text.replace('\\', '\\\\').replace('{', '\\{').replace('}', '\\}')
}

// contains_printf_placeholder reports whether text carries a C format
// placeholder. A bare percent ("100%") and a percent before a space are not
// placeholders, so a literal percentage is not reported.
fn contains_printf_placeholder(text string) bool {
	mut i := 0
	for i + 1 < text.len {
		if text[i] != `%` {
			i++
			continue
		}
		next := text[i + 1]
		if next in [`s`, `d`, `i`, `f`, `g`, `u`, `x`, `X`, `o`, `c`] {
			return true
		}
		if next >= `0` && next <= `9` {
			return true
		}
		i++
	}
	return false
}

// slugify turns a msgid into a Fluent id: ASCII letters and digits are kept
// lowercased and every other run becomes one dash. A text without ASCII letters
// or digits has no readable slug, so it becomes a hash.
fn slugify(text string) string {
	mut slug := []u8{}
	mut pending_dash := false
	for c in text.to_lower() {
		if (c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) {
			if pending_dash && slug.len > 0 {
				slug << `-`
			}
			pending_dash = false
			slug << u8(c)
			continue
		}
		pending_dash = true
	}
	if slug.len == 0 {
		return po_hash_id(text)
	}
	mut id := slug.bytestr()
	if id.len > po_max_id {
		id = id[..po_max_id]
		dash := id.last_index_u8(`-`)
		if dash > 0 {
			id = id[..dash]
		}
	}
	if id[0] >= `0` && id[0] <= `9` {
		id = 'msg-${id}'
	}
	return id
}

// po_hash_id returns a stable id for a msgid that has no ASCII slug.
fn po_hash_id(text string) string {
	return 'msg-${crc32.sum(text.bytes()):08x}'
}

// po_display shortens a msgid for a finding, on rune boundaries.
fn po_display(entry PoEntry) string {
	runes := entry.msgid.replace('\n', ' ').runes()
	if runes.len > 40 {
		return runes[..40].string() + '...'
	}
	return runes.string()
}
