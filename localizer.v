module intl

import parser

// LocalizerConfig tunes a single Localizer. It is a trailing `@[params]`
// argument of Bundle.localizer, so a call without any settings compiles as is.
@[params]
pub struct LocalizerConfig {
pub:
	// default_locale is the last fallback of this Localizer. The zero value,
	// none, means no default fallback: the chain ends at the language part and a
	// missing message degrades to its id. An empty tag is an error; omit the field
	// to disable the default.
	default_locale ?string
	// bidi_isolation wraps every placeable value in isolate marks; the zero
	// value is .off, so only .on turns isolation on.
	bidi_isolation BidiIsolation
	// max_output_bytes bounds one rendered message. none uses the default of
	// 4 MiB; zero is an error, not a request for an unlimited render.
	max_output_bytes ?int
	// max_expansions bounds the message and term references one render may
	// follow. none uses the default of 100_000; zero is an error.
	max_expansions ?int
}

// Localizer renders messages and formats values for one requested locale.
// It is immutable after creation, so one Bundle can serve concurrent requests
// with a Localizer per request. The type is @[heap] so a generated Msgs can
// store a &Localizer without an unsafe assignment.
@[heap]
pub struct Localizer {
	bundle &Bundle
	// locale is the resolved tag: the most specific loaded locale of the chain.
	locale string
	// fallbacks is the lookup chain, most specific first. Every entry is loaded
	// and the last one is the effective default locale.
	fallbacks        []string
	bidi             BidiIsolation
	max_output_bytes int
	max_expansions   int
}

// locale returns the locale the Localizer renders for, as a normalized tag.
// It is the most specific locale of the fallback chain that the bundle has, not
// necessarily the requested tag.
pub fn (l &Localizer) locale() string {
	return l.locale
}

// plural_category returns the plural category of n in the localizer's locale.
// It is the rule the renderer uses, exposed for subpackages that format a
// number themselves.
pub fn (l &Localizer) plural_category(n Number, kind PluralKind) PluralCategory {
	data := l.formatter().locale_data() or { return .other }
	return data.plural_rule(n, kind)
}

// tr renders the message with the given ID. A missing ID or a message that
// fails to render (for example a missing argument) degrades to the ID, so a
// broken translation never panics; tr_opt is the reporting variant.
pub fn (l &Localizer) tr(id string, args map[string]Value) string {
	location := l.find_message(id) or { return id }
	return l.render_message(location, args) or { return id }
}

// tr_opt renders the message with the given ID and reports every failure: a
// missing ID is an IntlError with kind .missing_key, and a failed render keeps
// its own error. It is the reporting variant of tr.
pub fn (l &Localizer) tr_opt(id string, args map[string]Value) !string {
	location := l.find_message(id) or { return missing_message_error(id, l.locale) }
	return l.render_message(location, args)
}

// tr_or renders the message with the given ID like tr, and returns text instead
// of the ID when no locale of the chain defines it. The text is returned
// verbatim, never parsed as a pattern, so a fallback that needs data is a
// message, not a text. It exists for dynamic IDs, which
// `intlcli.check_dir(usage_dir: ...)` cannot verify: a literal ID belongs in tr,
// where the check sees it. An empty
// text is unset, and a message that exists but fails to render still degrades to
// the ID, so a broken translation is not hidden behind the text.
pub fn (l &Localizer) tr_or(id string, text string, args map[string]Value) string {
	return l.tr_opt(id, args) or {
		if text != '' && is_missing_key(err) {
			return text
		}
		return id
	}
}

// is_missing_key reports whether err is the IntlError of an ID that no locale of
// the chain defines.
fn is_missing_key(err IError) bool {
	if err is IntlError {
		return err.kind == .missing_key
	}
	return false
}

// tr_attr renders the attribute with the given name (`.title` is passed as
// `title`) of the message with the given ID. A missing message, a missing
// attribute or a failed render degrades to the message ID, the same way tr
// does; tr_attr_opt is the reporting variant.
pub fn (l &Localizer) tr_attr(id string, attr string, args map[string]Value) string {
	return l.tr_attr_opt(id, attr, args) or { return id }
}

// tr_attr_opt is the reporting variant of tr_attr. A missing message or
// attribute is an IntlError with kind .missing_key, and a failed render keeps
// its own error.
pub fn (l &Localizer) tr_attr_opt(id string, attr string, args map[string]Value) !string {
	location := l.find_attribute(id, attr) or {
		if _ := l.find_message(id) {
			return missing_attribute_error(id, attr, l.locale)
		}
		return missing_message_error(id, l.locale)
	}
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

// message_locale returns the locale of the fallback chain that defines the
// message, so a caller can tell a translated string from a fallback one. A
// missing ID returns none.
pub fn (l &Localizer) message_locale(id string) ?string {
	location := l.find_message(id) or { return none }
	return location.tag
}

// has_local reports whether the localizer's own locale defines the message,
// without counting a fallback. It is the strict counterpart of has.
pub fn (l &Localizer) has_local(id string) bool {
	tag := l.message_locale(id) or { return false }
	return tag == l.locale
}

// MessageLocation names the locale of the fallback chain that defines a
// message. The message is rendered against that locale's resource and data.
struct MessageLocation {
	tag     string
	message parser.Message
}

// find_message scans the fallback chain in order and returns the first locale
// that defines the ID. A locale without a resource is skipped. The selected
// message is rendered entirely from that locale's resource: the chain never
// resolves an individual reference from another locale.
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
			locale:  location.tag
		}
	}
	return render_pattern(pattern, &resource, args,
		formats:          locale_formats_get(l.bundle.formats, location.tag)
		functions:        l.bundle.functions
		bidi:             l.bidi
		max_output_bytes: l.max_output_bytes
		max_expansions:   l.max_expansions
	)
}

// missing_message_error is the IntlError a reporting lookup returns for an ID
// that no locale of the chain defines.
fn missing_message_error(id string, locale string) IntlError {
	return IntlError{
		kind:    .missing_key
		message: 'message "${id}" is not defined in locale "${locale}"'
		id:      id
		locale:  locale
	}
}

// missing_attribute_error is the IntlError a reporting lookup returns for a
// message that exists but has no such attribute.
fn missing_attribute_error(id string, attr string, locale string) IntlError {
	return IntlError{
		kind:    .missing_key
		message: 'message "${id}" has no attribute "${attr}" in locale "${locale}"'
		id:      id
		locale:  locale
	}
}

// fallback_chain builds the lookup chain of a requested locale: the tag with
// its region and script, the progressively less specific tags, then the
// optional default locale. Only locales the bundle has are kept, so every entry
// is renderable. The order matches Locale.fallbacks.
fn fallback_chain(b &Bundle, locale Locale, default_tag ?string) []string {
	mut chain := []string{cap: 4}
	tags, tag_count := locale.fallback_tags()
	for i in 0 .. tag_count {
		if tags[i] in b.resources {
			chain << tags[i]
		}
	}
	if tag := default_tag {
		if tag !in chain {
			chain << tag
		}
	}
	return chain
}
