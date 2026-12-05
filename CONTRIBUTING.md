# Contributing to intl

Thanks for taking a look. This is a small, dependency-free V module, so the
process is deliberately lightweight.

## Requirements

- V 0.5.x or newer (`v version`).
- No C, JS or external module dependencies. Pure V only.

## Before you send a change

```bash
v fmt -w .      # formatting is mandatory
./ci.vsh        # fast gate: fmt, vet, root and subpackage tests
./ci.vsh full   # full gate: fast + build, generated data, example, lib, bench
```

- Formatting: `v fmt -w` on every `.v` file, tabs, LF endings.
- Public API: every public function, type and constant needs a doc comment that
  starts with its name. The comments are the input of the generated reference.
- Errors: return `!`/`?`. The runtime rules are in `SPECIFICATION.md`; the
  short version is that a library call never panics on translation data.
- No global mutable state. A `Bundle` is immutable after loading; a `Localizer`
  holds only per-request data.
- Markdown: keep lines at 100 characters or fewer.

## Generated data

Files under `cldr/` are produced by `intlgen/` and start with a
`Code generated ... DO NOT EDIT.` header, except the hand-written
`cldr/version/version.v` release pin.

- Never edit a generated file manually; change the generator and regenerate
  with `v run ./cmd/intlcli data-gen --json-dir intlgen/testdata/cldr --locales en
  -o cldr/en --package en`.
- The input is the pinned CLDR JSON in `intlgen/testdata/cldr/`, holding just the
  `en` files the generator reads. The module ships no other CLDR input; the path
  table and the way to obtain it are in `intlgen/README.md`.
- `data-gen --check` verifies the committed files instead of writing them, and
  `./ci.vsh full` runs it, so a hand edit or a stale input fails the gate.
- The release pin lives in `cldr/version/version.v`. When you move the pin,
  update it together with the fixture and the regenerated `cldr/en/version.v`;
  `cldr/version/version_test.v` fails when the two disagree.
- Locale data is derived from Unicode CLDR and is covered by the Unicode
  License; see `LICENSE`.

Flags and the data layout are in `SPECIFICATION.md`.

## Tests

- Golden tests live in `testdata/fluent/` as `<name>.ftl` + `<name>.out`.
  The `.ftl` is loaded as one locale and its `golden` message is rendered with
  isolation off; `.out` is the exact expected text plus one final line ending.
  Two comment directives tune the case: `# golden: locale=ru` picks the locale
  (default `en`) and `# golden: args=count=5, name=Анна` supplies unquoted
  comma-separated arguments (an integer, `true`/`false`, a dotted literal as a
  `Number`, and anything else as a string). Helper messages and terms stay in
  the same file.
- Multilingual fixtures go to `testdata/multilingual/` as a real locale tree
  (`<tag>.ftl` or `<tag>/<file>.ftl`), loaded with `load_dir`.
- Negative fixtures go to `testdata/invalid/`.
- CLDR conformance fixtures go to `testdata/plurals/`, `testdata/numbers/`,
  `testdata/dates/`, `testdata/ordinals/` and `testdata/spellout/`. The plural
  fixtures are copied verbatim from the pinned CLDR JSON, rule text included.
  The shipped-data conformance run covers `en`; the `ru` plural rule is
  exercised through `internal/testfix/`.
- New behaviour needs a test; a test must assert something meaningful.
- Concurrency tests go to `thread_test.v`: workers share one `Bundle`, build a
  `Localizer` per case and report failures through a channel.
- Table tests use a named struct with `input` / `expected` fields and a `const`
  array of cases; anonymous `[]struct{ ... }` literals do not compile in V.
- Tag table tests with `@[assert_continues]`, so one run reports every broken
  row.
- Assert messages read `'<case>: expected X, got Y'`: the case first, then
  `expected` before `got`, as in vlib.
- Smoke checks of the public API live in `tests/api.v`, not in
  `tests/smoke_test.v`: V skips the private-declaration check for `_test.v`
  files, so a private name compiles inside a test and a check written there
  would prove nothing. A new public name gets one call in `tests/api.v`.
- Never add `-prod` to a test run: it strips every `assert`, so a failing test
  reports `OK`. A `-prod` build is a separate check:
  `v -prod -shared -o /tmp/libintl_check.so .`

## Documentation

- `README.md` is the user-facing guide; `SPECIFICATION.md` is the normative
  architecture and API; `AGENTS.md` is for coding agents.
- Keep a fact in one place and link to it. Do not copy a section from one
  document into another.
- Doc comments are the only input of the generated API reference:
  `v doc -f md -o bin/docs .` renders the root package and
  `v doc -m -f md -o bin/docs .` renders every package. Do not commit the
  generated output.
- Doc comments explain the code and its invariants, not the plan. Keep them to
  two sentences unless the contract is genuinely complex.

## Commits

- One commit = one logical change.
- Message style: `area: short imperative summary`, for example
  `parser: handle escaped braces in patterns`.
- Do not commit binaries, editor metadata or `.env` files.
