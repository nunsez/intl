module cldr

import intl
import os
import strconv

// cldr_samples_path returns the pinned CLDR 49 sample fixture with this file
// name: the plurals.json or ordinals.json values, copied verbatim. It sits
// outside this package directory.
fn cldr_samples_path(file string) string {
	return os.join_path(@VMODROOT, 'testdata', 'plurals', file)
}

// PluralSample is one CLDR plural sample: a decimal literal, the rule family
// and the category the locale's rule assigns to it.
struct PluralSample {
	tag      string
	kind     intl.PluralKind
	input    string
	expected intl.PluralCategory
}

// Scaled is a decimal literal as its digits and visible fraction digit count,
// so a sample range can be walked without f64 rounding.
struct Scaled {
	value i64
	scale int
}

// parse_scaled splits a non-negative sample literal like "1.50" into 150 and 2.
fn parse_scaled(literal string) !Scaled {
	mut text := literal.trim_space()
	mut negative := false
	if text.starts_with('-') {
		negative = true
		text = text[1..]
	}
	dot := text.index('.') or { -1 }
	scale := if dot == -1 { 0 } else { text.len - 1 - dot }
	digits := text.replace('.', '')
	if digits == '' || !digits.bytes().all(it >= `0` && it <= `9`) {
		return error('"${literal}" is not a decimal sample')
	}
	mut value := strconv.atoi64(digits) or {
		return error('"${literal}" does not fit in i64')
	}
	if negative {
		value = -value
	}
	return Scaled{
		value: value
		scale: scale
	}
}

// format_scaled is the inverse of parse_scaled: it keeps exactly scale fraction
// digits, so "0.0~1.5" stays a v = 1 sample all the way through.
fn format_scaled(value i64, scale int) string {
	mut digits := if value < 0 { (-value).str() } else { value.str() }
	if scale > 0 {
		for digits.len <= scale {
			digits = '0' + digits
		}
		digits = digits[..digits.len - scale] + '.' + digits[digits.len - scale..]
	}
	if value < 0 {
		return '-' + digits
	}
	return digits
}

// expand_range expands one CLDR sample range such as "2~16" or "0.0~1.5". The
// step is one unit in the last visible digit, which is what CLDR means by "~".
fn expand_range(item string) ![]string {
	ends := item.split('~')
	if ends.len != 2 {
		return error('"${item}" is not a range')
	}
	lo := parse_scaled(ends[0])!
	hi := parse_scaled(ends[1])!
	if lo.scale != hi.scale {
		return error('"${item}" mixes ${lo.scale} and ${hi.scale} fraction digits')
	}
	if lo.value > hi.value {
		return error('"${item}" is an empty range')
	}
	mut out := []string{cap: int(hi.value - lo.value) + 1}
	for value := lo.value; value <= hi.value; value++ {
		out << format_scaled(value, lo.scale)
	}
	return out
}

// sample_literals returns every sample of one fixture value: the @integer and
// @decimal lists, with ranges expanded and the trailing ellipsis dropped.
fn sample_literals(value string) ![]string {
	mut out := []string{}
	for section in value.split('@') {
		body := section.trim_space()
		mut list := ''
		if body.starts_with('integer ') {
			list = body['integer '.len..]
		} else if body.starts_with('decimal ') {
			list = body['decimal '.len..]
		} else {
			continue
		}
		for item in list.split(',') {
			sample := item.trim_space()
			if sample == '' || sample == '…' {
				continue
			}
			if sample.contains('~') {
				out << expand_range(sample)!
			} else {
				out << sample
			}
		}
	}
	return out
}

// plural_category maps a CLDR category name to PluralCategory.
fn plural_category(name string) ?intl.PluralCategory {
	match name {
		'zero' { return .zero }
		'one' { return .one }
		'two' { return .two }
		'few' { return .few }
		'many' { return .many }
		'other' { return .other }
		else { return none }
	}
}

// plural_rule_for returns the generated rule a fixture tag is checked against.
fn plural_rule_for(tag string) ?intl.PluralRuleFn {
	match tag {
		'en' { return locale_en().plural_rule }
		'es' { return locale_es().plural_rule }
		'fr' { return locale_fr().plural_rule }
		'hi' { return locale_hi().plural_rule }
		'ru' { return locale_ru().plural_rule }
		else { return none }
	}
}

// parse_plural_samples reads the tab-separated fixture: tag, category, and the
// verbatim CLDR value the samples are extracted from.
fn parse_plural_samples(fixture string, kind intl.PluralKind) ![]PluralSample {
	mut samples := []PluralSample{}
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
		category := plural_category(fields[1].trim_space()) or {
			return error('line ${line_number}: unknown plural category "${fields[1]}"')
		}
		literals := sample_literals(fields[2]) or {
			return error('line ${line_number}: ${err.msg()}')
		}
		for input in literals {
			samples << PluralSample{
				tag:      tag
				kind:     kind
				input:    input
				expected: category
			}
		}
	}
	return samples
}

fn read_cldr_samples(file string, kind intl.PluralKind) ![]PluralSample {
	fixture := os.read_file(cldr_samples_path(file))!
	return parse_plural_samples(fixture, kind)
}

@[assert_continues]
fn test_cldr_plural_samples() ! {
	samples := read_cldr_samples('cldr49_plural_samples.tsv', .cardinal)!
	for c in samples {
		n := intl.num_str(c.input) or {
			assert false, '${c.tag} ${c.input}: expected a valid literal, got error "${err.msg()}"'
			continue
		}
		rule := plural_rule_for(c.tag) or {
			assert false, '${c.tag} ${c.input}: expected a known tag, got none'
			continue
		}
		got := rule(n, c.kind)
		assert got == c.expected, '${c.tag} ${c.input}: expected ${c.expected.str()}, got ${got.str()}'
	}
}

// test_cldr_ordinal_samples drives the same fixture machinery with the ordinal
// family, so a rule emitted only for cardinal fails here.
@[assert_continues]
fn test_cldr_ordinal_samples() ! {
	samples := read_cldr_samples('cldr49_ordinal_samples.tsv', .ordinal)!
	for c in samples {
		n := intl.num_str(c.input) or {
			assert false, '${c.tag} ${c.input}: expected a valid literal, got error "${err.msg()}"'
			continue
		}
		rule := plural_rule_for(c.tag) or {
			assert false, '${c.tag} ${c.input}: expected a known tag, got none'
			continue
		}
		got := rule(n, c.kind)
		assert got == c.expected, '${c.tag} ordinal ${c.input}: expected ${c.expected.str()}, got ${got.str()}'
	}
}

// test_cldr_plural_samples_are_complete keeps the conformance test honest: a
// parser that silently drops every sample would otherwise pass with no rows.
fn test_cldr_plural_samples_are_complete() ! {
	samples := read_cldr_samples('cldr49_plural_samples.tsv', .cardinal)!
	assert samples.len == 115, 'fixture: expected 115 samples, got ${samples.len}'
	mut counts := map[string]int{}
	for c in samples {
		key := '${c.tag}/${c.expected.str()}'
		counts[key] = (counts[key] or { 0 }) + 1
	}
	expected := {
		'en/one':   1
		'en/other': 43
		'ru/one':   10
		'ru/few':   18
		'ru/many':  21
		'ru/other': 22
	}
	for key, want in expected {
		got := counts[key] or { 0 }
		assert got == want, '${key}: expected ${want} samples, got ${got}'
	}
}

// test_cldr_ordinal_samples_are_complete does the same for the ordinal fixture.
fn test_cldr_ordinal_samples_are_complete() ! {
	samples := read_cldr_samples('cldr49_ordinal_samples.tsv', .ordinal)!
	assert samples.len == 151, 'fixture: expected 151 samples, got ${samples.len}'
	mut counts := map[string]int{}
	for c in samples {
		key := '${c.tag}/${c.expected.str()}'
		counts[key] = (counts[key] or { 0 }) + 1
	}
	expected := {
		'en/one':   10
		'en/two':   10
		'en/few':   10
		'en/other': 21
		'es/one':   10
		'es/other': 21
		'fr/one':   1
		'fr/other': 21
		'hi/one':   1
		'hi/two':   2
		'hi/few':   1
		'hi/many':  1
		'hi/other': 21
		'ru/other': 21
	}
	for key, want in expected {
		got := counts[key] or { 0 }
		assert got == want, '${key}: expected ${want} samples, got ${got}'
	}
}

fn test_expand_range() {
	cases := [
		RangeCase{'2~4', ['2', '3', '4']},
		RangeCase{'0.0~0.3', ['0.0', '0.1', '0.2', '0.3']},
		RangeCase{'0.0~1.5', [
			'0.0',
			'0.1',
			'0.2',
			'0.3',
			'0.4',
			'0.5',
			'0.6',
			'0.7',
			'0.8',
			'0.9',
			'1.0',
			'1.1',
			'1.2',
			'1.3',
			'1.4',
			'1.5',
		]},
	]
	for c in cases {
		got := expand_range(c.input) or {
			assert false, "'${c.input}': expected a range, got error '${err.msg()}'"
			continue
		}
		assert got == c.expected, "'${c.input}': expected ${c.expected}, got ${got}"
	}
	for bad in ['1.0~2', '4~2', '1~2~3', 'x~y'] {
		expand_range(bad) or {
			continue
		}
		assert false, "'${bad}': expected an error, got a range"
	}
}

fn test_sample_literals() {
	cases := [
		LiteralCase{'i = 1 and v = 0 @integer 1', ['1']},
		LiteralCase{'@integer 0, 2~3, … @decimal 1.0', ['0', '2', '3', '1.0']},
		LiteralCase{'@integer …', []},
		LiteralCase{'@decimal 0.0, …', ['0.0']},
	]
	for c in cases {
		got := sample_literals(c.input) or {
			assert false, "'${c.input}': expected samples, got error '${err.msg()}'"
			continue
		}
		assert got == c.expected, "'${c.input}': expected ${c.expected}, got ${got}"
	}
}

fn test_parse_plural_samples_rejects_bad_fixture() {
	bad := [
		BadFixtureCase{'en\tone', 'expected 3 tab-separated fields'},
		BadFixtureCase{'en\tunsupported\t@integer 1', 'unknown plural category'},
		BadFixtureCase{'en\tone\t@integer 1~x', 'is not a decimal sample'},
		BadFixtureCase{'en\tone\t@integer 2~1', 'is an empty range'},
	]
	for c in bad {
		parse_plural_samples(c.input, .cardinal) or {
			assert err.msg().contains(c.expected), "'${c.input}': expected an error containing '${c.expected}', got '${err.msg()}'"
			continue
		}
		assert false, "'${c.input}': expected an error, got samples"
	}
}

struct RangeCase {
	input    string
	expected []string
}

struct LiteralCase {
	input    string
	expected []string
}

struct BadFixtureCase {
	input    string
	expected string
}
