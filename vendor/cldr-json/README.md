# Vendored CLDR JSON

Input for `cmd/intlgen`. The files are copied verbatim from the
[`unicode-org/cldr-json`](https://github.com/unicode-org/cldr-json) repository
at tag [`49.0.0`](https://github.com/unicode-org/cldr-json/tree/49.0.0), so they
can be diffed against upstream.

| Path                                           | Consumer                 |
| ---------------------------------------------- | ------------------------ |
| `cldr-core/package.json`                       | `cldr_version`           |
| `cldr-core/supplemental/plurals.json`          | plural rules             |
| `cldr-core/supplemental/currencyData.json`     | currency fraction digits |
| `cldr-core/LICENSE`                            | Unicode License notice   |
| `cldr-numbers-full/package.json`               | numbers data tag         |
| `cldr-numbers-full/LICENSE`                    | Unicode License notice   |
| `cldr-numbers-full/main/<tag>/numbers.json`    | number patterns          |
| `cldr-numbers-full/main/<tag>/currencies.json` | currency symbols         |
| `cldr-dates-full/LICENSE`                      | Unicode License notice   |
| `cldr-dates-full/main/<tag>/ca-gregorian.json` | date patterns and names  |
| `cldr-dates-full/main/<tag>/dateFields.json`   | relative time patterns   |
| `cldr-misc-full/LICENSE`                       | Unicode License notice   |
| `cldr-misc-full/main/<tag>/listPatterns.json`  | list patterns            |

A generator step vendors the files it reads, so the table grows with the
generated data, not ahead of it.

## Updating

Change the tag below, download the same paths, then regenerate and commit both
the JSON and the regenerated `cldr/` files. `./ci.vsh full` fails while they are
out of date.

```bash
tag=49.0.0
base=https://raw.githubusercontent.com/unicode-org/cldr-json/$tag/cldr-json
for path in cldr-core/LICENSE cldr-core/package.json \
	cldr-core/supplemental/plurals.json cldr-core/supplemental/currencyData.json \
	cldr-numbers-full/LICENSE cldr-numbers-full/package.json \
	cldr-numbers-full/main/en/numbers.json cldr-numbers-full/main/en/currencies.json \
	cldr-numbers-full/main/ru/numbers.json cldr-numbers-full/main/ru/currencies.json \
	cldr-dates-full/LICENSE \
	cldr-dates-full/main/en/ca-gregorian.json cldr-dates-full/main/en/dateFields.json \
	cldr-dates-full/main/ru/ca-gregorian.json cldr-dates-full/main/ru/dateFields.json \
	cldr-misc-full/LICENSE \
	cldr-misc-full/main/en/listPatterns.json cldr-misc-full/main/ru/listPatterns.json; do
	curl -fsS --create-dirs -o "vendor/cldr-json/$path" "$base/$path"
done
v run ./cmd/intlgen
```

## License

Unicode License, see `cldr-core/LICENSE` and the notice in the repository
`LICENSE`.
