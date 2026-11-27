module intlcli

import cldr
import flag

const usage = 'usage: intl <command> [options]\n\ncommands:\n  check <locale-dir>\n  extract <src-dir> -o <file.ftl>\n  gen <source.ftl> -o <file.v>\n  gen-embed <locale-dir> -o <file.v>\n  import-po <file.po> -o <file.ftl>'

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
		'gen-embed' {
			return run_gen_embed(args[2..]) or {
				eprintln('intl gen-embed: ${err}')
				2
			}
		}
		'import-po' {
			return run_import_po(args[2..]) or {
				eprintln('intl import-po: ${err}')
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
	check_args := parse_check_args(args)!
	report := check_dir(check_args.path,
		locale_data:    [cldr.en()]
		default_locale: check_args.default_locale
	)!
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

// run_gen_embed writes the `$embed_file` list of one locale directory and
// returns the exit code: 1 when the directory cannot be embedded, 0 otherwise.
fn run_gen_embed(args []string) !int {
	dir, output := parse_gen_embed_args(args)!
	report := generate_embed(dir, output)!
	for finding in report.findings {
		eprintln(finding.str())
	}
	if report.exit_code() != 0 {
		eprintln('intl gen-embed: ${report.findings.len} errors, "${output}" was not written')
		return report.exit_code()
	}
	eprintln('embedded ${report.files} files from "${dir}" into "${output}"')
	return 0
}

// run_import_po imports one PO file into a Fluent resource and returns the exit
// code: 1 when the file cannot be imported, 0 otherwise.
fn run_import_po(args []string) !int {
	source, output, id_from_comment := parse_import_po_args(args)!
	report := import_po(source, output, id_from_comment: id_from_comment, locale_data: [cldr.en()])!
	for warning in report.warnings {
		eprintln(warning.str())
	}
	for finding in report.findings {
		eprintln(finding.str())
	}
	if report.exit_code() != 0 {
		eprintln('intl import-po: ${report.findings.len} errors, "${output}" was not written')
		return report.exit_code()
	}
	eprintln('imported ${report.messages} messages from "${source}" into "${output}"')
	if report.skipped > 0 {
		eprintln('skipped ${report.skipped} entries')
	}
	return 0
}

// parse_check_args reads the single positional argument of `intl check`.
// CheckArgs is the parsed command line of `intl check`.
struct CheckArgs {
	path           string
	default_locale string
}

fn parse_check_args(args []string) !CheckArgs {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl check')
	fp.description('Check Fluent resources for syntax and consistency errors.')
	default_locale := fp.string('default-locale', 0, '', 'reference locale for the cross-locale check')
	rest := fp.finalize()!
	if rest.len == 0 {
		return error('a locale directory is required')
	}
	if rest.len > 1 {
		return error('unexpected argument "${rest[1]}"')
	}
	return CheckArgs{
		path:           rest[0]
		default_locale: default_locale
	}
}

// parse_import_po_args reads the PO file, the `-o` output path and the id flag
// of `intl import-po`.
fn parse_import_po_args(args []string) !(string, string, bool) {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl import-po')
	fp.description('Import a gettext PO file into a Fluent resource.')
	output := fp.string('output', `o`, '', 'the .ftl file to write')
	id_from_comment := fp.bool('id-from-comment', 0, false, 'take message ids from `#. id: ...` comments')
	rest := fp.finalize()!
	if rest.len == 0 {
		return error('a PO file is required')
	}
	if rest.len > 1 {
		return error('unexpected argument "${rest[1]}"')
	}
	if output == '' {
		return error('an output file is required (-o)')
	}
	return rest[0], output, id_from_comment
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

// parse_gen_embed_args reads the locale directory and the `-o` output path of
// `intl gen-embed`.
fn parse_gen_embed_args(args []string) !(string, string) {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl gen-embed')
	fp.description('Generate the $embed_file list of a locale directory.')
	output := fp.string('output', `o`, '', 'the .v file to write')
	rest := fp.finalize()!
	if rest.len == 0 {
		return error('a locale directory is required')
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
