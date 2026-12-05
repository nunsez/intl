module intlcli

import flag
import intl.internal.fs
import os
import parser
import strings

// fmt_indent is the indentation of an attribute or a select variant.
const fmt_indent = '    '

// FmtArgs is the parsed command line of `intl fmt`.
struct FmtArgs {
	path  string
	check bool
}

// FmtBlockKind is what a run of lines is: an entry, a run of comments, or
// nothing yet.
enum FmtBlockKind {
	none
	entry
	comment
}

// FmtBlock is a run of consecutive lines that the formatter treats as one unit:
// an entry with its attributes and variants, or a run of comments.
struct FmtBlock {
	kind         FmtBlockKind
	lines        []string
	blank_before bool
}

// run_fmt formats every Fluent resource under the path and returns the exit
// code: 1 when a file cannot be read or written, when `--check` found a file
// that is not formatted, or when a file cannot be parsed; 2 for a usage error.
fn run_fmt(args []string) int {
	fmt_args := parse_fmt_args(args) or {
		eprintln('intl fmt: ${err.msg()}')
		return 2
	}
	files := fmt_files(fmt_args.path) or {
		eprintln('intl fmt: ${err.msg()}')
		return 1
	}
	mut rejected := false
	mut unformatted := 0
	for file in files {
		text := os.read_file(file) or {
			eprintln('intl fmt: cannot read "${file}": ${err.msg()}')
			return 1
		}
		formatted := format_resource(text) or {
			eprintln('${file}: ${err.msg()}')
			rejected = true
			continue
		}
		if formatted == text {
			continue
		}
		if fmt_args.check {
			println('${file}: not formatted')
			unformatted++
			continue
		}
		fs.write_atomic(file, formatted) or {
			eprintln('intl fmt: cannot write "${file}": ${err.msg()}')
			return 1
		}
	}
	if rejected {
		return 1
	}
	if fmt_args.check && unformatted > 0 {
		return 1
	}
	return 0
}

fn parse_fmt_args(args []string) !FmtArgs {
	mut fp := flag.new_flag_parser(args)
	fp.application('intl')
	fp.description('Format Fluent resources: indentation, spacing and blank lines.')
	check := fp.bool('check', 0, false, 'report the files that are not formatted, write nothing')
	rest := fp.finalize()!
	if rest.len != 1 {
		return error('expected exactly one resource file or directory')
	}
	return FmtArgs{
		path:  rest[0]
		check: check
	}
}

// fmt_files lists the resources to format: the file itself, or every `.ftl` file
// under a directory.
fn fmt_files(path string) ![]string {
	if os.is_file(path) {
		return [path]
	}
	if !os.is_dir(path) {
		return error('"${path}" is not a file or a directory')
	}
	return fs.walk_files(path, '.ftl', [])!
}

// format_resource returns the text with its structure normalized and every
// pattern left byte for byte as written. A file with a parse error is refused:
// rewriting the structure around an entry the parser could not read would move
// the error instead of reporting it.
//
// Normalized: the head of an entry at column 0 with one space around `=`, the
// indentation of attributes and variants, one blank line between two entries,
// runs of blank lines elsewhere, and one `\n` at the end. Line endings become
// `\n`. Never touched: the text of a pattern, the indentation of its
// continuation lines, blank lines inside an entry, and the text of a comment.
fn format_resource(text string) !string {
	resource, diagnostics := parser.parse(text, '', skip_cycle_check: true)!
	if diagnostics.len > 0 {
		first := diagnostics[0]
		return error('${first.line}:${first.column}: ${first.message}')
	}
	mut spans := []parser.Span{}
	for message in resource.messages {
		spans << message.span
	}
	for term in resource.terms {
		spans << term.span
	}
	spans.sort(a.start < b.start)
	lines, starts := split_lines(text)
	mut blocks := []FmtBlock{}
	mut lines_of_block := []string{}
	mut kind := FmtBlockKind.none
	mut span_of_block := -1
	mut blank_before := false
	mut pending_blank := false
	mut span := 0
	for i, line in lines {
		start := starts[i]
		end := start + line.len
		for span < spans.len && spans[span].end <= start {
			span++
		}
		// A line belongs to an entry when its first byte is inside the span, or
		// when the span starts inside the line: an entry may be indented, and its
		// span starts at the id, not at the column 0.
		inside := span < spans.len && ((start >= spans[span].start && start < spans[span].end)
			|| (end > spans[span].start && start < spans[span].end))
		if inside {
			if kind != .entry || span_of_block != span || pending_blank {
				push_block(mut blocks, kind, mut lines_of_block, blank_before)
				kind = .entry
				span_of_block = span
				blank_before = pending_blank
				pending_blank = false
			}
			lines_of_block << line
			continue
		}
		if line.trim_space() == '' {
			pending_blank = true
			continue
		}
		if kind != .comment || pending_blank {
			push_block(mut blocks, kind, mut lines_of_block, blank_before)
			kind = .comment
			blank_before = pending_blank
			pending_blank = false
		}
		lines_of_block << line
	}
	push_block(mut blocks, kind, mut lines_of_block, blank_before)
	return render_blocks(blocks)
}

// push_block appends the lines collected so far as one block and clears them.
fn push_block(mut blocks []FmtBlock, kind FmtBlockKind, mut lines []string, blank_before bool) {
	if kind == .none || lines.len == 0 {
		return
	}
	blocks << FmtBlock{
		kind:         kind
		lines:        lines.clone()
		blank_before: blank_before
	}
	lines.clear()
}

// render_blocks writes the blocks back. Two entries are always separated by one
// blank line; around a comment the blank line the author wrote is kept, but
// never more than one.
fn render_blocks(blocks []FmtBlock) string {
	mut out := strings.Builder{}
	for i, block in blocks {
		if i > 0 {
			previous := blocks[i - 1]
			separate := if previous.kind == .entry && block.kind == .entry {
				true
			} else {
				block.blank_before
			}
			if separate {
				out.write_string('\n')
			}
		}
		for j, line in block.lines {
			out.write_string(format_line(block.kind, j, line))
			out.write_string('\n')
		}
	}
	return out.str()
}

// format_line normalizes one line of a block. index 0 of an entry is its head;
// the lines after it are structural only when the grammar says so, which is why
// a continuation line is returned as written.
fn format_line(kind FmtBlockKind, index int, line string) string {
	if kind == .comment {
		// The indentation is structure, like the head of an entry; the comment
		// text after it is copied as written, including trailing spaces.
		return line.trim_left(' \t')
	}
	if index == 0 {
		return format_head(line)
	}
	body := line.trim_left(' \t')
	if body.starts_with('.') {
		return fmt_indent + format_head(body)
	}
	if body.starts_with('[') || body.starts_with('*[') {
		return fmt_indent + format_variant(body)
	}
	return line
}

// format_head normalizes `name = value`, which is the head of an entry and the
// head of an attribute. An empty value keeps no trailing space, so a block
// pattern on the next line reads the same.
fn format_head(line string) string {
	head := line.trim_space()
	eq := head.index_u8(`=`)
	if eq < 0 {
		return head
	}
	name := head[..eq].trim_space()
	value := head[eq + 1..].trim_space()
	if value == '' {
		return '${name} ='
	}
	return '${name} = ${value}'
}

// format_variant normalizes `[key] value` and `*[key] value`. The key is kept as
// written; only the spacing around it is normalized.
fn format_variant(line string) string {
	close := line.index_u8(`]`)
	if close < 0 {
		return line
	}
	key := line[..close + 1].trim_space()
	value := line[close + 1..].trim_space()
	if value == '' {
		return key
	}
	return '${key} ${value}'
}

// split_lines splits the text into lines and their byte offsets, and drops the
// `\r` of a CRLF ending, so the formatter writes `\n` everywhere.
fn split_lines(text string) ([]string, []int) {
	mut lines := []string{}
	mut starts := []int{}
	mut start := 0
	mut i := 0
	for i < text.len {
		if text[i] == `\n` {
			lines << trim_cr(text[start..i])
			starts << start
			start = i + 1
		}
		i++
	}
	if start < text.len {
		lines << trim_cr(text[start..])
		starts << start
	}
	return lines, starts
}

// trim_cr drops one trailing carriage return.
fn trim_cr(line string) string {
	if line.ends_with('\r') {
		return line[..line.len - 1]
	}
	return line
}
