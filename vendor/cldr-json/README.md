# Vendored CLDR JSON

Input for `cmd/intlgen`. The files are copied verbatim from the
[`unicode-org/cldr-json`](https://github.com/unicode-org/cldr-json) repository
at tag [`49.0.0`](https://github.com/unicode-org/cldr-json/tree/49.0.0), so they
can be diffed against upstream.

| Path                                  | Consumer                                   |
| ------------------------------------- | ------------------------------------------ |
| `cldr-core/package.json`              | `cldr_version` in `cldr/version.v`         |
| `cldr-core/supplemental/plurals.json` | plural rules for `cldr/gen_<locale>.v`     |
| `cldr-core/LICENSE`                   | Unicode License notice for all of the above |

A generator step vendors the files it reads, so the table grows with the
generated data, not ahead of it.

## Updating

Change the tag below, download the same paths, then regenerate and commit both
the JSON and the regenerated `cldr/` files. `./ci.vsh full` fails while they are
out of date.

```bash
tag=49.0.0
base=https://raw.githubusercontent.com/unicode-org/cldr-json/$tag/cldr-json
for path in cldr-core/LICENSE cldr-core/package.json cldr-core/supplemental/plurals.json; do
	curl -fsS --create-dirs -o "vendor/cldr-json/$path" "$base/$path"
done
v run ./cmd/intlgen
```

## License

Unicode License, see `cldr-core/LICENSE` and the notice in the repository
`LICENSE`.
