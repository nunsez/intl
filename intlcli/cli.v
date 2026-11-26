module intlcli

import cldr
import flag

const usage = 'usage: intl <command> [options]\n\ncommands:\n  check <locale-dir>\n  extract <src-dir> -o <file.ftl>\n  gen <source.ftl> -o <file.v>'

// run executes the command line and returns the process exit code.
pub fn run(args []string) int {
	if args.len < 2 {
		eprintln(usage)
		return 2
	}
	match args[1] {
		'check' {
			return run_check(args[2..]) or {
				eprintln('intl check: ${err}')
				2
			}
		}
		'extract' {
			return run_extract(args[2..]) or {
				eprintln('intl extract: ${err}')
				2
			}
		}
		'gen' {
			return run_gen(args[2..]) or {
				eprintln('intl gen: ${err}')
				2
			}
		}
		'help', '--help', '-h' {
			println(usage)
			return 0
		}
		else {
			eprintln('intl: unknown command "${args[1]}"')
			eprintln(usage)
			return 2
		}
	}
}

// run_check checks one locale directory, prints every finding and returns the
// exit code: 1 for an error, 0 when only warnings were reported.
fn run_check(args []string) !int {
	path := parse_check_args(args)!
	report := check_dir(path, locale_data: cldr.all())!
	for finding in report.findings {
		eprintln(finding.str())
	}
	if report.findings.len == 0 {
		eprintln('checked ${report.files} files: no issues')
	} else {
		eprintln('checked ${report.files} files: ${report.error_count()} errors, ${report.warning_count()} warnings')
	}
	return report.exit_code()
}

// run_extract extracts the message ids of one source tree into a Fluent
// resource and returns 0. A non-literal id is a warning, not a failure.
fn run_extract(args []string) !int {
	root, output := parse_extract_args(args)!
	report := extract_dir(root, output)!
	for warning in report.warnings {
		eprintln(warning.str())
	}
	eprintln('extracted ${report.usages.len} references from ${report.files} files into "${output}"')
	return 0
}

// run_gen writes the typed API of one source resource and returns the exit
// code: 1 when the resource cannot be generated, 0 otherwise.
fn run_gen(args []string) !int {
	source, output := parse_gen_args(args)!
	report := generate_file(source, output)!
	for warning in report.warnings {
		eprintln(warning.str())
	}
	for finding in report.findings {
		eprintln(finding.str())
	}
	if report.exit_code() != 0 {
		eprintln('intl gen: ${report.findings.len} errors, "${output}" was not written')
		return report.exit_code()
	}
	eprintln('generated ${report.messages} messages into "${output}"')
	return 0
}

// parse_check_args reads the single positional argument of `intl check`.
fn parse_check_args(args []string) !string {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl check')
	fp.description('Check Fluent resources for syntax and consistency errors.')
	rest := fp.finalize()!
	if rest.len == 0 {
		return error('a locale directory is required')
	}
	if rest.len > 1 {
		return error('unexpected argument "${rest[1]}"')
	}
	return rest[0]
}

// parse_gen_args reads the source file and the `-o` output path of `intl gen`.
fn parse_gen_args(args []string) !(string, string) {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl gen')
	fp.description('Generate a typed API for the messages of a Fluent resource.')
	output := fp.string('output', `o`, '', 'the .v file to write')
	rest := fp.finalize()!
	if rest.len == 0 {
		return error('a source file is required')
	}
	if rest.len > 1 {
		return error('unexpected argument "${rest[1]}"')
	}
	if output == '' {
		return error('an output file is required (-o)')
	}
	return rest[0], output
}

// parse_extract_args reads the source directory and the `-o` output path of
// `intl extract`.
fn parse_extract_args(args []string) !(string, string) {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl extract')
	fp.description('Extract tr/tr_attr message ids into a Fluent resource.')
	output := fp.string('output', `o`, '', 'the .ftl file to create or update')
	rest := fp.finalize()!
	if rest.len == 0 {
		return error('a source directory is required')
	}
	if rest.len > 1 {
		return error('unexpected argument "${rest[1]}"')
	}
	if output == '' {
		return error('an output file is required (-o)')
	}
	return rest[0], output
}
