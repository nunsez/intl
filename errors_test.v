module intl

import os
import parser
import rand
import intl.internal.testfix

// errors_test_bundle loads one en resource, so a test only describes the source
// whose error it checks.
fn errors_test_bundle(source string) &Bundle {
	return load_files({
		'en.ftl': source
	}, default_locale: 'en') or { panic('load_files: unexpected error "${err.msg()}"') }
}

// errors_test_localizer returns a localizer over the given bundle, so a render
// case does not repeat the load.
fn errors_test_localizer(source string) &Localizer {
	return errors_test_bundle(source).localizer('en') or {
		panic('localizer: unexpected error "${err.msg()}"')
	}
}

struct RenderErrorCase {
	name     string
	source   string
	args     map[string]Value
	expected string
}

fn render_error_cases() []RenderErrorCase {
	return [
		RenderErrorCase{
			name:     'missing variable'
			source:   'm = { $missing }'
			expected: 'render: unknown variable "$missing"'
		},
		RenderErrorCase{
			name:     'unknown function'
			source:   'm = { NOPE() }'
			expected: 'render: unknown function "NOPE"'
		},
		RenderErrorCase{
			name:     'wrong argument type'
			source:   'm = { NUMBER($s) }'
			args:     {
				's': 'text'
			}
			expected: 'render: NUMBER expects a number, got string'
		},
		RenderErrorCase{
			name:     'unknown term reference'
			source:   'm = { -nope }'
			expected: 'render: unknown term "-nope"'
		},
	]
}

@[assert_continues]
fn test_render_errors_are_classified() {
	for c in render_error_cases() {
		l := errors_test_localizer(c.source)
		l.tr_opt('m', c.args) or {
			assert err is IntlError, '${c.name}: expected IntlError, got "${err.msg()}"'
			assert err.kind == .render, '${c.name}: expected kind render, got ${err.kind}'
			assert err.msg() == c.expected, '${c.name}: expected "${c.expected}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected an error'
	}
}

fn errors_failing_function(_ FormatArgs) !string {
	return IntlError{ message: 'BOOM: failed on purpose' }
}

fn test_a_custom_function_error_is_a_render_error() {
	b := load_files({
		'en.ftl': 'm = { BOOM() }'
	},
		default_locale: 'en'
		functions:      {
			'BOOM': errors_failing_function
		}
	) or {
		assert false, 'load_files: ${err.msg()}'
		return
	}
	l := b.localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	l.tr_opt('m', {}) or {
		assert err is IntlError, 'expected IntlError, got "${err.msg()}"'
		assert err.kind == .render, 'expected kind render, got ${err.kind}'
		assert err.msg() == 'BOOM: failed on purpose', 'unexpected message "${err.msg()}"'
		return
	}
	assert false, 'expected an error'
}

fn test_a_missing_key_is_classified() {
	l := errors_test_bundle('m = value').localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	l.tr_opt('nope', {}) or {
		assert err is IntlError, 'expected IntlError, got "${err.msg()}"'
		assert err.kind == .missing_key, 'expected kind missing_key, got ${err.kind}'
		return
	}
	assert false, 'expected an error'
}

fn test_an_invalid_locale_is_classified() {
	parse_locale('') or {
		assert err is IntlError, 'parse_locale: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_locale, 'parse_locale: expected kind invalid_locale, got ${err.kind}'
		return
	}
	assert false, 'parse_locale: expected an error'
}

fn test_an_invalid_path_is_classified() {
	load_files({
		'/en.ftl': 'm = value'
	}, default_locale: 'en') or {
		assert err is IntlError, 'absolute path: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_path, 'absolute path: expected kind invalid_path, got ${err.kind}'
		return
	}
	assert false, 'absolute path: expected an error'
}

fn test_invalid_data_is_classified() {
	big := '# ' + 'x'.repeat(parser.max_resource_bytes)
	load_files({
		'en.ftl': big
	}, default_locale: 'en') or {
		assert err is IntlError, 'overlong resource: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'overlong resource: expected kind invalid_data, got ${err.kind}'
		return
	}
	assert false, 'overlong resource: expected an error'
}

fn test_an_io_error_is_classified() {
	missing := os.join_path(os.temp_dir(), 'intl_missing_${rand.ulid()}.ftl')
	read_locale_file(missing) or {
		assert err is IntlError, 'missing file: expected IntlError, got "${err.msg()}"'
		assert err.kind == .io, 'missing file: expected kind io, got ${err.kind}'
		return
	}
	assert false, 'missing file: expected an error'
}

fn test_an_unsupported_field_is_classified() {
	load_files({
		'en.ftl': 'm = value'
	},
		default_locale: 'en'
		locale_data:    [
			LocaleData{
				tag:           'en'
				plural_rule:   testfix.plural_en
				date_patterns: {
					'short': 'G y'
				}
			},
		]
	) or {
		assert err is IntlError, 'unsupported field: expected IntlError, got "${err.msg()}"'
		assert err.kind == .unsupported, 'unsupported field: expected kind unsupported, got ${err.kind}'
		return
	}
	assert false, 'unsupported field: expected an error'
}

fn test_a_duplicate_tag_is_classified() {
	load_files({
		'en.ftl': 'm = value'
	},
		default_locale: 'en'
		locale_data:    [
			LocaleData{
				tag:         'en'
				plural_rule: testfix.plural_en
			},
			LocaleData{
				tag:         'EN'
				plural_rule: testfix.plural_en
			},
		]
	) or {
		assert err is IntlError, 'duplicate tag: expected IntlError, got "${err.msg()}"'
		assert err.kind == .duplicate_id, 'duplicate tag: expected kind duplicate_id, got ${err.kind}'
		return
	}
	assert false, 'duplicate tag: expected an error'
}

fn test_a_missing_key_error_carries_the_id_and_locale() {
	l := errors_test_bundle('m = value').localizer('en') or {
		assert false, 'localizer: ${err.msg()}'
		return
	}
	l.tr_opt('nope', {}) or {
		assert err is IntlError, 'expected IntlError, got "${err.msg()}"'
		assert err.id == 'nope', 'id: expected "nope", got "${err.id}"'
		assert err.locale == 'en', 'locale: expected "en", got "${err.locale}"'
		return
	}
	assert false, 'expected an error'
}

fn test_a_duplicate_id_error_carries_the_id_and_locale() {
	load_files({
		'en.ftl': 'm = one\nm = two'
	}, default_locale: 'en') or {
		assert err is IntlError, 'expected IntlError, got "${err.msg()}"'
		assert err.id == 'm', 'id: expected "m", got "${err.id}"'
		assert err.locale == 'en', 'locale: expected "en", got "${err.locale}"'
		return
	}
	assert false, 'expected an error'
}

fn test_an_invalid_path_error_carries_the_path() {
	load_files({
		'/en.ftl': 'm = value'
	}, default_locale: 'en') or {
		assert err is IntlError, 'expected IntlError, got "${err.msg()}"'
		assert err.path == '/en.ftl', 'path: expected "/en.ftl", got "${err.path}"'
		return
	}
	assert false, 'expected an error'
}
