module cldr

import intl
import os
import strconv
import time

// date_samples_tags lists the shipped locales the fixture must cover. It is
// duplicated in the number fixture because V compiles each test file separately.
const date_samples_tags = ['ar', 'de', 'en', 'es', 'fr', 'hi', 'ja', 'ko', 'pl', 'pt', 'ru', 'zh']!

// DateSample is one CLDR date vector: the locale, what is formatted, the style,
// the UTC input and the text CLDR expects.
struct DateSample {
	tag      string
	kind     string
	style    intl.DateStyle
	input    string
	at       time.Time
	expected string
}

// date_samples_path returns the fixture under testdata/, which sits outside this
// package directory.
fn date_samples_path() string {
	return os.join_path(@VMODROOT, 'testdata', 'dates', 'cldr49_date_samples.tsv')
}

// sample_style maps the fixture's style name to DateStyle.
fn sample_style(name string) ?intl.DateStyle {
	match name {
		'short' { return .short }
		'medium' { return .medium }
		'long' { return .long }
		'full' { return .full }
		else { return none }
	}
}

// sample_int parses one digit-only field of a fixture timestamp.
fn sample_int(text string) !int {
	if text == '' {
		return error('empty timestamp field')
	}
	for c in text.bytes() {
		if c < `0` || c > `9` {
			return error('"${text}" is not a number')
		}
	}
	return strconv.atoi(text)!
}

// parse_sample_time reads the fixture's "YYYY-MM-DDTHH:MM:SSZ" UTC timestamp.
fn parse_sample_time(text string) !time.Time {
	if text.len != 20 || text[4] != `-` || text[7] != `-` || text[10] != `T`
		|| text[13] != `:` || text[16] != `:` || text[19] != `Z` {
		return error('"${text}" is not a YYYY-MM-DDTHH:MM:SSZ timestamp')
	}
	year := sample_int(text[0..4])!
	month := sample_int(text[5..7])!
	day := sample_int(text[8..10])!
	hour := sample_int(text[11..13])!
	minute := sample_int(text[14..16])!
	second := sample_int(text[17..19])!
	if month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59
		|| second > 59 {
		return error('"${text}" has an out-of-range field')
	}
	return time.new(time.Time{
		year:   year
		month:  month
		day:    day
		hour:   hour
		minute: minute
		second: second
	})
}

// parse_date_samples reads the tab-separated fixture: locale, kind, style, UTC
// input and expected text, with '#' comment lines. A malformed row is an error,
// not a skipped sample, so a fixture typo cannot silently shrink the run.
fn parse_date_samples(fixture string) ![]DateSample {
	mut samples := []DateSample{}
	mut line_number := 0
	for line in fixture.split_into_lines() {
		line_number++
		trimmed := line.trim_space()
		if trimmed == '' || trimmed.starts_with('#') {
			continue
		}
		fields := line.split('\t')
		if fields.len != 5 {
			return error('line ${line_number}: expected 5 tab-separated fields, got ${fields.len}')
		}
		tag := fields[0].trim_space()
		kind := fields[1].trim_space()
		style := sample_style(fields[2].trim_space()) or {
			return error('line ${line_number}: unknown style "${fields[2]}"')
		}
		input := fields[3].trim_space()
		if tag !in date_samples_tags {
			return error('line ${line_number}: unknown locale "${tag}"')
		}
		if kind != 'date' && kind != 'time' && kind != 'datetime' {
			return error('line ${line_number}: unknown kind "${kind}"')
		}
		at := parse_sample_time(input) or {
			return error('line ${line_number}: ${err.msg()}')
		}
		samples << DateSample{
			tag:      tag
			kind:     kind
			style:    style
			input:    input
			at:       at
			expected: fields[4]
		}
	}
	return samples
}

fn read_date_samples() ![]DateSample {
	return parse_date_samples(os.read_file(date_samples_path())!)
}

// date_conformance_bundle loads one message per locale with the generated data.
// It is local so this file also compiles as a standalone `v test` run.
fn date_conformance_bundle() !&intl.Bundle {
	mut files := map[string]string{}
	for data in all() {
		files['${data.tag}.ftl'] = 'a = A'
	}
	return intl.load_files(files, default_locale: 'en', locale_data: all())
}

// test_cldr_date_samples runs every vector through the public formatter. There
// is no time-only method: datetime always glues date and time with the locale's
// datetime pattern, so a "time" vector is checked as the suffix of datetime.
@[assert_continues]
fn test_cldr_date_samples() ! {
	b := date_conformance_bundle()!
	for c in read_date_samples()! {
		l := b.localizer(c.tag) or {
			assert false, '${c.tag}: localizer: ${err.msg()}'
			continue
		}
		if c.kind == 'date' {
			got := l.date(c.at, c.style)
			assert got == c.expected, '${c.tag} ${c.kind} ${c.style.str()} ${c.input}: expected "${c.expected}", got "${got}"'
			continue
		}
		got := l.datetime(c.at, c.style)
		if c.kind == 'time' {
			date := l.date(c.at, c.style)
			assert got.starts_with(date), '${c.tag} ${c.kind} ${c.style.str()} ${c.input}: "${got}" does not start with the date "${date}"'
			assert got.ends_with(c.expected), '${c.tag} ${c.kind} ${c.style.str()} ${c.input}: expected the time "${c.expected}", got "${got}"'
			continue
		}
		assert got == c.expected, '${c.tag} ${c.kind} ${c.style.str()} ${c.input}: expected "${c.expected}", got "${got}"'
	}
}

// test_cldr_date_samples_are_complete keeps the conformance test honest: a
// parser that drops rows, or a fixture that loses a locale, kind or style,
// would otherwise pass with fewer cases than the CLDR set has.
fn test_cldr_date_samples_are_complete() ! {
	samples := read_date_samples()!
	mut counts := map[string]int{}
	mut seen := map[string]bool{}
	for c in samples {
		seen[c.tag] = true
		counts['${c.tag}/${c.kind}/${c.style.str()}'] = (counts['${c.tag}/${c.kind}/${c.style.str()}'] or {
			0
		}) + 1
	}
	shipped := all().map(it.tag)
	for tag in shipped {
		assert tag in date_samples_tags, 'fixture: missing tag "${tag}" in the parser allow-list'
		assert seen[tag] or { false }, 'fixture: missing locale "${tag}"'
		for kind in ['date', 'time', 'datetime'] {
			for style in ['short', 'medium', 'long', 'full'] {
				key := '${tag}/${kind}/${style}'
				assert (counts[key] or { 0 }) >= 1, 'fixture: ${key} needs a sample'
			}
		}
	}
	for tag in date_samples_tags {
		assert tag in shipped, 'fixture: parser allow-list has an unshipped tag "${tag}"'
	}
}

fn test_parse_date_samples_rejects_bad_fixture() {
	bad := [
		BadDateFixture{'en\tdate\tshort\t2000-01-01T00:00:00Z', 'expected 5 tab-separated fields'},
		BadDateFixture{'en\tdate\ttiny\t2000-01-01T00:00:00Z\tx', 'unknown style'},
		BadDateFixture{'it\tdate\tshort\t2000-01-01T00:00:00Z\tx', 'unknown locale'},
		BadDateFixture{'en\tmonth\tshort\t2000-01-01T00:00:00Z\tx', 'unknown kind'},
		BadDateFixture{'en\tdate\tshort\t2000-01-01\tx', 'is not a YYYY-MM-DDTHH:MM:SSZ timestamp'},
		BadDateFixture{'en\tdate\tshort\t2000-13-01T00:00:00Z\tx', 'out-of-range field'},
	]
	for c in bad {
		parse_date_samples(c.input) or {
			assert err.msg().contains(c.expected), "'${c.input}': expected an error containing '${c.expected}', got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error, got samples"
	}
}

struct BadDateFixture {
	input    string
	expected string
}
