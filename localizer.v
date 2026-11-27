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
	location := l.find_message(id) or { return l.missing_opt(id) }
	return l.render_message(location, args)
}

// tr_attr renders the attribute with the given name (`.title` is passed as
// `title`) of the message with the given ID. A missing message or attribute
// follows missing_key_behavior, the same way tr does.
pub fn (l &Localizer) tr_attr(id string, attr string, args map[string]Value) string {
	return l.tr_attr_opt(id, attr, args) or { return id }
}

// tr_attr_opt is the diagnostic variant of tr_attr. A missing message or
// attribute is reported through missing_key_behavior, the same way tr_opt does;
// an attribute that fails to render is always an error.
pub fn (l &Localizer) tr_attr_opt(id string, attr string, args map[string]Value) !string {
	location := l.find_attribute(id, attr) or { return l.missing_opt(id) }
	return l.render_message(location, args)
}

// has reports whether the message with the given ID is defined anywhere in the
// fallback chain, so a message the default locale provides still counts.
pub fn (l &Localizer) has(id string) bool {
	l.find_message(id) or { return false }
	return true
}

// has_attr reports whether tr_attr finds the attribute: the message that
// defines the ID must carry it. An attribute does not fall through on its own.
pub fn (l &Localizer) has_attr(id string, attr string) bool {
	l.find_attribute(id, attr) or { return false }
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
		if message := resource.message(id) {
			return MessageLocation{
				tag:     tag
				message: message
			}
		}
	}
	return none
}

// find_attribute scans the fallback chain for the message that defines the ID
// and returns it with the attribute's pattern as its value. An attribute does
// not fall through on its own: a hit message without it is a miss.
fn (l &Localizer) find_attribute(id string, attr string) ?MessageLocation {
	location := l.find_message(id) or { return none }
	for attribute in location.message.attributes {
		if attribute.name == attr {
			return MessageLocation{
				tag:     location.tag
				message: parser.Message{
					...location.message
					value: attribute.value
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
		return IntlError{
			kind:    .invalid_locale
			message: 'locale "${location.tag}" has no resource'
		}
	}
	return render_pattern(pattern, &resource, args,
		formats:   locale_formats_get(l.bundle.formats, location.tag)
		functions: l.bundle.functions
		bidi:      l.bidi
	)
}

// missing_opt returns the tr_opt/tr_attr_opt result for an ID that no locale of
// the chain defines.
fn (l &Localizer) missing_opt(id string) !string {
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

// missing returns the tr/tr_attr result for an ID that no locale of the chain
// defines. Under .error both still return the ID, so a broken translation never
// panics; tr_opt/tr_attr_opt are the diagnostic channels.
fn (l &Localizer) missing(id string) string {
	return match l.missing_key_behavior {
		.key { id }
		.empty { '' }
		.error { id }
	}
}

// fallback_chain builds the lookup chain of a requested locale: the tag with
// its region and script, the progressively less specific tags, then the
// effective default locale. Only locales the bundle has are kept, so every
// entry is renderable. The order matches Locale.fallbacks.
fn fallback_chain(b &Bundle, locale Locale, default_tag string) []string {
	mut chain := []string{cap: 4}
	language := locale.language
	if locale.region != '' {
		tag := if locale.script == '' {
			'${language}-${locale.region}'
		} else {
			'${language}-${locale.script}-${locale.region}'
		}
		if tag in b.resources {
			chain << tag
		}
	}
	if locale.script != '' {
		tag := '${language}-${locale.script}'
		if tag in b.resources {
			chain << tag
		}
	}
	if language in b.resources {
		chain << language
	}
	if default_tag !in chain {
		chain << default_tag
	}
	return chain
}
