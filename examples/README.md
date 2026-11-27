# Example: a localized cart page

A small V program that uses `intl` the way an application does: real `.ftl`
resources on disk, the locale negotiated from an `Accept-Language` header, and a
page rendered with plural forms, currency, percent, a date, relative time and a
list.

## Layout

| Path          | Contents                                                        |
| ------------- | --------------------------------------------------------------- |
| `main.v`      | `load_bundle` (load once), `page` (negotiate, render), `render` |
| `locales/`    | `en.ftl`, the resource the example ships                        |
| `main_test.v` | pins the exact page of the example                              |

## Run

The example is a package of the module itself, so it needs no `v.mod` of its own.
From the repository root:

```bash
v run ./examples                    # en-US,en;q=0.9, the default header
v run ./examples 'en-GB,en;q=0.9'   # the header is the first argument
v run ./examples 'de-AT,de'         # nothing matches: the default locale wins
```

The default header renders the English page:

```text
Aurora shop
Hello, Anna!
5 items in your cart
Total: €1,234.50
Discount: 15%
Placed on Mar 5, 2024, 2:07 PM
You will pay €1,234.50
in 3 days
books, music, and games
```

Isolation is off by default, so the page is plain text. Pass
`bidi_isolation: .on` to `bundle.localizer` when a value may be right-to-left:
every placeable value is then wrapped in FSI/PDI marks (U+2068/U+2069), and a
terminal does not show them.

## Check it

```bash
v run ./cmd/intlcli check examples/locales   # ids, cycles, plural categories
v test ./examples                            # the pinned page
```

`load_bundle` resolves `locales/` from `main.v` itself, so the example runs from
the repository root and from its own directory alike. An application usually
keeps the resources next to its binary instead.

`main` calls `load_bundle` once and passes the same bundle to every `page` call:
the loaders build their data on each call, and a bundle is immutable after
loading, so per-request loading only adds allocations.
