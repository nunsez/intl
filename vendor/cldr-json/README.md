# Vendored CLDR JSON

Input for `cmd/intlgen`. The files are copied verbatim from the
[`unicode-org/cldr-json`](https://github.com/unicode-org/cldr-json) repository
at tag [`49.0.0`](https://github.com/unicode-org/cldr-json/tree/49.0.0), so they
can be diffed against upstream.

| Path                                           | Consumer                 |
| ---------------------------------------------- | ------------------------ |
| `cldr-core/package.json`                       | `cldr_version`           |
| `cldr-core/supplemental/plurals.json`          | cardinal plural rules    |
| `cldr-core/supplemental/ordinals.json`         | ordinal plural rules     |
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
| `cldr-rbnf/LICENSE`                            | Unicode License notice   |
| `cldr-rbnf/package.json`                       | RBNF data tag            |
| `cldr-rbnf/rbnf/<tag>-OrdinalRules.txt`        | ordinal affixes          |
| `cldr-rbnf/rbnf/<tag>-SpelloutRules.txt`       | spellout rules           |

A generator step vendors the files it reads, so the table grows with the
generated data, not ahead of it.

## Updating

Change the tag below, download the same paths, then regenerate and commit both
the JSON and the regenerated `cldr/` files. `./ci.vsh full` fails while they are
out of date.

```bash
release=49.0.0
base=https://raw.githubusercontent.com/unicode-org/cldr-json/$release/cldr-json
for path in cldr-core/LICENSE cldr-core/package.json \
	cldr-core/supplemental/plurals.json cldr-core/supplemental/ordinals.json \
	cldr-core/supplemental/currencyData.json \
	cldr-numbers-full/LICENSE cldr-numbers-full/package.json \
	cldr-dates-full/LICENSE cldr-misc-full/LICENSE \
	cldr-rbnf/LICENSE cldr-rbnf/package.json; do
	curl -fsS --create-dirs -o "vendor/cldr-json/$path" "$base/$path"
done
for locale in ar de en es fr hi ja ko pl pt ru zh; do
	for path in cldr-numbers-full/main/$locale/numbers.json \
		cldr-numbers-full/main/$locale/currencies.json \
		cldr-dates-full/main/$locale/ca-gregorian.json \
		cldr-dates-full/main/$locale/dateFields.json \
		cldr-misc-full/main/$locale/listPatterns.json; do
		curl -fsS --create-dirs -o "vendor/cldr-json/$path" "$base/$path"
	done
done
for locale in ar en es fr hi ja ko pt ru zh; do
	curl -fsS --create-dirs -o "vendor/cldr-json/cldr-rbnf/rbnf/$locale-OrdinalRules.txt" \
		"$base/cldr-rbnf/rbnf/$locale-OrdinalRules.txt"
done
for locale in ar de en es fr hi ja ko pl pt ru zh; do
	curl -fsS --create-dirs -o "vendor/cldr-json/cldr-rbnf/rbnf/$locale-SpelloutRules.txt" \
		"$base/cldr-rbnf/rbnf/$locale-SpelloutRules.txt"
done
v run ./cmd/intlgen
```

## License

Unicode License, see `cldr-core/LICENSE` and the notice in the repository
`LICENSE`.
