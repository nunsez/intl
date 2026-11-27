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
		return IntlError{
			kind:    .invalid_locale
			message: 'invalid locale tag ${tag}: ${err.msg()}'
			locale:  tag
		}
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
// header expresses, best first. A range covers a tag when the tag is in the
// range's fallback chain, so `ru-RU` still falls back to `ru` while `ru` does
// not cover `ru-RU`. Ranges are prioritised strictly by q and then by header
// order, so a higher q wins even against a range that names the tag more
// precisely: `en-US;q=0.5, en;q=0.9` ranks `en` above `en-US`. `*` speaks only
// for the tags no other range covers and never outranks a range that names the
// tag, and q=0 drops a tag whose best covering range has q=0. Malformed entries
// are left out, and a header over
// the size or range limits is rejected as a whole because a partial parse would
// silently drop preferences; an empty result means "no acceptable locale, use
// the default".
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
		mut named := ?Negotiated{}
		mut wildcard := ?Negotiated{}
		for range in ranges {
			if range.wildcard {
				candidate := Negotiated{
					tag:         tag
					q:           range.q
					range_index: range.index
				}
				if current := wildcard {
					if candidate.better_range(current) {
						wildcard = candidate
					}
				} else {
					wildcard = candidate
				}
				continue
			}
			match_index := range_match_index(range, tag) or { continue }
			candidate := Negotiated{
				tag:         tag
				q:           range.q
				range_index: range.index
				match_index: match_index
			}
			if current := named {
				if candidate.better_range(current) {
					named = candidate
				}
			} else {
				named = candidate
			}
		}
		// A range that covers the tag wins over '*' whatever the q values: the
		// wildcard only speaks for the tags no other range covers.
		chosen := named or { wildcard or { continue } }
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

// range_match_index returns the position of the tag in the range's fallback
// chain, or none when the range does not cover the tag.
fn range_match_index(range AcceptRange, tag string) ?int {
	for i, candidate in range.tags {
		if candidate == tag {
			return i
		}
	}
	return none
}

// Negotiated is one available tag with the preference its winning range
// assigned.
struct Negotiated {
	tag string
	q   f64
	// range_index is the winning range's position in the header.
	range_index int
	// match_index is the tag's position in the winning range's chain.
	match_index int
}

// better_range reports whether a should give its tag the q over b: a higher q
// wins, and an equal q keeps the earlier header entry.
fn (a Negotiated) better_range(b Negotiated) bool {
	if a.q != b.q {
		return a.q > b.q
	}
	return a.range_index < b.range_index
}

// sort_negotiated orders tags by descending q, then by the header position and
// chain position of their winning range, then by the caller's order. The
// built-in comparison sort is stable, so equal keys keep the caller's order
// instead of making the ranking depend on the sort algorithm.
fn sort_negotiated(mut candidates []Negotiated) {
	candidates.sort_with_compare(compare_negotiated)
}

// compare_negotiated is the three-way form of ranks_before for sort_with_compare.
fn compare_negotiated(a &Negotiated, b &Negotiated) int {
	if ranks_before(*a, *b) {
		return -1
	}
	if ranks_before(*b, *a) {
		return 1
	}
	return 0
}

// ranks_before reports whether a must precede b in the result.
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
