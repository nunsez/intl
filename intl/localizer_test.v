module intl

// Each _test.v file is compiled on its own, so assert_todo_error from
// bundle_test.v is not visible here; the two checks are repeated instead.
fn test_localizer_returns_todo() {
	b := &Bundle{
		default_locale: 'en'
	}
	b.localizer('ru') or {
		assert err is IntlError, 'localizer: expected IntlError, got "${err.msg()}"'
		assert err.msg().starts_with('TODO'), 'localizer: expected a TODO error, got "${err.msg()}"'
		return
	}
	assert false, 'localizer: expected an error, got a localizer'
}
