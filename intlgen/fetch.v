module intlgen

import crypto.sha256
import flag
import json2
import net.http
import os
import time

// fetch_manifest_name is the file the fetcher writes next to the data. It lets a
// repeated run keep the files that are already there and unchanged.
const fetch_manifest_name = 'manifest.json'

// max_fetch_bytes bounds one downloaded file. CLDR JSON files are far smaller;
// the bound keeps a mistyped URL or a hostile response from filling memory.
const max_fetch_bytes = 16 * 1024 * 1024

// fetch_timeout bounds one request, so a stalled connection cannot hang the
// command. The retry count covers transient socket errors; a 404 is final.
const fetch_timeout = 30 * time.second
const fetch_max_retries = 5

// max_locale_tag_len is the longest CLDR tag the fetcher accepts. BCP 47 tags
// are at most 35 characters; the limit leaves room without allowing an
// unbounded path component.
const max_locale_tag_len = 64

// FetchOptions is the parsed command line of `intl data-fetch`.
struct FetchOptions {
	release string
	locales []string
	out     string = 'cldr-json'
}

// FetchManifest is what one completed run downloaded: the release and the hash of
// every file it wrote.
struct FetchManifest {
	release string
	files   []ManifestFile
}

// ManifestFile is one downloaded file and its content hash.
struct ManifestFile {
	path   string
	sha256 string
}

// FetchReport is the result of one run: how many files were written, kept and
// absent, so the caller can report it in one line.
struct FetchReport {
mut:
	release string
	written int
	kept    int
	absent  int
}

// run_fetch executes `intl data-fetch` and returns the process exit code: 2 for a
// usage error, 1 when a file cannot be downloaded or written.
fn run_fetch(args []string) int {
	opts := parse_fetch_args(args) or {
		eprintln('intl: data-fetch: ${err}')
		return 2
	}
	report := fetch(opts) or {
		eprintln('intl: data-fetch: ${err}')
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
	eprintln('fetched ${report.written} files, kept ${report.kept}, for ${opts.locales.len} locales from CLDR ${report.release} into "${opts.out}"')
	return 0
}

// parse_fetch_args reads the command line of `intl data-fetch`. It takes the
// arguments after the command word, so the executable is not part of them.
fn parse_fetch_args(args []string) !FetchOptions {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl data-fetch')
	fp.description('Download the CLDR JSON of the locales to generate.')
	release := fp.string('release', 0, '', 'CLDR release tag to download, such as 49.0.0')
	locales := fp.string('locales', 0, '', 'comma-separated tags to download')
	out := fp.string('out', `o`, 'cldr-json', 'directory to write the JSON into')
	rest := fp.finalize()!
	if rest.len > 0 {
		return error('unexpected argument "${rest[0]}"')
	}
	if !is_data_version(release) {
		return error('invalid release "${release}": expected a tag like 49.0.0')
	}
	if out == '' {
		return error('an output directory is required (--out)')
	}
	return FetchOptions{
		release: release
		locales: parse_fetch_locales(locales)!
		out:     out
	}
}

// parse_fetch_locales splits the --locales list into sorted, duplicate-free tags.
// An empty list is an error: there is no shipped set to fall back to.
// split_locale_list splits a comma-separated --locales value, trims the parts,
// drops the empty ones and returns the sorted, duplicate-free list.
fn split_locale_list(raw string) []string {
	mut tags := []string{}
	for part in raw.split(',') {
		tag := part.trim_space()
		if tag != '' && tag !in tags {
			tags << tag
		}
	}
	tags.sort()
	return tags
}

fn parse_fetch_locales(raw string) ![]string {
	tags := split_locale_list(raw)
	if tags.len == 0 {
		return error('at least one locale is required (--locales)')
	}
	for tag in tags {
		if !is_fetch_tag(tag) {
			return error('invalid locale tag "${tag}"')
		}
	}
	return tags
}

// is_fetch_tag reports whether a tag is safe as a URL and path component: ASCII
// letters, digits and dashes, not empty and not starting or ending with a dash.
// This rejects `..`, separators and whitespace before they reach a path join.
fn is_fetch_tag(tag string) bool {
	if tag == '' || tag.len > max_locale_tag_len {
		return false
	}
	if tag[0] == `-` || tag[tag.len - 1] == `-` {
		return false
	}
	for i in 0 .. tag.len {
		c := tag[i]
		if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)
			|| c == `-`) {
			return false
		}
	}
	return true
}

// fetch downloads the CLDR files of the requested locales into the output
// directory and writes the manifest. A file the manifest already records with the
// same hash is kept, so a repeated run only downloads what changed.
fn fetch(opts FetchOptions) !FetchReport {
	os.mkdir_all(opts.out) or { return error('cannot create "${opts.out}": ${err}') }
	mut manifest := read_fetch_manifest(opts.out)
	if recorded := manifest {
		// A manifest of another release describes other bytes, so its hashes
		// cannot decide whether a file is up to date.
		if recorded.release != opts.release {
			manifest = none
		}
	}
	mut report := FetchReport{
		release: opts.release
	}
	mut files := []ManifestFile{}
	for file in input_files(opts.locales) {
		if up_to_date(opts.out, manifest, file.path) {
			files << ManifestFile{
				path:   file.path
				sha256: previous_hash(manifest, file.path)
			}
			report.kept++
			continue
		}
		text := download(release_url(opts.release, file.path)) or {
			if file.optional && err.msg().ends_with('HTTP 404') {
				report.absent++
				continue
			}
			return error(err.msg())
		}
		write_input_file(opts.out, file.path, text)!
		files << ManifestFile{
			path:   file.path
			sha256: sha256.hexhash(text)
		}
		report.written++
	}
	write_fetch_manifest(opts.out, FetchManifest{
		release: opts.release
		files:   files
	})!
	return report
}

// up_to_date reports whether the output directory already holds the file the
// manifest recorded for it, with the recorded hash.
fn up_to_date(dir string, manifest ?FetchManifest, path string) bool {
	hash := previous_hash(manifest, path)
	if hash == '' {
		return false
	}
	text := os.read_file(os.join_path(dir, path)) or { return false }
	return sha256.hexhash(text) == hash
}

// previous_hash returns the hash the manifest recorded for one path, or an empty
// string when it has none.
fn previous_hash(manifest ?FetchManifest, path string) string {
	recorded := manifest or { return '' }
	for file in recorded.files {
		if file.path == path {
			return file.sha256
		}
	}
	return ''
}

// download returns the body of one URL. A status other than 200 is an error, so a
// moved or mistyped path fails loudly instead of writing an error page.
fn download(url string) !string {
	response := http.fetch(
		method:        .get
		url:           url
		read_timeout:  fetch_timeout
		write_timeout: fetch_timeout
		max_retries:   fetch_max_retries
	) or { return error('cannot download "${url}": ${err}') }
	if response.status_code != 200 {
		return error('cannot download "${url}": HTTP ${response.status_code}')
	}
	if response.body.len > max_fetch_bytes {
		return error('cannot download "${url}": the file is too large (${response.body.len} bytes, max ${max_fetch_bytes})')
	}
	return response.body
}

// write_input_file writes one downloaded file under the output directory,
// creating its parent directories.
fn write_input_file(dir string, rel string, text string) ! {
	if !is_safe_relative_path(rel) {
		return error('invalid output path "${rel}"')
	}
	path := os.join_path(dir, rel)
	os.mkdir_all(os.dir(path))!
	os.write_file(path, text) or { return error('cannot write "${path}": ${err}') }
}

// is_safe_relative_path rejects an absolute path and a `..` segment, so a
// manifest or a locale tag can never make the fetcher write outside its output
// directory.
fn is_safe_relative_path(path string) bool {
	if path == '' || path.starts_with('/') || path.starts_with('\\') {
		return false
	}
	if path.len >= 2 && path[1] == `:` {
		return false
	}
	for segment in path.replace('\\', '/').split('/') {
		if segment == '..' {
			return false
		}
	}
	return true
}

// read_fetch_manifest returns the manifest of the output directory, or none when
// it is missing, unreadable or malformed. The manifest is a cache, so a broken one
// only means the next run downloads everything again.
fn read_fetch_manifest(dir string) ?FetchManifest {
	path := os.join_path(dir, fetch_manifest_name)
	text := os.read_file(path) or { return none }
	return json2.decode[FetchManifest](text) or { none }
}

// write_fetch_manifest records what the run downloaded, so a repeated run can
// keep the unchanged files.
fn write_fetch_manifest(dir string, manifest FetchManifest) ! {
	path := os.join_path(dir, fetch_manifest_name)
	os.mkdir_all(os.dir(path))!
	os.write_file(path, json2.encode(manifest)) or {
		return error('cannot write "${path}": ${err}')
	}
}
