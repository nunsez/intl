module main

import intl
import intl.cldr
import os
import time

// locale_dir is resolved from this file, so the example runs from the repository
// root (`v run ./examples`) as well as from its own directory (`v run .`).
const locale_dir = os.join_path(os.dir(@FILE), 'locales')

// default_accept_language is the header a Russian browser sends: ru-RU wins,
// ru and en are the fallbacks. The first command line argument replaces it.
const default_accept_language = 'ru-RU,ru;q=0.9,en;q=0.8'

// when is fixed, so the output does not change from one run to the next.
const when = time.Time{
	year:   2024
	month:  3
	day:    5
	hour:   14
	minute: 7
}

fn main() {
	header := if os.args.len > 1 { os.args[1] } else { default_accept_language }
	bundle := load_bundle() or {
		eprintln(err.msg())
		exit(1)
	}
	lines := page(bundle, header) or {
		eprintln(err.msg())
		exit(1)
	}
	for line in lines {
		println(line)
	}
}

// load_bundle loads the resources and the locale data once, at startup. Both are
// immutable after loading, so every request reuses the same bundle.
fn load_bundle() !&intl.Bundle {
	return intl.load_dir(locale_dir, default_locale: 'en', locale_data: cldr.all()) or { return err }
}

// page renders the cart page for one Accept-Language header, one line per value.
fn page(bundle &intl.Bundle, header string) ![]string {
	// The header is ranked against the loaded locales; an empty result means no
	// range is acceptable, and the bundle's default locale takes over.
	ranked := intl.negotiate(header, bundle.locales())
	tag := if ranked.len > 0 { ranked[0] } else { bundle.default_locale }
	// No config: isolation keeps its default, so every placeable value is wrapped
	// in FSI/PDI and an RTL value keeps its direction inside a message of the
	// other one.
	l := bundle.localizer(tag) or { return err }
	return render(l)
}

// render builds the page of one localizer: the localized messages first, then
// the values the Localizer formats without a message.
fn render(l &intl.Localizer) []string {
	args := {
		'name':     intl.Value('Анна')
		'count':    intl.Value(5)
		'total':    intl.Value(intl.num(1234.5))
		'discount': intl.Value(0.15)
		'date':     intl.Value(when)
	}
	return [
		l.tr('title', args),
		l.tr('greeting', args),
		l.tr('items', args),
		l.tr('total', args),
		l.tr('discount', args),
		l.tr('placed', args),
		l.tr_attr('checkout', 'hint', args),
		l.relative(3, .day),
		l.list(['books', 'music', 'games'], .and),
	]
}
