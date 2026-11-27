module cldr

import intl
import os
import strconv

// NumberSample is one CLDR number vector: the locale, the format style, the
// input value and the text CLDR expects.
struct NumberSample {
	tag      string
	format   string
	input    string
	value    f64
	expected string
}

// number_samples_path returns the fixture under testdata/, which sits outside
// this package directory.
fn number_samples_path() string {
	return os.join_path(@VMODROOT, 'testdata', 'numbers', 'cldr49_number_samples.tsv')
}

// parse_number_samples reads the tab-separated fixture: locale, format, input
// and expected text, with '#' comment lines. A malformed row is an error, not a
// skipped sample, so a fixture typo cannot silently shrink the run.
fn parse_number_samples(fixture string) ![]NumberSample {
	mut samples := []NumberSample{}
	mut line_number := 0
	for line in fixture.split_into_lines() {
		line_number++
		trimmed := line.trim_space()
		if trimmed == '' || trimmed.starts_with('#') {
			continue
		}
		fields := line.split('\t')
		if fields.len != 4 {
			return error('line ${line_number}: expected 4 tab-separated fields, got ${fields.len}')
		}
		tag := fields[0].trim_space()
		format := fields[1].trim_space()
		input := fields[2].trim_space()
		if format != 'decimal' && format != 'percent' {
			return error('line ${line_number}: unknown number format "${format}"')
		}
		if tag !in ['en', 'ru', 'es', 'pl'] {
			return error('line ${line_number}: unknown locale "${tag}"')
		}
		value := strconv.atof64(input) or {
			return error('line ${line_number}: "${input}" is not a number')
		}
		samples << NumberSample{
			tag:      tag
			format:   format
			input:    input
			value:    value
			expected: fields[3]
		}
	}
	return samples
}

fn read_number_samples() ![]NumberSample {
	return parse_number_samples(os.read_file(number_samples_path())!)
}

// number_conformance_bundle loads one message per locale with the generated
// data. It is local so this file also compiles as a standalone `v test` run.
fn number_conformance_bundle() !&intl.Bundle {
	return intl.load_files({
		'en.ftl': 'a = A'
		'ru.ftl': 'a = A'
		'es.ftl': 'a = A'
		'pl.ftl': 'a = A'
	}, default_locale: 'en', locale_data: all())
}

@[assert_continues]
fn test_cldr_number_samples() ! {
	b := number_conformance_bundle()!
	for c in read_number_samples()! {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		mut got := ''
		if c.format == 'percent' {
			got = l.percent(c.value)
		} else {
			got = l.number(c.value)
		}
		assert got == c.expected, '${c.tag} ${c.format} ${c.input}: expected "${c.expected}", got "${got}"'
	}
}

// test_cldr_number_samples_are_complete keeps the conformance test honest: a
// parser that drops rows, or a fixture that loses a locale or a style, would
// otherwise pass with fewer cases than the CLDR set has.
fn test_cldr_number_samples_are_complete() ! {
	samples := read_number_samples()!
	assert samples.len == 24, 'fixture: expected 24 samples, got ${samples.len}'
	mut counts := map[string]int{}
	for c in samples {
		key := '${c.tag}/${c.format}'
		counts[key] = (counts[key] or { 0 }) + 1
	}
	for key, want in {
		'en/decimal': 5
		'en/percent': 5
		'ru/decimal': 5
		'ru/percent': 5
		'es/decimal': 2
		'pl/decimal': 2
	} {
		got := counts[key] or { 0 }
		assert got == want, '${key}: expected ${want} samples, got ${got}'
	}
}

fn test_parse_number_samples_rejects_bad_fixture() {
	bad := [
		BadNumberFixture{'en\tdecimal\t1.0', 'expected 4 tab-separated fields'},
		BadNumberFixture{'en\tscientific\t1.0\t1', 'unknown number format'},
		BadNumberFixture{'de\tdecimal\t1.0\t1', 'unknown locale'},
		BadNumberFixture{'en\tdecimal\tone\t1', 'is not a number'},
	]
	for c in bad {
		parse_number_samples(c.input) or {
			assert err.msg().contains(c.expected), "'${c.input}': expected an error containing '${c.expected}', got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error, got samples"
	}
}

struct BadNumberFixture {
	input    string
	expected string
}
