module cldr

// all must not ship two entries for one tag: Bundle rejects duplicate tags at
// load time, so a duplicate here would make every load fail.
fn test_all_has_unique_tags() {
	data := all()
	for i, d in data {
		for other in data[i + 1..] {
			assert d.tag != other.tag, 'all(): duplicate tag "${d.tag}"'
		}
	}
}
