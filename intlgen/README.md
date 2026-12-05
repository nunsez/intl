# intlgen

The locale data commands of the `intl` binary: `data-bootstrap` fetches and
generates in one run, `data-fetch` downloads Unicode CLDR JSON, and `data-gen`
turns it into `intl.LocaleData` sources.

The module ships no CLDR input of its own. You download the JSON of the locales
you need and point the generator at it; the generated `.v` file goes into your
project and is compiled like any other source.

## Getting the input

`data-bootstrap` downloads the CLDR files of the locales you name, generates the
sources, and removes the downloaded JSON when it succeeds:

```bash
v run ./cmd/intlcli data-bootstrap --locales de,ru -o locales_data
```

`--release` defaults to the CLDR version the module ships (`cldr.cldr_version`),
and `--package` defaults to the output directory name. The JSON goes to a
temporary directory; pass `--keep-json` to keep it, or `--json-dir <dir>` to
fetch into a directory you manage. A failed run leaves the JSON and prints its
path.

For an offline or reproducible run, split the two steps:

```bash
v run ./cmd/intlcli data-fetch --release 49.0.0 --locales de,ru --out cldr-json
v run ./cmd/intlcli data-gen --json-dir cldr-json --locales de,ru -o locales_data --package main
```

`--release` is one immutable upstream tag, so the same release always names the
same bytes. The run writes `manifest.json` next to the data, with the release and
the SHA-256 of every file, and a repeated run keeps the files whose hash still
matches instead of downloading them again. Deleting the manifest forces a full
download.

The files are read from
`https://raw.githubusercontent.com/unicode-org/cldr-json/<release>/cldr-json/<path>`.
If that path ever moves, download the JSON by hand and pass the directory to
`--json-dir`: the generator reads a plain directory, laid out like the
[`unicode-org/cldr-json`](https://github.com/unicode-org/cldr-json) repository.
A full checkout works too:

```bash
git clone --depth 1 -b 49.0.0 https://github.com/unicode-org/cldr-json /tmp/cldr-json
v run ./cmd/intlcli data-gen --json-dir /tmp/cldr-json --locales de,ru \
  -o locales_data --package main
```

Only the paths in the table below are read, so a partial copy with just those
files is enough.

| Path                                           | Consumer                 |
| ---------------------------------------------- | ------------------------ |
| `cldr-core/package.json`                       | `cldr_version`           |
| `cldr-core/supplemental/plurals.json`          | cardinal plural rules    |
| `cldr-core/supplemental/ordinals.json`         | ordinal plural rules     |
| `cldr-core/supplemental/currencyData.json`     | currency fraction digits |
| `cldr-numbers-full/main/<tag>/numbers.json`    | number patterns          |
| `cldr-numbers-full/main/<tag>/currencies.json` | currency symbols         |
| `cldr-dates-full/main/<tag>/ca-gregorian.json` | date patterns and names  |
| `cldr-dates-full/main/<tag>/dateFields.json`   | relative time patterns   |
| `cldr-misc-full/main/<tag>/listPatterns.json`  | list patterns            |
| `cldr-rbnf/rbnf/<tag>-OrdinalRules.txt`        | ordinal affixes          |
| `cldr-rbnf/rbnf/<tag>-SpelloutRules.txt`       | spellout rules           |

A locale needs every per-locale path of the table, except the two RBNF files:
CLDR omits them for locales without ordinal or spellout rules, and the generator
then emits an empty rule set.

The pinned fixture in `testdata/cldr/` also holds `cldr-rbnf/package.json`, which
the generator never reads: the module's own tests use it to check that the pinned
RBNF rules come from the same release as the core data. `data-fetch` does not
download it.

The data is covered by the Unicode License; see `LICENSE` in the module root.

## Flags

`data-bootstrap`:

- `--locales <tags>`: comma-separated tags to download and generate. Required.
- `--release <tag>`: the CLDR release to download. Default `cldr.cldr_version`.
- `--json-dir <dir>`: directory to keep the JSON in. Default: a temporary
  directory removed after a successful run.
- `--keep-json`: keep that temporary directory.
- `--out <dir>`, `-o <dir>`: output directory, relative to the current directory
  or absolute. Default `cldr`.
- `--package <name>`: V package name of the generated files. Default: the output
  directory name, detected like `gen`.

`data-fetch`:

- `--release <tag>`: the CLDR release to download, such as `49.0.0`. Required.
- `--locales <tags>`: comma-separated tags to download. Required. A tag may
  contain only ASCII letters, digits and dashes; separators and `..` are
  rejected before they reach a path.
- `--out <dir>`, `-o <dir>`: directory to write the JSON into. Default
  `cldr-json`.

`data-gen`:

- `--json-dir <dir>`: the input directory. Required.
- `--locales <tags>`: comma-separated tags to generate. Required; every tag must
  be a locale the input covers, because one missing from any package cannot be
  generated.
- `--out <dir>`, `-o <dir>`: output directory, relative to the current directory
  or absolute. Default `cldr`.
- `--package <name>`: V package name of the generated files. Default `cldr`.
- `--check`: verify the generated files instead of writing them, and list every
  file that is missing or out of date at once.

A run that writes files prints the plural categories of the generated locales,
which are the values `CheckConfig.plural_categories` needs.
A tag with a dash keeps its spelling in `tag`, but the file and the generated
function use an underscore and lowercase: `pt-PT` becomes `gen_pt_pt.v` and
`locale_pt_pt()`. CLDR keys most plural rules by language, so a regional tag
without an exact rule uses its language's rule (`en-GB` -> `en`).

## Shipped English data

`cldr/en/gen_en.v` is the only locale data the module ships. It lives in its own
package so a future shipped locale can be imported without compiling the rest.
The release pin is the hand-written `cldr/version/version.v`; `cldr/version.v`
re-exports it. The generated `cldr/en/version.v` carries the same value, and
`cldr/version/version_test.v` keeps the two in sync. The data is regenerated
from the pinned input in `testdata/cldr/`, which holds just the `en` files the
generator reads:

```bash
v run ./cmd/intlcli data-gen --json-dir intlgen/testdata/cldr --locales en -o cldr/en --package en
```

`./ci.vsh full` runs the same command with `--check`, so a hand edit or a stale
input fails the gate.

To move the pin to a newer CLDR release, fetch it and replace the fixture, then
update `cldr/version/version.v` and regenerate:

```bash
v run ./cmd/intlcli data-fetch --release 50.0.0 --locales en --out /tmp/cldr-json
cp -R /tmp/cldr-json/cldr-* intlgen/testdata/cldr/
v run ./cmd/intlcli data-gen --json-dir intlgen/testdata/cldr --locales en -o cldr/en --package en
```

Commit the fixture and the regenerated files together: the gate compares them.
