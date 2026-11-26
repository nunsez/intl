module intlcli

import cldr
import flag

const usage = 'usage: intl check <locale-dir>'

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
