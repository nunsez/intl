module main

import intl

fn main() {
	l := intl.load_files([])!
	_ = l.tr('greeting', {})
	_ = l.tr_attr('greeting', 'title', {})
	_ = l.tr('cart-items', {
		'count': 5
	})
	// l.tr('commented-out', {})
	println("l.tr('inside-a-string', {})")
	println(r"l.tr('inside-a-raw-string', {})")
	id := 'dynamic'
	_ = l.tr(id, {})
}
