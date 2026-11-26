module main

import flag
import os

// Options configures one generator run.
struct Options {
	root  string = @VMODROOT // module root, the base of every path below
	check bool // verify the generated files instead of writing them
}

fn main() {
	opts := parse_args(os.args) or {
		eprintln('intlgen: ${err}')
		exit(1)
	}
	run(opts) or {
		eprintln('intlgen: ${err}')
		exit(1)
	}
}

// parse_args reads the command line into Options.
fn parse_args(args []string) !Options {
	mut fp := flag.new_flag_parser(args)
	fp.application('intlgen')
	fp.description('Generate the cldr/ sources from the vendored CLDR JSON.')
	fp.skip_executable()
	check := fp.bool('check', 0, false, 'verify the generated files are up to date')
	root := fp.string('root', 0, @VMODROOT, 'module root to read and write')
	rest := fp.finalize()!
	if rest.len > 0 {
		return error('unexpected argument "${rest[0]}"')
	}
	return Options{
		root:  root
		check: check
	}
}

// run writes the generated files, or verifies them when `check` is set and
// reports the first one that is missing or out of date.
fn run(opts Options) ! {
	version := read_cldr_version(opts.root)!
	locales := read_plural_rules(opts.root, generated_locales)!
	numbers := read_number_data(opts.root, generated_locales)!
	dates := read_date_data(opts.root, generated_locales)!
	for file in generated(version, locales, numbers, dates)! {
		full := os.join_path(opts.root, file.path)
		if !opts.check {
			os.write_file(full, file.content)!
			continue
		}
		current := os.read_file(full) or {
			return error('${file.path} is missing: run `v run ./cmd/intlgen`')
		}
		if current != file.content {
			return error('${file.path} is out of date: run `v run ./cmd/intlgen`')
		}
	}
}
