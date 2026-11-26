module main

// Speed and memory benchmark for BCP-47 parsing, Locale helpers and Number
// operands.
//
// Run with:
//
//	v -prod run ./cmd/bench
//
// Every measurement is a warm-up pass followed by `repeats` timed passes; the
// reported ns/op is the median, with the min/max spread in parentheses. The
// sanity checks run first: if they fail, the numbers below are meaningless.

import intl
import intl.rfc5646
import os
import time

// tags and invalid_tags are fixed arrays: the lists never change, and a slice is
// taken once per benchmark call, so no dynamic array is needed.
const tags = ['en', 'ru-RU', 'zh-Hant-TW', 'sr-Latn-RS', 'es-419', 'de-Qaaa']!
const invalid_tags = ['', 'ru-', 'ru_RU', 'en-US-Latn', 'ru-RU-x-foo', 'abcdefghi']!

// numbers are decimal literals of every shape num_str accepts: integer, fraction,
// sign and leading dot.
const numbers = ['0', '1', '1.5', '1234.56', '-9876.543', '.0001']!
// invalid_numbers are the literals num_str must reject.
const invalid_numbers = ['1e3', '1.2.3', '--1', '1,5', '']!

// iterations is the number of passes over the input list in one timed run.
const iterations = 200_000
// warmup is the number of passes before timing, to let caches and the GC settle.
const warmup = 20_000
// repeats is the number of timed runs; the median of them is reported.
const repeats = 5

// run calls f for every item of list, iters times, and returns a checksum so
// that the compiler cannot drop the calls.
fn run[T](f fn (T) int, list []T, iters int) int {
	mut sink := 0
	for _ in 0 .. iters {
		for item in list {
			sink += f(item)
		}
	}
	return sink
}

// bench times f over list and returns the median ns/op. Call sites name the type
// explicitly: a call without `[T]` infers it only once, so a later call with
// another type fails to compile.
fn bench[T](name string, f fn (T) int, list []T) f64 {
	run[T](f, list, warmup)
	mut samples := []f64{cap: repeats}
	for _ in 0 .. repeats {
		mut sw := time.new_stopwatch()
		run[T](f, list, iterations)
		el := sw.elapsed()
		// the double cast: f64() on the i64 of microseconds is rejected inside a
		// generic function
		samples << f64(i64(el.microseconds())) * 1000.0 / f64(iterations * list.len)
	}
	samples.sort()
	median := samples[samples.len / 2]
	println('${name:-32} ${median:7.1f} ns/op  (min ${samples[0]:.1f}, max ${samples[samples.len - 1]:.1f}, n=${samples.len})')
	return median
}

// parse_raw runs the parser only, without case normalization.
fn parse_raw(tag string) int {
	s := rfc5646.parse(tag) or { return 0 }
	return s.language.len + s.script.len + s.region.len
}

// parse_locale runs the public path: parse plus normalization.
fn parse_locale(tag string) int {
	l := intl.parse_locale(tag) or { return 0 }
	return l.language.len + l.script.len + l.region.len
}

// parse_error runs the public path on an invalid tag and reads the message.
fn parse_error(tag string) int {
	intl.parse_locale(tag) or { return err.msg().len }
	return 0
}

// num_parse runs num_str and reads the parsed scale.
fn num_parse(literal string) int {
	n := intl.num_str(literal) or { return 0 }
	return n.v()
}

// num_error runs num_str on an invalid literal and reads the message.
fn num_error(literal string) int {
	intl.num_str(literal) or { return err.msg().len }
	return 0
}

// num_i reads the integer operand.
fn num_i(n intl.Number) int {
	return n.i()
}

// num_v reads the visible fraction digit count.
fn num_v(n intl.Number) int {
	return n.v()
}

// locale_str renders the normalized tag.
fn locale_str(l intl.Locale) int {
	return l.str().len
}

// locale_fallbacks builds the fallback chain.
fn locale_fallbacks(l intl.Locale) int {
	return l.fallbacks().len
}

// lower_ascii is a vlib baseline for the normalization cost.
fn lower_ascii(tag string) int {
	return tag.to_lower_ascii().len
}

// upper_ascii is a vlib baseline for the normalization cost.
fn upper_ascii(tag string) int {
	return tag.to_upper_ascii().len
}

// rss_kb returns the current resident set size in kilobytes, or -1 if unknown.
fn rss_kb() int {
	r := os.exec(['ps', '-o', 'rss=', '-p', '${os.getpid()}'])
	out := r.output.trim_space()
	if out == '' {
		return -1
	}
	return out.int()
}

// check_sanity verifies that parsing still produces the expected normalized tags.
fn check_sanity() {
	cases := {
		'en':         'en'
		'ru-RU':      'ru-RU'
		'zh-hant-tw': 'zh-Hant-TW'
		'MN-cYRL-mn': 'mn-Cyrl-MN'
		'es-419':     'es-419'
		'de-Qaaa':    'de-Qaaa'
		'EN-us':      'en-US'
		'zh-HANT':    'zh-Hant'
	}
	for tag, want in cases {
		l := intl.parse_locale(tag) or { panic('parse_locale("${tag}") failed: ${err.msg()}') }
		if l.str() != want {
			panic('parse_locale("${tag}").str() = "${l.str()}", want "${want}"')
		}
	}
	for tag in invalid_tags {
		intl.parse_locale(tag) or { continue }
		panic('parse_locale("${tag}") must fail')
	}
	num_cases := {
		'0':         0
		'1':         0
		'1.5':       1
		'1234.56':   2
		'-9876.543': 3
		'.0001':     4
	}
	for literal, want in num_cases {
		n := intl.num_str(literal) or {
			panic('num_str("${literal}") failed: ${err.msg()}')
		}
		if n.v() != want {
			panic('num_str("${literal}").v() = ${n.v()}, want ${want}')
		}
	}
	for literal in invalid_numbers {
		intl.num_str(literal) or { continue }
		panic('num_str("${literal}") must fail')
	}
	println('sanity checks: ok (${cases.len} valid, ${invalid_tags.len} invalid tags, ${num_cases.len} numbers)')
}

fn main() {
	check_sanity()
	println('settings: warm-up ${warmup}, ${repeats} runs of ${iterations} passes\n')

	raw_ns := bench[string]('rfc5646.parse', parse_raw, tags[..])
	locale_ns := bench[string]('intl.parse_locale', parse_locale, tags[..])
	println('${'normalization overhead':-32} ${locale_ns - raw_ns:7.1f} ns/op  (parse_locale - parse)\n')

	bench[string]('intl.parse_locale (error path)', parse_error, invalid_tags[..])

	mut locales := []intl.Locale{cap: tags.len}
	for tag in tags {
		locales << intl.parse_locale(tag) or { panic(err.msg()) }
	}
	bench[intl.Locale]('Locale.str', locale_str, locales)
	bench[intl.Locale]('Locale.fallbacks', locale_fallbacks, locales)
	println('')

	bench[string]("'zh'.to_lower_ascii()", lower_ascii, tags[..])
	bench[string]("'zh'.to_upper_ascii()", upper_ascii, tags[..])
	println('')

	bench[string]('intl.num_str', num_parse, numbers[..])
	bench[string]('intl.num_str (error path)', num_error, invalid_numbers[..])
	mut number_values := []intl.Number{cap: numbers.len}
	for literal in numbers {
		number_values << intl.num_str(literal) or { panic(err.msg()) }
	}
	bench[intl.Number]('Number.i', num_i, number_values)
	bench[intl.Number]('Number.v', num_v, number_values)

	// memory: repeated parse_locale must not grow the RSS noticeably
	before := rss_kb()
	mut sink := 0
	for _ in 0 .. 3_000_000 {
		l := intl.parse_locale('zh-Hant-TW') or { panic(err.msg()) }
		sink += l.region.len
	}
	after := rss_kb()
	if before >= 0 && after >= 0 {
		println('\nrss: ${before} KB -> ${after} KB after 3M parse_locale (sink=${sink})')
	} else {
		println('\nrss: unavailable on this system (sink=${sink})')
	}
}
