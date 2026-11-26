module main

import json2
import os

// vendor_dir is the vendored CLDR JSON, laid out as in the upstream repository.
const vendor_dir = 'vendor/cldr-json'

// CldrPackage is the part of a vendored `package.json` the generator reads.
struct CldrPackage {
	version string
}

// read_cldr_version returns the CLDR data version of the vendored JSON, such
// as `49.0.0`.
fn read_cldr_version(root string) !string {
	path := os.join_path(root, vendor_dir, 'cldr-core', 'package.json')
	text := os.read_file(path) or { return error('cannot read ${path}: ${err}') }
	pkg := json2.decode[CldrPackage](text) or { return error('cannot decode ${path}: ${err}') }
	if !is_data_version(pkg.version) {
		return error('${path}: unexpected CLDR version "${pkg.version}"')
	}
	return pkg.version
}

// is_data_version reports whether `s` looks like a CLDR data version, which is
// three dot-separated numbers, such as `49.0.0`.
fn is_data_version(s string) bool {
	parts := s.split('.')
	if parts.len != 3 {
		return false
	}
	return parts.all(is_digits(it))
}

// is_digits reports whether `s` is one or more ASCII digits.
fn is_digits(s string) bool {
	if s == '' {
		return false
	}
	for i in 0 .. s.len {
		if s[i] < `0` || s[i] > `9` {
			return false
		}
	}
	return true
}
