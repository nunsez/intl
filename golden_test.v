module intl

import os
import strconv
import intl.internal.testfix

// golden_dir holds the <name>.ftl + <name>.out corpus. Every fixture renders
// its `golden` message and must reproduce the .out file byte for byte, except
// for the single line ending that terminates the file.
const golden_dir = 'testdata/fluent'

// golden_locale_data is the data a fixture may render with: the hand-written
// English and Russian rules. A fixture picks one through `# golden: locale=`.
fn golden_locale_data() []LocaleData {
	return [
		LocaleData{
			tag:         'en'
			plural_rule: testfix.plural_en
		},
		LocaleData{
			tag:         'ru'
			plural_rule: testfix.plural_ru
		},
	]
}

// GoldenHeader is the test metadata a .ftl fixture declares in comments.
struct GoldenHeader {
mut:
	locale string
	args   map[string]Value
}

// parse_golden_header reads `# golden: key=value` comments. Only `locale` and
// `args` are known, so a typo fails the fixture instead of being ignored.
fn parse_golden_header(text string, name string) !GoldenHeader {
	mut header := GoldenHeader{
		locale: 'en'
	}
	mut seen := map[string]bool{}
	for line in text.split_into_lines() {
		if !line.starts_with('# golden:') {
			continue
		}
		directive := line['# golden:'.len..].trim_space()
		dkey, draw := directive.split_once('=') or {
			return error('${name}: malformed golden directive "${line}"')
		}
		key := dkey.trim_space()
		raw := draw.trim_space()
		if key in seen {
			return error('${name}: duplicate golden directive "${key}"')
		}
		seen[key] = true
		match key {
			'locale' { header.locale = raw }
			'args' { header.args = parse_golden_args(raw, name)! }
			else {
				return error('${name}: unknown golden directive "${key}"')
			}
		}
	}
	return header
}

// parse_golden_args reads the comma-separated `name=value` list of an `args`
// directive. Values are unquoted, so a value cannot contain a comma.
fn parse_golden_args(raw string, name string) !map[string]Value {
	mut args := map[string]Value{}
	if raw == '' {
		return args
	}
	for entry in raw.split(',') {
		pair := entry.trim_space()
		pkey, pvalue := pair.split_once('=') or {
			return error('${name}: malformed golden argument "${pair}"')
		}
		key := pkey.trim_space()
		value := pvalue.trim_space()
		if key == '' || value == '' {
			return error('${name}: malformed golden argument "${pair}"')
		}
		if key in args {
			return error('${name}: duplicate golden argument "${key}"')
		}
		args[key] = golden_value(value, name)!
	}
	return args
}

// golden_value maps an unquoted directive value to a Value: a literal with a
// dot keeps its visible fraction digits as a Number, an integer is an int,
// true and false are bools, everything else is a string.
fn golden_value(text string, name string) !Value {
	if text in ['true', 'false'] {
		return Value(text == 'true')
	}
	if text.contains('.') {
		n := num_str(text) or {
			return error('${name}: invalid golden number "${text}": ${err.msg()}')
		}
		return Value(n)
	}
	if text.bytes().all((it >= `0` && it <= `9`) || it == `-`) {
		return Value(strconv.atoi(text) or {
			return error('${name}: invalid golden integer "${text}": ${err.msg()}')
		})
	}
	return Value(text)
}

// golden_names lists the fixture names in sorted order.
fn golden_names() ![]string {
	entries := os.ls(golden_dir) or {
		return error('cannot list ${golden_dir}: ${err.msg()}')
	}
	mut names := []string{}
	for entry in entries {
		if entry.ends_with('.ftl') {
			names << entry[..entry.len - 4]
		}
	}
	names.sort()
	return names
}

// golden_expected returns the .out content without its single final line
// ending, so a fixture can still pin an output that ends with a newline.
fn golden_expected(text string, name string) !string {
	if text.ends_with('\r\n') {
		return text[..text.len - 2]
	}
	if text.ends_with('\n') {
		return text[..text.len - 1]
	}
	return error('${name}: .out must end with a line ending')
}

// render_golden loads one fixture, renders its `golden` message and returns the
// actual and the expected text.
fn render_golden(name string) !(string, string) {
	ftl := os.read_file(os.join_path(golden_dir, '${name}.ftl')) or {
		return error('${name}: cannot read the fixture: ${err.msg()}')
	}
	out := os.read_file(os.join_path(golden_dir, '${name}.out')) or {
		return error('${name}: cannot read the expected output: ${err.msg()}')
	}
	header := parse_golden_header(ftl, name)!
	bundle := load_files({
		'${header.locale}.ftl': ftl
	}, default_locale: header.locale, locale_data: golden_locale_data())!
	localizer := bundle.localizer(header.locale, bidi_isolation: .off)!
	got := localizer.tr_opt('golden', header.args)!
	return got, golden_expected(out, name)!
}

@[assert_continues]
fn test_golden_fluent_corpus() {
	names := golden_names() or {
		assert false, 'golden: ${err.msg()}'
		return
	}
	assert names.len > 0, 'golden: no fixtures in ${golden_dir}'
	for name in names {
		got, expected := render_golden(name) or {
			assert false, '${name}: ${err.msg()}'
			continue
		}
		assert got == expected, '${name}: expected "${expected}", got "${got}"'
	}
}

@[assert_continues]
fn test_golden_fixtures_are_paired() {
	entries := os.ls(golden_dir) or {
		assert false, 'golden: cannot list ${golden_dir}: ${err.msg()}'
		return
	}
	for entry in entries {
		if entry.ends_with('.ftl') {
			out := '${entry[..entry.len - 4]}.out'
			assert out in entries, '${entry}: expected a paired "${out}"'
		} else if entry.ends_with('.out') {
			ftl := '${entry[..entry.len - 4]}.ftl'
			assert ftl in entries, '${entry}: expected a paired "${ftl}"'
		}
	}
}

struct GoldenHeaderErrorCase {
	name     string
	input    string
	expected string
}

const golden_header_error_cases = [
	GoldenHeaderErrorCase{
		name:     'unknown directive'
		input:    '# golden: local=ru\n'
		expected: 'unknown golden directive "local"'
	},
	GoldenHeaderErrorCase{
		name:     'duplicate directive'
		input:    '# golden: locale=en\n# golden: locale=ru\n'
		expected: 'duplicate golden directive "locale"'
	},
	GoldenHeaderErrorCase{
		name:     'directive without a value'
		input:    '# golden: locale\n'
		expected: 'malformed golden directive'
	},
	GoldenHeaderErrorCase{
		name:     'argument without a value'
		input:    '# golden: args=count=\n'
		expected: 'malformed golden argument "count="'
	},
]

@[assert_continues]
fn test_parse_golden_header_rejects_bad_directives() {
	for c in golden_header_error_cases {
		parse_golden_header(c.input, 'case') or {
			assert err.msg().contains(c.expected), '${c.name}: expected "${c.expected}", got "${err.msg()}"'
			continue
		}
		assert false, '${c.name}: expected an error'
	}
}
