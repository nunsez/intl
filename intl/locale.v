module intl

import rfc5646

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
