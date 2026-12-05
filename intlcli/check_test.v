module intlcli

import cldr
import intl
import json2
import os
import parser
import intl.internal.testfix

// ru_locale_data is the Russian rule the check tests need: the generated data
// ships only en, so a hand-written rule keeps the category warnings covered.
fn ru_locale_data() intl.LocaleData {
	return intl.LocaleData{
		tag:               'ru'
		plural_rule:       testfix.plural_ru
		plural_categories: [.one, .few, .many, .other]
	}
}

// es_locale_data is the Spanish shape: "many" is only reachable at 10^6.
fn es_locale_data() intl.LocaleData {
	return intl.LocaleData{
		tag:               'es'
		plural_rule:       testfix.plural_es
		plural_categories: [.one, .many, .other]
	}
}

// many_locale_data is the es/fr/pt shape under another tag: `many` is only
// reachable at 10^6, so a hand-written rule keeps the magnitude test covered.
fn many_locale_data(tag string) intl.LocaleData {
	return intl.LocaleData{
		tag:               tag
		plural_rule:       testfix.plural_es
		plural_categories: [.one, .many, .other]
	}
}

// check_fixture returns the path of one `testdata/` tree.
fn check_fixture(name string) string {
	return os.join_path(@DIR, 'testdata', name)
}

fn test_check_valid_tree_has_no_findings() {
	root := check_fixture('valid')
	report := check_dir(root, locale_data: [cldr.en(), ru_locale_data()])!
	assert report.files == 2, 'valid: expected 2 files, got ${report.files}'
	assert report.findings.len == 0, 'valid: expected no findings, got ${report.findings}'
	assert report.exit_code() == 0, 'valid: expected exit code 0, got ${report.exit_code()}'
}

fn test_check_warns_when_a_locale_has_no_data() {
	root := check_fixture('valid')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.error_count() == 0, 'no data: expected no errors, got ${report.findings}'
	warnings := report.findings.filter(it.severity == .warning)
	assert warnings.len == 1, 'no data: expected one warning, got ${report.findings}'
	assert warnings[0].file == os.join_path(root, 'ru.ftl'), 'no data: expected ru.ftl, got "${warnings[0].file}"'
	assert warnings[0].message == 'locale "ru" has no data: plural categories are not checked', 'no data: got "${warnings[0].message}"'
}

fn test_check_compares_placeables_across_locales() {
	root := check_fixture('placeables')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 3, 'placeables: expected 3 findings, got ${report.findings}'
	messages := report.findings.map(it.message)
	assert 'message "greeting" in "ru" does not use variable "$name" of "en"' in messages, 'placeables: got ${messages}'
	assert 'message "checkout" in "ru" does not use variable "$total" of "en"' in messages, 'placeables: got ${messages}'
	assert 'message "checkout" in "ru" has attribute ".extra" not in "en"' in messages, 'placeables: got ${messages}'
	assert report.error_count() == 3, 'placeables: expected 3 errors, got ${report.error_count()}'
	assert report.exit_code() == 1, 'placeables: expected exit code 1, got ${report.exit_code()}'
	for finding in report.findings {
		assert finding.file == os.join_path(root, 'ru.ftl'), 'placeables: expected ru.ftl, got "${finding.file}"'
	}
}

fn test_check_placeables_uses_the_configured_reference() {
	root := check_fixture('placeables')
	report := check_dir(root, locale_data: [cldr.en()], default_locale: 'ru')!
	assert report.findings.len == 3, 'placeables reference: expected 3 findings, got ${report.findings}'
	messages := report.findings.map(it.message)
	assert 'message "greeting" in "en" uses variable "$name" not in "ru"' in messages, 'placeables reference: got ${messages}'
	assert 'message "checkout" in "en" uses variable "$total" not in "ru"' in messages, 'placeables reference: got ${messages}'
	assert 'message "checkout" in "en" is missing attribute ".extra" of "ru"' in messages, 'placeables reference: got ${messages}'
}

fn test_check_placeables_rejects_an_unloaded_reference() {
	report := check_dir(check_fixture('placeables'),
		locale_data:    [cldr.en()]
		default_locale: 'de'
	)!
	assert report.findings.len == 1, 'placeables reference: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message == 'default locale "de" is not loaded', 'placeables reference: got "${report.findings[0].message}"'
	assert report.error_count() == 1, 'placeables reference: expected 1 error, got ${report.error_count()}'
}

// A locale that lacks a top-level entry of the reference, or carries one the
// reference does not know, gets a warning in both directions: the fallback chain
// renders a missing entry as a whole message, so a partially translated locale
// must not fail the gate, and an entry the reference does not define is dead
// data. A missing reference target inside an existing message is an error, see
// test_check_reports_a_missing_reference_target.
fn test_check_reports_untranslated_and_stale_entries() {
	root := check_fixture('coverage')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 3, 'coverage: expected 3 findings, got ${report.findings}'
	en := os.join_path(root, 'en.ftl')
	ru := os.join_path(root, 'ru.ftl')
	unused := report.findings[0]
	assert unused.severity == .warning, 'coverage unused: expected a warning, got ${unused.severity}'
	assert unused.file == en, 'coverage unused: expected en.ftl, got "${unused.file}"'
	assert unused.line == 2, 'coverage unused: expected line 2, got ${unused.line}'
	assert unused.message == 'message "unused" of "en" is not translated in "ru"', 'coverage unused: got "${unused.message}"'
	extra := report.findings[1]
	assert extra.file == ru, 'coverage extra: expected ru.ftl, got "${extra.file}"'
	assert extra.line == 2, 'coverage extra: expected line 2, got ${extra.line}'
	assert extra.message == 'message "extra" in "ru" is not defined in "en"', 'coverage extra: got "${extra.message}"'
	term := report.findings[2]
	assert term.file == en, 'coverage term: expected en.ftl, got "${term.file}"'
	assert term.line == 3, 'coverage term: expected line 3, got ${term.line}'
	assert term.message == 'term "-brand" of "en" is not translated in "ru"', 'coverage term: got "${term.message}"'
	assert report.error_count() == 0, 'coverage: expected no errors, got ${report.findings}'
	assert report.exit_code() == 0, 'coverage: expected exit code 0, got ${report.exit_code()}'
}

// The reference decides the direction: with ru as the reference, en is the
// translated side and its entries are the stale ones.
// A semantic select is a set of cases the message promises, so a locale that
// drops or invents one no longer renders what the reference promised. The plural
// select in the same file is not compared: its variants follow the locale's
// categories, which the plural check covers.
fn test_check_compares_select_variants() {
	root := check_fixture('selects')
	report := check_dir(root, locale_data: [cldr.en(), ru_locale_data()])!
	assert report.findings.len == 3, 'selects: expected 3 findings, got ${report.findings}'
	missing := report.findings[0]
	assert missing.line == 8, 'selects: expected status on line 8, got ${missing.line}'
	assert missing.message == 'message "status" in "ru" is missing select variant "[closed]" of "$state" in "en"', 'selects: got "${missing.message}"'
	extra := report.findings[1]
	assert extra.line == 13, 'selects: expected mood on line 13, got ${extra.line}'
	assert extra.message == 'message "mood" in "ru" has select variant "[sad]" of "$mood" not in "en"', 'selects: got "${extra.message}"'
	dropped := report.findings[2]
	assert dropped.line == 19, 'selects: expected place on line 19, got ${dropped.line}'
	assert dropped.message == 'message "place" in "ru" does not select on "$place" of "en"', 'selects: got "${dropped.message}"'
	assert report.exit_code() == 1, 'selects: expected exit code 1, got ${report.exit_code()}'
}

// A numeric select is an exact match, not a plural-category select: a locale
// may legitimately drop `[1]`, and the plural check must not require `one`.
fn test_check_compares_numeric_select_variants() {
	root := temp_check_dir('numeric_selects')!
	defer {
		os.rmdir_all(root) or {}
	}
	os.write_file(os.join_path(root, 'en.ftl'), 'items = { $n ->\n    [0] none\n    [1] one\n   *[other] many\n}')!
	os.write_file(os.join_path(root, 'ru.ftl'), 'items = { $n ->\n    [0] none\n   *[other] many\n}')!
	report := check_dir(root, locale_data: [cldr.en(), ru_locale_data()])!
	assert report.findings.len == 1, 'numeric selects: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.message == 'message "items" in "ru" is missing select variant "[1]" of "$n" in "en"', 'numeric selects: got "${finding.message}"'
}

// A numeric select covers its categories by exact value, so the plural check
// must not warn about a category that the reference does not declare.
fn test_check_does_not_warn_about_numeric_select_categories() {
	root := temp_check_dir('numeric_categories')!
	defer {
		os.rmdir_all(root) or {}
	}
	os.write_file(os.join_path(root, 'en.ftl'), 'items = { $n ->\n    [0] none\n    [1] one\n   *[other] many\n}')!
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 0, 'numeric categories: expected no findings, got ${report.findings}'
	assert report.exit_code() == 0, 'numeric categories: expected exit code 0, got ${report.exit_code()}'
}

// A mixed select still has to cover the categories it names: the numeric exact
// keys do not replace the category variants.
fn test_check_warns_about_mixed_numeric_select_categories() {
	root := temp_check_dir('mixed_categories')!
	defer {
		os.rmdir_all(root) or {}
	}
	os.write_file(os.join_path(root, 'ru.ftl'), 'items = { $n ->\n    [0] none\n    [one] one\n   *[other] many\n}')!
	report := check_dir(root, locale_data: [ru_locale_data()])!
	assert report.findings.len == 1, 'mixed categories: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.message == 'message "items" is missing plural categories for "ru": few, many', 'mixed categories: got "${finding.message}"'
}

// A dropped function call loses the formatting the reference promised; an added
// one needs no new input from the caller, so it is allowed.
fn test_check_compares_function_calls() {
	root := check_fixture('functions')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 1, 'functions: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.line == 1, 'functions: expected total on line 1, got ${finding.line}'
	assert finding.severity == .error, 'functions: expected an error, got ${finding.severity}'
	assert finding.message == 'message "total" in "ru" does not call NUMBER() of "en"', 'functions: got "${finding.message}"'
}

// Stats count messages and terms together, and translated is derived from total
// and missing rather than stored, so it cannot disagree with them.
fn test_check_reports_translation_stats() {
	root := check_fixture('coverage')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.stats.len == 1, 'stats: expected 1 locale, got ${report.stats}'
	stats := report.stats[0]
	assert stats.locale == 'ru', 'stats: expected ru, got "${stats.locale}"'
	assert stats.total == 3, 'stats: expected 3 entries in the reference, got ${stats.total}'
	assert stats.missing == 2, 'stats: expected 2 missing, got ${stats.missing}'
	assert stats.stale == 1, 'stats: expected 1 stale, got ${stats.stale}'
	assert stats.translated() == 1, 'stats: expected 1 translated, got ${stats.translated()}'
}

// A single locale has no reference to compare with, so there is no coverage to
// report and no stats entry to read.
fn test_check_has_no_stats_without_a_reference() {
	report := check_dir(check_fixture('static'), locale_data: [cldr.en()])!
	assert report.stats.len == 0, 'stats: expected no locales, got ${report.stats}'
}

fn test_check_coverage_uses_the_configured_reference() {
	root := check_fixture('coverage')
	report := check_dir(root, locale_data: [cldr.en()], default_locale: 'ru')!
	assert report.findings.len == 3, 'coverage reference: expected 3 findings, got ${report.findings}'
	messages := report.findings.map(it.message)
	assert 'message "extra" of "ru" is not translated in "en"' in messages, 'coverage reference: got ${messages}'
	assert 'message "unused" in "en" is not defined in "ru"' in messages, 'coverage reference: got ${messages}'
	assert 'term "-brand" in "en" is not defined in "ru"' in messages, 'coverage reference: got ${messages}'
}

fn test_check_does_not_warn_without_a_plural_select() {
	root := check_fixture('static')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 0, 'static: expected no findings, got ${report.findings}'
}

fn test_check_reports_a_missing_reference_target() {
	base := temp_check_dir('missing_reference')!
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(base, 'en.ftl'), 'shared = Shared\ngreeting = Hi { shared }\n')!
	os.write_file(os.join_path(base, 'de.ftl'), 'greeting = Hallo { shared }\n')!
	report := check_dir(base, locale_data: [cldr.en()])!
	errors := report.findings.filter(it.severity == .error)
	assert errors.len == 1, 'missing reference: expected 1 error, got ${report.findings}'
	finding := errors[0]
	assert finding.file == os.join_path(base, 'de.ftl'), 'missing reference: expected de.ftl, got "${finding.file}"'
	assert finding.line == 1, 'missing reference: expected line 1, got ${finding.line}'
	assert finding.code == .structure, 'missing reference: expected code structure, got ${finding.code}'
	assert finding.message == 'message "greeting" in "de" references "shared", which is not defined in "de"', 'missing reference: got "${finding.message}"'
	assert report.exit_code() == 1, 'missing reference: expected exit code 1, got ${report.exit_code()}'
}

fn test_check_reports_a_missing_reference_in_the_reference_locale() {
	base := temp_check_dir('missing_reference_en')!
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(base, 'en.ftl'), 'greeting = Hi { shared }\n')!
	report := check_dir(base, locale_data: [cldr.en()])!
	errors := report.findings.filter(it.severity == .error)
	assert errors.len == 1, 'missing reference in reference locale: expected 1 error, got ${report.findings}'
	assert errors[0].message == 'message "greeting" in "en" references "shared", which is not defined in "en"', 'missing reference in reference locale: got "${errors[0].message}"'
	assert report.exit_code() == 1, 'missing reference in reference locale: expected exit code 1, got ${report.exit_code()}'
}

fn test_check_reports_a_missing_reference_from_a_term() {
	base := temp_check_dir('missing_term_reference')!
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(base, 'en.ftl'), '-brand = Brand\n')!
	os.write_file(os.join_path(base, 'de.ftl'), '-brand = { name }\n')!
	report := check_dir(base, locale_data: [cldr.en()])!
	errors := report.findings.filter(it.severity == .error)
	assert errors.len == 1, 'missing term reference: expected 1 error, got ${report.findings}'
	assert errors[0].message == 'term "-brand" in "de" references "name", which is not defined in "de"', 'missing term reference: got "${errors[0].message}"'
	assert report.exit_code() == 1, 'missing term reference: expected exit code 1, got ${report.exit_code()}'
}

fn test_check_reports_syntax_errors() {
	root := check_fixture('syntax')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.error_count() == 1, 'syntax: expected 1 error, got ${report.findings}'
	finding := report.findings[0]
	assert finding.file == os.join_path(root, 'en.ftl'), 'syntax: expected en.ftl, got "${finding.file}"'
	assert finding.line == 4, 'syntax: expected line 4, got ${finding.line}'
	assert finding.column == 1, 'syntax: expected column 1, got ${finding.column}'
	assert finding.message == 'a select needs a default variant', 'syntax: expected the default-variant error, got "${finding.message}"'
	assert report.exit_code() == 1, 'syntax: expected exit code 1, got ${report.exit_code()}'
}

fn test_check_reports_duplicates() {
	root := check_fixture('duplicates')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 4, 'duplicates: expected 4 findings, got ${report.findings}'
	en := os.join_path(root, 'en', 'a.ftl')
	extra := os.join_path(root, 'en', 'b.ftl')
	attribute := report.findings[0]
	assert attribute.file == en, 'duplicates attribute: expected a.ftl, got "${attribute.file}"'
	assert attribute.message == 'duplicate attribute ".title" on message "greeting"', 'duplicates attribute: expected the title duplicate, got "${attribute.message}"'
	message := report.findings[1]
	assert message.file == extra, 'duplicates message: expected b.ftl, got "${message.file}"'
	assert message.line == 1, 'duplicates message: expected line 1, got ${message.line}'
	assert message.message == 'duplicate message id "greeting" (first defined in ${en}:1)', 'duplicates message: got "${message.message}"'
	repeated := report.findings[2]
	assert repeated.line == 3, 'duplicates repeated: expected line 3, got ${repeated.line}'
	assert repeated.message == 'duplicate message id "greeting" (first defined in ${en}:1)', 'duplicates repeated: got "${repeated.message}"'
	term := report.findings[3]
	assert term.line == 2, 'duplicates term: expected line 2, got ${term.line}'
	assert term.message == 'duplicate term id "-brand" (first defined in ${en}:4)', 'duplicates term: got "${term.message}"'
	assert report.exit_code() == 1, 'duplicates: expected exit code 1, got ${report.exit_code()}'
}

fn test_check_warns_about_missing_plural_categories() {
	root := check_fixture('categories')
	report := check_dir(root, locale_data: [cldr.en(), ru_locale_data()])!
	assert report.findings.len == 1, 'categories: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.severity == .warning, 'categories: expected a warning, got ${finding.severity}'
	assert finding.file == os.join_path(root, 'ru.ftl'), 'categories: expected ru.ftl, got "${finding.file}"'
	assert finding.line == 1, 'categories: expected line 1, got ${finding.line}'
	assert finding.message == 'message "items" is missing plural categories for "ru": few, many', 'categories: got "${finding.message}"'
	assert report.exit_code() == 0, 'categories: expected exit code 0, got ${report.exit_code()}'
}

// One warning per entry, not per locale: each finding names the message and its
// line, so two incomplete messages produce two distinct, fixable findings.
fn test_check_warns_about_missing_plural_categories_per_message() {
	root := check_fixture('categories_messages')
	report := check_dir(root, locale_data: [cldr.en(), ru_locale_data()])!
	assert report.findings.len == 2, 'categories per message: expected 2 findings, got ${report.findings}'
	items := report.findings[0]
	assert items.line == 1, 'categories per message: expected items on line 1, got ${items.line}'
	assert items.message == 'message "items" is missing plural categories for "ru": few, many', 'categories per message: got "${items.message}"'
	files := report.findings[1]
	assert files.line == 6, 'categories per message: expected files on line 6, got ${files.line}'
	assert files.message == 'message "files" is missing plural categories for "ru": few', 'categories per message: got "${files.message}"'
}

fn test_check_warns_about_million_scale_plural_categories() {
	root := check_fixture('magnitude')
	report := check_dir(root,
		locale_data: [cldr.en(), es_locale_data(), many_locale_data('fr'), many_locale_data('pt')]
	)!
	assert report.findings.len == 1, 'magnitude: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.severity == .warning, 'magnitude: expected a warning, got ${finding.severity}'
	assert finding.file == os.join_path(root, 'es.ftl'), 'magnitude: expected es.ftl, got "${finding.file}"'
	assert finding.message == 'message "items" is missing plural categories for "es": many', 'magnitude: got "${finding.message}"'
	assert report.exit_code() == 0, 'magnitude: expected exit code 0, got ${report.exit_code()}'
}

fn test_produced_categories_include_million_scale_many() {
	for data in [
		intl.LocaleData{
			tag:         'es'
			plural_rule: testfix.plural_es
		},
		intl.LocaleData{
			tag:         'en'
			plural_rule: testfix.plural_en
		},
	] {
		categories := produced_categories(data)
		if data.tag == 'es' {
			assert 'many' in categories, '${data.tag}: expected many, got ${categories}'
		} else {
			assert 'many' !in categories, '${data.tag}: expected no many, got ${categories}'
		}
	}
}

// Every shipped locale carries its categories, and they are exactly what the
// probe finds: a rule that the generator lists but never returns, or a category
// only a number outside the probe reaches, fails here instead of silently
// changing the plural coverage warning.
fn test_generated_plural_categories_match_the_probe() {
	for data in [cldr.en()] {
		assert data.plural_categories.len > 0, '${data.tag}: generated data has no plural_categories'
		assert data.plural_categories.last() == .other, '${data.tag}: plural_categories must end with other, got ${data.plural_categories}'
		generated := data.plural_categories.map(it.str())
		probed := probed_categories(data.plural_rule)
		assert generated == probed, '${data.tag}: generated ${generated}, probed ${probed}'
	}
}

// Hand-written data may leave plural_categories empty; the probe still finds the
// set, so the check does not silently stop warning about missing categories.
fn test_produced_categories_fall_back_to_probing() {
	data := intl.LocaleData{
		tag:         'xx'
		plural_rule: cldr.en().plural_rule
	}
	assert produced_categories(data) == ['one', 'other'], 'expected the probed set, got ${produced_categories(data)}'
}

fn test_check_reports_cycles() {
	root := check_fixture('cycles')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 2, 'cycles: expected 2 findings, got ${report.findings}'
	cross := report.findings[0]
	assert cross.file == os.join_path(root, 'en', 'a.ftl'), 'cycles cross: expected a.ftl, got "${cross.file}"'
	assert cross.message == 'locale "en": reference cycle: a -> b -> a', 'cycles cross: got "${cross.message}"'
	self := report.findings[1]
	assert self.file == os.join_path(root, 'en', 'z.ftl'), 'cycles self: expected z.ftl, got "${self.file}"'
	assert self.message == 'locale "en": reference cycle: self -> self', 'cycles self: got "${self.message}"'
}

// A cycle is reported once, by the merged resource. The per-file parse must not
// drop the cyclic file and turn other references to it into false "not defined"
// errors.
fn test_check_reports_a_cycle_once_without_cascading_missing_references() {
	root := temp_check_dir('cycle_cascade')!
	defer {
		os.rmdir_all(root) or {}
	}
	os.mkdir_all(os.join_path(root, 'en'))!
	os.write_file(os.join_path(root, 'en', 'a.ftl'), 'a = { b }\nb = { a }')!
	os.write_file(os.join_path(root, 'en', 'c.ftl'), 'c = { a }')!
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 1, 'cycle cascade: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message.contains('reference cycle'), 'cycle cascade: got "${report.findings[0].message}"'
}

fn test_check_rejects_an_empty_directory() {
	root := check_fixture('empty')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.files == 0, 'empty: expected 0 files, got ${report.files}'
	assert report.findings.len == 1, 'empty: expected 1 finding, got ${report.findings}'
	assert report.findings[0].message == 'no Fluent files found', 'empty: got "${report.findings[0].message}"'
	assert report.exit_code() == 1, 'empty: expected exit code 1, got ${report.exit_code()}'
}

fn test_check_rejects_an_invalid_locale_tag() {
	root := check_fixture('invalid_tag')
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.findings.len == 1, 'invalid_tag: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.file == os.join_path(root, 'not_a_tag!.ftl'), 'invalid_tag: got "${finding.file}"'
	assert finding.code == .structure, 'invalid_tag: expected code structure, got ${finding.code}'
	assert finding.message.starts_with('invalid locale tag not_a_tag!: '), 'invalid_tag: got "${finding.message}"'
	assert report.exit_code() == 1, 'invalid_tag: expected exit code 1, got ${report.exit_code()}'
}

fn test_finding_str() {
	positioned := Finding{
		file:     'en.ftl'
		line:     2
		column:   3
		severity: .error
		message:  'boom'
	}
	assert positioned.str() == 'en.ftl:2:3: error: boom', 'finding str: got "${positioned.str()}"'
	line_only := Finding{
		file:     'en.ftl'
		line:     2
		severity: .error
		message:  'boom'
	}
	assert line_only.str() == 'en.ftl:2: error: boom', 'finding line str: got "${line_only.str()}"'
	file_only := Finding{
		file:     'en.ftl'
		severity: .warning
		message:  'hm'
	}
	assert file_only.str() == 'en.ftl: warning: hm', 'finding file str: got "${file_only.str()}"'
}

fn test_stats_line() {
	full := LocaleStats{
		locale:  'ru'
		total:   500
		missing: 88
		stale:   3
	}
	assert stats_line(full) == 'ru: 412/500 translated (82%), 88 missing, 3 stale', 'stats line: got "${stats_line(full)}"'
	empty := LocaleStats{
		locale: 'de'
	}
	assert stats_line(empty) == 'de: 0/0 translated (100%), 0 missing, 0 stale', 'stats line empty reference: got "${stats_line(empty)}"'
}

fn test_parse_check_args() {
	parsed := parse_check_args(['locales'])!
	assert parsed.path == 'locales', 'parse_check_args: expected "locales", got "${parsed.path}"'
	assert parsed.default_locale == '', 'parse_check_args: expected no default locale, got "${parsed.default_locale}"'
	with_default := parse_check_args(['--default-locale', 'de', 'locales'])!
	assert with_default.default_locale == 'de', 'parse_check_args: expected de, got "${with_default.default_locale}"'
	parse_check_args([]) or {
		assert err.msg() == 'a locale directory is required', 'parse_check_args: got "${err.msg()}"'
		return
	}
	assert false, 'parse_check_args: expected an error for a missing directory'
}

fn test_check_uses_declared_categories() {
	root := check_fixture('categories')
	report := check_dir(root,
		locale_data:       [cldr.en()]
		plural_categories: {
			'ru': [.one, .few, .many, .other]
		}
	)!
	assert report.findings.len == 1, 'declared categories: expected 1 finding, got ${report.findings}'
	finding := report.findings[0]
	assert finding.severity == .warning, 'declared categories: expected a warning, got ${finding.severity}'
	assert finding.message == 'message "items" is missing plural categories for "ru": few, many', 'declared categories: got "${finding.message}"'
}

// The declared set is the caller's word against the default table: a narrower
// set is checked, not overridden by the ru data that would also be found.
fn test_check_declared_categories_take_precedence_over_data() {
	root := check_fixture('categories')
	report := check_dir(root,
		locale_data:       [cldr.en(), ru_locale_data()]
		plural_categories: {
			'ru': [.one, .other]
		}
	)!
	assert report.findings.len == 0, 'declared precedence: expected no findings, got ${report.findings}'
}

// A declared set is looked up through the fallback chain, so a regional tag uses
// the language entry, exactly like locale_data_for does.
fn test_required_categories_walk_the_fallback_chain() {
	config := CheckConfig{
		plural_categories: {
			'ru': [.one, .few, .many, .other]
		}
	}
	assert required_categories('ru-RU', config) == ['one', 'few', 'many', 'other'], 'declared fallback: got ${required_categories('ru-RU', config)}'
	assert required_categories('ru', config) == ['one', 'few', 'many', 'other'], 'declared exact: got ${required_categories('ru', config)}'
	assert required_categories('de', config) == []string{}, 'declared other locale: got ${required_categories('de', config)}'
}

fn test_parse_check_args_reads_locale_data() {
	parsed := parse_check_args(['--plural-categories', 'ru=one,few,many,other', '--plural-categories',
		'de=one,other', 'locales'])!
	assert parsed.path == 'locales', 'plural categories: expected "locales", got "${parsed.path}"'
	ru := parsed.plural_categories['ru'].map(it.str())
	assert ru == ['one', 'few', 'many', 'other'], 'locale data ru: got ${ru}'
	de := parsed.plural_categories['de'].map(it.str())
	assert de == ['one', 'other'], 'locale data de: got ${de}'
	no_data := parse_check_args(['locales'])!
	assert no_data.plural_categories.len == 0, 'plural categories: expected an empty map, got ${no_data.plural_categories}'
}

// A tag is normalized before it is stored, so the same locale written two ways is
// one entry and the second spelling is the duplicate.
fn test_parse_check_args_normalizes_the_locale_tag() {
	parsed := parse_check_args(['--plural-categories', 'RU=one,other', 'locales'])!
	assert 'ru' in parsed.plural_categories, 'normalized tag: expected ru, got ${parsed.plural_categories}'
	assert 'RU' !in parsed.plural_categories, 'normalized tag: got ${parsed.plural_categories}'
}

fn test_parse_check_args_reads_json() {
	parsed := parse_check_args(['--json', 'locales'])!
	assert parsed.json, 'json: expected the flag to be set'
	assert parsed.path == 'locales', 'json: expected "locales", got "${parsed.path}"'
	plain := parse_check_args(['locales'])!
	assert !plain.json, 'json: expected the flag to be off by default'
}

// The document is the public report shape, so a consumer decodes it back into
// CheckReport without a second schema to keep in sync.
fn test_check_report_json_round_trips() {
	root := check_fixture('coverage')
	report := check_dir(root, locale_data: [cldr.en()])!
	text := check_report_json(report)
	assert text.starts_with('{"files":2,"findings":['), 'json: expected a compact document, got "${text}"'
	decoded := json2.decode[CheckReport](text)!
	assert decoded.files == 2, 'json: expected 2 files, got ${decoded.files}'
	assert decoded.findings.len == 3, 'json: expected 3 findings, got ${decoded.findings}'
	first := decoded.findings[0]
	assert first.file == os.join_path(root, 'en.ftl'), 'json: expected en.ftl, got "${first.file}"'
	assert first.line == 2, 'json: expected line 2, got ${first.line}'
	assert first.column == 0, 'json: expected no column, got ${first.column}'
	assert first.severity == .warning, 'json: expected a warning, got ${first.severity}'
	assert first.code == .coverage, 'json: expected code coverage, got ${first.code}'
	assert first.message == 'message "unused" of "en" is not translated in "ru"', 'json: got "${first.message}"'
	assert decoded.exit_code() == report.exit_code(), 'json: exit code changed by the round trip'
	assert decoded.stats.len == 1, 'json: expected 1 stats entry, got ${decoded.stats}'
	assert decoded.stats[0].locale == 'ru', 'json: expected ru, got "${decoded.stats[0].locale}"'
	assert decoded.stats[0].translated() == 1, 'json: expected 1 translated, got ${decoded.stats[0].translated()}'
}

// BadPluralCategoriesCase is one rejected `--plural-categories` spelling and the error it must
// produce.
struct BadPluralCategoriesCase {
	input    []string
	expected string
}

const bad_plural_categories_cases = [
	BadPluralCategoriesCase{['--plural-categories', 'ru', 'locales'], '--plural-categories expects "tag=one,other", got "ru"'},
	BadPluralCategoriesCase{['--plural-categories', 'ru=', 'locales'], '--plural-categories expects "tag=one,other", got "ru="'},
	BadPluralCategoriesCase{['--plural-categories', '=one,other', 'locales'], '--plural-categories expects "tag=one,other", got "=one,other"'},
	BadPluralCategoriesCase{['--plural-categories', 'ru=one,bad', 'locales'], '--plural-categories: unknown plural category "bad" for "ru": use zero, one, two, few, many, other'},
	BadPluralCategoriesCase{['--plural-categories', 'ru=one,one', 'locales'], '--plural-categories: duplicate plural category "one" for "ru"'},
	BadPluralCategoriesCase{['--plural-categories', 'ru=one,few', 'locales'], '--plural-categories: "ru" must declare the "other" category'},
	BadPluralCategoriesCase{[
		'--plural-categories',
		'ru=one,other',
		'--plural-categories',
		'RU=one,other',
		'locales',
	], '--plural-categories: duplicate locale "ru"'},
]

@[assert_continues]
fn test_parse_check_args_rejects_bad_plural_categories() {
	for case in bad_plural_categories_cases {
		parse_check_args(case.input) or {
			assert err.msg() == case.expected, '${case.input}: expected "${case.expected}", got "${err.msg()}"'
			continue
		}
		assert false, '${case.input}: expected an error, got a parsed command line'
	}
}

fn test_parse_check_args_rejects_a_second_argument() {
	parse_check_args(['locales', 'extra']) or {
		assert err.msg() == 'unexpected argument "extra"', 'parse_check_args: got "${err.msg()}"'
		return
	}
	assert false, 'parse_check_args: expected an error for an extra argument'
}

fn test_run_maps_commands_to_exit_codes() {
	assert run(['intl', 'help']) == 0, 'run help: expected exit code 0'
	assert run(['intl', 'unknown']) == 2, 'run unknown: expected exit code 2'
	assert run(['intl', 'check', check_fixture('valid')]) == 0, 'run check valid: expected exit code 0'
	assert run(['intl', 'check', check_fixture('syntax')]) == 1, 'run check syntax: expected exit code 1'
	assert run(['intl', 'check', '/nonexistent-intl-check-dir']) == 1, 'run check missing dir: expected exit code 1'
	assert run(['intl', 'check']) == 2, 'run check without arguments: expected exit code 2'
	assert run(['intl']) == 2, 'run without arguments: expected exit code 2'
	// The locale data commands belong to `intlgen`, but the dispatcher owns their
	// exit codes: a usage error is 2, before any file is touched.
	assert run(['intl', 'data-gen']) == 2, 'run data-gen without flags: expected exit code 2'
	assert run(['intl', 'data-fetch', '--locales', 'en']) == 2, 'run data-fetch without a release: expected exit code 2'
}

// temp_check_dir creates a fresh directory for a test that builds its own tree.
fn temp_check_dir(tag string) !string {
	path := os.join_path(os.temp_dir(), 'intl_check_${tag}_${os.getpid()}')
	os.rmdir_all(path) or {}
	os.mkdir_all(path)!
	return path
}

fn test_check_does_not_follow_symlinks() {
	base := temp_check_dir('symlinks')!
	defer {
		os.rmdir_all(base) or {}
	}
	root := os.join_path(base, 'locales')
	outside := os.join_path(base, 'outside')
	os.mkdir_all(root)!
	os.mkdir_all(os.join_path(outside, 'ru'))!
	os.write_file(os.join_path(root, 'en.ftl'), 'e = E')!
	os.write_file(os.join_path(root, '.hidden.ftl'), 'broken = {')!
	os.write_file(os.join_path(outside, 'linked.ftl'), 'leak = Leak')!
	os.write_file(os.join_path(outside, 'ru', 'a.ftl'), 'a = A')!
	os.mkdir_all(os.join_path(root, '.hidden'))!
	os.write_file(os.join_path(root, '.hidden', 'x.ftl'), 'broken = {')!
	os.symlink(os.join_path(outside, 'linked.ftl'), os.join_path(root, 'linked.ftl')) or {
		assert false, 'symlink file: ${err.msg()}'
		return
	}
	os.symlink(os.join_path(outside, 'ru'), os.join_path(root, 'ru')) or {
		assert false, 'symlink dir: ${err.msg()}'
		return
	}
	os.symlink(root, os.join_path(root, 'loop')) or {
		assert false, 'symlink loop: ${err.msg()}'
		return
	}
	report := check_dir(root, locale_data: [cldr.en()])!
	assert report.files == 1, 'symlinks: expected 1 file, got ${report.files}'
	assert report.findings.len == 0, 'symlinks: expected no findings, got ${report.findings}'
}

fn test_check_dir_returns_classified_errors() {
	check_dir('', CheckConfig{}) or {
		if err is intl.IntlError {
			assert err.kind == .invalid_path, 'empty path: expected invalid_path, got ${err.kind}'
			return
		}
		assert false, 'empty path: expected IntlError, got "${err.msg()}"'
		return
	}
	assert false, 'empty path: expected an error'
}

fn test_check_reports_an_oversized_file_without_reading_it() {
	base := temp_check_dir('oversized')!
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(base, 'en.ftl'), 'x = ' + 'a'.repeat(parser.max_resource_bytes))!
	report := check_dir(base, locale_data: [cldr.en()])!
	assert report.error_count() == 1, 'oversized: expected one error, got ${report.findings}'
	assert report.findings[0].code == .io, 'oversized: expected code io, got ${report.findings[0].code}'
	assert report.findings[0].message.contains('too large'), 'oversized: got "${report.findings[0].message}"'
	assert report.files == 0, 'oversized: expected 0 read files, got ${report.files}'
}
