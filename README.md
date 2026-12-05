# intl

Modern internationalization (i18n) library for [V](https://vlang.io).

`intl` is built around Fluent-style message syntax, ID-based keys and CLDR data.
It has no C dependencies and keeps no global mutable state: a `Bundle` is
immutable after loading, so one bundle can serve concurrent requests, and a
`Localizer` is cheap to create per request.

## Why

Most V projects either use gettext or roll their own string maps. Both push the
sentence structure into code, which breaks for languages with complex plurals.

`intl` moves structure into the translation files, so a translator can decide how
a phrase is built:

```ftl
# locales/en.ftl
cart-items = { $count ->
    [one] { $count } item
   *[other] { $count } items
}
```

## Requirements

- V 0.5.x or newer.
- Pure V toolchain. No system gettext, ICU or CLDR runtime libraries.
- The module is not on VPM yet: place the repository in a directory V searches,
  for example `~/.vmodules/intl`, or set `VMODULES`.

## Quick start

One resource uses the message IDs the program renders:

```ftl
# locales/en.ftl
cart-items = { $count ->
    [one] { $count } item
   *[other] { $count } items
}
greeting = Hello, { $name }!
```

The program loads the directory, picks a locale and renders messages and
formatted values:

```v
module main

import intl
import intl.cldr
import time

// when is fixed, so the output below does not change from one run to the next.
const when = time.Time{
	year:   2024
	month:  3
	day:    5
	hour:   14
	minute: 7
}

fn main() {
	bundle := intl.load_dir('locales', locale_data: [cldr.en()]) or {
		eprintln(err.msg())
		exit(1)
	}
	// en-GB -> en: a locale the bundle does not have falls back to the closest
	// loaded one.
	l := bundle.localizer('en-GB') or {
		eprintln(err.msg())
		exit(1)
	}

	args := {
		'count': intl.Value(5)
		'name':  intl.Value('Anna')
	}
	println(l.tr('greeting', args))
	println(l.tr('cart-items', args))
	println(l.number(1234567.891))
	println(l.currency(intl.money(123450, 'EUR')))
	println(l.percent(0.15))
	println(l.date(when, .medium))
	println(l.relative(3, .day))
	println(l.list(['books', 'music', 'games'], .and))
}
```

```text
Hello, Anna!
5 items
1,234,567.891
€1,234.50
15%
Mar 5, 2024
in 3 days
books, music, and games
```

Isolation is off by default, so the output is plain text. Argument values are
always stripped of the bidi controls (`U+061C`, `U+200E`, `U+200F`,
`U+202A..U+202E`, `U+2066..U+2069`), so an untrusted value cannot reorder the
text around it or close an isolate. Pass
`bidi_isolation: .on` to `localizer` when a value may be right-to-left and must
keep its direction inside a sentence of the other direction: every placeable
value is then additionally wrapped in the FSI/PDI marks (`⁨…⁩`).

## Loading translations

Three loaders share one config struct:

| Loader                                      | Source                                        |
| ------------------------------------------- | --------------------------------------------- |
| `load_dir(path, config)`                    | `<tag>.ftl` and `<tag>/<file>.ftl`, one level |
| `load_files(files, config)`                 | a map of relative path -> Fluent text         |
| `load_embedded(dir, files, config)`         | `$embed_file` data, see below                 |

`LoaderConfig` has three fields:

- `locale_data` — the CLDR data to use, usually `[cldr.en()]`. English is the
  only locale the module ships; a resource for another locale must be paired
  with generated data, see "Supported locales". The data lookup follows the
  locale chain, so `de-AT` uses the `de` data when it has none of its own. Every
  loaded locale must resolve data through its tag or a less specific one in its
  chain; a locale without data is a load error, even when its messages are
  static.
- `on_diagnostics` — what a skipped entry becomes: `.ignore` (the zero value,
  the entry is dropped and collected on the bundle) or `.error` (the load fails
  with the first diagnostic). A loader never prints anything: the collected
  entries are read through `bundle.diagnostics()`. A reference to a dropped
  entry is a missing target and fails the load.
- `functions` — the custom formatting functions a placeable may call by name;
  the built-in `NUMBER` and `DATETIME` names are reserved. See
  "Custom formatting functions".

All paths use `/` or `\` and are relative to the locale directory; an absolute
path (`/en.ftl`, `\en.ftl`, `//host/en.ftl`) or a drive prefix (`C:/en.ftl`,
`c:en.ftl`) fails the load. Several files of one locale are merged in path
order. A load fails on a duplicate message or
term ID, a repeated attribute name, a reference cycle across files, or a reference
to an id the same locale does not define.

Directory walkers never follow symbolic links: `load_dir`, `intlcli.check_dir` and
`intl gen-embed` skip a link instead of reading through it, so none of them can
leave its root or loop. They also skip dot entries and non-Fluent files.

A single resource file is limited to 4 MiB and 20 000 entry attempts (messages,
terms and malformed entries together); a larger file fails the load instead of
being turned into an AST, and `load_dir` checks the size before it reads the
file. Counting attempts keeps a file of broken lines from allocating one
diagnostic per line. The limits are fixed and apply per file: the loaders do not
bound the total size or the number of files, so a caller that accepts resources
from an untrusted source must bound its own input. Split a large locale over
`<tag>/<file>.ftl` files instead.

A malformed entry is a diagnostic, not a parse failure: the parser drops it
and keeps going, so under the default policy a bundle always exists and can
report its own degradation. `bundle.diagnostics()` returns the skipped entries
in path order as a snapshot, and the returned slice is a copy, so writing to it
cannot change the bundle. The default policy is `.ignore`, which keeps the
load compatible but silent, so an application that ships translations should
check the diagnostics once at startup:

```v
module main

import intl
import intl.cldr

fn main() {
	bundle := intl.load_dir('locales', locale_data: [cldr.en()]) or {
		eprintln(err.msg())
		exit(1)
	}
	// A skipped entry degrades its translation to the ID; report it at startup
	// instead of waiting for a user to notice.
	for diagnostic in bundle.diagnostics() {
		eprintln('intl: ${diagnostic.msg()}')
	}
}
```

`on_diagnostics: .error` turns the first skipped entry into a load error when
fail-fast startup is preferable. It rejects the same entries that the default
policy leaves for `bundle.diagnostics()`.

After loading, `bundle.locales()` returns the sorted tags (`['en']`) as a
fresh slice, so a caller may modify it without touching the bundle;
`bundle.has_locale` normalizes the tag before checking it, so `has_locale('RU')`
is `true`. A bundle has no default locale: the caller chooses the fallback
policy when it creates a `Localizer`.

## Messages

`Localizer` has nine lookups:

| Method                                     | Missing message or failed render          |
| ------------------------------------------ | ----------------------------------------- |
| `tr(id, args) string`                      | degrades: returns the ID, never panics    |
| `tr_or(id, text, args) string`             | degrades: returns `text` for a missing ID |
| `tr_opt(id, args) !string`                 | reports: `IntlError` with `kind`          |
| `tr_attr(id, attr, args) string`           | degrades: returns the ID                  |
| `tr_attr_opt(id, attr, args) !string`      | reports: `IntlError` with `kind`          |
| `has(id) bool`                             | —                                         |
| `has_local(id) bool`                       | — (does not count a fallback)             |
| `message_locale(id) ?string`               | `none`                                    |
| `has_attr(id, attr) bool`                  | —                                         |

The naming is the whole contract: `tr` and `tr_attr` never fail — a missing ID
or a message that fails to render (for example because an argument is missing)
returns the ID — while `tr_opt` and `tr_attr_opt` report both cases as an
`IntlError`, so a caller never has to guess from the returned text whether the
lookup succeeded. `tr_or` is `tr` for an ID the usage check cannot see: it
returns its `text` instead of the ID when no locale of the chain defines the
message. The text is printed verbatim, never parsed as a pattern, so a fallback
that needs data is a message, not a text; an empty text is unset. A message that
exists but fails to render still degrades to the ID, so a broken translation is
never hidden behind the text. Keep a literal ID in `tr`, where
`intlcli.check_dir(usage_dir: ...)` verifies it:
`l.tr_or(id_from_config, 'Unknown option', {})`.

`has_attr` answers whether `tr_attr` would find the attribute: an attribute does
not fall through on its own, so the locale that defines the message must carry
it.

A loaded message is self-contained: its references and terms are defined in the
same locale, because the loader rejects a missing target. The fallback chain
selects a whole message, so `tr` never resolves an individual reference from
another locale.

Every error the loader and the runtime return is an `IntlError` with a `kind`
field, so a caller can branch on the cause without matching the message:
`.render` (a placeable failed: missing variable, unknown function, wrong
argument type),
`.missing_key`, `.duplicate_id`, `.invalid_locale`, `.invalid_path`,
`.invalid_data`, `.invalid_number` (a `Number` constructor rejected its input),
`.io` and `.unsupported` (a locale pattern uses a field the formatter does not
render). `.unknown` is the zero value of an error that has no
specific kind yet; new kinds are appended, so existing codes do not change. The
parser's `parse` returns a `ParseError` instead, because it reports a source
position; `intlcli.check_dir` also returns `IntlError`. The error carries the
context it names — `id` (the message or term), `locale`
(the normalized tag), `path` (the resource or directory) and `line`/`column`
(the 1-based source position, zero when there is none) — so a report can be
built without parsing `message`. A wrapped parse error keeps its position and
does not repeat the path inside the message.

Arguments are `map[string]Value`, where `Value` is
`bool | f64 | int | string | time.Time | Number | Money`. A map that mixes
variants needs the cast (`'count': intl.Value(5)`), because V does not infer the
sumtype; a map with one value type does not. `int` and `f64` are separate
variants.

`Number` keeps the visible fraction digits, because a CLDR plural rule reads the
form the user sees: `1.5` and `1.50` can choose different categories. Build it
with `intl.num_str` or `intl.num_scaled` when that matters; `intl.num` is the
fast path and loses the digits. `num` rejects NaN and the infinities; `num_str`
and `num_scaled` also reject a value outside `|value| < 2^63` or a scale outside
`0..15`.

A placeable formats its value with the locale of the message, so `{ $count }`
and `NUMBER($count)` print the same digits: `int`, `f64` and `Number` use the
decimal pattern (grouping, separators and the visible scale), `time.Time` uses
the medium date and time, and `Money` uses the currency pattern. A `string` and
a `bool` have no locale form and are printed as they are. A numeric literal such
as `{ 1234567 }` is formatted with the same pattern as a variable. An `int` is
formatted on the integer path, so every digit of a value above 2^53 is printed;
`NUMBER($int)` uses that path when it has no options, while an option that needs
fraction or significant digits goes through `f64` and carries the same limit.

### Fluent subset

The parser understands this subset of Fluent:

- messages, attributes (`msg.attr = ...`), terms (`-brand = ...`);
- variables (`{ $name }`), string (`{ "text" }`) and number (`{ 42 }`) literals,
  message and term references;
- select expressions `{ $count -> [one] ... *[other] ... }` with an exact match,
  then the CLDR plural category, then the default variant;
- `NUMBER(...)` and `DATETIME(...)` placeables and custom functions; a bare
  placeable formats its value with the locale, see above;
- escapes `\\`, `\{`, `\}` in text and `\"`, `\\`, `\uXXXX` in strings;
- `#` comments.

```ftl
-brand = Aurora
welcome = Welcome to { -brand }!
title = { $count ->
    [one] One item
   *[other] { NUMBER($count, minimumFractionDigits: 0) } items
}
checkout = Ready to pay.
    .hint = Shipping is calculated at checkout.
```

A message is rendered entirely from one locale. A message or term reference
resolves only in the merged resource of the locale that defines the referencing
entry; a reference the locale does not define fails the load. The fallback chain
selects a whole message, so a partially translated locale still renders a
missing top-level message from the next locale, but it never mixes a translated
message with a reference from another locale.

These Fluent forms are rejected with an explicit parse error instead of being
silently misread. The message names the form:

| Form | Error message |
| --- | --- |
| `{ msg.attr }`, `{ -term.attr }` | `attribute references are not supported` |
| `{ -term(case: "genitive") }` | `term references with arguments are not supported` |
| `{ msg(arg: $x) }` | `message references with arguments are not supported` |
| `{ NUMBER($x) -> ... }` | `function calls as select selectors are not supported` |
| `{ msg -> ... }` | `message references as select selectors are not supported` |
| `{ -term -> ... }` | `term references as select selectors are not supported` |

A variable inside a named argument (`NUMBER($x, minimumFractionDigits: $d)`) is
rejected with `variable references in named arguments are not supported`.

A call name must start with an uppercase letter, so a lowercase
`{ msg(arg: $x) }` is reported as a message reference with arguments;
the loader enforces the same rule. Every error carries the resource
name and position, for example
`test.ftl:1:15: attribute references are not supported`.

There is no MF2 frontend yet and no Unicode collation or segmentation.

## Formatting

Core formatting methods live on `Localizer` and read the locale data of the
resolved locale; `spellout` and `datefields` are subpackages that take their
rules or data explicitly. A data field that is empty falls back to the CLDR root pattern
or root names instead of failing; a loaded locale always has a `LocaleData`.

| Call                                                  | Example (`en`)           |
| ----------------------------------------------------- | ------------------------ |
| `number(x)`                                           | `1,234,567.891`          |
| `number_with(x, min_fd: 1, max_fd: 2)`                | `1,234.50`               |
| `currency(money(123450, 'USD'))`                      | `$1,234.50`              |
| `percent(0.15)`                                       | `15%`                    |
| `compact(1234567, .short)`                            | `1.2M`                   |
| `compact(1234567, .long)`                             | `1.2 million`            |
| `ordinal(21, gender: .feminine)`                      | `21st`                   |
| `cldr.spellout_en().format(l, 21)`                    | `twenty-one`             |
| `date(when, .full)`                                   | `Tuesday, March 5, 2024` |
| `datetime(when, .short)`                              | `3/5/24, 2:07\u202fPM`   |
| `time(when, .short)`                                  | `2:07\u202fPM`           |
| `date_fields(when, year: .numeric, month: .long)`     | `March 2024`             |
| `relative(-1, .year)`                                 | `1 year ago`             |
| `list(['a', 'b', 'c'], .or)`                          | `a, b, or c`             |

`DateStyle` is `.short`, `.medium`, `.long` or `.full`; `RelativeUnit` covers
seconds through years; `ListStyle` is `.and` or `.or`; `CompactStyle` is
`.short` or `.long`. Ordinals accept an optional `gender` (`OrdinalGender`), and
a locale without gendered forms uses its default one. `spellout` is
integer-only.

`spellout` and `datefields` are subpackages: the core `intl` package does not
link the RBNF engine or the field/skeleton matcher. `Rules.format` takes the
localizer (`cldr.spellout_en().format(l, n)` for the shipped locale), and
`Localizer.date_fields` takes the fields as named arguments; `datefields.format`
is the standalone form for a caller that already has a `datefields.Data`.

`number_with` takes a `NumberOptions`: `style` (`NumberStyle`), `currency`,
`min_fd`/`max_fd`, `min_sig`/`max_sig`, `scale`, `grouping`, `sign_display`
(`SignDisplay`), `currency_display` (`CurrencyDisplay`), `notation` (`Notation`)
and `compact_style`. When `max_fd` is below `min_fd`, the maximum is raised to
the minimum; an explicit `max_fd` still wins over a minimum raised by the
value's visible scale. `sign_display: .auto` already covers the Intl
`negative` case, because a rounded zero never prints as `-0`. `date_fields`
takes the date and time fields as named arguments:
`year`, `day`, `hour`, `minute` and `second` (`.numeric` or `.two_digit`),
`month` (`.numeric`, `.two_digit`, `.long`, `.short`, `.narrow`) and `weekday`
(`.long`, `.short`, `.narrow`); an unset field is not printed. A
`datefields.Options` literal is the reusable form for `datefields.format`.

### Fluent options

`NUMBER(...)` and `DATETIME(...)` take named options inside a message.

- `NUMBER`: `style` (`decimal`, `currency`, `percent`), `currency`,
  `currencyDisplay` (`symbol`, `code`), `notation` (`standard`, `compact`),
  `compactDisplay` (`short`, `long`), `useGrouping` (`0`/`1`),
  `minimumFractionDigits`, `maximumFractionDigits`,
  `minimumSignificantDigits`, `maximumSignificantDigits`, `signDisplay`
  (`auto`, `never`, `always`, `exceptZero`).
- `DATETIME`: `dateStyle`, `timeStyle` (`short`, `medium`, `long`, `full`);
  `year`, `day`, `hour`, `minute`, `second` (`numeric`, `2-digit`); `month`
  (also `long`, `short`, `narrow`); `weekday` (`long`, `short`, `narrow`).

Significant digits override fraction digits. `signDisplay` uses the ASCII `+`,
and `never` prints the absolute value. `notation: "compact"` combines with any
`style`; `compactDisplay` is ignored without it, explicit digit options override
the compact defaults, and values beyond the largest magnitude keep its pattern.
`DATETIME` field options override
`dateStyle`/`timeStyle`; the locale's CLDR skeleton supplies the field order.

## Locale negotiation

Locale handling is pure and needs no bundle, so an application can pick a tag
before it loads anything:

```v
module main

import intl

fn main() {
	loc := intl.parse_locale('en-GB') or {
		eprintln(err.msg())
		exit(1)
	}
	println(loc.str())                     // en-GB
	println(loc.fallbacks().map(it.str())) // ['en-GB', 'en']
	// Accept-Language: best first, q=0 excludes, '*' fills in the rest.
	println(intl.negotiate('en-GB;q=0.9,en;q=0.8', ['en', 'en-GB'])) // ['en-GB', 'en']
}
```

Ranges use RFC 4647 Lookup and rank strictly by `q`, then by header order: a
lower `q` never outranks a higher one, even when it names the tag more
precisely, so `en-US;q=0.5, en;q=0.9` prefers `en`. A range is truncated from
the end until it exactly matches an available tag, so `en-GB` falls back to
`en`, `zh-Hant-TW` picks `zh-Hant` when it is available, and `en` does not match
`en-US`. `*` fills the tags no named range matched and never displaces a named
match; a named range with `q=0` excludes its lookup match. `cldr.tags()` is the
sorted available list when the application serves the shipped locale.

`Bundle.localizer(tag)` applies the same fallback chain against the loaded
locales. `LocalizerConfig.default_locale` is an optional last fallback for this
localizer. Omit it (`none`, the zero value) for no default: the chain ends at
the language part and a missing message degrades to its ID. Set
`default_locale: 'en'` to append `en` when it is not already in the chain; an
empty string is an error. A tag that is not loaded and has no configured default
is an error, not a silent fallback.
`LocalizerConfig.bidi_isolation` turns isolate marks on. `message_locale(id)`
names the locale that actually defines a message, and `has_local(id)` is `has`
without counting a fallback, so a page can mark untranslated content.

`LocalizerConfig.max_output_bytes` and `max_expansions` bound one render. The
defaults are 4 MiB and 100_000 message or term references; a zero value is an
error, not a request for an unlimited render. A render that exceeds either limit
is a render error: `tr` returns the ID and `tr_opt` reports `.render`.

## Embedding translations

`load_embedded` takes the data of `$embed_file` placeables and returns `!&Bundle`.
The files must be embedded as `<dir>/<path>`; with `-prod` the bytes are in the
binary, while a debug build reads them from disk at startup, so only `-prod`
survives deleting the sources. In a debug build a missing or unreadable file
makes V's `embed_file` panic; build a deployment with `-prod`.

```v
module main

import intl
import intl.cldr

const files = [
	$embed_file('locales/en.ftl'),
]

fn main() {
	bundle := intl.load_embedded('locales', files, locale_data: [cldr.en()]) or {
		panic(err.msg())
	}
	l := bundle.localizer('en') or {
		eprintln(err.msg())
		exit(1)
	}
	println(l.tr('greeting', {'name': 'Anna'}))
}
```

`intl gen-embed` writes that `files` list for a locale directory, so a new
translation file cannot be forgotten.

## Reloading translations

A bundle reads its sources once. In a debug build `$embed_file.data()` caches the
bytes it read from disk, so calling `load_embedded` again returns the same text;
a running process never picks up an edited `.ftl` on its own.

Hot reload means building a **new** `Bundle`, never mutating the current one. The
message index and the parsed patterns are derived during the load, so replacing
the data in place would leave them stale, and a `Bundle` is shared between
requests, so it must stay read-only for concurrent readers. Keep the current
bundle behind a `sync.RwMutex` (or an atomic pointer), call `load_dir` or
`load_files` when your file watcher reports a change, swap the pointer, and
create a `Localizer` per request from the bundle that is current at that moment.

```v
module main

import intl
import intl.cldr
import os
import sync

struct App {
mut:
	lock   sync.RwMutex
	bundle &intl.Bundle
}

fn new_app(dir string) !App {
	bundle := intl.load_dir(dir, locale_data: [cldr.en()])!
	return App{
		bundle: bundle
	}
}

fn (mut app App) reload(dir string) ! {
	b := intl.load_dir(dir, locale_data: [cldr.en()])!
	app.lock.lock()
	defer {
		app.lock.unlock()
	}
	app.bundle = b
}

fn (mut app App) localizer(tag string) !&intl.Localizer {
	app.lock.rlock()
	defer {
		app.lock.runlock()
	}
	return app.bundle.localizer(tag)
}

fn main() {
	mut app := new_app('locales') or {
		eprintln(err.msg())
		exit(1)
	}
	// A file watcher calls app.reload('locales') after each change; requests
	// that arrive in between keep using the bundle they were started with.
	l := app.localizer('en') or {
		eprintln(err.msg())
		exit(1)
	}
	println(l.tr('greeting', {'name': 'Anna'}))
}
```

The old bundle keeps answering the requests that already hold it, so a reload
never observes a half-built index or a half-parsed pattern.

## Custom formatting functions

A placeable can call a custom function passed to the loader. The function
receives the positional and named arguments and returns the rendered text or an
error that degrades the message. The functions are part of the load, so the
bundle stays immutable; the built-in `NUMBER` and `DATETIME` names are
reserved.

With `shout = { UPPER($name) }!` in the resource:

```v
module main

import intl
import intl.cldr

fn upper(args intl.FormatArgs) !string {
	if args.positional.len != 1 {
		return error('UPPER: expected one argument')
	}
	value := args.positional[0]
	match value {
		string { return value.to_upper() }
		else { return error('UPPER: expected a string') }
	}
}

fn main() {
	bundle := intl.load_dir('locales', locale_data: [cldr.en()], functions: {
		'UPPER': upper
	}) or {
		eprintln(err.msg())
		exit(1)
	}
	l := bundle.localizer('en') or {
		eprintln(err.msg())
		exit(1)
	}
	println(l.tr('shout', {'name': 'anna'})) // ANNA!
}
```

## Command line

One binary, `cmd/intlcli`; `ci.vsh` builds it into `bin/intl`:

```bash
v run ./cmd/intlcli fmt locales
v run ./cmd/intlcli gen locales -o messages_gen.v
v run ./cmd/intlcli gen-embed locales -o locales_embed.v
v run ./cmd/intlcli data-bootstrap --locales de,ru -o locales_data
v run ./cmd/intlcli data-fetch --release 49.0.0 --locales de,ru --out cldr-json
v run ./cmd/intlcli data-gen --json-dir cldr-json --locales de,ru -o locales_data --package main
```

| Command | Does |
| --- | --- |
| `fmt <file\|dir>` | normalizes the structure of a resource, never its patterns |
| `gen <ftl\|dir> -o <v>` | writes a typed `Msgs` wrapper |
| `gen-embed <dir> -o <v>` | writes the sorted `$embed_file` list |
| `data-bootstrap --locales <tags> -o <dir>` | fetches, generates, removes the temporary JSON |
| `data-fetch --release <tag> --locales <tags>` | downloads the CLDR JSON of those locales |
| `data-gen --json-dir <dir> --locales <tags> -o <dir>` | writes their `intl.LocaleData` sources |

`gen` takes a resource file or a locale directory. A directory is generated from
its reference locale: `en` when it is loaded, otherwise the first sorted tag;
`--default-locale <tag>` overrides it, and a reference spread over several files
becomes one API. The
generated package exposes `new_msgs(l)`; each message method takes a `@[params]`
struct, so a call names only the arguments it passes:

```text
msgs := messages.new_msgs(l)
msgs.cart_items(count: 5)
msgs.plain()
```

## Checking resources

`intlcli.check_dir` is the checker; there is no separate `check` command. It
returns a `CheckReport` with findings, per-locale stats and an exit code.

```v
module main

import intl.cldr
import intl.intlcli

fn main() {
	report := intlcli.check_dir('locales',
		locale_data: [cldr.en()]
		usage_dir:   'src'
	) or {
		eprintln(err.msg())
		exit(1)
	}
	for finding in report.findings {
		eprintln(finding.str())
	}
	exit(report.exit_code())
}
```

`CheckConfig` takes `locale_data`, `plural_categories`, `default_locale`,
`usage_dir`, `warn_locale_data` and `require_locale_data`. The reference is `en`
when it is loaded, otherwise the first sorted tag; `default_locale` overrides it.
A translation that drops a variable, an attribute, a semantic select variant or
a function call of the reference is an error; so is a message or term reference
whose target the same locale does not define. Coverage in either direction is a
warning: the fallback chain renders a missing top-level entry as a whole message,
so a partially translated locale must not fail the gate. `report.stats` carries
one entry per non-reference locale (`total`, `missing`, `stale`).

`usage_dir` scans V sources for the ids the project uses and reports a literal
the reference does not define as an error and a message or term nothing uses as
a warning. A call that does not pass the id literally suppresses the unused
warning and is reported once.

A locale other than English needs its plural categories before the plural check
can say anything. `plural_categories` declares them as a map from tag to
categories; `other` is required, and `data-gen` prints the values after a run
that writes files.

`warn_locale_data` reports a locale without `LocaleData`; `require_locale_data`
makes that an error. The library leaves both off because it cannot see data the
application passes at load time; set them in a project gate.

`CheckReport` is a plain struct, so `json2.encode(report)` is the whole JSON
document. The `code` field of a finding is stable across releases, so a consumer
branches on it instead of on `message`.

`fmt <file|dir> [--check]` rewrites only the structure of a resource: one space
around `=`, the head at column 0, four spaces for attributes and select
variants, one blank line between entries, `\n` endings and one final break. A
value, the indentation of its continuation lines, blank lines inside an entry and
comment text are copied as written, so formatting cannot change what a resource
renders. `--check` writes nothing and exits with `1` when a file is not
formatted; formatting is idempotent.

`gen`, `gen-embed` and `data-gen` exit with `1` when the output is rejected and is
not written; for `gen` and `gen-embed` an unreadable source or directory is also
`1`. `data-fetch` exits with `1` when a file cannot be downloaded or written. A
usage error exits with `2`.
`gen` refuses an output that would belong to the `intl` module (its directory
declares `module intl` or is named `intl`), because the generated wrapper imports
`intl` and would import itself. The full flag reference is in
[`SPECIFICATION.md`](SPECIFICATION.md#10-command-line).

## Supported locales

English only. `cldr.en()` returns the generated data; `cldr.tags()` returns
`['en']`, the sorted available list for `negotiate`. The data lives in its own
package, `cldr/en`, and is generated from CLDR at development time and committed
as `cldr/en/gen_en.v`, so the module needs no CLDR runtime library. A future
shipped locale gets its own `cldr/<tag>` package, so an application compiles only
the locales it imports.

Other locales are not shipped, and the module carries no CLDR input of its own.
`data-bootstrap` is the one-command path: it downloads the CLDR JSON of the
locales you name, generates the sources, and removes the downloaded JSON when it
succeeds.

```bash
v run ./cmd/intlcli data-bootstrap --locales de,ru -o locales_data
```

`--release` defaults to the CLDR version the module ships (`cldr.cldr_version`),
`--package` defaults to the output directory name, and the JSON goes to a
temporary directory. Pass `--keep-json` to keep that directory, or `--json-dir
<dir>` to fetch into a directory you manage. A failed run leaves the JSON and
prints its path, so the data can be inspected. The generator prints the plural
categories for `CheckConfig.plural_categories`.

For an offline or reproducible run, split the two steps: `data-fetch` downloads
the JSON of the locales you name, and `data-gen` turns it into V sources you
compile in your project.

```bash
v run ./cmd/intlcli data-fetch --release 49.0.0 --locales de,ru --out cldr-json
v run ./cmd/intlcli data-gen --json-dir cldr-json --locales de,ru -o locales_data --package main
```

`data-fetch` downloads only the files the generator reads, at one immutable
release tag, and records their hashes in `manifest.json`, so a repeated run keeps
what already matches. `--json-dir` accepts any directory laid out like the
upstream repository, so a manual download or a full checkout works too.
`--locales` takes the locales that directory covers: a locale whose numbers,
dates or list patterns are missing is rejected up front instead of failing
halfway through generation. The path table is in
[`intlgen/README.md`](intlgen/README.md).

Each `gen_<tag>.v` exports `locale_<tag>()`; a dash in the tag becomes an
underscore and the identifier is lowercased in the file name (`pt-PT` ->
`gen_pt_pt.v`, `locale_pt_pt()`), while the data keeps the original
`tag: 'pt-PT'`. Commit the files and pass the result through
`LoaderConfig.locale_data`. `--check` verifies the shipped `en` files and is
what `ci.vsh` runs; it lists every file that is missing or out of date at once,
so one run names the whole set to regenerate. A run that writes
files prints the `--plural-categories` values of the generated locales, which are
the values `CheckConfig.plural_categories` needs.

The loader below serves the shipped English data; a generated locale joins the
same slice:

```v
module main

import intl
import intl.cldr

fn main() {
	bundle := intl.load_dir('locales', locale_data: [cldr.en()]) or {
		eprintln(err.msg())
		exit(1)
	}
	_ = bundle
}
```

With `de` generated into this package, the slice becomes
`[cldr.en(), locale_de()]`.

A resource for a locale without data is rejected: the loader requires a
`LocaleData` for every loaded locale, so a missing record cannot silently format
with root patterns or pluralize by `*[other]`. The data lookup follows the
locale chain (`de-AT` -> `de`), so a regional resource can use its language's
data.

Locale data is a data-only API: `intl.LocaleData` is a plain struct literal, so
you can ship your own data without importing `cldr` and pass it through
`LoaderConfig.locale_data`. The fields are append-only — a field is never
removed, renamed or repurposed — because a literal in your code is part of the
contract. `plural_categories` declares which cardinal categories the plural
rule can return; generated data fills it, and a hand-written locale may leave it
empty, in which case `intlcli.check_dir` derives the set by probing the rule.

The loader validates the data before a bundle exists: a nil plural rule and a
compact magnitude that is not a positive power of ten are load errors
(`IntlError`), not silent fallbacks. Spellout rules are not part of
`LocaleData`: they are passed to `spellout.format` directly, so run
`spellout.validate(rules)` once when you wire a hand-written table. A broken
spellout table degrades to plain digits instead of failing a load. Incomplete
month and weekday name lists are not an error: the date formatter falls back to
the root names.

## Development

```bash
./ci.vsh          # fast gate: fmt, vet, test
./ci.vsh full     # fast + build tools, verify generated data, run the example, lib, bench
./ci.vsh profile  # build the benchmark with v -profile and run one pass
```

API reference: `v doc intl` prints the exact signatures and doc comments; from
the repository root, `v doc -m .` covers every package.

`ci.vsh full` also verifies the committed `cldr/en/gen_*.v` files against the
pinned input in `intlgen/testdata/cldr/`: `bin/intl data-gen --check` fails when
they are out of date. `data-gen` is an offline generator, so it is the same
command an application runs against its own CLDR JSON, as described in
"Supported locales".

`cmd/bench` measures parsing, plural rules, loading, rendering and formatting,
including `tr` on a generated 10k-message catalog and a message that references
100 others; `v -prod run ./cmd/bench` prints ns/op with the min/max spread, and
`./ci.vsh profile` writes `bin/bench.profile.txt` from a single profiled pass.

The runnable cart example is in [`examples/`](examples/README.md). Tests are
plain V tests; `./ci.vsh` runs the root package and every subpackage, including
the CLDR conformance vectors for numbers, dates, plurals, ordinals and spellout.

## Limitations

- Only a subset of the Fluent grammar is supported (no full MF2 frontend yet).
- No full Unicode collation, word or line segmentation, display names, plural
  ranges, units or scientific notation.
- Only the `latn` numbering system is supported: every locale prints ASCII
  digits and latn separators, including locales whose CLDR default is another
  system (`ar` prints `1,234`, not Arabic-Indic digits).
- No time zone support. The generator removes CLDR time zone fields from time
  patterns, and formatting prints the `time.Time` it is given without
  converting it.
- Date and time patterns support only `y`, `M`, `L`, `d`, `E`, `c`, `H`, `h`,
  `m`, `s` and `a`; any other unquoted ASCII letter, including a time zone
  field, is rejected when the bundle loads instead of being printed literally.
  Quote a letter (`'G'`) to keep it as text.
- BCP-47 support covers language, script and region subtags. Variants,
  extensions and private-use subtags are rejected, `_` is not accepted as a
  separator (`en_US` is an error), and `und` carries no data of its own; a locale
  with no loaded fallback needs an explicit `LocalizerConfig.default_locale`.
- English is the only shipped locale; a resource for another locale needs its
  generated data. Data is looked up through the locale chain, so `de-AT` can
  use `de` data; a locale without data anywhere in the chain is a load error.
  `data-gen` keys plural rules by language when CLDR has no exact entry
  (`en-GB` uses `en`).
- `Number` is backed by `f64` plus a scale, which is enough for UI quantities
  but not for arbitrary precision arithmetic. Its contract is `|value| < 2^63`:
  `num_str` and `num_scaled` return an error outside it, while `num` accepts a
  finite value and lets `i()` saturate; all three reject NaN and the infinities.
- Plural rules cover the CLDR operands `n`, `i`, `v`, `w`, `f`, `t` and `e`. The
  compact exponent `e` is only set by `compact`, so a `Number` built by hand has
  `e = 0` and its rules see it as a plain number.
- `spellout` covers integers only; fractional spellout and `>>>` / divisor
  modifiers are not implemented. It lives in `intl.spellout` and takes the
  rules explicitly.
- `ordinal` prints every digit of an `int`, but its plural category is read
  through the f64 plural operands, so a value at or above 2^53 can pick the
  wrong suffix.
- ICU MessageFormat `selectordinal` is not implemented. A message that needs an
  ordinal takes the formatted value as an argument, e.g. `{ $rank }` with
  `l.ordinal(rank)`, and selects on a separate category if it must branch.
- Currency spacing is a heuristic: a space is inserted only where the locale's
  currency pattern leaves a gap next to `¤`; CLDR currency spacing rules are
  not implemented. An empty currency code prints the ISO `XXX` code with two
  fraction digits, so the currency pattern never degrades to a bare number.
- `Money` stores integer minor units (`money(123450, 'USD')` is `$1,234.50`),
  so the amount is exact and never passes through an `f64`. The fraction digit
  count comes from the locale's currency data; `money_scaled(minor, code,
  scale)` sets it explicitly for a currency the data does not carry, and the
  formatter clamps it to `0..4`. `Number` is still `f64` and carries its own
  limit.
- A negative number uses the pattern's negative subpattern when it has one;
  otherwise the ASCII minus is placed before the positive prefix. The CLDR
  `minusSign` and `plusSign` fields are not modeled, so a locale whose sign
  differs from ASCII `-` must carry it in the negative subpattern.
- No GUI translation editor; TMS integration is file based only.
