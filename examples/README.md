# Example: a localized cart page

A small V program that uses `intl` the way an application does: real `.ftl`
resources on disk, the locale negotiated from an `Accept-Language` header, and a
page rendered with plural forms, currency, percent, a date, relative time and a
list.

## Layout

| Path           | Contents                                                          |
| -------------- | ----------------------------------------------------------------- |
| `main.v`       | `load_bundle` (load once), `page` (negotiate, render), `render`   |
| `locales/`     | `en.ftl` and `ru.ftl`, the same message IDs in both                |
| `main_test.v`  | pins the exact page of both locales                               |

## Run

The example is a package of the module itself, so it needs no `v.mod` of its own.
From the repository root:

```bash
v run ./examples                    # ru-RU,ru;q=0.9,en;q=0.8, the default header
v run ./examples 'en-US,en;q=0.9'   # the header is the first argument
v run ./examples 'de-AT,de'         # nothing matches: the default locale wins
```

The default header renders the Russian page:

```text
Магазин ⁨Aurora⁩
Привет, ⁨Анна⁩!
⁨5⁩ товаров в корзине
Итого: ⁨1 234,50 €⁩
Скидка: ⁨15 %⁩
Оформлен ⁨5 мар. 2024 г., 14:07⁩
К оплате ⁨1 234,50 €⁩
через 3 дня
books, music и games
```

Every placeable value is wrapped in FSI/PDI marks (U+2068/U+2069), because
BiDi isolation is on by default; a terminal does not show them. Pass
`bidi_isolation: .off` to `bundle.localizer` to turn them off.

## Check it

```bash
v run ./cmd/intlcli check examples/locales   # ids, cycles, plural categories
v test ./examples                            # the pinned page of both locales
```

`load_bundle` resolves `locales/` from `main.v` itself, so the example runs from
the repository root and from its own directory alike. An application usually
keeps the resources next to its binary instead.

`main` calls `load_bundle` once and passes the same bundle to every `page` call:
`cldr.all()` and the loaders build their data on each call, and a bundle is
immutable after loading, so per-request loading only adds allocations.
