module cldr

import intl
import os
import strconv

// OrdinalSample is one CLDR ordinal vector: the locale, the input value, the
// gender the affixes agree with and the text CLDR expects.
struct OrdinalSample {
	tag      string
	input    int
	gender   ?intl.OrdinalGender
	expected string
}

// ordinal_gender_names are the values of the fixture's gender column; '-' asks
// for the default form.
const ordinal_gender_names = ['-', 'masculine', 'feminine', 'neuter']

// parse_ordinal_gender maps the fixture's gender column to the API enum. The
// caller validates the name first, so only 'neuter' is left as the else branch.
fn parse_ordinal_gender(gender string) ?intl.OrdinalGender {
	if gender == '-' {
		return none
	}
	return match gender {
		'masculine' { intl.OrdinalGender.masculine }
		'feminine' { intl.OrdinalGender.feminine }
		else { intl.OrdinalGender.neuter }
	}
}

// ordinal_samples_path returns the fixture under testdata/, which sits outside
// this package directory.
fn ordinal_samples_path() string {
	return os.join_path(@VMODROOT, 'testdata', 'ordinals', 'cldr49_ordinal_samples.tsv')
}

// parse_ordinal_samples reads the tab-separated fixture: locale, input, gender
// and expected text, with '#' comment lines. A malformed row is an error, not a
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
		if fields.len != 4 {
			return error('line ${line_number}: expected 4 tab-separated fields, got ${fields.len}')
		}
		tag := fields[0].trim_space()
		if tag == '' {
			return error('line ${line_number}: the locale is empty')
		}
		input := fields[1].trim_space()
		value := strconv.atoi(input) or {
			return error('line ${line_number}: "${input}" is not an integer')
		}
		gender_name := fields[2].trim_space()
		if gender_name !in ordinal_gender_names {
			return error('line ${line_number}: unknown gender "${gender_name}"')
		}
		samples << OrdinalSample{
			tag:      tag
			input:    value
			gender:   parse_ordinal_gender(gender_name)
			expected: fields[3]
		}
	}
	return samples
}

fn read_ordinal_samples() ![]OrdinalSample {
	return parse_ordinal_samples(os.read_file(ordinal_samples_path())!)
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

@[assert_continues]
fn test_cldr_ordinal_samples() ! {
	b := ordinal_conformance_bundle()!
	for c in read_ordinal_samples()! {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := if gender := c.gender {
			l.ordinal(c.input, gender: gender)
		} else {
			l.ordinal(c.input)
		}
		assert got == c.expected, '${c.tag} ${c.input}: expected "${c.expected}", got "${got}"'
	}
}

// test_cldr_ordinal_samples_are_complete keeps the conformance test honest: a
// parser that drops rows, or a fixture that loses a locale, would otherwise
// pass with fewer cases than the pinned set has.
fn test_cldr_ordinal_samples_are_complete() ! {
	samples := read_ordinal_samples()!
	assert samples.len == 85, 'fixture: expected 85 samples, got ${samples.len}'
	mut counts := map[string]int{}
	for c in samples {
		counts[c.tag] = (counts[c.tag] or { 0 }) + 1
	}
	expected := {
		'ar': 3
		'de': 5
		'en': 11
		'es': 10
		'fr': 9
		'hi': 17
		'ja': 4
		'ko': 3
		'pl': 3
		'pt': 7
		'ru': 10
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
		BadOrdinalFixture{'en\t1\t-', 'expected 4 tab-separated fields'},
		BadOrdinalFixture{'\t1\t-\t1st', 'the locale is empty'},
		BadOrdinalFixture{'en\tfirst\t-\t1st', 'is not an integer'},
		BadOrdinalFixture{'en\t1\tfemale\t1st', 'unknown gender "female"'},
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
