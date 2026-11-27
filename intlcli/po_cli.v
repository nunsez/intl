module intlcli

import intl
import os

// ImportPoConfig holds what an import needs besides the two paths.
@[params]
struct ImportPoConfig {
pub:
	// id_from_comment takes the message id from a `#. id: ...` comment instead
	// of deriving it from the msgid.
	id_from_comment bool
	locale_data     []intl.LocaleData
}

// ImportReport is the result of one `intl import-po` run.
struct ImportReport {
mut:
	messages int
	skipped  int
	findings []Finding
	warnings []Finding
}

// exit_code maps the report to a process exit code.
fn (r &ImportReport) exit_code() int {
	if r.findings.len > 0 {
		return 1
	}
	return 0
}

// import_po converts one PO file into a Fluent resource and writes it to output.
// The file is written only when every entry imported, so a refused run leaves no
// half-written catalog behind.
fn import_po(source string, output string, config ImportPoConfig) !ImportReport {
	if source == '' {
		return error('a PO file is required')
	}
	if output == '' {
		return error('an output file is required (-o)')
	}
	text := os.read_file(source) or {
		return error('cannot read "${source}": ${err.msg()}')
	}
	if os.exists(output) {
		return error('"${output}" already exists; remove it to import again')
	}
	parsed, diagnostics := parse_po(text, source)
	mut report := ImportReport{}
	for diagnostic in diagnostics {
		report.findings << diagnostic
	}
	if report.findings.len > 0 {
		return report
	}
	mut mapping := PluralMapping{}
	if parsed.entries.any(it.is_plural) {
		tag := po_locale(parsed.header, output) or {
			report.findings << Finding{
				file:     source
				severity: .error
				message:  err.msg()
			}
			return report
		}
		data := locale_data_for(tag, config.locale_data) or {
			report.findings << Finding{
				file:     source
				severity: .error
				message:  'no CLDR plural data for "${tag}", so the plural entries cannot be mapped to CLDR categories'
			}
			return report
		}
		mapping = map_plural_forms(parsed.header, data.plural_rule, source, mut report) or {
			return report
		}
	}
	mut blocks := []string{}
	mut origins := map[string]int{}
	for entry in parsed.entries {
		if 'fuzzy' in entry.flags {
			report.warnings << Finding{
				file:     source
				line:     entry.line
				severity: .warning
				message:  'skipping the fuzzy entry "${po_display(entry)}"'
			}
			report.skipped++
			continue
		}
		id := po_entry_id(entry, config.id_from_comment, source, mut report) or { continue }
		if first := origins[id] {
			report.findings << Finding{
				file:     source
				line:     entry.line
				severity: .error
				message:  'entries on lines ${first} and ${entry.line} both map to the id "${id}"; give one of them an `#. id:` comment'
			}
			continue
		}
		origins[id] = entry.line
		if entry.is_plural {
			if block := render_plural_entry(id, entry, mapping, source, mut report) {
				blocks << block
			}
			continue
		}
		if block := render_simple_entry(id, entry, source, mut report) {
			blocks << block
		}
	}
	if report.findings.len > 0 {
		return report
	}
	if blocks.len == 0 {
		report.findings << Finding{
			file:     source
			severity: .error
			message:  'no translatable messages found'
		}
		return report
	}
	content := blocks.join('\n\n') + '\n'
	write_generated(output, content)!
	report.messages = blocks.len
	return report
}

// po_locale returns the locale of the file: the `Language:` header, else the
// output name without `.ftl`, normalized through the BCP-47 parser.
fn po_locale(header string, output string) !string {
	mut raw := ''
	for field in header.split('\n') {
		text := field.trim_space()
		if text.starts_with('Language:') {
			raw = text[9..].trim_space()
			break
		}
	}
	if raw == '' {
		name := os.file_name(output)
		raw = if name.ends_with('.ftl') { name[..name.len - 4] } else { name }
	}
	if raw == '' {
		return error('cannot determine the locale: add a `Language:` header to the PO file or name the output after one ("ru.ftl")')
	}
	locale := intl.parse_locale(raw.replace('_', '-')) or {
		return error('invalid locale "${raw}": ${err.msg()}')
	}
	return locale.str()
}
