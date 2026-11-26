# intl

Modern internationalization (i18n) library for [V](https://vlang.io).

`intl` is built around Fluent-style message syntax, ID-based keys and CLDR data.
It has no C dependencies and keeps no global mutable state: a `Bundle` is
immutable after loading, so one bundle can serve concurrent requests, and a
`Localizer` is cheap to create per request.

## Status

**v0.0.0 — work in progress, the API is not stable yet.**

Nothing is released yet. The public API shown below is the planned v1 surface.

## Why

Most V projects either use gettext or roll their own string maps. Both push the
sentence structure into code, which breaks for languages with complex plurals.

`intl` moves structure into the translation files, so a translator can decide how
a phrase is built:

```ftl
# locales/ru.ftl
cart-items = { $count ->
    [one] { $count } товар
    [few] { $count } товара
    [many] { $count } товаров
   *[other] { $count } товара
}
```

## Planned API

```v
import intl
import intl.cldr

fn main() {
	bundle := intl.load_dir('locales', default_locale: 'en', locale_data: cldr.all())!
	l := bundle.localizer('ru-RU')!

	println(l.tr('cart-items', {'count': 5})) // 5 товаров
	println(l.number(1234567.891))            // 1 234 567,891
	println(l.currency(intl.money(1234.5, 'RUB'))) // 1 234,50 ₽
}
```

Design points:

- Message IDs, not English source text as keys.
- Fluent-compatible subset of `.ftl` instead of ICU MF1.
- CLDR cardinal and ordinal plural rules, full Russian support.
- Number, compact, currency, percent, ordinal (including gendered affixes),
  spellout (numbers in words), date, time, relative time and list formatting.
- Fluent `NUMBER`/`DATETIME` placeables and custom formatting functions
  (`bundle.register_function`) share the same formatters.
- Locale negotiation and fallback (`ru-RU -> ru -> en`).
- Translations and locale data can be embedded into the binary.
- Locale data is passed in explicitly, so an application compiles only the
  locales it imports.
- Pure V, no C or JS, no external dependencies.

## Requirements

- V 0.5.x or newer.
- Pure V toolchain. No system gettext, ICU or CLDR runtime libraries.

## Supported locales (v1)

`ar`, `de`, `en`, `es`, `fr`, `hi`, `ja`, `ko`, `pl`, `pt`, `ru`, `zh`. Locale
data is generated from CLDR at development time and committed to the
repository, so adding a locale means adding data, not code.

## Limitations (v1)

- Only a subset of the Fluent grammar is supported (no full MF2 frontend yet).
- No full Unicode collation, word or line segmentation.
- Locale data is available for the locales listed above; other tags fall back
  to the default locale.
- `Number` is backed by `f64` plus a scale, which is enough for UI quantities
  but not for arbitrary precision arithmetic.
- No GUI translation editor; TMS integration is file based only.

## License

- Source code: MIT, see [`LICENSE`](LICENSE).
- Locale data generated from the [Unicode CLDR](https://cldr.unicode.org/):
  [Unicode License](https://www.unicode.org/license.txt), see [`LICENSE`](LICENSE).
