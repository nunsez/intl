module rfc5646

pub struct Subtags {
pub:
	language string
	script   string
	region   string
}

enum Stage {
	init
	language
	script
	region
}

enum StageSymbols {
	empty
	digit
	alpha
	mixed
}

struct Parser {
	input string
mut:
	stage   Stage        = .init
	symbols StageSymbols = .empty
	pos     int
	count   int
pub mut:
	language string
	script   string
	region   string
}

// parse splits a BCP-47 tag into its language, script and region subtags. Variant,
// extension and private-use subtags are rejected as unsupported.
pub fn parse(input string) !Subtags {
	mut parser := Parser{ input: input }
	parser.parse()!
	return Subtags{
		language: parser.language
		script:   parser.script
		region:   parser.region
	}
}

// parse scans the input and fills the subtag fields. Errors carry the byte offset of
// the offending position; the fields are only complete after a successful call.
pub fn (mut p Parser) parse() ! {
	for p.pos < p.input.len {
		current := p.input[p.pos]

		match current {
			`-` {
				p.flush_subtag()!
				p.pos++
				continue
			}
			`a`...`z`, `A`...`Z` {
				p.accumulate(.alpha)
			}
			`0`...`9` {
				p.accumulate(.digit)
			}
			else { p.set_error('invalid character `${current}`')! }
		}

		p.pos++
		p.count++
	}

	if p.count == 0 {
		p.set_error('empty tag or trailing delimiter')!
	}

	if p.count > 0 {
		p.flush_subtag()!
	}
}

fn (mut p Parser) flush_subtag() ! {
	match p.stage {
		.init {
			match p.symbols {
				.alpha {
					match p.count {
						2, 3 { p.set_language() }
						else { p.set_error('invalid language')! }
					}
				}
				else { p.set_error('invalid language')! }
			}
		}
		.language {
			match p.symbols {
				.alpha {
					match p.count {
						4 { p.set_script() }
						2 { p.set_region() }
						else { p.set_error('invalid script or region')! }
					}
				}
				.digit {
					match p.count {
						3 { p.set_region() }
						else { p.set_error('invalid region')! }
					}
				}
				else { p.set_error('invalid script or region')! }
			}
		}
		.script {
			match p.symbols {
				.alpha {
					match p.count {
						2 { p.set_region() }
						else { p.set_error('invalid region')! }
					}
				}
				.digit {
					match p.count {
						3 { p.set_region() }
						else { p.set_error('invalid region')! }
					}
				}
				else { p.set_error('invalid region')! }
			}
		}
		.region {
			p.set_error('unsupported subtag')!
		}
	}
}

fn (mut p Parser) set_error(desc string) ! {
	return error('${desc}: ${p.pos}')
}

fn (p &Parser) part() string {
	return p.input[(p.pos - p.count)..p.pos]
}

fn (mut p Parser) set_language() {
	p.language = p.part()
	p.stage = .language
	p.symbols = .empty
	p.count = 0
}

fn (mut p Parser) set_script() {
	p.script = p.part()
	p.stage = .script
	p.symbols = .empty
	p.count = 0
}

fn (mut p Parser) set_region() {
	p.region = p.part()
	p.stage = .region
	p.symbols = .empty
	p.count = 0
}

@[inline]
fn (mut p Parser) accumulate(kind StageSymbols) {
	if p.symbols == .empty {
		p.symbols = kind
	} else if p.symbols != kind {
		p.symbols = .mixed
	}
}
