#!/usr/bin/env -S v run

import os
import x.imp

const exe = $if windows { '.exe' } $else { '' }

// cldr_fixture is the pinned CLDR input the `gen` flow regenerates cldr/ from.
const cldr_fixture = 'intlgen/testdata/cldr'

// lib_ext is the suffix V gives a -shared output on this platform: it appends
// .dylib on macOS unless the name already ends with it.
const lib_ext = $if windows { '.dll' } $else $if macos { '.dylib' } $else { '.so' }

fn main() {
	os.chdir(@VMODROOT) or {
		eprintln('cannot enter ${@VMODROOT}: ${err}')
		exit(1)
	}
	intl_cli := os.join_path('bin', 'intl${exe}')
	bench_bin := os.join_path('bin', 'bench${exe}')
	profile_bin := os.join_path('bin', 'bench-profile${exe}')
	profile_file := os.join_path('bin', 'bench.profile.txt')
	example_bin := os.join_path('bin', 'example${exe}')
	lib_bin := os.join_path('bin', 'libintl${lib_ext}')
	// The module under test is this checkout, not a copy installed in
	// ~/.vmodules. Keep the search path explicit so the gate cannot pass against
	// stale code.
	module_path := '${os.dir(@VMODROOT)}|@vlib'
	mut ctx := imp.new()
	ctx.add_flow(
		id:   'fmt'
		help: 'fail if anything is unformatted'
		flow: cmd('v', 'fmt', '-verify', '.')
	)
	ctx.add_flow(
		id:   'vet'
		help: 'vet the whole module, warnings are errors'
		flow: cmd('v', 'vet', '-W', '.')
	)
	ctx.add_flow(
		id:   'test'
		help: 'run the root and the subpackage tests'
		// `v test <dir>` discovers the test files of the directory recursively and
		// skips every `testdata`, so `.` covers the whole module: the root package
		// and `cldr`, `intlgen`, `intlcli`, `parser`, `number`, `internal/testfix`,
		// `examples`, `cmd/bench` and `tests`. Naming those directories again would
		// run the same files twice.
		flow: cmd('v', '-path', module_path, 'test', '.')
	)
	ctx.add_flow(
		id:    'build'
		help:  'build the tools with -prod into bin/'
		check: .none
		gives: [intl_cli, bench_bin]
		flow:  cmd_seq([
			['v', '-path', module_path, '-prod', '-o', intl_cli, './cmd/intlcli'],
			['v', '-path', module_path, '-prod', '-o', bench_bin, './cmd/bench'],
		])
	)
	ctx.add_flow(
		id:    'gen'
		help:  'verify the generated cldr/ sources are up to date'
		check: .none
		takes: [intl_cli]
		flow:  cmd(intl_cli, 'data-gen', '--check', '--json-dir', cldr_fixture, '--locales', 'en')
	)
	ctx.add_flow(
		id:    'bench'
		help:  'run the benchmark and its sanity checks'
		check: .none
		takes: [bench_bin]
		flow:  cmd(bench_bin)
	)
	ctx.add_flow(
		id:    'profile'
		help:  'build the benchmark with v -profile and run one pass'
		check: .none
		flow:  cmd_seq([
			['v', '-path', module_path, '-prod', '-profile', profile_file, '-o', profile_bin,
				'./cmd/bench'],
			[profile_bin, '--profile'],
		])
	)
	ctx.add_flow(
		id:    'example'
		help:  'check the example locales, then build and run the example'
		check: .none
		takes: [intl_cli]
		gives: [example_bin]
		flow:  cmd_seq([
			[intl_cli, 'check', 'examples/locales'],
			['v', '-path', module_path, '-prod', '-o', example_bin, './examples'],
			[example_bin],
		])
	)
	ctx.add_flow(
		id:    'lib'
		help:  'build the module as a -prod shared library'
		check: .none
		gives: [lib_bin]
		flow:  cmd('v', '-path', module_path, '-prod', '-shared', '-o', lib_bin, '.')
	)
	ctx.add_flow(
		id:   'fast'
		help: 'the fast gate: fmt, vet, test'
		pre:  [
			imp.FlowDep{ id: 'fmt' },
			imp.FlowDep{ id: 'vet' },
			imp.FlowDep{ id: 'test' },
		]
		flow: fn (_ imp.Flow) ! {}
	)
	ctx.add_flow(
		id:   'full'
		help: 'the full gate: fast + build + gen + example + lib + bench'
		pre:  [
			imp.FlowDep{ id: 'fast' },
			imp.FlowDep{ id: 'build' },
			imp.FlowDep{ id: 'gen' },
			imp.FlowDep{ id: 'example' },
			imp.FlowDep{ id: 'lib' },
			imp.FlowDep{ id: 'bench' },
		]
		flow: fn (_ imp.Flow) ! {}
	)
	ctx.default(['fast'])
	ctx.flow()
}

fn cmd(args ...string) imp.FlowFn {
	return cmd_seq([args])
}

fn cmd_seq(commands [][]string) imp.FlowFn {
	return fn [commands] (_ imp.Flow) ! {
		for command in commands {
			imp.system_args(command)!
		}
	}
}
