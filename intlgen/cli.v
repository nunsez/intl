module intlgen

import flag
import os

// Options configures one generator run.
struct Options {
	json_dir     string   // directory holding the CLDR JSON, laid out as upstream
	locales      []string // tags to generate, at least one
	out          string = 'cldr' // output directory, relative to the current directory or absolute
	package_name string = 'cldr' // V package name of the generated files
	check        bool // verify the generated files instead of writing them
}

// run executes one `intl data-gen` or `intl data-fetch` command and returns the
// process exit code. `args` has the shape of `os.args`: the program name, the
// command word and the flags. A bare flag list is the generator, so the entry
// point keeps working when a caller omits the command word.
pub fn run(args []string) int {
	if args.len < 2 {
		eprintln('intl: expected "fetch" or "gen"')
		return 2
	}
	match args[1] {
		'fetch' {
			return run_fetch(args[2..])
		}
		'gen' {
			return run_generate(args[2..])
		}
		'bootstrap' {
			return run_bootstrap(args[2..])
		}
		else {
			return run_generate(args[1..])
		}
	}
}

// BootstrapOptions is the parsed command line of `intl data-bootstrap`: one
// fetch followed by one generation over the same directory and tags.
struct BootstrapOptions {
	fetch FetchOptions
	gen   Options
}

// run_bootstrap downloads the CLDR input and generates the locale data in one
// run. It is the one-command path from "I need locale de" to a generated file.
fn run_bootstrap(args []string) int {
	opts := parse_bootstrap_args(args) or {
		eprintln('intl: data-bootstrap: ${err}')
		return 2
	}
	report := fetch(opts.fetch) or {
		eprintln('intl: data-bootstrap: ${err}')
		return 1
	}
	if report.absent > 0 {
		count := if report.absent == 1 {
			'1 optional file is'
		} else {
			'${report.absent} optional files are'
		}
		eprintln('note: ${count} absent from CLDR ${report.release}')
	}
	eprintln('fetched ${report.written} files, kept ${report.kept}, for ${opts.fetch.locales.len} locales from CLDR ${report.release} into "${opts.fetch.out}"')
	rules := generate(opts.gen) or {
		eprintln('intl: data-bootstrap: ${err}')
		return 1
	}
	println(plural_categories_hint(rules))
	return 0
}

// parse_bootstrap_args reads the command line of `intl data-bootstrap`. It
// shares the release, tag and package validation of the two separate commands.
fn parse_bootstrap_args(args []string) !BootstrapOptions {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl data-bootstrap')
	fp.description('Download the CLDR JSON and generate the locale data in one run.')
	release := fp.string('release', 0, '', 'CLDR release tag to download, such as 49.0.0')
	locales := fp.string('locales', 0, '', 'comma-separated tags to download and generate')
	json_dir := fp.string('json-dir', 0, 'cldr-json', 'directory to write the CLDR JSON into')
	out := fp.string('out', `o`, 'cldr', 'output directory, relative to the current directory or absolute')
	package_name := fp.string('package', 0, 'cldr', 'V package name of the generated files')
	rest := fp.finalize()!
	if rest.len > 0 {
		return error('unexpected argument "${rest[0]}"')
	}
	if !is_data_version(release) {
		return error('invalid release "${release}": expected a tag like 49.0.0')
	}
	if json_dir == '' {
		return error('an input directory is required (--json-dir)')
	}
	if !valid_package_name(package_name) {
		return error('invalid package name "${package_name}": use [a-z][a-z0-9_]*')
	}
	tags := parse_fetch_locales(locales)!
	return BootstrapOptions{
		fetch: FetchOptions{
			release: release
			locales: tags
			out:     json_dir
		}
		gen:   Options{
			json_dir:     json_dir
			locales:      tags
			out:          out
			package_name: package_name
		}
	}
}

// run_generate executes the generator command and returns the process exit code:
// 2 for a usage error, 1 when the output cannot be generated or written.
fn run_generate(args []string) int {
	opts := parse_args(args) or {
		eprintln('intl: data-gen: ${err}')
		return 2
	}
	rules := generate(opts) or {
		eprintln('intl: data-gen: ${err}')
		return 1
	}
	if !opts.check {
		println(plural_categories_hint(rules))
	}
	return 0
}

// plural_categories_hint renders the `CheckConfig.plural_categories` map of the
// generated locales, so a project copies it into its checker call instead of
// reading the categories out of the generated source. The cardinal family is
// what the map declares; `other` is the fallback every locale has, so it is
// appended rather than read from the rules, exactly as the generated
// `plural_categories` does.
fn plural_categories_hint(rules []LocaleRules) string {
	mut entries := []string{cap: rules.len}
	for locale in rules {
		mut categories := locale.rules.map(it.category)
		categories << 'other'
		mut names := []string{cap: categories.len}
		for category in categories {
			names << '.' + category
		}
		entries << "'${locale.tag}': [${names.join(', ')}]"
	}
	return 'note: intlcli.check_dir(plural_categories: ...) needs the plural categories of the generated locales:\n  ${entries.join('\n  ')}'
}

// parse_args reads the generator command line into Options. It takes the
// arguments after the command word, so the executable is not part of them.
fn parse_args(args []string) !Options {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl data-gen')
	fp.description('Generate locale data sources from CLDR JSON.')
	check := fp.bool('check', 0, false, 'verify the generated files are up to date')
	json_dir := fp.string('json-dir', 0, '', 'directory holding the CLDR JSON, laid out as upstream')
	locales := fp.string('locales', 0, '', 'comma-separated tags to generate')
	out := fp.string('out', `o`, 'cldr', 'output directory, relative to the current directory or absolute')
	package_name := fp.string('package', 0, 'cldr', 'V package name of the generated files')
	rest := fp.finalize()!
	if rest.len > 0 {
		return error('unexpected argument "${rest[0]}"')
	}
	if !valid_package_name(package_name) {
		return error('invalid package name "${package_name}": use [a-z][a-z0-9_]*')
	}
	if json_dir == '' {
		return error('an input directory is required (--json-dir)')
	}
	if !os.is_dir(json_dir) {
		return error('input directory "${json_dir}" is not a directory')
	}
	return Options{
		json_dir:     json_dir
		locales:      parse_locales(locales, json_dir)!
		out:          out
		package_name: package_name
		check:        check
	}
}

// parse_locales splits the --locales list, validates every tag against the input
// directory, and returns a sorted, duplicate-free list. An empty list is an error:
// the input directory may hold many locales and there is no shipped set to fall
// back to.
fn parse_locales(raw string, data_dir string) ![]string {
	mut parts := []string{}
	for part in raw.split(',') {
		tag := part.trim_space()
		if tag != '' {
			parts << tag
		}
	}
	if parts.len == 0 {
		return error('at least one locale is required (--locales)')
	}
	available := read_locale_tags(data_dir)!
	mut tags := []string{}
	for tag in parts {
		if tag !in available {
			return error('unknown locale "${tag}": the CLDR data in "${data_dir}" has no locale for it')
		}
		if tag !in tags {
			tags << tag
		}
	}
	tags.sort()
	return tags
}

// valid_package_name reports whether name is a lowercase V module name.
fn valid_package_name(name string) bool {
	if name.len == 0 {
		return false
	}
	if name[0] < `a` || name[0] > `z` {
		return false
	}
	for c in name {
		if (c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) || c == `_` {
			continue
		}
		return false
	}
	return true
}

// generate writes the generated files, or verifies them when `check` is set. A
// check reports every file that is missing or out of date at once, so one run
// lists the whole set to regenerate instead of stopping at the first. It returns
// the plural rules it read, so the caller can name the categories of every locale.
fn generate(opts Options) ![]LocaleRules {
	tags := opts.locales
	out := if opts.out != '' { opts.out } else { 'cldr' }
	package_name := if opts.package_name != '' { opts.package_name } else { 'cldr' }
	version := read_cldr_version(opts.json_dir)!
	locales := read_plural_rules(opts.json_dir, tags)!
	numbers := read_number_data(opts.json_dir, tags)!
	dates := read_date_data(opts.json_dir, tags)!
	ordinals := read_ordinal_data(opts.json_dir, tags)!
	spellouts := read_spellout_data(opts.json_dir, tags)!
	mut stale := []string{}
	for file in generated(version, locales, numbers, dates, ordinals, spellouts, package_name)! {
		full := os.join_path(out, file.path)
		if !opts.check {
			os.mkdir_all(os.dir(full))!
			os.write_file(full, file.content)!
			continue
		}
		current := os.read_file(full) or {
			stale << '${full} is missing'
			continue
		}
		if current != file.content {
			stale << '${full} is out of date'
		}
	}
	if stale.len > 0 {
		count := if stale.len == 1 {
			'1 generated file is'
		} else {
			'${stale.len} generated files are'
		}
		return error('${count} not up to date (run the generator again):\n  ${stale.join('\n  ')}')
	}
	return locales
}
