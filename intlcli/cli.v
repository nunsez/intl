module intlcli

import flag
import intl.intlgen
import os

const usage = 'usage: intl <command> [options]\n\ncommands:\n  fmt <file.ftl|locale-dir> [--check]\n  gen <source.ftl|locale-dir> -o <file.v>\n  gen-embed <locale-dir> -o <file.v>\n  data-fetch --release <tag> --locales <tags> [--out <dir>]\n  data-gen --json-dir <dir> --locales <tags> -o <dir> [--check] [--package <name>]\n  data-bootstrap --locales <tags> [-o <dir>] [--release <tag>] [--json-dir <dir>] [--keep-json] [--package <name>]'

// run executes the command line and returns the process exit code.
pub fn run(args []string) int {
	if args.len < 2 {
		eprintln(usage)
		return 2
	}
	match args[1] {
		'fmt' {
			return run_fmt(args[2..])
		}
		'gen' {
			return run_gen(args[2..])
		}
		'gen-embed' {
			return run_gen_embed(args[2..])
		}
		'data-fetch', 'data-gen', 'data-bootstrap' {
			// The locale data commands live in `intlgen`, which owns their flags
			// and findings. It reads `os.args`, so it gets the program name and the
			// command word back.
			command := match args[1] {
				'data-fetch' { 'fetch' }
				'data-gen' { 'gen' }
				else { 'bootstrap' }
			}
			mut forwarded := [args[0], command]
			forwarded << args[2..]
			return intlgen.run(forwarded)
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

// run_gen writes the typed API of a resource or of the reference locale of a
// locale directory. A usage error exits 2; a source or output error exits 1
// without writing the output.
fn run_gen(args []string) int {
	gen_args := parse_gen_args(args) or {
		eprintln('intl gen: ${err}')
		return 2
	}
	dir := os.is_dir(gen_args.source)
	if gen_args.default_locale != '' && !dir {
		eprintln('intl gen: --default-locale needs a locale directory, not a single file')
		return 2
	}
	mut report := GenReport{}
	if dir {
		report = generate_dir(gen_args.source, gen_args.output, gen_args.default_locale) or {
			eprintln('intl gen: ${err}')
			return 1
		}
	} else {
		report = generate_file(gen_args.source, gen_args.output) or {
			eprintln('intl gen: ${err}')
			return 1
		}
	}
	for warning in report.warnings {
		eprintln(warning.str())
	}
	for finding in report.findings {
		eprintln(finding.str())
	}
	if report.exit_code() != 0 {
		eprintln('intl gen: ${report.findings.len} errors, "${gen_args.output}" was not written')
		return report.exit_code()
	}
	eprintln('generated ${report.messages} messages into "${gen_args.output}"')
	return 0
}

// run_gen_embed writes the `$embed_file` list of one locale directory. A usage
// error exits 2; a directory or output error exits 1 without writing the output.
fn run_gen_embed(args []string) int {
	dir, output := parse_gen_embed_args(args) or {
		eprintln('intl gen-embed: ${err}')
		return 2
	}
	report := generate_embed(dir, output) or {
		eprintln('intl gen-embed: ${err}')
		return 1
	}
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

// parse_gen_args reads the source file and the `-o` output path of `intl gen`.
// GenArgs is the parsed command line of `intl gen`.
struct GenArgs {
	source         string
	output         string
	default_locale string
}

fn parse_gen_args(args []string) !GenArgs {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl gen')
	fp.description('Generate a typed API for the messages of a Fluent resource or of the reference locale of a locale directory.')
	output := fp.string('output', `o`, '', 'the .v file to write')
	default_locale := fp.string('default-locale', 0, '', 'reference locale of a locale directory')
	rest := fp.finalize()!
	if rest.len == 0 {
		return error('a source file or a locale directory is required')
	}
	if rest.len > 1 {
		return error('unexpected argument "${rest[1]}"')
	}
	if output == '' {
		return error('an output file is required (-o)')
	}
	return GenArgs{
		source:         rest[0]
		output:         output
		default_locale: default_locale
	}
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
