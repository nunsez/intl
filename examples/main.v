module main

import intl
import intl.cldr
import os
import time

// locale_dir is resolved from this file, so the example runs from the repository
// root (`v run ./examples`) as well as from its own directory (`v run .`).
const locale_dir = os.join_path(os.dir(@FILE), 'locales')

// default_accept_language is the header an English browser sends: en-US wins
// and en is the fallback. The first command line argument replaces it.
const default_accept_language = 'en-US,en;q=0.9'

// default_locale is the fallback of the example page. A bundle no longer owns a
// default, so the caller decides it once and passes it to every Localizer.
const default_locale = 'en'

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
	return intl.load_dir(locale_dir, locale_data: [cldr.en()]) or { return err }
}

// page renders the cart page for one Accept-Language header, one line per value.
fn page(bundle &intl.Bundle, header string) ![]string {
	// The header is ranked against the loaded locales; an empty result means no
	// range is acceptable, and the example's default locale takes over.
	ranked := intl.negotiate(header, bundle.locales())
	tag := if ranked.len > 0 { ranked[0] } else { default_locale }
	// No isolation config: it keeps its default off, so the page is plain text.
	// Pass bidi_isolation: .on when a value may be right-to-left.
	l := bundle.localizer(tag, default_locale: default_locale) or { return err }
	return render(l)
}

// render builds the page of one localizer: the localized messages first, then
// the values the Localizer formats without a message.
fn render(l &intl.Localizer) []string {
	args := {
		'name':     intl.Value('Anna')
		'count':    intl.Value(5)
		'total':    intl.Value(intl.num(1234.5) or { panic(err) })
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
