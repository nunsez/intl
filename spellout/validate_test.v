module spellout

import errors

// valid_rules is the smallest table validation accepts: one entry ruleset with
// a rule for 0.
fn valid_rules() Rules {
	return Rules{
		entry:    '%n'
		rulesets: {
			'%n': Ruleset{
				rules: [
					Rule{
						base:    0
						divisor: 1
						tokens:  [Token{
							kind: .text
							text: 'zero'
						}]
					},
				]
			}
		}
	}
}

fn test_validate_rejects_a_missing_entry() {
	rules := Rules{
		...valid_rules()
		entry: ''
	}
	validate(rules) or {
		assert err is errors.IntlError, 'empty entry: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'empty entry: expected kind invalid_data, got ${err.kind}'
		assert err.msg().contains('entry ruleset is required'), 'empty entry: unexpected message "${err.msg()}"'
		return
	}
	assert false, 'empty entry: expected an error'
}

fn test_validate_rejects_an_unknown_entry() {
	rules := Rules{
		...valid_rules()
		entry: '%gone'
	}
	validate(rules) or {
		assert err is errors.IntlError, 'missing entry: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'missing entry: expected kind invalid_data, got ${err.kind}'
		assert err.msg().contains('%gone'), 'missing entry: expected the message to name the ruleset, got "${err.msg()}"'
		return
	}
	assert false, 'missing entry: expected an error'
}

fn test_validate_rejects_a_missing_target() {
	rules := Rules{
		entry:    '%n'
		rulesets: {
			'%n': Ruleset{
				rules: [
					Rule{
						base:    0
						divisor: 1
						tokens:  [Token{
							kind:    .substitution
							value:   .number
							ruleset: '%gone'
						}]
					},
				]
			}
		}
	}
	validate(rules) or {
		assert err is errors.IntlError, 'missing target: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'missing target: expected kind invalid_data, got ${err.kind}'
		assert err.msg().contains('%gone'), 'missing target: expected the message to name the ruleset, got "${err.msg()}"'
		return
	}
	assert false, 'missing target: expected an error'
}

fn test_validate_rejects_unsorted_rules() {
	rules := Rules{
		...valid_rules()
		rulesets: {
			'%n': Ruleset{
				rules: [
					Rule{
						base:    10
						divisor: 10
						tokens:  [Token{
							kind: .text
							text: 'ten'
						}]
					},
					Rule{
						base:    0
						divisor: 1
						tokens:  [Token{
							kind: .text
							text: 'zero'
						}]
					},
				]
			}
		}
	}
	validate(rules) or {
		assert err is errors.IntlError, 'unsorted: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'unsorted: expected kind invalid_data, got ${err.kind}'
		assert err.msg().contains('not sorted by base'), 'unsorted: unexpected message "${err.msg()}"'
		return
	}
	assert false, 'unsorted: expected an error'
}

fn test_validate_rejects_an_entry_without_a_zero_rule() {
	rules := Rules{
		entry:    '%n'
		rulesets: {
			'%n': Ruleset{
				rules: [
					Rule{
						base:    1
						divisor: 1
						tokens:  [Token{
							kind: .text
							text: 'one'
						}]
					},
				]
			}
		}
	}
	validate(rules) or {
		assert err is errors.IntlError, 'no zero rule: expected IntlError, got "${err.msg()}"'
		assert err.kind == .invalid_data, 'no zero rule: expected kind invalid_data, got ${err.kind}'
		assert err.msg().contains('no rule for 0'), 'no zero rule: unexpected message "${err.msg()}"'
		return
	}
	assert false, 'no zero rule: expected an error'
}
