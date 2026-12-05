module gen

import intl

// This file is compiled next to the generated `messages_gen.v` by `gen_test.v`,
// so the typed API is checked by the compiler instead of by string comparison.
fn make(l &intl.Localizer) Msgs {
	return new_msgs(l)
}

fn render(m Msgs) string {
	return m.cart_items(count: 1) + m.total(amount: intl.num(1.5) or { panic(err) }, count: 2) +
		m.gender(gender: 'male') + m.summary(count: 1, gender: 'male') +
		m.place(place: 0) + m.type_(match_: 'x') + m.plain() + m.labeled()
}

fn test_the_generated_api_is_usable() {
	assert true
}
