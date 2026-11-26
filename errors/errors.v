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

// ParseError is a syntax error in a Fluent resource. Positions are 1-based and
// the column counts runes; file is empty when the text has no known source.
pub struct ParseError implements IError {
pub:
	file    string
	line    int
	column  int
	message string
}

// msg formats the error as `file:line:column: message`, omitting an empty file.
pub fn (e ParseError) msg() string {
	if e.file == '' {
		return '${e.line}:${e.column}: ${e.message}'
	}
	return '${e.file}:${e.line}:${e.column}: ${e.message}'
}

// code returns a numeric error code.
pub fn (e ParseError) code() int {
	return 0
}
