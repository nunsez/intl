module intl

import parser

// MissingKeyBehavior decides what tr returns when a message ID is not found.
// The zero value is .key, so a LocalizerConfig without the field behaves like
// the default.
pub enum MissingKeyBehavior {
	key   // return the ID itself
	empty // return ''
	error // report through tr_opt; tr falls back to the ID
}

// LocalizerConfig tunes a single Localizer. It is a trailing `@[params]`
// argument of Bundle.localizer, so a call without any settings compiles as is.
@[params]
pub struct LocalizerConfig {
pub:
	// default_locale overrides Bundle.default_locale for this Localizer.
	// Unlike the bundle field it may name a locale the bundle does not have;
	// localizer then reports an error instead of falling back silently.
	default_locale       string
	missing_key_behavior MissingKeyBehavior
	// bidi_isolation wraps every placeable value in isolate marks; the zero
	// value is .on, so only .off turns isolation off.
	bidi_isolation BidiIsolation
}

// Localizer renders messages and formats values for one requested locale.
// It is immutable after creation, so one Bundle can serve concurrent requests
// with a Localizer per request.
pub struct Localizer {
	bundle &Bundle
	// locale is the resolved tag: the most specific loaded locale of the chain.
	locale string
	// fallbacks is the lookup chain, most specific first. Every entry is loaded
	// and the last one is the effective default locale.
	fallbacks            []string
	missing_key_behavior MissingKeyBehavior
	bidi                 BidiIsolation
}

// locale returns the locale the Localizer renders for, as a normalized tag.
// It is the most specific locale of the fallback chain that the bundle has, not
// necessarily the requested tag.
pub fn (l &Localizer) locale() string {
	return l.locale
}

// tr renders the message with the given ID. A missing ID never panics: the
// result follows LocalizerConfig.missing_key_behavior. A message that fails to
// render (for example a missing argument) degrades to its ID as well.
pub fn (l &Localizer) tr(id string, args map[string]Value) string {
	location := l.find_message(id) or { return l.missing(id) }
	return l.render_message(location, args) or { return id }
}

// tr_opt renders the message with the given ID and reports a missing ID
// through missing_key_behavior: .key and .empty return the same fallback text
// as tr, .error returns an IntlError. A message that fails to render is always
// an error, so tr_opt is the diagnostic variant of tr.
pub fn (l &Localizer) tr_opt(id string, args map[string]Value) !string {
	location := l.find_message(id) or {
		match l.missing_key_behavior {
			.key { return id }
			.empty { return '' }
			.error {
				return IntlError{
					kind:    .missing_key
					message: 'message "${id}" is not defined in locale "${l.locale}"'
				}
			}
		}
	}
	return l.render_message(location, args)
}

// tr_attr renders the attribute with the given name (`.title` is passed as
// `title`) of the message with the given ID. A missing message or attribute
// follows missing_key_behavior, the same way tr does.
pub fn (l &Localizer) tr_attr(id string, attr string, args map[string]Value) string {
	location := l.find_message(id) or { return l.missing(id) }
	for attribute in location.message.attributes {
		if attribute.name == attr {
			return l.render_in_locale(location, attribute.value, args) or { return id }
		}
	}
	return l.missing(id)
}

// has reports whether the message with the given ID is defined anywhere in the
// fallback chain, so a message the default locale provides still counts.
pub fn (l &Localizer) has(id string) bool {
	l.find_message(id) or { return false }
	return true
}

// MessageLocation names the locale of the fallback chain that defines a
// message. The message is rendered against that locale's resource and data.
struct MessageLocation {
	tag     string
	message parser.Message
}

// find_message scans the fallback chain in order and returns the first locale
// that defines the ID. A locale without a resource is skipped.
fn (l &Localizer) find_message(id string) ?MessageLocation {
	for tag in l.fallbacks {
		resource := l.bundle.resources[tag] or { continue }
		for message in resource.messages {
			if message.id == id {
				return MessageLocation{
					tag:     tag
					message: message
				}
			}
		}
	}
	return none
}

// render_message renders the value of a located message.
fn (l &Localizer) render_message(location MessageLocation, args map[string]Value) !string {
	return l.render_in_locale(location, location.message.value, args)
}

// render_in_locale renders a pattern of a located message with the data of its
// own locale, so a fallback message still pluralizes by the fallback's rules.
fn (l &Localizer) render_in_locale(location MessageLocation, pattern parser.Pattern, args map[string]Value) !string {
	resource := l.bundle.resources[location.tag] or {
		return IntlError{ message: 'locale "${location.tag}" has no resource' }
	}
	data := locale_data_get(l.bundle.locale_data, location.tag)
	return render_pattern(pattern, &resource, args,
		data:      data
		functions: l.bundle.functions
		bidi:      l.bidi
	)
}

// missing returns the tr/tr_attr result for an ID that no locale of the chain
// defines. Under .error tr still returns the ID, so a broken translation never
// panics; tr_opt is the diagnostic channel.
fn (l &Localizer) missing(id string) string {
	return match l.missing_key_behavior {
		.key { id }
		.empty { '' }
		.error { id }
	}
}

// fallback_chain builds the lookup chain of a requested locale: the language
// part of the tag, most specific first, then the effective default locale. Only
// locales the bundle has are kept, so every entry is renderable.
fn fallback_chain(b &Bundle, locale Locale, default_tag string) []string {
	mut chain := []string{cap: 4}
	for candidate in locale.fallbacks() {
		tag := candidate.str()
		if tag in b.resources && tag !in chain {
			chain << tag
		}
	}
	if default_tag !in chain {
		chain << default_tag
	}
	return chain
}
