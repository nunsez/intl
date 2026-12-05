module intl

// OrdinalGender is the grammatical gender of the noun an ordinal agrees with.
pub enum OrdinalGender {
	masculine
	feminine
	neuter
}

// OrdinalOptions selects an ordinal form. Without a gender the call uses the
// locale's `%digits-ordinal` form, which is what a date ordinal needs.
@[params]
pub struct OrdinalOptions {
pub:
	gender ?OrdinalGender
}

// ordinal formats n as an ordinal, such as 1st or 第1: the locale's decimal
// pattern prints the number and the CLDR ordinal affixes surround it. A negative
// n is outside the contract and prints the bare number, as does a locale without
// ordinal data; the suffix otherwise follows the ordinal plural category, which
// reads its operands as f64 and so may pick the wrong category above 2^53. An
// explicit gender picks the gendered affixes, and a locale that has none falls
// back to the default form.
pub fn (l &Localizer) ordinal(n int, opts OrdinalOptions) string {
	return l.formatter().ordinal(n, opts)
}

// ordinal formats n with the ordinal affixes of the formatter's locale.
fn (f &Formatter) ordinal(n int, opts OrdinalOptions) string {
	// The integer path keeps the digits exact above 2^53, where an f64 round
	// trip would print the wrong number.
	digits := f.format_int(i64(n))
	if n < 0 {
		return digits
	}
	data := f.locale_data() or { return digits }
	forms := data.ordinal.forms
	form := if gender := opts.gender {
		forms[gender.str()] or { forms[ordinal_default_form] or { return digits } }
	} else {
		forms[ordinal_default_form] or { return digits }
	}
	mut suffix := form.suffix
	if form.suffixes.len > 0 {
		category := data.plural_rule(num(f64(n)) or { return digits }, .ordinal).str()
		suffix = form.suffixes[category] or { form.suffixes['other'] or { '' } }
	}
	return form.prefix + digits + suffix
}
