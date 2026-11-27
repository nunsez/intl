module intl

import v.embed_file
import os
import parser

// Bundle holds the loaded Fluent resources and the locale data of every
// available locale. Everything but the custom function registry is immutable
// after loading, and functions are registered before the bundle is shared, so
// one Bundle can serve concurrent requests. A reload is a new Bundle, never a
// mutation of an existing one.
@[noinit]
pub struct Bundle {
	// resources holds the merged resource of every locale, keyed by normalized
	// tag. A resource is stored by value: readers copy two slice headers, so no
	// reader can mutate the bundle.
	resources map[string]parser.Resource
	// locale_data indexes LocaleData by normalized tag. A locale may have
	// resources without data; formatting then degrades instead of failing.
	locale_data map[string]&LocaleData
	// formats holds the parsed patterns of every locale in locale_data, so a
	// formatting call reads a parsed pattern instead of parsing one.
	formats map[string]&LocaleFormats
	// diagnostics holds every entry the parser skipped, in path order. The
	// entries are kept regardless of the loader policy, so a caller can report
	// them after a successful load.
	diagnostics []ParseError
	// tags holds the sorted normalized tags of the loaded locales. It is built
	// once, so a per-request localizer does not sort the resource keys again.
	tags []string
mut:
	// functions holds the custom formatting functions registered on the bundle,
	// keyed by the name a placeable calls. It is the one mutable field: register
	// functions before the bundle is shared, then treat it as read-only.
	functions map[string]FormatFunction
pub:
	default_locale string
}

// DiagnosticsPolicy decides what a loader does with the entries the parser
// skipped. The zero value is .ignore, so a config without the field keeps
// loading a broken resource instead of failing.
pub enum DiagnosticsPolicy {
	ignore // load the rest, report nothing
	warn   // load the rest and print each diagnostic to stderr
	error  // fail the load with the first diagnostic
}

// LoaderConfig holds everything a loader needs except the source itself. It is
// a trailing @[params] parameter, so every value passed to a loader is named at
// the call site.
@[params]
pub struct LoaderConfig {
pub:
	default_locale string
	locale_data    []LocaleData
	// on_diagnostics only decides whether a skipped entry is reported or fatal;
	// the diagnostics themselves are always available on the bundle.
	on_diagnostics DiagnosticsPolicy
}

// load_files loads translations from an in-memory map of path -> Fluent text.
// Paths are relative to the locale directory and use '/' or '\': '<tag>.ftl' or
// '<tag>/<file>.ftl', one level deep. An absolute path or a drive prefix is an
// error. Several files of one locale are merged in path order.
// config.default_locale is used when a requested locale is not available.
// Entries the parser skips are kept on the bundle; config.on_diagnostics
// decides whether they are printed or fail the load.
pub fn load_files(files map[string]string, config LoaderConfig) !&Bundle {
	mut paths := files.keys()
	paths.sort()
	mut tags := []string{}
	mut seen := map[string]bool{}
	mut messages := map[string][]parser.Message{}
	mut terms := map[string][]parser.Term{}
	mut diagnostics := []ParseError{}
	for path in paths {
		tag := resource_tag(path)!
		// A broken entry is a diagnostic, not a load error: the parser skips it
		// and the rest of the resource loads.
		parsed, file_diagnostics := parser.parse(files[path], path, skip_cycle_check: true) or {
			return IntlError{
				kind:    .invalid_data
				message: '${path}: ${err.msg()}'
			}
		}
		diagnostics << file_diagnostics
		if tag !in seen {
			seen[tag] = true
			tags << tag
		}
		messages[tag] << parsed.messages
		terms[tag] << parsed.terms
	}
	apply_diagnostics(diagnostics, config.on_diagnostics)!
	tags.sort()
	mut resources := map[string]parser.Resource{}
	for tag in tags {
		mut merged := parser.Resource{
			messages: messages[tag]
			terms:    terms[tag]
		}
		// The index is rebuilt after the merge: parse indexes one file, while a
		// locale may be split over several files.
		merged.build_index()
		// Duplicates are checked before cycles: two entries with one id are a
		// data error that no cycle check can report clearly.
		check_duplicate_ids(merged, tag)!
		// parse checks each file on its own; a cycle that spans two files of the
		// same locale is only visible here.
		parser.check_reference_cycles(merged) or {
			return IntlError{
				kind:    .invalid_data
				message: 'locale "${tag}": ${err.msg()}'
			}
		}
		resources[tag] = merged
	}
	default_locale := default_locale_tag(config.default_locale, tags)!
	data := locale_data_map(config.locale_data)!
	return &Bundle{
		resources:      resources
		locale_data:    data
		formats:        locale_formats_map(data, tags)
		diagnostics:    diagnostics
		tags:           tags
		functions:      map[string]FormatFunction{}
		default_locale: default_locale
	}
}

// apply_diagnostics enforces the loader policy on the skipped entries. The
// diagnostics are already collected; this only reports or rejects them.
fn apply_diagnostics(diagnostics []ParseError, policy DiagnosticsPolicy) ! {
	if diagnostics.len == 0 || policy == .ignore {
		return
	}
	if policy == .warn {
		for diagnostic in diagnostics {
			eprintln('intl: warning: ${diagnostic.msg()}')
		}
		return
	}
	return IntlError{
		kind:    .invalid_data
		message: diagnostics[0].msg()
	}
}

// diagnostics returns the entries the parser skipped during the load, in path
// order. They are non-fatal by definition, so a bundle exists and can report
// its own degradation. The returned slice is a snapshot: writing to it does not
// touch the bundle.
pub fn (b &Bundle) diagnostics() []ParseError {
	return b.diagnostics.clone()
}

// register_function adds a custom formatting function that a Fluent placeable
// calls by name, for example `{ UPPER($name) }`. The name starts with an
// uppercase ASCII letter, the Fluent convention that separates a function call
// from a message reference with arguments. Register every function before the
// bundle is shared: the map is not synchronized and a Localizer reads it on
// every render. The built-in NUMBER and DATETIME names are reserved.
pub fn (mut b Bundle) register_function(name string, f FormatFunction) ! {
	if name == '' {
		return IntlError{
			kind:    .invalid_data
			message: 'register_function: the name must not be empty'
		}
	}
	if name[0] < `A` || name[0] > `Z` {
		return IntlError{
			kind:    .invalid_data
			message: 'register_function: the name must start with an uppercase letter'
		}
	}
	if name == number_function || name == datetime_function {
		return IntlError{
			kind:    .invalid_data
			message: 'register_function: "${name}" is a built-in function'
		}
	}
	if name in b.functions {
		return IntlError{
			kind:    .invalid_data
			message: 'register_function: "${name}" is already registered'
		}
	}
	b.functions[name] = f
}

// check_duplicate_ids rejects a merged resource that holds two messages with
// one id, two terms with one id, or one entry that repeats an attribute name.
// Messages and terms have separate namespaces, so `a` and `-a` may coexist;
// tag names the locale in the error. Duplicates are only visible after the
// merge, which is why this is a load error and not a parse diagnostic.
fn check_duplicate_ids(resource parser.Resource, tag string) ! {
	mut messages := map[string]bool{}
	for message in resource.messages {
		if message.id in messages {
			return IntlError{
				kind:    .duplicate_id
				message: 'locale "${tag}": duplicate message id "${message.id}"'
			}
		}
		messages[message.id] = true
		check_duplicate_attributes(message.attributes, 'message', message.id, tag)!
	}
	mut terms := map[string]bool{}
	for term in resource.terms {
		if term.id in terms {
			return IntlError{
				kind:    .duplicate_id
				message: 'locale "${tag}": duplicate term id "-${term.id}"'
			}
		}
		terms[term.id] = true
		check_duplicate_attributes(term.attributes, 'term', '-${term.id}', tag)!
	}
}

// check_duplicate_attributes rejects an entry that names one attribute twice.
fn check_duplicate_attributes(attributes []parser.Attribute, entry_kind string, id string, tag string) ! {
	if attributes.len < 2 {
		return
	}
	mut names := map[string]bool{}
	for attribute in attributes {
		if attribute.name in names {
			return IntlError{
				kind:    .duplicate_id
				message: 'locale "${tag}": duplicate attribute ".${attribute.name}" on ${entry_kind} "${id}"'
			}
		}
		names[attribute.name] = true
	}
}

// is_absolute_resource_path reports whether path leaves the locale directory
// before normalization: a leading separator or a Windows drive prefix.
fn is_absolute_resource_path(path string) bool {
	if path.starts_with('/') || path.starts_with('\\') {
		return true
	}
	if path.len < 2 || path[1] != `:` {
		return false
	}
	c := path[0]
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)
}

// resource_tag returns the normalized locale tag of a loader path: the file
// name without '.ftl' at the top level, the directory name one level down.
fn resource_tag(path string) !string {
	if is_absolute_resource_path(path) {
		return IntlError{
			kind:    .invalid_path
			message: 'resource path "${path}" must be relative to the locale directory'
		}
	}
	mut segments := []string{}
	for segment in path.replace('\\', '/').split('/') {
		match segment {
			'', '.' {}
			'..' {
				return IntlError{
					kind:    .invalid_path
					message: 'resource path "${path}" must stay inside the locale directory'
				}
			}
			else {
				segments << segment
			}
		}
	}
	if segments.len == 0 || segments.len > 2 {
		return IntlError{
			kind:    .invalid_path
			message: 'resource path "${path}" must be "<tag>.ftl" or "<tag>/<file>.ftl"'
		}
	}
	name := segments[segments.len - 1]
	if !name.ends_with('.ftl') {
		return IntlError{
			kind:    .invalid_path
			message: 'resource path "${path}" must end with ".ftl"'
		}
	}
	raw_tag := if segments.len == 2 { segments[0] } else { name[..name.len - 4] }
	locale := parse_locale(raw_tag) or {
		return IntlError{
			kind:    .invalid_locale
			message: 'resource path "${path}": ${err.msg()}'
		}
	}
	return locale.str()
}

// default_locale_tag normalizes the configured default locale and checks the
// bundle invariant: it must name one of the loaded locales. tags is sorted.
fn default_locale_tag(raw string, tags []string) !string {
	if raw == '' {
		return IntlError{
			kind:    .invalid_locale
			message: 'default_locale is required'
		}
	}
	locale := parse_locale(raw) or {
		return IntlError{
			kind:    .invalid_locale
			message: 'invalid default_locale "${raw}": ${err.msg()}'
		}
	}
	tag := locale.str()
	if tag !in tags {
		available := if tags.len == 0 { 'none' } else { tags.join(', ') }
		return IntlError{
			kind:    .invalid_locale
			message: 'default locale "${tag}" is not loaded (available: ${available})'
		}
	}
	return tag
}

// load_dir loads every '<tag>.ftl' and '<tag>/<file>.ftl' under path, merging
// the resources of one locale into one. Other entries, including symbolic
// links, are ignored.
// config.default_locale is used when a requested locale is not available.
pub fn load_dir(path string, config LoaderConfig) !&Bundle {
	if path == '' {
		return IntlError{
			kind:    .invalid_path
			message: 'locale directory is required'
		}
	}
	if !os.is_dir(path) {
		return IntlError{
			kind:    .invalid_path
			message: 'locale directory "${path}" is not a directory'
		}
	}
	mut files := map[string]string{}
	for entry in dir_entries(path)! {
		if entry.starts_with('.') {
			continue
		}
		full := os.join_path(path, entry)
		if os.is_link(full) {
			continue
		}
		if os.is_dir(full) {
			for name in dir_entries(full)! {
				if name.starts_with('.') || !name.ends_with('.ftl') {
					continue
				}
				file := os.join_path(full, name)
				if os.is_link(file) {
					continue
				}
				files['${entry}/${name}'] = read_locale_file(file)!
			}
		} else if entry.ends_with('.ftl') {
			files[entry] = read_locale_file(full)!
		}
	}
	// The walker only collects paths and reads them; the path grammar, the merge
	// order and the default-locale check stay in load_files.
	return load_files(files, config)
}

// dir_entries lists a directory in sorted order, so the walk does not depend on
// the file system's order.
fn dir_entries(path string) ![]string {
	mut entries := os.ls(path) or {
		return IntlError{
			kind:    .io
			message: 'cannot list "${path}": ${err.msg()}'
		}
	}
	entries.sort()
	return entries
}

// read_locale_file reads one Fluent file, naming it in the error. The size is
// checked before the read, so a huge file never reaches memory.
fn read_locale_file(path string) !string {
	info := os.stat(path) or {
		return IntlError{
			kind:    .io
			message: 'cannot read "${path}": ${err.msg()}'
		}
	}
	if info.size > parser.max_resource_bytes {
		return IntlError{
			kind:    .invalid_data
			message: 'cannot read "${path}": the file is too large (${info.size} bytes, max ${parser.max_resource_bytes})'
		}
	}
	return os.read_file(path) or {
		return IntlError{
			kind:    .io
			message: 'cannot read "${path}": ${err.msg()}'
		}
	}
}

// must_embedded loads translations embedded with $embed_file and panics if they
// cannot be loaded. Each file must be embedded as '<dir>/<path>'; without -prod
// the bytes are not embedded and are read from disk at startup instead.
pub fn must_embedded(dir string, files []embed_file.EmbedFileData, config LoaderConfig) &Bundle {
	return load_embedded(dir, files, config) or { panic(err.msg()) }
}

// load_embedded is the fallible half of must_embedded: it reads every embedded
// file, which is the only check that the data is present, and loads the bundle.
fn load_embedded(dir string, files []embed_file.EmbedFileData, config LoaderConfig) !&Bundle {
	mut texts := map[string]string{}
	for file in files {
		texts[embedded_key(file.path, dir)!] = file.to_string()
	}
	return load_files(texts, config)
}

// embedded_key is the path of an embedded file relative to dir, which is the key
// load_files expects: '<tag>.ftl' or '<tag>/<file>.ftl'.
fn embedded_key(path string, dir string) !string {
	prefix := dir.replace('\\', '/').trim_right('/')
	normalized := path.replace('\\', '/')
	if prefix == '' {
		return normalized
	}
	if !normalized.starts_with('${prefix}/') {
		return IntlError{
			kind:    .invalid_path
			message: 'embedded file "${path}" is not under "${dir}"'
		}
	}
	return normalized[prefix.len + 1..]
}

// localizer creates a Localizer for the requested tag. The tag is negotiated
// against the loaded locales through the fallback chain (ru-RU -> ru ->
// default), so a locale the bundle does not have resolves to the closest one it
// does. An invalid tag and a default locale that is not loaded are errors.
pub fn (b &Bundle) localizer(tag string, config LocalizerConfig) !&Localizer {
	locale := parse_locale(tag)!
	// The bundle's own default was validated at load, so only a per-request
	// override needs the full check against the loaded tags.
	default_tag := if config.default_locale == '' {
		if b.default_locale == '' {
			return IntlError{
				kind:    .invalid_locale
				message: 'default_locale is required'
			}
		}
		b.default_locale
	} else {
		default_locale_tag(config.default_locale, b.tags)!
	}
	fallbacks := fallback_chain(b, locale, default_tag)
	return &Localizer{
		bundle:               b
		locale:               fallbacks[0]
		fallbacks:            fallbacks
		missing_key_behavior: config.missing_key_behavior
		bidi:                 config.bidi_isolation
	}
}

// has_locale reports whether the bundle has translations for the tag, which is
// normalized first, so 'EN' and 'en' are the same question.
pub fn (b &Bundle) has_locale(tag string) bool {
	locale := parse_locale(tag) or { return false }
	return locale.str() in b.resources
}

// locales returns the tags the bundle has translations for, sorted. The
// returned slice is a snapshot: writing to it does not touch the bundle.
pub fn (b &Bundle) locales() []string {
	return b.tags.clone()
}
