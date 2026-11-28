module main

fn greet(l &Localizer, msgs &Msgs) {
	println(l.tr('greeting', {
		'name': 'Anna'
	}))
	println(msgs.farewell())
	println(l.tr('typo'))
}
