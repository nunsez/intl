module intl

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
}

// Localizer renders messages and formats values for one requested locale.
// It is immutable after creation, so one Bundle can serve concurrent requests
// with a Localizer per request.
pub struct Localizer {
	locale string
	// TODO: bundle, fallback chain and config are added at the first step
	// that reads them.
}

// locale returns the locale the Localizer renders for, as a normalized tag.
pub fn (l &Localizer) locale() string {
	return l.locale
}

// tr renders the message with the given ID. A missing ID never panics: the
// result follows LocalizerConfig.missing_key_behavior.
//
// TODO: resource lookup, argument binding and rendering.
pub fn (l &Localizer) tr(id string, args map[string]Value) string {
	return id
}

// tr_opt renders the message with the given ID and reports a missing ID as
// none, so the caller can tell it apart from an empty translation.
//
// TODO: resource lookup, argument binding and rendering.
pub fn (l &Localizer) tr_opt(id string, args map[string]Value) ?string {
	return none
}

// tr_attr renders one Fluent attribute (`.title` and so on) of the message
// with the given ID.
//
// TODO: attribute lookup and rendering.
pub fn (l &Localizer) tr_attr(id string, attr string, args map[string]Value) string {
	return ''
}

// has reports whether the message with the given ID is available.
//
// TODO: resource lookup over the fallback chain.
pub fn (l &Localizer) has(id string) bool {
	return false
}
