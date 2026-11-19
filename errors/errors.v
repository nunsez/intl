module errors

// IntlError is the module's generic error type.
pub struct IntlError implements IError {
pub:
	message string
}

// msg returns the human-readable error message.
pub fn (e IntlError) msg() string {
	return e.message
}

// code returns a numeric error code.
pub fn (e IntlError) code() int {
	return 0
}
