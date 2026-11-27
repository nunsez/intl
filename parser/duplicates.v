module parser

// EntryKind is the id namespace an entry belongs to: messages and terms are
// separate, so `a` and `-a` may coexist.
pub enum EntryKind {
	message
	term
}

// Duplicate is one id or attribute name that a resource defines more than once.
pub struct Duplicate {
pub:
	kind      EntryKind
	id        string // entry id, without the term dash
	attribute string // repeated attribute name; empty when the entry id repeats
	first     int    // index of the first entry in messages or terms
	second    int    // index of the repeated entry; the owning entry for an attribute
}

// str formats the duplicate without a position, so a caller can add its own.
pub fn (d Duplicate) str() string {
	match d.kind {
		.message {
			if d.attribute != '' {
				return 'duplicate attribute ".${d.attribute}" on message "${d.id}"'
			}
			return 'duplicate message id "${d.id}"'
		}
		.term {
			if d.attribute != '' {
				return 'duplicate attribute ".${d.attribute}" on term "-${d.id}"'
			}
			return 'duplicate term id "-${d.id}"'
		}
	}
}

// duplicates lists every repeated message id, term id and attribute name in
// entry order. Messages and terms are separate namespaces, and an attribute is
// only a duplicate within its own entry.
pub fn duplicates(resource Resource) []Duplicate {
	mut out := []Duplicate{}
	mut message_ids := map[string]int{}
	for i, message in resource.messages {
		if message.id in message_ids {
			out << Duplicate{
				kind:   .message
				id:     message.id
				first:  message_ids[message.id]
				second: i
			}
		} else {
			message_ids[message.id] = i
		}
		append_attribute_duplicates(message.attributes, .message, message.id, i, mut out)
	}
	mut term_ids := map[string]int{}
	for i, term in resource.terms {
		if term.id in term_ids {
			out << Duplicate{
				kind:   .term
				id:     term.id
				first:  term_ids[term.id]
				second: i
			}
		} else {
			term_ids[term.id] = i
		}
		append_attribute_duplicates(term.attributes, .term, term.id, i, mut out)
	}
	return out
}

// append_attribute_duplicates appends one duplicate per repeated attribute
// name. Both positions name the owning entry, so a caller reports the entry
// rather than a line inside it.
fn append_attribute_duplicates(attributes []Attribute, kind EntryKind, id string, entry int, mut out []Duplicate) {
	if attributes.len < 2 {
		return
	}
	mut names := map[string]bool{}
	for attribute in attributes {
		if attribute.name in names {
			out << Duplicate{
				kind:      kind
				id:        id
				attribute: attribute.name
				first:     entry
				second:    entry
			}
		}
		names[attribute.name] = true
	}
}
