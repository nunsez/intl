module vsrc

import encoding.utf8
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
