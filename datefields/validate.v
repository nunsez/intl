module datefields

import errors

// validate_pattern rejects a pattern letter the formatter would print
// literally. Text in single quotes is literal and is skipped, so a quoted
// unsupported letter stays visible in the output.
pub fn validate_pattern(pattern string, label string) ! {
	runes := pattern.runes()
	mut quoted := false
	mut i := 0
	for i < runes.len {
		c := runes[i]
		if c == `'` {
			if i + 1 < runes.len && runes[i + 1] == `'` {
				i += 2
				continue
			}
			quoted = !quoted
			i++
			continue
		}
		if !quoted && is_ascii_letter(c) && !is_supported_field(c) {
			return errors.IntlError{
				kind:    .unsupported
				message: '${label} "${pattern}" uses the unsupported field "${c}"'
			}
		}
		i++
	}
}

// validate_datetime_pattern checks the placeholders of a datetime pattern. The
// formatter substitutes only {0} (date) and {1} (time); any other placeholder or
// a missing part is a data error, not a literal to print.
pub fn validate_datetime_pattern(pattern string, label string) ! {
	runes := pattern.runes()
	mut has_date := false
	mut has_time := false
	mut i := 0
	for i < runes.len {
		c := runes[i]
		if c == `{` {
			if i + 2 < runes.len && runes[i + 2] == `}` && (runes[i + 1] == `0` || runes[i + 1] == `1`) {
				if runes[i + 1] == `0` {
					has_date = true
				} else {
					has_time = true
				}
				i += 3
				continue
			}
			return errors.IntlError{
				kind:    .invalid_data
				message: '${label} "${pattern}" has an invalid placeholder'
			}
		}
		if c == `}` {
			return errors.IntlError{
				kind:    .invalid_data
				message: '${label} "${pattern}" has an unmatched "}"'
			}
		}
		i++
	}
	if !has_date || !has_time {
		return errors.IntlError{
			kind:    .invalid_data
			message: '${label} "${pattern}" must contain both {0} and {1}'
		}
	}
}

// is_ascii_letter reports whether c is an ASCII letter, which CLDR reserves as
// a pattern field.
fn is_ascii_letter(c rune) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)
}
