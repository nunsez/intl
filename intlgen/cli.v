module intlgen

import flag
import os

// Options configures one generator run.
struct Options {
	root         string = @VMODROOT // module root, the base of every relative path
	locales      []string // tags to generate; empty means generated_locales
	out          string = 'cldr' // output directory, relative to root or absolute
	package_name string = 'cldr' // V package name of the generated files
	check        bool // verify the generated files instead of writing them
}

// run executes the command line and returns the process exit code.
pub fn run(args []string) int {
	opts := parse_args(args) or {
		eprintln('intlgen: ${err}')
		return 1
	}
	rules := generate(opts) or {
		eprintln('intlgen: ${err}')
		return 1
	}
	if !opts.check {
		println(check_flags_hint(rules))
	}
	return 0
}

// check_flags_hint renders the `--plural-categories` values of the generated
// locales, so a project copies them into `intl check` instead of reading the
// categories out of the generated source. The cardinal family is what the flag
// declares; `other` is the fallback every locale has, so it is appended rather
// than read from the rules, exactly as the generated `plural_categories` does.
fn check_flags_hint(rules []LocaleRules) string {
	mut flags := []string{cap: rules.len}
	for locale in rules {
		mut categories := locale.rules.map(it.category)
		categories << 'other'
		flags << '--plural-categories ${locale.tag}=${categories.join(',')}'
	}
	return 'note: `intl check <dir>` needs the plural categories of the generated locales:\n  ${flags.join('\n  ')}'
}

// parse_args reads the command line into Options.
fn parse_args(args []string) !Options {
	mut fp := flag.new_flag_parser(args)
	fp.application('intlgen')
	fp.description('Generate locale data sources from the vendored CLDR JSON.')
	fp.skip_executable()
	check := fp.bool('check', 0, false, 'verify the generated files are up to date')
	root := fp.string('root', 0, @VMODROOT, 'module root to read and write')
	locales := fp.string('locales', 0, '', 'comma-separated tags (default: the shipped set)')
	out := fp.string('out', 0, 'cldr', 'output directory, relative to --root or absolute')
	package_name := fp.string('package', 0, 'cldr', 'V package name of the generated files')
	rest := fp.finalize()!
	if rest.len > 0 {
		return error('unexpected argument "${rest[0]}"')
	}
	if !valid_package_name(package_name) {
		return error('invalid package name "${package_name}": use [a-z][a-z0-9_]*')
	}
	return Options{
		root:         root
		locales:      parse_locales(locales, root)!
		out:          out
		package_name: package_name
		check:        check
	}
}

// parse_locales splits the --locales list, validates every tag against the
// vendored CLDR, and returns a sorted, duplicate-free list. An empty input selects
// the shipped locales, and then the CLDR is not read at all, so a default run does
// not depend on the vendored data being present.
fn parse_locales(raw string, root string) ![]string {
	mut parts := []string{}
	for part in raw.split(',') {
		tag := part.trim_space()
		if tag != '' {
			parts << tag
		}
	}
	if parts.len == 0 {
		return generated_locales.clone()
	}
	available := read_locale_tags(root)!
	mut tags := []string{}
	for tag in parts {
		if tag !in available {
			return error('unknown locale "${tag}": the vendored CLDR data has no locale for it')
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
	tags := if opts.locales.len > 0 { opts.locales } else { generated_locales }
	out := if opts.out != '' { opts.out } else { 'cldr' }
	package_name := if opts.package_name != '' { opts.package_name } else { 'cldr' }
	out_dir := if os.is_abs_path(out) { out } else { os.join_path(opts.root, out) }
	version := read_cldr_version(opts.root)!
	locales := read_plural_rules(opts.root, tags)!
	numbers := read_number_data(opts.root, tags)!
	dates := read_date_data(opts.root, tags)!
	ordinals := read_ordinal_data(opts.root, tags)!
	spellouts := read_spellout_data(opts.root, tags)!
	mut stale := []string{}
	for file in generated(version, locales, numbers, dates, ordinals, spellouts, package_name)! {
		full := os.join_path(out_dir, file.path)
		display := os.join_path(out, file.path)
		if !opts.check {
			os.mkdir_all(os.dir(full))!
			os.write_file(full, file.content)!
			continue
		}
		current := os.read_file(full) or {
			stale << '${display} is missing'
			continue
		}
		if current != file.content {
			stale << '${display} is out of date'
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
