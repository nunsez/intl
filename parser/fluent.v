module parser

// Resource is the parsed content of one Fluent resource: messages and terms in
// source order.
pub struct Resource {
pub mut:
	messages []Message
	terms    []Term
}

// parse parses Fluent text into messages and terms.
//
// TODO: tokenizer, values, escapes, attributes, terms, placeables, select,
// function calls, reference cycles and parse errors with file/line/column.
// A broken entry is skipped; the rest of the resource still loads.
pub fn parse(text string) !Resource {
	return error('TODO: the Fluent parser is not implemented yet')
}
