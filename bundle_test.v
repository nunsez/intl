module intl

// assert_todo_error pins that a loader reports IntlError with a TODO message
// instead of panicking while it is a stub.
fn assert_todo_error(err IError, case string) {
	assert err is IntlError, '${case}: expected IntlError, got "${err.msg()}"'
	assert err.msg().starts_with('TODO'), '${case}: expected a TODO error, got "${err.msg()}"'
}

fn test_load_files_returns_todo() {
	load_files({}, default_locale: 'en') or {
		assert_todo_error(err, 'load_files')
		return
	}
	assert false, 'load_files: expected an error, got a bundle'
}

fn test_load_dir_returns_todo() {
	load_dir('/nonexistent', default_locale: 'en') or {
		assert_todo_error(err, 'load_dir')
		return
	}
	assert false, 'load_dir: expected an error, got a bundle'
}

fn test_bundle_without_resources_has_no_locales() {
	b := &Bundle{
		default_locale: 'en'
	}
	assert !b.has_locale('en'), 'has_locale: expected false, got true'
	assert b.locales().len == 0, 'locales: expected 0, got ${b.locales().len}'
}
