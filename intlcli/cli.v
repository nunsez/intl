module intlcli

import cldr
import flag
import intl
import intl.intlgen
import json2
import os

const usage = 'usage: intl <command> [options]\n\ncommands:\n  check <locale-dir>\n  fmt <file.ftl|locale-dir> [--check]\n  gen <source.ftl|locale-dir> -o <file.v>\n  gen-embed <locale-dir> -o <file.v>\n  data-fetch --release <tag> --locales <tags> [--out <dir>]\n  data-gen --json-dir <dir> --locales <tags> -o <dir> [--check] [--package <name>]'

// run executes the command line and returns the process exit code.
pub fn run(args []string) int {
	if args.len < 2 {
		eprintln(usage)
		return 2
	}
	match args[1] {
		'check' {
			return run_check(args[2..])
		}
		'fmt' {
			return run_fmt(args[2..])
		}
		'gen' {
			return run_gen(args[2..])
		}
		'gen-embed' {
			return run_gen_embed(args[2..])
		}
		'data-fetch', 'data-gen' {
			// The locale data commands live in `intlgen`, which owns its flags and
			// its findings. It reads `os.args`, so it gets the program name and the
			// command word back.
			command := if args[1] == 'data-fetch' { 'fetch' } else { 'gen' }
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

// run_check checks one locale directory, prints every finding and returns the
// exit code: 1 for an error, 0 when only warnings were reported. A usage error
// exits 2. With `json` the report goes to stdout as JSON and nothing is written
// to stderr, so a tool reads one stream.
fn run_check(args []string) int {
	check_args := parse_check_args(args) or {
		eprintln('intl check: ${err.msg()}')
		return 2
	}
	report := check_dir(check_args.path,
		locale_data:       [cldr.en()]
		plural_categories: check_args.plural_categories
		default_locale:    check_args.default_locale
		usage_dir:         check_args.usage_dir
	) or {
		eprintln('intl check: ${err.msg()}')
		return 1
	}
	if check_args.json {
		println(check_report_json(report))
		return report.exit_code()
	}
	for finding in report.findings {
		eprintln(finding.str())
	}
	for stats in report.stats {
		eprintln(stats_line(stats))
	}
	if report.findings.len == 0 {
		eprintln('checked ${report.files} files: no issues')
	} else {
		eprintln('checked ${report.files} files: ${report.error_count()} errors, ${report.warning_count()} warnings')
	}
	return report.exit_code()
}

// check_report_json renders a report as the JSON of its public shape, so the
// document has one definition: `CheckReport` itself. The caller counts the
// findings from the list rather than from a summary that could disagree with it.
fn check_report_json(report CheckReport) string {
	return json2.encode(report)
}

// stats_line formats the coverage of one locale as one line of the human report.
// An empty reference counts as fully translated: there is nothing to miss.
fn stats_line(stats LocaleStats) string {
	translated := stats.translated()
	percent := if stats.total > 0 { translated * 100 / stats.total } else { 100 }
	return '${stats.locale}: ${translated}/${stats.total} translated (${percent}%), ${stats.missing} missing, ${stats.stale} stale'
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

// CheckArgs is the parsed command line of `intl check`.
struct CheckArgs {
	path              string
	default_locale    string
	plural_categories map[string][]intl.PluralCategory
	usage_dir         string
	json              bool
}

// parse_check_args reads the positional locale directory and the flags of `intl
// check`.
fn parse_check_args(args []string) !CheckArgs {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl check')
	fp.description('Check Fluent resources for syntax and consistency errors.')
	default_locale := fp.string('default-locale', 0, '', 'reference locale for the cross-locale check')
	json := fp.bool('json', 0, false, 'write the report to stdout as JSON')
	usage_dir := fp.string('usage', 0, '', 'directory of V sources to scan for the messages they use')
	declared := fp.string_multi('plural-categories', 0, 'plural categories of a locale, as tag=one,other; repeatable',
		flag.FlagConfig{})
	rest := fp.finalize()!
	if rest.len == 0 {
		return error('a locale directory is required')
	}
	if rest.len > 1 {
		return error('unexpected argument "${rest[1]}"')
	}
	return CheckArgs{
		path:              rest[0]
		default_locale:    default_locale
		plural_categories: parse_plural_categories(declared)!
		usage_dir:         usage_dir
		json:              json
	}
}

// parse_plural_categories turns the `--plural-categories` values into the
// categories of each locale. A value is `tag=one,other`: the tag is normalized
// the way a resource tag is, so `RU` and `ru` are the same entry and a repeat is
// an error, and `other` is required, because every locale has it and a set
// without it would hide a real gap.
fn parse_plural_categories(values []string) !map[string][]intl.PluralCategory {
	mut declared := map[string][]intl.PluralCategory{}
	for value in values {
		parts := value.split('=')
		if parts.len != 2 || parts[0].trim_space() == '' || parts[1].trim_space() == '' {
			return error('--plural-categories expects "tag=one,other", got "${value}"')
		}
		raw_tag := parts[0].trim_space()
		locale := intl.parse_locale(raw_tag) or {
			return error('--plural-categories: invalid locale "${raw_tag}": ${err.msg()}')
		}
		tag := locale.str()
		if tag in declared {
			return error('--plural-categories: duplicate locale "${tag}"')
		}
		mut categories := []intl.PluralCategory{}
		for name in parts[1].split(',') {
			trimmed := name.trim_space()
			category := plural_category_from_name(trimmed) or {
				return error('--plural-categories: unknown plural category "${trimmed}" for "${tag}": use ${plural_category_names.join(', ')}')
			}
			if category in categories {
				return error('--plural-categories: duplicate plural category "${trimmed}" for "${tag}"')
			}
			categories << category
		}
		if intl.PluralCategory.other !in categories {
			return error('--plural-categories: "${tag}" must declare the "other" category')
		}
		declared[tag] = categories
	}
	return declared
}

// plural_category_from_name returns the category a `--plural-categories` value names.
fn plural_category_from_name(name string) ?intl.PluralCategory {
	for category in [intl.PluralCategory.zero, .one, .two, .few, .many, .other] {
		if category.str() == name {
			return category
		}
	}
	return none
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
