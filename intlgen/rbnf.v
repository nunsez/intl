module intlgen

// RbnfRule is one rule line of an RBNF file: the ruleset it belongs to, its
// rule descriptor and its body as written after the colon.
struct RbnfRule {
	ruleset string
	key     string
	body    string
}

// split_rbnf_rules splits an RBNF file into its rules, in file order. where
// names the input in error messages. Comments and blank lines are skipped.
//
// The body keeps its trailing blanks: an apostrophe-prefixed body such as
// `0: ' ;` means a single space, so trimming it would change the output. The
// apostrophe itself is stripped here; it is RBNF's way of saying that the body
// starts with a blank, so the blanks after it are kept.
fn split_rbnf_rules(where string, text string) ![]RbnfRule {
	mut rules := []RbnfRule{}
	mut current := ''
	mut seen := map[string]bool{}
	mut line_number := 0
	for raw in text.split_into_lines() {
		line_number++
		line := raw.trim_space()
		if line == '' || line.starts_with('#') {
			continue
		}
		if line.starts_with('%') {
			if !line.ends_with(':') {
				return error('${where}: line ${line_number}: malformed ruleset header "${line}"')
			}
			current = line.all_before(':').trim_space()
			if current in seen {
				return error('${where}: line ${line_number}: duplicate ruleset "${current}"')
			}
			seen[current] = true
			continue
		}
		if current == '' {
			return error('${where}: line ${line_number}: rule outside a ruleset')
		}
		if !line.ends_with(';') {
			return error('${where}: line ${line_number}: rule "${line}" does not end with ";"')
		}
		colon := raw.index(':') or {
			return error('${where}: line ${line_number}: rule "${line}" has no ":"')
		}
		semi := raw.last_index(';') or {
			return error('${where}: line ${line_number}: rule "${line}" does not end with ";"')
		}
		mut body := raw[colon + 1..semi].trim_left(' \t')
		if body.starts_with("'") {
			body = body[1..]
		}
		rules << RbnfRule{
			ruleset: current
			key:     raw[..colon].trim_space()
			body:    body
		}
	}
	return rules
}

// rbnf_references returns the rulesets a rule body refers to, in the order they
// appear. Only the three named-substitution forms are followed; `>>` and `>>>`
// stay in the current ruleset.
fn rbnf_references(body string) []string {
	mut names := []string{}
	mut i := 0
	for i + 1 < body.len {
		open := body[i]
		if body[i + 1] != `%` || (open != `=` && open != `<` && open != `>`) {
			i++
			continue
		}
		close := body.index_after(body[i..i + 1], i + 2) or { break }
		names << body[i + 1..close]
		i = close + 1
	}
	return names
}
