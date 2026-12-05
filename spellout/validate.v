module spellout

import errors

// validate checks the invariants a lookup relies on: the entry ruleset exists,
// every substitution target exists and the bases ascend, which is what the
// binary search assumes. A broken table would otherwise degrade to the plain
// number without a word.
pub fn validate(rules Rules) ! {
	if rules.rulesets.len == 0 {
		return
	}
	if rules.entry == '' {
		return errors.IntlError{
			kind:    .invalid_data
			message: 'spellout entry ruleset is required'
		}
	}
	if rules.entry !in rules.rulesets {
		return errors.IntlError{
			kind:    .invalid_data
			message: 'spellout entry ruleset "${rules.entry}" is missing'
		}
	}
	for name, ruleset in rules.rulesets {
		validate_tokens(ruleset.negative, name, rules.rulesets)!
		if ruleset.rules.len == 0 {
			return errors.IntlError{
				kind:    .invalid_data
				message: 'spellout ruleset "${name}" has no rules'
			}
		}
		mut previous := i64(0)
		for i, rule in ruleset.rules {
			if i > 0 && rule.base <= previous {
				return errors.IntlError{
					kind:    .invalid_data
					message: 'spellout ruleset "${name}" is not sorted by base at ${rule.base}'
				}
			}
			previous = rule.base
			validate_tokens(rule.tokens, name, rules.rulesets)!
		}
	}
	entry := rules.rulesets[rules.entry]
	if entry.rules[0].base != 0 {
		return errors.IntlError{
			kind:    .invalid_data
			message: 'spellout entry ruleset "${rules.entry}" has no rule for 0'
		}
	}
}

// validate checks these rules. It is the method form of the package function.
pub fn (r Rules) validate() ! {
	validate(r)!
}

// validate_tokens rejects a substitution that names a ruleset the table does
// not have; the lookup would fail on every call that reaches it.
fn validate_tokens(tokens []Token, ruleset string, rulesets map[string]Ruleset) ! {
	for token in tokens {
		if token.kind != .substitution || token.ruleset == '' {
			continue
		}
		if token.ruleset !in rulesets {
			return errors.IntlError{
				kind:    .invalid_data
				message: 'spellout ruleset "${ruleset}" refers to the missing ruleset "${token.ruleset}"'
			}
		}
	}
}
