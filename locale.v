module intl

import rfc5646
import strconv

pub struct Locale {
pub:
	language string @[required]
	script   string
	region   string
}

// parse_locale parses a BCP-47 tag into a normalized Locale.
pub fn parse_locale(tag string) !Locale {
	subtags := rfc5646.parse(tag) or {
		return IntlError{ message: 'invalid locale tag ${tag}: ${err.msg()}' }
	}

	return Locale{
		language: subtags.language.to_lower_ascii()
		script:   title_ascii(subtags.script.to_lower_ascii())
		region:   subtags.region.to_upper_ascii()
	}
}

// str returns the normalized tag, e.g. 'sr-Latn-RS'.
pub fn (l &Locale) str() string {
	mut result := l.language
	if l.script != '' {
		result += '-${l.script}'
	}
	if l.region != '' {
		result += '-${l.region}'
	}
	return result
}

// fallbacks returns the lookup chain, most specific first:
// sr-Latn-RS -> [sr-Latn-RS, sr-Latn, en]; ru-RU -> [ru-RU, ru].
pub fn (l &Locale) fallbacks() []Locale {
	mut locales := []Locale{cap: 3}
	if l.region != '' {
		locales << Locale{ language: l.language, script: l.script, region: l.region }
	}
	if l.script != '' {
		locales << Locale{ language: l.language, script: l.script }
	}
	locales << Locale{ language: l.language }
	return locales
}

// negotiate ranks the available tags by the preference an Accept-Language
// header expresses, best first. A range matches a tag when the tag is in the
// range's fallback chain, so `en-US` matches `en` but `en` does not match
// `en-US`; `*` matches every tag in the caller's order. Entries with q=0, a
// malformed tag or an out-of-range q are left out, so an empty result means
// "no acceptable locale, use the default".
pub fn negotiate(header string, available []string) []string {
	// Normalize the available tags first: the result must be usable as a
	// Localizer tag, and a caller may pass 'EN' or repeat a tag.
	mut tags := []string{cap: available.len}
	mut known := map[string]bool{}
	for tag in available {
		locale := parse_locale(tag) or { continue }
		normalized := locale.str()
		if normalized !in known {
			known[normalized] = true
			tags << normalized
		}
	}
	if tags.len == 0 {
		return []
	}
	mut ranges := []AcceptRange{cap: 8}
	for i, entry in header.split(',') {
		if range := parse_accept_range(entry, i) {
			ranges << range
		}
	}
	if ranges.len == 0 {
		return []
	}
	// q=0 forbids a tag for the whole header, even if a later wildcard accepts
	// it, so the exclusion is collected before anything is chosen.
	mut excluded := map[string]bool{}
	for range in ranges {
		if range.q != 0.0 {
			continue
		}
		for tag in tags {
			if range_accepts(range, tag) {
				excluded[tag] = true
			}
		}
	}
	sort_ranges(mut ranges)
	mut chosen := []string{cap: tags.len}
	mut taken := map[string]bool{}
	for range in ranges {
		// A specific range walks its own chain, most specific first; a wildcard
		// has no chain and takes the available tags in the caller's order.
		candidates := if range.wildcard { tags } else { range.tags }
		for tag in candidates {
			if tag in taken || tag in excluded || tag !in known {
				continue
			}
			taken[tag] = true
			chosen << tag
		}
	}
	return chosen
}

// AcceptRange is one comma-separated entry of an Accept-Language header.
struct AcceptRange {
	// tags is the range's fallback chain, most specific first; empty for '*'.
	tags     []string
	wildcard bool
	q        f64
	// index is the position in the header, the tie-break for equal q.
	index int
}

// parse_accept_range parses one header entry. It returns none for an entry that
// is empty, carries an invalid tag or a q-value outside 0..1.
fn parse_accept_range(entry string, index int) ?AcceptRange {
	parts := entry.split(';')
	raw := parts[0].trim_space()
	if raw == '' {
		return none
	}
	mut q := 1.0
	for param in parts[1..] {
		trimmed := param.trim_space()
		eq := trimmed.index('=') or { continue }
		if trimmed[..eq].trim_space().to_lower_ascii() != 'q' {
			continue
		}
		q = strconv.atof64(trimmed[eq + 1..].trim_space()) or { return none }
		if q < 0.0 || q > 1.0 {
			return none
		}
	}
	if raw == '*' {
		return AcceptRange{
			wildcard: true
			q:        q
			index:    index
		}
	}
	locale := parse_locale(raw) or { return none }
	mut tags := []string{cap: 3}
	for candidate in locale.fallbacks() {
		tags << candidate.str()
	}
	return AcceptRange{
		tags:  tags
		q:     q
		index: index
	}
}

// range_accepts reports whether the range covers the normalized tag.
fn range_accepts(range AcceptRange, tag string) bool {
	return range.wildcard || tag in range.tags
}

// sort_ranges orders ranges by descending q and keeps header order on a tie.
// The insertion sort is stable by construction; a tie broken by the sort
// algorithm would make the ranking depend on the platform's sort.
fn sort_ranges(mut ranges []AcceptRange) {
	for i in 1 .. ranges.len {
		mut j := i
		for j > 0 && ranges[j - 1].q < ranges[j].q {
			ranges[j - 1], ranges[j] = ranges[j], ranges[j - 1]
			j--
		}
	}
}

// title_ascii returns str with its first ASCII letter uppercased and the rest
// lowercased, the BCP-47 form of a script subtag: 'Hant', not 'HANT' or
// 'hant'. Non-ASCII bytes are copied unchanged. A local helper because
// string.capitalize() goes through runes() and allocates several strings.
fn title_ascii(str string) string {
	if str == '' {
		return str
	}
	mut buf := []u8{len: str.len}
	for i, c in str.bytes() {
		if i == 0 {
			buf[i] = if c >= `a` && c <= `z` { c - 32 } else { c }
		} else {
			buf[i] = if c >= `A` && c <= `Z` { c + 32 } else { c }
		}
	}
	return buf.bytestr()
}
