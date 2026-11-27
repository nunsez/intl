module cldr

import intl
import os
import strconv

// SpelloutSample is one CLDR spellout vector: the locale, the input value and
// the text CLDR expects.
struct SpelloutSample {
	tag      string
	input    int
	expected string
}

// spellout_samples_path returns the fixture under testdata/, which sits outside
// this package directory.
fn spellout_samples_path() string {
	return os.join_path(@VMODROOT, 'testdata', 'spellout', 'cldr49_spellout_samples.tsv')
}

// parse_spellout_samples reads the tab-separated fixture: locale, input and
// expected text, with '#' comment lines. A malformed row is an error, not a
// skipped sample, so a fixture typo cannot silently shrink the run.
fn parse_spellout_samples(fixture string) ![]SpelloutSample {
	mut samples := []SpelloutSample{}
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
		value := strconv.atoi64(input) or {
			return error('line ${line_number}: "${input}" is not an integer')
		}
		samples << SpelloutSample{
			tag:      tag
			input:    int(value)
			expected: fields[2]
		}
	}
	return samples
}

fn read_spellout_samples() ![]SpelloutSample {
	return parse_spellout_samples(os.read_file(spellout_samples_path())!)
}

// spellout_conformance_bundle loads one message per locale with the generated
// data. It is local so this file also compiles as a standalone `v test` run.
fn spellout_conformance_bundle() !&intl.Bundle {
	mut files := map[string]string{}
	for data in [en()] {
		files['${data.tag}.ftl'] = 'a = A'
	}
	return intl.load_files(files, default_locale: 'en', locale_data: [en()])
}

@[assert_continues]
fn test_cldr_spellout_samples() ! {
	b := spellout_conformance_bundle()!
	for c in read_spellout_samples()! {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		got := l.spellout(c.input)
		assert got == c.expected, '${c.tag} ${c.input}: expected "${c.expected}", got "${got}"'
	}
}

// test_cldr_spellout_samples_are_complete keeps the conformance test honest: a
// parser that drops rows, or a fixture that loses a locale, would otherwise
// pass with fewer cases than the pinned set has.
fn test_cldr_spellout_samples_are_complete() ! {
	samples := read_spellout_samples()!
	assert samples.len == 14, 'fixture: expected 14 samples, got ${samples.len}'
	mut counts := map[string]int{}
	for c in samples {
		counts[c.tag] = (counts[c.tag] or { 0 }) + 1
	}
	for data in [en()] {
		got := counts[data.tag] or { 0 }
		assert got == 14, '${data.tag}: expected 14 samples, got ${got}'
	}
}

fn test_parse_spellout_samples_rejects_bad_fixture() {
	bad := [
		BadSpelloutFixture{'en\t1', 'expected 3 tab-separated fields'},
		BadSpelloutFixture{'\t1\tone', 'the locale is empty'},
		BadSpelloutFixture{'en\tfirst\tone', 'is not an integer'},
	]
	for c in bad {
		parse_spellout_samples(c.input) or {
			assert err.msg().contains(c.expected), "'${c.input}': expected an error containing '${c.expected}', got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error, got samples"
	}
}

struct BadSpelloutFixture {
	input    string
	expected string
}
