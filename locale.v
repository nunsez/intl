module intl

import math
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
// `en-US`; `*` matches every tag in the caller's order, and the most specific
// matching range decides a tag's q, so `en-US;q=0.5, en;q=0.9` gives `en` a
// q of 0.5 and q=0 removes a tag only when it is that tag's best range.
// Malformed entries are left out, and a header over the size or range limits is
// rejected as a whole because a partial parse would silently drop preferences;
// an empty result means "no acceptable locale, use the default".
pub fn negotiate(header string, available []string) []string {
	if header.len > max_accept_header_bytes {
		return []
	}
	entries := header.split(',')
	if entries.len > max_accept_ranges {
		return []
	}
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
	for i, entry in entries {
		if range := parse_accept_range(entry, i) {
			ranges << range
		}
	}
	if ranges.len == 0 {
		return []
	}
	mut candidates := []Negotiated{cap: tags.len}
	for tag in tags {
		mut best := ?Negotiated{}
		for range in ranges {
			match_index := range_match_index(range, tag) or { continue }
			candidate := Negotiated{
				tag:         tag
				q:           range.q
				specificity: range.specificity()
				range_index: range.index
				match_index: match_index
			}
			if current := best {
				if candidate.more_specific(current) {
					best = candidate
				}
			} else {
				best = candidate
			}
		}
		chosen := best or { continue }
		// q=0 removes a tag only when its most specific range forbids it.
		if chosen.q != 0.0 {
			candidates << chosen
		}
	}
	sort_negotiated(mut candidates)
	return candidates.map(it.tag)
}

// max_accept_header_bytes bounds the size of an Accept-Language header: it is
// untrusted input, and every entry costs a tag parse and a fallback chain.
const max_accept_header_bytes = 8 * 1024

// max_accept_ranges bounds the number of comma-separated entries; browsers
// send a handful, and negotiation is quadratic in ranges x tags.
const max_accept_ranges = 32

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
// is empty, carries an invalid tag or a q-value that is not a finite number in
// 0..1; strconv.atof64 accepts 'nan' and 'inf', so both are rejected here.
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
		if !math.is_finite(q) || q < 0.0 || q > 1.0 {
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

// specificity returns the number of subtags the range names; a wildcard names
// none. More subtags mean a more specific range.
fn (range AcceptRange) specificity() int {
	return range.tags.len
}

// range_match_index returns the position of the tag in the range's fallback
// chain, or none when the range does not cover the tag. A wildcard covers every
// tag at position 0.
fn range_match_index(range AcceptRange, tag string) ?int {
	if range.wildcard {
		return 0
	}
	for i, candidate in range.tags {
		if candidate == tag {
			return i
		}
	}
	return none
}

// Negotiated is one available tag with the preference its best range assigned.
struct Negotiated {
	tag string
	q   f64
	// specificity is the subtag count of the range that won for this tag.
	specificity int
	// range_index is the winning range's position in the header.
	range_index int
	// match_index is the tag's position in the winning range's chain.
	match_index int
}

// more_specific reports whether a is a better range for its tag than b: a more
// specific range wins even with a lower q, and equal ranges fall back to q, the
// closer chain match and finally the earlier header entry.
fn (a Negotiated) more_specific(b Negotiated) bool {
	if a.specificity != b.specificity {
		return a.specificity > b.specificity
	}
	if a.q != b.q {
		return a.q > b.q
	}
	if a.match_index != b.match_index {
		return a.match_index < b.match_index
	}
	return a.range_index < b.range_index
}

// sort_negotiated orders tags by descending q, then by the header position and
// chain position of their winning range, then by the caller's order. The
// insertion sort is stable by construction; a tie broken by the sort algorithm
// would make the ranking depend on the platform's sort.
fn sort_negotiated(mut candidates []Negotiated) {
	for i in 1 .. candidates.len {
		mut j := i
		for j > 0 && ranks_before(candidates[j], candidates[j - 1]) {
			candidates[j - 1], candidates[j] = candidates[j], candidates[j - 1]
			j--
		}
	}
}

// ranks_before reports whether a must precede b in the result. Equal keys keep
// the caller's order because the sort never swaps them.
fn ranks_before(a Negotiated, b Negotiated) bool {
	if a.q != b.q {
		return a.q > b.q
	}
	if a.range_index != b.range_index {
		return a.range_index < b.range_index
	}
	return a.match_index < b.match_index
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
