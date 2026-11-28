module main

fn greet(l &Localizer, key string) {
	println(l.tr(key))
	println(l.tr('greeting', {
		'name': 'Anna'
	}))
}
