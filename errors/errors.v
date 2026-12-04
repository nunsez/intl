module errors

// IntlErrorKind classifies an IntlError, so a caller can branch on the cause
// without matching the message text. unknown is the zero value: every error
// that has no specific kind yet stays unclassified. New kinds are appended, so
// the numeric codes of the existing ones do not change.
pub enum IntlErrorKind {
	unknown
	duplicate_id
	missing_key
	render
	invalid_locale
	invalid_path
	invalid_data
	io
	unsupported
	invalid_number
}

// IntlError is the module's generic error type. kind classifies the cause;
// id, locale, path, line and column carry the structured context the error
// names, so a caller can build a report without parsing message. A field is
// empty or zero when the error does not name it.
pub struct IntlError implements IError {
pub:
	message string
	kind    IntlErrorKind
	// id is the message or term ID the error is about.
	id string
	// locale is the normalized tag the error is about.
	locale string
	// path is the resource path or directory the error is about.
	path string
	// line and column are the 1-based source position; zero means none.
	line   int
	column int
}

// msg returns the human-readable error message.
pub fn (e IntlError) msg() string {
	return e.message
}

// code returns the kind as a number, so unknown errors still code 0.
pub fn (e IntlError) code() int {
	return int(e.kind)
}

// str returns the message without the numeric code, so `${err}` stays readable
// in a CLI. The code is available through code() for a caller that needs it.
pub fn (e IntlError) str() string {
	return e.message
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

// code is required by IError. A parse error carries no numeric code, so it is
// always 0; the position and the message are the useful fields.
pub fn (e ParseError) code() int {
	return 0
}

// str returns the formatted position and message, without the numeric code.
pub fn (e ParseError) str() string {
	return e.msg()
}
