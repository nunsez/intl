module main

// Speed and memory benchmark for the public API: BCP-47 parsing, Locale and
// Number operands, generated plural rules, bundle loading, message rendering
// and formatting, including rendering from a 10k-message catalog.
//
// Run with:
//
//	v -prod run ./cmd/bench
//
// Every workload is a warm-up pass (a tenth of the timed passes) followed by
// `repeats` timed passes; the reported ns/op is the median, with the min/max
// spread in parentheses. The sanity checks run first: if they fail, the numbers
// below are meaningless.
//
// To profile the workloads instead of timing them, compile with V's profiler
// and run one pass:
//
//	v -prod -profile bench.profile.txt run ./cmd/bench -- --profile
//
// `./ci.vsh profile` does exactly that and writes bin/bench.profile.txt.

import intl
import intl.cldr
import intl.rfc5646
import os
import strings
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

// bench_dir is cmd/bench, so the fixture tree is reached from the repo root
// regardless of the working directory the binary runs in.
const bench_dir = os.dir(@FILE)
const fixture_dir = os.join_path(os.dir(os.dir(bench_dir)), 'testdata', 'multilingual')

// large_catalog_size is the message count of the large-catalog workload, the
// size at which a linear message lookup starts to show.
const large_catalog_size = 10_000
// large_catalog_refs is how many messages the wide message references, so one
// render pays that many lookups.
const large_catalog_refs = 100
// large_catalog_budget_ratio is the largest allowed cost of the last message
// relative to the first. A linear lookup is orders of magnitude above it, an
// indexed one stays near 1.
const large_catalog_budget_ratio = 4.0

// long_list_sizes are the item counts of the long-list workloads, the sizes at
// which a quadratic join starts to show.
const long_list_sizes = [100, 1000]!

// negotiate_tags_count is the size of the available list in the negotiation
// workload, far above the handful of tags a real application offers.
const negotiate_tags_count = 1000
// negotiate_ranges_count is the number of header entries; the last one is '*',
// so every available tag becomes a candidate that the sort has to order.
const negotiate_ranges_count = 32

// long_message_chunks is how many literal chunks the long message has, so one
// render feeds many parts through the renderer's builder.
const long_message_chunks = 100
// long_message_chunk is one literal chunk of the long message, long enough that
// the parts add up to a multi-kilobyte result.
const long_message_chunk = 'Lorem ipsum dolor sit amet, consectetur adipiscing elit.'

// many_files_count is the file count of the split-tree load workload, the shape
// a translation tree split per component has.
const many_files_count = 100
// many_files_entries is the message count of one file in that tree.
const many_files_entries = 10

// Level picks one of the three iteration counts. The counts match the cost of a
// workload: light is nanosecond-scale, medium microsecond-scale and heavy
// millisecond-scale.
enum Level {
	light
	medium
	heavy
}

// Settings controls one benchmark run.
struct Settings {
	light   int
	medium  int
	heavy   int
	repeats int
	profile bool
mut:
	help bool
}

// default_settings returns the timed-run settings.
fn default_settings() Settings {
	return Settings{
		light:   200_000
		medium:  20_000
		heavy:   1_000
		repeats: 5
	}
}

// profile_settings runs every workload once and skips the warm-up, so the
// functions in the V profile are the workloads themselves.
fn profile_settings() Settings {
	return Settings{
		light:   1
		medium:  1
		heavy:   1
		repeats: 1
		profile: true
	}
}

// Fixture is one localizer per measured locale.
struct Fixture {
	en &intl.Localizer
	ru &intl.Localizer
}

// FormatInput is one formatter call site: the localizer and the fixed time.
struct FormatInput {
	loc &intl.Localizer
	t   time.Time
}

// PluralInput is one plural-rule call: the generated rule, its family and the
// number to categorize.
struct PluralInput {
	rule intl.PluralRuleFn @[required]
	kind intl.PluralKind
	n    intl.Number
}

// LoadInput is the in-memory resource tree of the fixture plus the locale data
// a caller passes to load_files.
struct LoadInput {
	files map[string]string
	data  []intl.LocaleData
}

// LargeEnv holds the localizer of the large catalog. It is built apart from Env
// so the fixture's memory line stays about the fixture.
struct LargeEnv {
	loc &intl.Localizer
}

// ListInput is one long list to format, the shape a caller passes to `list`.
struct ListInput {
	loc   &intl.Localizer
	items []string
}

// NegotiateInput is one Accept-Language header and the available tags it ranks.
struct NegotiateInput {
	header    string
	available []string
}

// Env holds everything the workloads read. It is built once, so a benchmark
// measures the API call and not the setup.
struct Env {
	bundle     &intl.Bundle
	fixture    Fixture
	format     []FormatInput
	long_list  []ListInput
	negotiate  NegotiateInput
	cardinal   []PluralInput
	ordinal    []PluralInput
	load_input LoadInput
	// load_all_input is the same locale data over a resource per shipped locale,
	// so the load workload can show what parsing every reachable locale costs.
	load_all_input LoadInput
	// load_many_input is the same locale data over a tree split into many files,
	// so the load workload can compare one resource against a split tree.
	load_many_input LoadInput
}

// settings_from_args parses the command line. Unknown arguments are an error,
// so a typo cannot silently run the default benchmark.
fn settings_from_args(args []string) !Settings {
	mut settings := default_settings()
	for arg in args {
		match arg {
			'--profile' { settings = profile_settings() }
			'-h', '--help' { settings.help = true }
			else { return error('unknown argument "${arg}"') }
		}
	}
	return settings
}

// iters returns the pass count of one workload level.
fn (s Settings) iters(level Level) int {
	return match level {
		.light { s.light }
		.medium { s.medium }
		.heavy { s.heavy }
	}
}

// describe returns the one-line settings summary printed before the numbers.
fn (s Settings) describe() string {
	if s.profile {
		return 'profile mode: one pass per workload, no warm-up (timings are coarse)'
	}
	return 'warm-up 10%, ${s.repeats} runs; passes: light ${s.light}, medium ${s.medium}, heavy ${s.heavy}'
}

// print_usage prints the accepted flags.
fn print_usage() {
	println('usage: bench [--profile]')
	println('')
	println('  --profile  run every workload once, for use with v -profile')
	println('  -h, --help print this help')
}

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

// median returns the middle value of samples and sorts a copy first; an even
// count is the mean of the two middle values. An empty list is 0.
fn median(samples []f64) f64 {
	if samples.len == 0 {
		return 0
	}
	mut sorted := samples.clone()
	sorted.sort()
	n := sorted.len
	if n % 2 == 1 {
		return sorted[n / 2]
	}
	return (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
}

// ns_per_op converts a microsecond duration to nanoseconds per operation.
fn ns_per_op(elapsed_us i64, ops int) f64 {
	if ops <= 0 {
		return 0
	}
	return f64(elapsed_us) * 1000.0 / f64(ops)
}

// bench times f over list and returns the median ns/op. Call sites name the type
// explicitly: a call without `[T]` infers it only once, so a later call with
// another type fails to compile.
fn bench[T](name string, f fn (T) int, list []T, settings Settings, level Level) f64 {
	if list.len == 0 {
		return 0
	}
	iters := settings.iters(level)
	warmup := if iters > 10 { iters / 10 } else { 0 }
	if warmup > 0 {
		run[T](f, list, warmup)
	}
	mut samples := []f64{cap: settings.repeats}
	for _ in 0 .. settings.repeats {
		mut sw := time.new_stopwatch()
		run[T](f, list, iters)
		el := sw.elapsed()
		// the double cast: f64() on the i64 of microseconds is rejected inside a
		// generic function
		samples << ns_per_op(i64(el.microseconds()), iters * list.len)
	}
	samples.sort()
	println('${name:-40} ${median(samples):9.1f} ns/op  (min ${samples[0]:.1f}, max ${samples[samples.len - 1]:.1f}, n=${samples.len})')
	return median(samples)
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

// num_operands reads every operand a plural rule can ask for, which is the cost
// of one render before the rule itself runs.
fn num_operands(n intl.Number) int {
	return n.i() + n.v() + n.f() + n.t() + n.w()
}

// num_operands_once reads the same operands through the one-shot accessor, the
// path a generated plural rule takes.
fn num_operands_once(n intl.Number) int {
	o := n.operands()
	return o.i + o.v + o.f + o.t + o.w
}

// plural_category runs one generated plural rule.
fn plural_category(input PluralInput) int {
	return int(input.rule(input.n, input.kind))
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

// format_number runs the decimal formatter.
fn format_number(input FormatInput) int {
	return input.loc.number(1234.5678).len
}

// format_number_scaled runs the scaled formatter with fixed fraction digits.
fn format_number_scaled(input FormatInput) int {
	return input.loc.number_scaled(1234.5678, 2, 2).len
}

// format_currency runs the currency formatter.
fn format_currency(input FormatInput) int {
	return input.loc.currency(intl.money(1234.5, 'USD')).len
}

// format_percent runs the percent formatter.
fn format_percent(input FormatInput) int {
	return input.loc.percent(0.42).len
}

// format_compact runs the short compact formatter.
fn format_compact(input FormatInput) int {
	return input.loc.compact(1_234_567.0, .short).len
}

// format_date runs the medium date formatter.
fn format_date(input FormatInput) int {
	return input.loc.date(input.t, .medium).len
}

// format_datetime runs the medium date-time formatter.
fn format_datetime(input FormatInput) int {
	return input.loc.datetime(input.t, .medium).len
}

// format_relative runs the relative formatter.
fn format_relative(input FormatInput) int {
	return input.loc.relative(-3, .day).len
}

// format_list runs the list formatter.
fn format_list(input FormatInput) int {
	return input.loc.list(['one', 'two', 'three'], .and).len
}

// format_list_long runs the list formatter on a long list, where the join cost
// dominates the pattern substitution.
fn format_list_long(input ListInput) int {
	return input.loc.list(input.items, .and).len
}

// format_ordinal runs the ordinal formatter.
fn format_ordinal(input FormatInput) int {
	return input.loc.ordinal(23).len
}

// negotiate_rank ranks the available tags against the header, the cost of one
// Locale negotiation.
fn negotiate_rank(input NegotiateInput) int {
	return intl.negotiate(input.header, input.available).len
}

// format_spellout runs the spellout formatter.
fn format_spellout(input FormatInput) int {
	return input.loc.spellout(1234).len
}

// new_localizer builds a per-request Localizer for a loaded locale, the hot
// path of a server that creates one per request.
fn new_localizer(env Env) int {
	l := env.bundle.localizer('ru-RU', bidi_isolation: .off) or { return 0 }
	return l.locale().len
}

// new_localizer_default builds a per-request Localizer with a default-locale
// override, which takes the per-request policy path.
fn new_localizer_default(env Env) int {
	l := env.bundle.localizer('ru-RU', default_locale: 'ru', bidi_isolation: .off) or {
		return 0
	}
	return l.locale().len
}

// render_term renders a message with a term reference.
fn render_term(env Env) int {
	return env.fixture.en.tr('welcome', {}).len
}

// render_select renders a string select.
fn render_select(env Env) int {
	return env.fixture.en.tr('nav', {
		'section': 'cart'
	}).len
}

// render_plural renders a numeric select with a formatted argument.
fn render_plural(env Env) int {
	return env.fixture.ru.tr('items', {
		'count': 5
	}).len
}

// render_attr renders an attribute of a message.
fn render_attr(env Env) int {
	return env.fixture.ru.tr_attr('cart', 'summary', {
		'count': 2
	}).len
}

// render_missing renders an ID the bundle does not have.
fn render_missing(env Env) int {
	return env.fixture.en.tr('missing-key', {}).len
}

// render_missing_opt renders a missing ID through the diagnostic variant.
fn render_missing_opt(env Env) int {
	got := env.fixture.en.tr_opt('missing-key', {}) or { return err.msg().len }
	return got.len
}

// render_has asks whether a message is defined.
fn render_has(env Env) int {
	return if env.fixture.en.has('welcome') { 1 } else { 0 }
}

// render_large_first renders the first message of the large catalog, the
// cheapest lookup the catalog allows.
fn render_large_first(env LargeEnv) int {
	return env.loc.tr('msg-0', {}).len
}

// render_large_last renders the last message of the large catalog, the most
// expensive lookup a linear scan would make.
fn render_large_last(env LargeEnv) int {
	return env.loc.tr('msg-${large_catalog_size - 1}', {}).len
}

// render_large_wide renders the message that references 100 others.
fn render_large_wide(env LargeEnv) int {
	return env.loc.tr('wide', {}).len
}

// render_large_long renders the long message, whose many literal parts exercise
// the renderer's capacity estimate.
fn render_large_long(env LargeEnv) int {
	return env.loc.tr('long', {}).len
}

// load_bundle parses and merges the fixture resources.
fn load_bundle(input LoadInput) int {
	bundle := intl.load_files(input.files,
		default_locale: 'en'
		locale_data:    input.data
	) or {
		return 0
	}
	return bundle.locales().len
}

// cldr_all counts the shipped locale tags, the list a caller negotiates over.
fn cldr_all(_ int) int {
	return cldr.tags().len
}

// cldr_locale builds the generated locale data of the shipped locale, which is
// what a runtime that serves one locale pays for at startup.
fn cldr_locale(_ int) int {
	return cldr.en().tag.len
}

// plural_ru is a minimal Russian rule for the fixture: the generated data ships
// only en, but the bench still measures a three-category rule.
fn plural_ru(n intl.Number, _ intl.PluralKind) intl.PluralCategory {
	if n.v() > 0 {
		return .other
	}
	i := n.i()
	if i % 10 == 1 && i % 100 != 11 {
		return .one
	}
	if i % 10 in [2, 3, 4] && i % 100 !in [12, 13, 14] {
		return .few
	}
	if i % 10 == 0 || i % 10 in [5, 6, 7, 8, 9] || i % 100 in [11, 12, 13, 14] {
		return .many
	}
	return .other
}

// ru_data is the fixture data for ru and ru-RU: the rule the messages need, with
// the root number and date patterns.
fn bench_ru_data(tag string) intl.LocaleData {
	return intl.LocaleData{
		tag:               tag
		plural_rule:       plural_ru
		plural_categories: [.one, .few, .many, .other]
	}
}

// fixture_files reads the fixture tree into the map load_files expects, so the
// loading benchmark measures parsing and merging, not disk I/O.
fn fixture_files() !map[string]string {
	return {
		'en.ftl':         os.read_file(os.join_path(fixture_dir, 'en.ftl'))!
		'ru/main.ftl':    os.read_file(os.join_path(fixture_dir, 'ru', 'main.ftl'))!
		'ru/extra.ftl':   os.read_file(os.join_path(fixture_dir, 'ru', 'extra.ftl'))!
		'ru-RU/main.ftl': os.read_file(os.join_path(fixture_dir, 'ru-RU', 'main.ftl'))!
	}
}

// large_catalog_files builds the in-memory .ftl tree of the large catalog: the
// wide message first, the long message next, then one plain message per index,
// so the highest index is the last entry.
fn large_catalog_files() map[string]string {
	mut refs := []string{cap: large_catalog_refs}
	for i in 0 .. large_catalog_refs {
		refs << '{msg-${i}}'
	}
	mut text := strings.new_builder(large_catalog_size * 24)
	text.write_string('wide = ${refs.join(' ')}\n')
	text.write_string(long_message())
	text.write_string('\n')
	for i in 0 .. large_catalog_size {
		text.write_string('msg-${i} = Message ${i}\n')
	}
	return {
		'en.ftl': text.str()
	}
}

// all_locales_files builds one in-memory resource per shipped locale, the shape
// of an app that ships a translation for every locale it has data for.
fn all_locales_files() map[string]string {
	mut files := map[string]string{}
	for tag in cldr.tags() {
		files['${tag}.ftl'] = 'hello = Hello { $name }\nother = Other\n'
	}
	return files
}

// many_files builds the in-memory .ftl tree of one locale split into many
// files. Every file references the message the first file defines, so the
// reference graph spans the whole tree and only the merged resource is complete.
fn many_files() map[string]string {
	mut files := map[string]string{}
	for i in 0 .. many_files_count {
		mut text := strings.new_builder((many_files_entries + 1) * 40)
		if i == 0 {
			text.write_string('shared = Shared text\n')
		}
		for j in 0 .. many_files_entries {
			text.write_string('msg-${i}-${j} = Message ${i} ${j} {shared}\n')
		}
		files['en/part${i}.ftl'] = text.str()
	}
	return files
}

// long_message builds the long message: a reference and a literal chunk per
// repetition, so the rendered text is dominated by literal parts.
fn long_message() string {
	mut out := strings.new_builder(long_message_chunks * (long_message_chunk.len + 12))
	out.write_string('long =')
	for _ in 0 .. long_message_chunks {
		out.write_string(' {msg-0} ')
		out.write_string(long_message_chunk)
	}
	return out.str()
}

// data_for returns the generated data of one tag.
fn data_for(all []intl.LocaleData, tag string) !intl.LocaleData {
	for data in all {
		if data.tag == tag {
			return data
		}
	}
	return error('locale data for "${tag}" is missing')
}

// load_env builds the fixture bundle and the workload inputs. It runs once, so
// the benchmark numbers do not include the setup.
fn load_env() !Env {
	files := fixture_files()!
	data := [cldr.en(), bench_ru_data('ru'), bench_ru_data('ru-RU')]
	bundle := intl.load_files(files, default_locale: 'en', locale_data: data)!
	en := bundle.localizer('en', bidi_isolation: .off)!
	ru := bundle.localizer('ru', bidi_isolation: .off)!
	en_data := data_for(data, 'en')!
	ru_data := data_for(data, 'ru')!
	clock := time.new(time.Time{
		year:   2024
		month:  3
		day:    5
		hour:   14
		minute: 7
		second: 9
	})
	mut long_list := []ListInput{cap: long_list_sizes.len}
	for items in long_list_items() {
		long_list << ListInput{
			loc:   en
			items: items
		}
	}
	return Env{
		bundle:          bundle
		fixture:         Fixture{
			en: en
			ru: ru
		}
		format:          [FormatInput{ loc: en, t: clock }]
		long_list:       long_list
		negotiate:       negotiate_input()
		cardinal:        [
			PluralInput{ rule: en_data.plural_rule, kind: .cardinal, n: intl.num(5) },
			PluralInput{ rule: ru_data.plural_rule, kind: .cardinal, n: intl.num(5) },
		]
		ordinal:         [
			PluralInput{ rule: en_data.plural_rule, kind: .ordinal, n: intl.num(23) },
			PluralInput{ rule: ru_data.plural_rule, kind: .ordinal, n: intl.num(23) },
		]
		load_input:      LoadInput{
			files: files
			data:  data
		}
		load_all_input:  LoadInput{
			files: all_locales_files()
			data:  data
		}
		load_many_input: LoadInput{
			files: many_files()
			data:  data
		}
	}
}

// load_large_env builds the large-catalog bundle with the same locale data as
// the fixture, so only the catalog size differs.
fn load_large_env(data []intl.LocaleData) !LargeEnv {
	bundle := intl.load_files(large_catalog_files(), default_locale: 'en', locale_data: data)!
	return LargeEnv{
		loc: bundle.localizer('en', bidi_isolation: .off)!
	}
}

// long_list_items builds one item list per size in long_list_sizes.
fn long_list_items() [][]string {
	mut lists := [][]string{cap: long_list_sizes.len}
	for size in long_list_sizes {
		mut items := []string{cap: size}
		for i in 0 .. size {
			items << 'item ${i}'
		}
		lists << items
	}
	return lists
}

// three_digits renders i in 0..999 as a three-digit numeric region subtag.
fn three_digits(i int) string {
	return '${i / 100}${(i / 10) % 10}${i % 10}'
}

// negotiate_input builds the negotiation workload: a thousand available tags
// and a header whose last entry is '*', so all of them are ranked. The tags are
// ordered from the lowest rank to the highest, the worst case for a sort that
// inserts in place.
fn negotiate_input() NegotiateInput {
	mut available := []string{cap: negotiate_tags_count}
	for i in negotiate_ranges_count .. negotiate_tags_count {
		available << 'en-${three_digits(i)}'
	}
	for i in 1 .. negotiate_ranges_count {
		available << 'en-${three_digits(i)}'
	}
	available << 'en'
	mut entries := []string{cap: negotiate_ranges_count}
	for i in 1 .. negotiate_ranges_count {
		entries << 'en-${three_digits(i)};q=0.9'
	}
	entries << '*;q=0.1'
	return NegotiateInput{
		header:    entries.join(', ')
		available: available
	}
}

// check_large_sanity verifies that the large catalog loaded and that the first,
// last and wide messages render, so the timings below measure real lookups.
fn check_large_sanity(env LargeEnv) ! {
	first := env.loc.tr('msg-0', {})
	if first != 'Message 0' {
		return error('large catalog: msg-0 = "${first}", want "Message 0"')
	}
	last_id := 'msg-${large_catalog_size - 1}'
	last := env.loc.tr(last_id, {})
	want_last := 'Message ${large_catalog_size - 1}'
	if last != want_last {
		return error('large catalog: ${last_id} = "${last}", want "${want_last}"')
	}
	wide := env.loc.tr('wide', {})
	if wide.count('Message ') != large_catalog_refs {
		return error('large catalog: wide rendered ${wide.count('Message ')} messages, want ${large_catalog_refs}')
	}
	long := env.loc.tr('long', {})
	if long.count(long_message_chunk) != long_message_chunks {
		return error('large catalog: long rendered ${long.count(long_message_chunk)} chunks, want ${long_message_chunks}')
	}
}

// check_large_catalog_budget compares the cost of the last and the first
// message and returns the ratio. A ratio above the budget means the lookup
// became linear again. A non-positive baseline cannot be compared and yields 0.
fn check_large_catalog_budget(first_ns f64, last_ns f64) !f64 {
	if first_ns <= 0 {
		return 0
	}
	ratio := last_ns / first_ns
	if ratio > large_catalog_budget_ratio {
		return error('last message ${ratio:.1f}x the first (${last_ns:.1f} vs ${first_ns:.1f} ns/op), budget ${large_catalog_budget_ratio:.1f}x')
	}
	return ratio
}

// check_sanity verifies that parsing, loading, rendering and formatting still
// produce the expected values. It runs in -prod too, where asserts are gone, so
// every mismatch is returned as an error.
fn check_sanity(env Env) ! {
	tag_cases := {
		'en':         'en'
		'ru-RU':      'ru-RU'
		'zh-hant-tw': 'zh-Hant-TW'
		'MN-cYRL-mn': 'mn-Cyrl-MN'
		'es-419':     'es-419'
		'de-Qaaa':    'de-Qaaa'
		'EN-us':      'en-US'
		'zh-HANT':    'zh-Hant'
	}
	for tag, want in tag_cases {
		l := intl.parse_locale(tag) or { return error('parse_locale("${tag}") failed: ${err.msg()}') }
		if l.str() != want {
			return error('parse_locale("${tag}").str() = "${l.str()}", want "${want}"')
		}
	}
	for tag in invalid_tags {
		intl.parse_locale(tag) or { continue }
		return error('parse_locale("${tag}") must fail')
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
			return error('num_str("${literal}") failed: ${err.msg()}')
		}
		if n.v() != want {
			return error('num_str("${literal}").v() = ${n.v()}, want ${want}')
		}
	}
	for literal in invalid_numbers {
		intl.num_str(literal) or { continue }
		return error('num_str("${literal}") must fail')
	}
	render_cases := {
		'welcome': 'Welcome to Aurora'
		'footer':  'English footer'
	}
	for id, want in render_cases {
		got := env.fixture.en.tr(id, {})
		if got != want {
			return error('en.tr("${id}") = "${got}", want "${want}"')
		}
	}
	got_items := env.fixture.ru.tr('items', {
		'count': 5
	})
	if got_items != '5 предметов' {
		return error('ru.tr("items", 5) = "${got_items}", want "5 предметов"')
	}
	got_summary := env.fixture.ru.tr_attr('cart', 'summary', {
		'count': 2
	})
	if got_summary != '2 предмета в корзине' {
		return error('ru.tr_attr("cart", "summary", 2) = "${got_summary}", want "2 предмета в корзине"')
	}
	got_number := env.fixture.en.number(1234.5)
	if got_number != '1,234.5' {
		return error('en.number(1234.5) = "${got_number}", want "1,234.5"')
	}
	got_date := env.fixture.en.date(env.format[0].t, .medium)
	if got_date != 'Mar 5, 2024' {
		return error('en.date(.medium) = "${got_date}", want "Mar 5, 2024"')
	}
	got_ordinal := env.fixture.en.ordinal(2)
	if got_ordinal != '2nd' {
		return error('en.ordinal(2) = "${got_ordinal}", want "2nd"')
	}
	got_spellout := env.fixture.en.spellout(21)
	if got_spellout != 'twenty-one' {
		return error('en.spellout(21) = "${got_spellout}", want "twenty-one"')
	}
	for input in env.long_list {
		got := input.loc.list(input.items, .and)
		if got.count('item ') != input.items.len {
			return error('list of ${input.items.len} items rendered ${got.count('item ')} items')
		}
	}
	if negotiate_rank(env.negotiate) != env.negotiate.available.len {
		return error('negotiate must rank every available tag')
	}
	ru_five := env.cardinal[1]
	if ru_five.rule(ru_five.n, .cardinal) != .many {
		return error('ru plural rule(5) must be "many"')
	}
	if load_bundle(env.load_input) != 3 {
		return error('load_files must load en, ru and ru-RU')
	}
	if load_bundle(env.load_all_input) != cldr.tags().len {
		return error('load_files must load every shipped locale')
	}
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

// report_memory prints the RSS before and after the allocating workloads. It is
// skipped in profile mode, where the extra loops would bury the workloads.
fn report_memory(env Env, settings Settings, start_kb int, loaded_kb int, large_kb int) {
	println('')
	if settings.profile {
		println('rss: skipped in profile mode')
		return
	}
	if start_kb >= 0 && loaded_kb >= 0 {
		println('rss: ${start_kb} KB -> ${loaded_kb} KB after loading the fixture')
	} else {
		println('rss: unavailable on this system')
	}
	if loaded_kb >= 0 && large_kb >= 0 {
		println('rss: ${loaded_kb} KB -> ${large_kb} KB after the ${large_catalog_size}-message catalog')
	}
	mut sink := 0
	parse_before := rss_kb()
	for _ in 0 .. 3_000_000 {
		l := intl.parse_locale('zh-Hant-TW') or { panic(err.msg()) }
		sink += l.region.len
	}
	parse_after := rss_kb()
	render_before := rss_kb()
	for _ in 0 .. 200_000 {
		sink += env.fixture.ru.tr('items', {
			'count': 5
		}).len
	}
	render_after := rss_kb()
	if parse_before >= 0 && parse_after >= 0 {
		println('rss: ${parse_before} KB -> ${parse_after} KB after 3M parse_locale (sink=${sink})')
	} else {
		println('rss: unavailable on this system (sink=${sink})')
	}
	if render_before >= 0 && render_after >= 0 {
		println('rss: ${render_before} KB -> ${render_after} KB after 200k renders (sink=${sink})')
	}
}

fn main() {
	settings := settings_from_args(os.args[1..]) or {
		eprintln(err.msg())
		print_usage()
		exit(2)
	}
	if settings.help {
		print_usage()
		return
	}
	start_kb := if settings.profile { -1 } else { rss_kb() }
	env := load_env() or {
		eprintln('cannot load the benchmark fixtures: ${err.msg()}')
		exit(1)
	}
	loaded_kb := if settings.profile { -1 } else { rss_kb() }
	check_sanity(env) or {
		eprintln('sanity checks failed: ${err.msg()}')
		exit(1)
	}
	large_env := load_large_env(env.load_input.data) or {
		eprintln('cannot load the large catalog: ${err.msg()}')
		exit(1)
	}
	large_kb := if settings.profile { -1 } else { rss_kb() }
	check_large_sanity(large_env) or {
		eprintln('large catalog sanity checks failed: ${err.msg()}')
		exit(1)
	}
	println('sanity checks: ok (${tags.len} tags, ${invalid_tags.len} invalid tags, ${numbers.len} numbers)')
	println('settings: ${settings.describe()}\n')

	raw_ns := bench[string]('rfc5646.parse', parse_raw, tags[..], settings, .light)
	locale_ns := bench[string]('intl.parse_locale', parse_locale, tags[..], settings, .light)
	println('${'normalization overhead':-40} ${locale_ns - raw_ns:9.1f} ns/op  (parse_locale - parse)\n')

	bench[string]('intl.parse_locale (error path)', parse_error, invalid_tags[..], settings, .light)

	mut locales := []intl.Locale{cap: tags.len}
	for tag in tags {
		locales << intl.parse_locale(tag) or { panic(err.msg()) }
	}
	bench[intl.Locale]('Locale.str', locale_str, locales, settings, .light)
	bench[intl.Locale]('Locale.fallbacks', locale_fallbacks, locales, settings, .light)
	println('')

	bench[string]("'zh'.to_lower_ascii()", lower_ascii, tags[..], settings, .light)
	bench[string]("'zh'.to_upper_ascii()", upper_ascii, tags[..], settings, .light)
	println('')

	bench[string]('intl.num_str', num_parse, numbers[..], settings, .light)
	bench[string]('intl.num_str (error path)', num_error, invalid_numbers[..], settings, .light)
	mut number_values := []intl.Number{cap: numbers.len}
	for literal in numbers {
		number_values << intl.num_str(literal) or { panic(err.msg()) }
	}
	bench[intl.Number]('Number.i', num_i, number_values, settings, .light)
	bench[intl.Number]('Number.v', num_v, number_values, settings, .light)
	bench[intl.Number]('Number operands (i,v,f,t,w)', num_operands, number_values, settings, .light)
	bench[intl.Number]('Number.operands (i,v,f,t,w)', num_operands_once, number_values, settings, .light)
	println('')

	bench[PluralInput]('Plural rule (cardinal)', plural_category, env.cardinal, settings, .light)
	bench[PluralInput]('Plural rule (ordinal)', plural_category, env.ordinal, settings, .light)
	println('')

	bench[FormatInput]('Localizer.number', format_number, env.format, settings, .medium)
	bench[FormatInput]('Localizer.number_scaled', format_number_scaled, env.format, settings, .medium)
	bench[FormatInput]('Localizer.currency', format_currency, env.format, settings, .medium)
	bench[FormatInput]('Localizer.percent', format_percent, env.format, settings, .medium)
	bench[FormatInput]('Localizer.compact', format_compact, env.format, settings, .medium)
	bench[FormatInput]('Localizer.date', format_date, env.format, settings, .medium)
	bench[FormatInput]('Localizer.datetime', format_datetime, env.format, settings, .medium)
	bench[FormatInput]('Localizer.relative', format_relative, env.format, settings, .medium)
	bench[FormatInput]('Localizer.list', format_list, env.format, settings, .medium)
	for input in env.long_list {
		bench[ListInput]('Localizer.list (${input.items.len} items)', format_list_long,
			[input], settings, .medium)
	}
	bench[FormatInput]('Localizer.ordinal', format_ordinal, env.format, settings, .medium)
	bench[FormatInput]('Localizer.spellout', format_spellout, env.format, settings, .medium)
	bench[NegotiateInput]('intl.negotiate (1000 tags)', negotiate_rank, [env.negotiate], settings,
		.medium)
	println('')

	one := [env]
	bench[Env]('Localizer.tr (term)', render_term, one, settings, .medium)
	bench[Env]('Localizer.tr (string select)', render_select, one, settings, .medium)
	bench[Env]('Localizer.tr (plural)', render_plural, one, settings, .medium)
	bench[Env]('Localizer.tr_attr (plural)', render_attr, one, settings, .medium)
	bench[Env]('Localizer.tr (missing key)', render_missing, one, settings, .medium)
	bench[Env]('Localizer.tr_opt (missing key)', render_missing_opt, one, settings, .medium)
	bench[Env]('Localizer.has', render_has, one, settings, .medium)
	bench[Env]('Bundle.localizer', new_localizer, one, settings, .medium)
	bench[Env]('Bundle.localizer (default override)', new_localizer_default, one, settings, .medium)
	println('')

	large := [large_env]
	first_ns := bench[LargeEnv]('Localizer.tr (10k catalog, first)', render_large_first, large, settings, .medium)
	last_ns := bench[LargeEnv]('Localizer.tr (10k catalog, last)', render_large_last, large, settings, .medium)
	bench[LargeEnv]('Localizer.tr (10k catalog, 100 refs)', render_large_wide, large, settings, .medium)
	bench[LargeEnv]('Localizer.tr (10k catalog, long)', render_large_long, large, settings, .medium)
	if !settings.profile {
		ratio := check_large_catalog_budget(first_ns, last_ns) or {
			eprintln('large catalog budget failed: ${err.msg()}')
			exit(1)
		}
		println('${'large catalog budget':-40} ${ratio:9.2f} x first (limit ${large_catalog_budget_ratio:.1f}x)')
	}
	println('')

	bench[LoadInput]('intl.load_files', load_bundle, [env.load_input], settings, .heavy)
	bench[LoadInput]('intl.load_files (shipped locales)', load_bundle, [env.load_all_input], settings,
		.heavy)
	bench[LoadInput]('intl.load_files (100 files)', load_bundle, [env.load_many_input], settings,
		.heavy)
	bench[int]('cldr.tags', cldr_all, [0], settings, .heavy)
	bench[int]('cldr.en', cldr_locale, [0], settings, .heavy)

	report_memory(env, settings, start_kb, loaded_kb, large_kb)
}
