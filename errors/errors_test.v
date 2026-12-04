module errors

// str keeps the message readable when a CLI interpolates the error.
fn test_intl_error_str_omits_the_code() {
	err := IntlError{
		message: 'message is missing'
		kind:    .missing_key
	}
	assert err.str() == 'message is missing', 'str: got "${err.str()}"'
	assert '${err}' == 'message is missing', 'interpolation: got "${err}"'
}

// str keeps the position that msg() formats.
fn test_parse_error_str_uses_the_position() {
	err := ParseError{
		file:    'en.ftl'
		line:    3
		column:  5
		message: 'expected `=`'
	}
	assert err.str() == 'en.ftl:3:5: expected `=`', 'str: got "${err.str()}"'
	assert '${err}' == 'en.ftl:3:5: expected `=`', 'interpolation: got "${err}"'
}
