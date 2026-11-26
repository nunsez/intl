module intl

import os

// readme_example is one ```v block of README.md, numbered from 1 in document
// order.
struct ReadmeExample {
	number int
	source string
}

// test_readme_examples_build keeps the README from drifting away from the API:
// every ```v block must be a complete program, and every one of them is built
// against this checkout.
fn test_readme_examples_build() {
	readme := os.join_path(os.dir(@FILE), 'README.md')
	text := os.read_file(readme) or {
		assert false, 'cannot read ${readme}: ${err.msg()}'
		return
	}
	examples := readme_examples(text)
	assert examples.len >= 3, 'README.md: expected at least 3 ```v examples, got ${examples.len}'
	for example in examples {
		assert example.source.contains('module main'), 'README.md example ${example.number}: expected a complete program with "module main"'
		assert example.source.contains('fn main()'), 'README.md example ${example.number}: expected a complete program with "fn main()"'
	}

	dir := os.join_path(os.temp_dir(), 'intl_readme_${os.getpid()}')
	os.mkdir_all(dir) or {
		assert false, 'cannot create ${dir}: ${err.msg()}'
		return
	}
	defer {
		os.rmdir_all(dir) or {}
	}
	search_path := readme_search_path(dir)
	for example in examples {
		source := os.join_path(dir, 'example_${example.number}.v')
		binary := os.join_path(dir, 'example_${example.number}')
		os.write_file(source, example.source) or {
			assert false, 'cannot write ${source}: ${err.msg()}'
			return
		}
		result := os.exec([@VEXE, '-path', search_path, '-o', binary, source])
		assert result.exit_code == 0, 'README.md example ${example.number} does not build:\n${result.output}'
	}
}

// readme_search_path returns a -path value that resolves `import intl` to this
// checkout. A symlink named after the module works for any checkout name; the
// parent directory is the fallback when symlinks are not available.
fn readme_search_path(dir string) string {
	modules := os.join_path(dir, 'modules')
	os.mkdir_all(modules) or { return '${os.dir(@VMODROOT)}|@vlib|@vmodules' }
	link := os.join_path(modules, 'intl')
	os.symlink(os.real_path(@VMODROOT), link) or {}
	if os.exists(link) {
		return '${modules}|@vlib|@vmodules'
	}
	return '${os.dir(@VMODROOT)}|@vlib|@vmodules'
}

// readme_examples collects the fenced blocks whose info string is exactly `v`.
// Any other fence, including ```text and ```ftl, is skipped.
fn readme_examples(text string) []ReadmeExample {
	mut examples := []ReadmeExample{}
	mut lines := []string{}
	mut info := ''
	mut in_block := false
	for line in text.split_into_lines() {
		trimmed := line.trim_space()
		if !in_block && trimmed.starts_with('```') {
			in_block = true
			info = trimmed[3..].trim_space()
			lines = []
			continue
		}
		if in_block && trimmed == '```' {
			in_block = false
			if info == 'v' {
				examples << ReadmeExample{
					number: examples.len + 1
					source: lines.join('\n') + '\n'
				}
			}
			continue
		}
		if in_block {
			lines << line
		}
	}
	return examples
}

fn test_readme_examples_extracts_only_v_blocks() {
	sample := '```ftl\ncart-items = items\n```\n\n```v\nmodule main\n\nfn main() {}\n```\n'
	examples := readme_examples(sample)
	assert examples.len == 1, 'extract: expected 1 example, got ${examples.len}'
	assert examples[0].number == 1, 'extract: expected example 1, got ${examples[0].number}'
	assert examples[0].source == 'module main\n\nfn main() {}\n', 'extract: got ${examples[0].source}'
}
