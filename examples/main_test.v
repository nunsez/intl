module main

// The expected page is the exact output of the example. Isolation is off by
// default, so the values are plain text.
const expected_en = [
	'Aurora shop',
	'Hello, Anna!',
	'5 items in your cart',
	'Total: €1,234.50',
	'Discount: 15%',
	'Placed on Mar 5, 2024, 2:07\u202fPM',
	'You will pay €1,234.50',
	'in 3 days',
	'books, music, and games',
]

struct PageCase {
	header   string
	expected []string
}

// page_cases cover negotiation, the fallback to the default locale and an
// empty header.
const page_cases = [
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
