module cldr

import intl
import os
import strconv

// OrdinalSample is one CLDR ordinal vector: the locale, the input value and the
// text CLDR expects.
struct OrdinalSample {
	tag      string
	input    int
	expected string
}

// ordinal_samples_path returns the fixture under testdata/, which sits outside
// this package directory.
fn ordinal_samples_path() string {
	return os.join_path(@VMODROOT, 'testdata', 'ordinals', 'cldr49_ordinal_samples.tsv')
}

// parse_ordinal_samples reads the tab-separated fixture: locale, input and
// expected text, with '#' comment lines. A malformed row is an error, not a
// skipped sample, so a fixture typo cannot silently shrink the run.
fn parse_ordinal_samples(fixture string) ![]OrdinalSample {
	mut samples := []OrdinalSample{}
	mut line_number := 0
	for line in fixture.split_into_lines() {
		line_number++
		trimmed := line.trim_space()
		if trimmed == '' || trimmed.starts_with('#') {
			continue
		}
		fields := line.split('\t')
		if fields.len != 3 {
			return error('line ${line_number}: expected 3 tab-separated fields, got ${fields.len}')
		}
		tag := fields[0].trim_space()
		if tag == '' {
			return error('line ${line_number}: the locale is empty')
		}
		input := fields[1].trim_space()
		value := strconv.atoi(input) or {
			return error('line ${line_number}: "${input}" is not an integer')
		}
		samples << OrdinalSample{
			tag:      tag
			input:    value
			expected: fields[2]
		}
	}
	return samples
}

fn read_ordinal_samples() ![]OrdinalSample {
	return parse_ordinal_samples(os.read_file(ordinal_samples_path())!)
}

// ordinal_data_for returns the generated data of one locale, or none when the
// tag is not shipped.
fn ordinal_data_for(tag string) ?intl.LocaleData {
	for data in all() {
		if data.tag == tag {
			return data
		}
	}
	return none
}

// ordinal_conformance_bundle loads one message per locale with the generated
// data. It is local so this file also compiles as a standalone `v test` run.
fn ordinal_conformance_bundle() !&intl.Bundle {
	mut files := map[string]string{}
	for data in all() {
		files['${data.tag}.ftl'] = 'a = A'
	}
	return intl.load_files(files, default_locale: 'en', locale_data: all())
}

// ordinal_text renders one sample from the generated affixes: the decimal
// formatter prints the number and the ordinal plural rule picks the suffix when
// the locale has one per category.
fn ordinal_text(l &intl.Localizer, data intl.LocaleData, n int) string {
	mut suffix := data.ordinal.suffix
	if data.ordinal.suffixes.len > 0 {
		category := data.plural_rule(intl.num(n), .ordinal).str()
		suffix = data.ordinal.suffixes[category] or { data.ordinal.suffixes['other'] or { '' } }
	}
	return data.ordinal.prefix + l.number(f64(n)) + suffix
}

@[assert_continues]
fn test_cldr_ordinal_samples() ! {
	b := ordinal_conformance_bundle()!
	for c in read_ordinal_samples()! {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		data := ordinal_data_for(c.tag) or {
			assert false, '${c.tag} ${c.input}: expected a known locale, got none'
			continue
		}
		got := ordinal_text(l, data, c.input)
		assert got == c.expected, '${c.tag} ${c.input}: expected "${c.expected}", got "${got}"'
	}
}

// test_cldr_ordinal_samples_are_complete keeps the conformance test honest: a
// parser that drops rows, or a fixture that loses a locale, would otherwise
// pass with fewer cases than the pinned set has.
fn test_cldr_ordinal_samples_are_complete() ! {
	samples := read_ordinal_samples()!
	assert samples.len == 54, 'fixture: expected 54 samples, got ${samples.len}'
	mut counts := map[string]int{}
	for c in samples {
		counts[c.tag] = (counts[c.tag] or { 0 }) + 1
	}
	expected := {
		'ar': 3
		'de': 3
		'en': 9
		'es': 5
		'fr': 5
		'hi': 9
		'ja': 4
		'ko': 3
		'pl': 3
		'pt': 4
		'ru': 3
		'zh': 3
	}
	for data in all() {
		want := expected[data.tag] or { 0 }
		got := counts[data.tag] or { 0 }
		assert got == want, '${data.tag}: expected ${want} samples, got ${got}'
	}
}

fn test_parse_ordinal_samples_rejects_bad_fixture() {
	bad := [
		BadOrdinalFixture{'en\t1', 'expected 3 tab-separated fields'},
		BadOrdinalFixture{'\t1\t1st', 'the locale is empty'},
		BadOrdinalFixture{'en\tfirst\t1st', 'is not an integer'},
	]
	for c in bad {
		parse_ordinal_samples(c.input) or {
			assert err.msg().contains(c.expected), "'${c.input}': expected an error containing '${c.expected}', got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error, got samples"
	}
}

struct BadOrdinalFixture {
	input    string
	expected string
}
