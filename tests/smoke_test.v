module tests

// The checks themselves live in api.v: a regular file is the only place where V
// enforces the private-declaration rule, and this file only runs them.

fn test_public_api() {
	check_locale()
	check_negotiate()
	check_number()
	check_number_options()
	check_datetime_options()
	check_value_arguments()
	check_error_type()
	check_duplicate_id_error_kind()
	check_parse_error_type()
	check_config_structs()
	check_localizer()
	check_functions()
	check_loaders_reject_empty_source()
	check_load_dir_rejects_empty_source()
	check_must_embedded()
	check_cldr_data()
	check_locale_data_literal()
	check_compact()
	check_ordinal()
	check_spellout()
	check_intlcli()
	check_intlcli_usage()
	run_intlcli()
}
