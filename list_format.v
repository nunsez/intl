module intl

import strings

// default_list_* are the CLDR root list patterns. A locale without list data
// joins items like the root locale instead of failing.
const default_list_and = '{0} and {1}'
const default_list_and_many = '{0}, {1}, and {2}'
const default_list_or = '{0} or {1}'
const default_list_or_many = '{0}, {1}, or {2}'

// ListStyle selects the conjunction between the items of a list.
pub enum ListStyle {
	and
	or
}

// list joins items with the locale's conjunction: an and/or pair for two items
// and the locale's serial pattern for three or more. An empty list renders as
// an empty string and a single item as itself.
pub fn (l &Localizer) list(items []string, style ListStyle) string {
	return l.formatter().list(items, style)
}

// list joins items with the locale's conjunction.
fn (f &Formatter) list(items []string, style ListStyle) string {
	if items.len == 0 {
		return ''
	}
	if items.len == 1 {
		return items[0]
	}
	patterns := f.list_patterns(style)
	if items.len == 2 {
		return format_list_pattern(patterns.pair(style), items)
	}
	last := items.len - 1
	many := patterns.many(style)
	separator := list_head_separator(many)
	// The head is every item but the last two, joined by the serial separator.
	mut head_len := separator.len * (last - 2)
	for i in 0 .. last - 1 {
		head_len += items[i].len
	}
	mut head := strings.new_builder(head_len)
	head.write_string(items[0])
	for i in 1 .. last - 1 {
		head.write_string(separator)
		head.write_string(items[i])
	}
	return format_list_pattern(many, [head.str(), items[last - 1], items[last]])
}

// list_patterns returns the locale's patterns for style, filling an empty
// pattern from the root data; a locale without list data uses the root data.
fn (f &Formatter) list_patterns(style ListStyle) ListPatterns {
	defaults := default_list_patterns()
	data := f.locale_data() or { return defaults }
	list := data.list
	return match style {
		.and {
			ListPatterns{
				and:      if list.and == '' { defaults.and } else { list.and }
				and_many: if list.and_many == '' { defaults.and_many } else { list.and_many }
			}
		}
		.or {
			ListPatterns{
				or:      if list.or == '' { defaults.or } else { list.or }
				or_many: if list.or_many == '' { defaults.or_many } else { list.or_many }
			}
		}
	}
}

// default_list_patterns is the CLDR root data: English forms with the Oxford
// comma, the same fallback the relative and date formatters use.
fn default_list_patterns() ListPatterns {
	return ListPatterns{
		and:      default_list_and
		and_many: default_list_and_many
		or:       default_list_or
		or_many:  default_list_or_many
	}
}

// pair returns the two-item pattern of style.
fn (p ListPatterns) pair(style ListStyle) string {
	return match style {
		.and { p.and }
		.or { p.or }
	}
}

// many returns the serial pattern of style; {0} is the joined head.
fn (p ListPatterns) many(style ListStyle) string {
	return match style {
		.and { p.and_many }
		.or { p.or_many }
	}
}

// list_head_separator returns the text between {0} and {1} in a serial pattern,
// which is the separator between the leading items.
fn list_head_separator(pattern string) string {
	open := pattern.index('{0}') or { return ', ' }
	rest := pattern[open + 3..]
	end := rest.index('{1}') or { return ', ' }
	return rest[..end]
}

// format_list_pattern substitutes {0}, {1}, ... in one pass, so braces inside an
// item are never read as placeholders.
fn format_list_pattern(pattern string, parts []string) string {
	mut out_len := pattern.len
	for part in parts {
		out_len += part.len
	}
	mut out := strings.new_builder(out_len)
	mut i := 0
	for i < pattern.len {
		if pattern[i] == `{` && i + 2 < pattern.len && pattern[i + 2] == `}`
			&& pattern[i + 1] >= `0` && pattern[i + 1] <= `9` {
			index := int(pattern[i + 1] - `0`)
			if index < parts.len {
				out.write_string(parts[index])
				i += 3
				continue
			}
		}
		out.write_u8(pattern[i])
		i++
	}
	return out.str()
}
