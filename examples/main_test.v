module main

// The expected pages are the exact output of the example. Every placeable is
// wrapped in FSI/PDI, because isolation is on by default, and the Russian
// patterns group digits with a no-break space.
const expected_en = [
	'\u2068Aurora\u2069 shop',
	'Hello, \u2068Анна\u2069!',
	'\u20685\u2069 items in your cart',
	'Total: \u2068€1,234.50\u2069',
	'Discount: \u206815%\u2069',
	'Placed on \u2068Mar 5, 2024, 2:07\u202fPM\u2069',
	'You will pay \u2068€1,234.50\u2069',
	'in 3 days',
	'books, music, and games',
]

const expected_ru = [
	'Магазин \u2068Aurora\u2069',
	'Привет, \u2068Анна\u2069!',
	'\u20685\u2069 товаров в корзине',
	'Итого: \u20681\u00a0234,50\u00a0€\u2069',
	'Скидка: \u206815\u00a0%\u2069',
	'Оформлен \u20685 мар. 2024\u202fг., 14:07\u2069',
	'К оплате \u20681\u00a0234,50\u00a0€\u2069',
	'через 3 дня',
	'books, music и games',
]

struct PageCase {
	header   string
	expected []string
}

// page_cases cover negotiation, the fallback to the default locale and an
// empty header. The Russian case is the only one that exercises a non-English
// plural category and number pattern.
const page_cases = [
	PageCase{'ru-RU,ru;q=0.9,en;q=0.8', expected_ru},
	PageCase{'en-US,en;q=0.9', expected_en},
	PageCase{'de-AT,de;q=0.9', expected_en},
	PageCase{'', expected_en},
]

@[assert_continues]
fn test_page() {
	bundle := load_bundle() or {
		assert false, 'unexpected load error "${err.msg()}"'
		return
	}
	for case in page_cases {
		got := page(bundle, case.header) or {
			assert false, '${case.header}: unexpected error "${err.msg()}"'
			continue
		}
		assert got == case.expected, '${case.header}: expected ${case.expected}, got ${got}'
	}
}
