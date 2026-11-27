module cldr

import intl
import os
import strconv

// number_samples_tags lists the shipped locales the fixture must cover. It is
// duplicated in the date fixture because V compiles each test file separately.
const number_samples_tags = ['ar', 'de', 'en', 'es', 'fr', 'hi', 'ja', 'ko', 'pl', 'pt', 'ru',
	'zh']!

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
		if tag !in number_samples_tags {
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
	mut files := map[string]string{}
	for data in all() {
		files['${data.tag}.ftl'] = 'a = A'
	}
	return intl.load_files(files, default_locale: 'en', locale_data: all())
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
// otherwise pass with fewer cases than the CLDR set has. Every shipped locale
// needs decimal and percent rows plus the 4- and 5-digit grouping pair.
fn test_cldr_number_samples_are_complete() ! {
	samples := read_number_samples()!
	mut counts := map[string]int{}
	mut decimals := map[string][]string{}
	mut seen := map[string]bool{}
	for c in samples {
		seen[c.tag] = true
		counts['${c.tag}/${c.format}'] = (counts['${c.tag}/${c.format}'] or { 0 }) + 1
		if c.format == 'decimal' {
			decimals[c.tag] << c.input
		}
	}
	shipped := all().map(it.tag)
	for tag in shipped {
		assert tag in number_samples_tags, 'fixture: missing tag "${tag}" in the parser allow-list'
		assert seen[tag] or { false }, 'fixture: missing locale "${tag}"'
		assert (counts['${tag}/decimal'] or { 0 }) >= 2, 'fixture: ${tag} needs decimal rows'
		assert (counts['${tag}/percent'] or { 0 }) >= 1, 'fixture: ${tag} needs a percent row'
		inputs := decimals[tag] or { []string{} }
		for value in ['1234', '12345'] {
			assert value in inputs, 'fixture: ${tag} needs the grouping value ${value}'
		}
	}
	for tag in number_samples_tags {
		assert tag in shipped, 'fixture: parser allow-list has an unshipped tag "${tag}"'
	}
}

fn test_parse_number_samples_rejects_bad_fixture() {
	bad := [
		BadNumberFixture{'en\tdecimal\t1.0', 'expected 4 tab-separated fields'},
		BadNumberFixture{'en\tscientific\t1.0\t1', 'unknown number format'},
		BadNumberFixture{'it\tdecimal\t1.0\t1', 'unknown locale'},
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
