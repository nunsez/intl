module intl

import math
import strconv

// Locale is a normalized BCP-47 tag: a language with an optional script and
// region. The literal is closed outside this module: `parse_locale` and
// `Locale.from_parts` are the only constructors, so every Locale is normalized.
@[noinit]
pub struct Locale {
pub:
	language string @[required]
	script   string
	region   string
}

// parse_locale parses a BCP-47 tag into a normalized Locale.
pub fn parse_locale(tag string) !Locale {
	subtags := parse_subtags(tag) or {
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

// Locale.from_parts builds a normalized Locale from its three parts. An empty script
// or region is allowed; an empty language is not. Each part must be one subtag,
// so a full tag belongs in `parse_locale`.
//
// ```v
// Locale.from_parts('EN', 'latn', 'us')! // 'en-Latn-US'
// Locale.from_parts('ru', '', '')!      // 'ru'
// ```
pub fn Locale.from_parts(language string, script string, region string) !Locale {
	if language.contains('-') || script.contains('-') || region.contains('-') {
		return IntlError{
			kind:    .invalid_locale
			message: 'Locale.from_parts: each part must be one subtag'
		}
	}
	mut tag := language
	if script != '' {
		tag += '-' + script
	}
	if region != '' {
		tag += '-' + region
	}
	return parse_locale(tag)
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

// fallback_entries builds the language chain, most specific first:
// sr-Latn-RS -> [sr-Latn-RS, sr-Latn, sr]; ru-RU -> [ru-RU, ru]. The fixed
// array avoids a heap allocation; count is the number of used entries.
fn (l &Locale) fallback_entries() ([3]Locale, int) {
	mut entries := [3]Locale{}
	mut count := 0
	if l.region != '' {
		entries[count] = Locale{ language: l.language, script: l.script, region: l.region }
		count++
	}
	if l.script != '' {
		entries[count] = Locale{ language: l.language, script: l.script }
		count++
	}
	entries[count] = Locale{ language: l.language }
	count++
	return entries, count
}

// fallbacks returns the language chain, most specific first:
// sr-Latn-RS -> [sr-Latn-RS, sr-Latn, sr]; ru-RU -> [ru-RU, ru]. The
// effective default locale is appended by Localizer, not by this method.
pub fn (l &Locale) fallbacks() []Locale {
	entries, count := l.fallback_entries()
	mut locales := []Locale{cap: count}
	for i in 0 .. count {
		locales << entries[i]
	}
	return locales
}

// fallback_tags returns the same chain as fallbacks, as tags. The Localizer
// lookup uses it to avoid building a Locale or string array for every request.
fn (l &Locale) fallback_tags() ([3]string, int) {
	entries, count := l.fallback_entries()
	mut tags := [3]string{}
	for i in 0 .. count {
		tags[i] = entries[i].str()
	}
	return tags, count
}

// negotiate ranks the available tags by an Accept-Language header using RFC
// 4647 Lookup. Ranges are processed by descending q and then header order; each
// range is truncated from the end until it exactly matches an available tag,
// and that tag is added once. A range therefore matches only a tag at or below
// its own specificity: `en-US` can fall back to `en`, while `en` does not match
// `en-US`. `*` fills the remaining tags in caller order and never displaces a
// named match; a named range with q=0 excludes its match from the wildcard.
// Malformed entries are ignored, and a header over the size or range limits is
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
	ranges.sort_with_compare(compare_accept_ranges)
	mut candidates := []Negotiated{cap: tags.len}
	mut chosen := map[string]bool{}
	mut excluded := map[string]bool{}
	mut wildcard := ?AcceptRange{}
	for range in ranges {
		if range.wildcard {
			if wildcard == none {
				wildcard = range
			}
			continue
		}
		mut matched := ''
		mut match_index := 0
		for i, candidate in range.tags {
			if known[candidate] {
				matched = candidate
				match_index = i
				break
			}
		}
		if matched == '' {
			continue
		}
		if range.q == 0.0 {
			if matched !in chosen {
				excluded[matched] = true
			}
			continue
		}
		if matched in chosen {
			continue
		}
		chosen[matched] = true
		candidates << Negotiated{
			tag:         matched
			q:           range.q
			range_index: range.index
			match_index: match_index
		}
	}
	if w := wildcard {
		if w.q > 0.0 {
			for tag in tags {
				if tag in chosen || tag in excluded {
					continue
				}
				candidates << Negotiated{
					tag:         tag
					q:           w.q
					range_index: w.index
				}
			}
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

// compare_accept_ranges orders ranges by descending q, then by header position.
fn compare_accept_ranges(a &AcceptRange, b &AcceptRange) int {
	if a.q != b.q {
		return if a.q > b.q { -1 } else { 1 }
	}
	if a.index != b.index {
		return if a.index < b.index { -1 } else { 1 }
	}
	return 0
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

struct Subtags {
pub:
	language string
	script   string
	region   string
}

enum Stage {
	init
	language
	script
	region
}

enum StageSymbols {
	empty
	digit
	alpha
	mixed
}

struct Parser {
	input string
mut:
	stage   Stage        = .init
	symbols StageSymbols = .empty
	pos     int
	count   int
pub mut:
	language string
	script   string
	region   string
}

// parse_subtags splits a BCP-47 tag into its language, script and region subtags. Variant,
// extension and private-use subtags are rejected as unsupported.
fn parse_subtags(input string) !Subtags {
	mut parser := Parser{ input: input }
	parser.parse()!
	return Subtags{
		language: parser.language
		script:   parser.script
		region:   parser.region
	}
}

// parse scans the input and fills the subtag fields. Errors carry the byte offset of
// the offending position; the fields are only complete after a successful call.
pub fn (mut p Parser) parse() ! {
	for p.pos < p.input.len {
		current := p.input[p.pos]

		match current {
			`-` {
				p.flush_subtag()!
				p.pos++
				continue
			}
			`a`...`z`, `A`...`Z` {
				p.accumulate(.alpha)
			}
			`0`...`9` {
				p.accumulate(.digit)
			}
			else { p.set_error('invalid character `${current}`')! }
		}

		p.pos++
		p.count++
	}

	if p.count == 0 {
		p.set_error('empty tag or trailing delimiter')!
	}

	if p.count > 0 {
		p.flush_subtag()!
	}
}

fn (mut p Parser) flush_subtag() ! {
	match p.stage {
		.init {
			match p.symbols {
				.alpha {
					match p.count {
						2, 3 { p.set_language() }
						else { p.set_error('invalid language')! }
					}
				}
				else { p.set_error('invalid language')! }
			}
		}
		.language {
			match p.symbols {
				.alpha {
					match p.count {
						4 { p.set_script() }
						2 { p.set_region() }
						else { p.set_error('invalid script or region')! }
					}
				}
				.digit {
					match p.count {
						3 { p.set_region() }
						else { p.set_error('invalid region')! }
					}
				}
				else { p.set_error('invalid script or region')! }
			}
		}
		.script {
			match p.symbols {
				.alpha {
					match p.count {
						2 { p.set_region() }
						else { p.set_error('invalid region')! }
					}
				}
				.digit {
					match p.count {
						3 { p.set_region() }
						else { p.set_error('invalid region')! }
					}
				}
				else { p.set_error('invalid region')! }
			}
		}
		.region {
			p.set_error('unsupported subtag')!
		}
	}
}

fn (mut p Parser) set_error(desc string) ! {
	return error('${desc}: ${p.pos}')
}

fn (p &Parser) part() string {
	return p.input[(p.pos - p.count)..p.pos]
}

fn (mut p Parser) set_language() {
	p.language = p.part()
	p.stage = .language
	p.symbols = .empty
	p.count = 0
}

fn (mut p Parser) set_script() {
	p.script = p.part()
	p.stage = .script
	p.symbols = .empty
	p.count = 0
}

fn (mut p Parser) set_region() {
	p.region = p.part()
	p.stage = .region
	p.symbols = .empty
	p.count = 0
}

@[inline]
fn (mut p Parser) accumulate(kind StageSymbols) {
	if p.symbols == .empty {
		p.symbols = kind
	} else if p.symbols != kind {
		p.symbols = .mixed
	}
}
