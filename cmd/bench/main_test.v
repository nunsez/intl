module main

import os
import intl.cldr

fn test_default_settings() {
	s := settings_from_args([]) or {
		assert false, 'settings_from_args: ${err.msg()}'
		return
	}
	assert s.light == 200_000
	assert s.medium == 20_000
	assert s.heavy == 1_000
	assert s.repeats == 5
	assert !s.profile
	assert !s.help
	assert s.describe().contains('5 runs')
}

fn test_profile_settings_run_one_pass() {
	s := settings_from_args(['--profile']) or {
		assert false, 'settings_from_args: ${err.msg()}'
		return
	}
	assert s.profile
	assert s.iters(.light) == 1
	assert s.iters(.medium) == 1
	assert s.iters(.heavy) == 1
	assert s.repeats == 1
	assert s.describe().contains('profile mode')
}

fn test_help_flag() {
	s := settings_from_args(['--help']) or {
		assert false, 'settings_from_args: ${err.msg()}'
		return
	}
	assert s.help
}

fn test_unknown_argument_is_an_error() {
	settings_from_args(['--nope']) or {
		assert err.msg().contains('unknown argument')
		return
	}
	assert false, 'expected an error'
}

fn test_median_odd_count() {
	assert median([3.0, 1.0, 2.0]) == 2.0
}

fn test_median_even_count() {
	assert median([4.0, 1.0, 3.0, 2.0]) == 2.5
}

fn test_median_of_nothing_is_zero() {
	assert median([]f64{}) == 0
}

fn test_ns_per_op() {
	assert ns_per_op(2, 4) == 500.0
	assert ns_per_op(5, 0) == 0
	assert ns_per_op(5, -1) == 0
}

fn identity(x int) int {
	return x
}

fn test_run_visits_every_item() {
	assert run[int](identity, [1, 2, 3], 2) == 12
	assert run[int](identity, [1, 2, 3], 0) == 0
}

fn test_fixture_tree_is_where_the_benchmark_expects_it() {
	assert os.is_dir(fixture_dir), 'fixture_dir "${fixture_dir}" is not a directory'
	for path in ['en.ftl', 'ru/main.ftl', 'ru/extra.ftl', 'ru-RU/main.ftl'] {
		full := os.join_path(fixture_dir, path)
		assert os.is_file(full), 'fixture "${full}" is missing'
	}
}

fn test_load_env_and_sanity() {
	env := load_env() or {
		assert false, 'load_env: ${err.msg()}'
		return
	}
	check_sanity(env) or {
		assert false, 'check_sanity: ${err.msg()}'
		return
	}
	assert env.format.len == 2
	assert env.cardinal.len == 2
	assert env.ordinal.len == 2
}

fn test_workloads_read_the_loaded_fixture() {
	env := load_env() or {
		assert false, 'load_env: ${err.msg()}'
		return
	}
	assert load_bundle(env.load_input) == 3
	assert load_bundle(env.load_all_input) == cldr.tags().len
	assert load_bundle(env.load_many_input) == 1
	assert render_term(env) > 0
	assert render_select(env) > 0
	assert render_plural(env) > 0
	assert render_attr(env) > 0
	assert render_missing(env) > 0
	assert render_missing_opt(env) > 0
	assert render_has(env) == 1
	assert new_localizer(env) > 0
	assert new_localizer_default(env) > 0
	for input in env.format {
		assert format_number(input) > 0
		assert format_number_scaled(input) > 0
		assert format_currency(input) > 0
		assert format_percent(input) > 0
		assert format_compact(input) > 0
		assert format_date(input) > 0
		assert format_datetime(input) > 0
		assert format_relative(input) > 0
		assert format_list(input) > 0
		assert format_ordinal(input) > 0
		assert format_spellout(input) > 0
	}
	assert env.cardinal[0].rule(env.cardinal[0].n, .cardinal) == .other
	assert env.cardinal[1].rule(env.cardinal[1].n, .cardinal) == .many
}

fn test_data_for_rejects_a_missing_tag() {
	data_for([], 'xx') or {
		assert err.msg().contains('"xx"')
		return
	}
	assert false, 'expected an error'
}

fn test_large_catalog_files_shape() {
	files := large_catalog_files()
	assert files.len == 1
	text := files['en.ftl'] or {
		assert false, 'en.ftl is missing'
		return
	}
	assert text.starts_with('wide = {msg-0} ')
	assert text.contains('\nlong = {msg-0} ')
	assert text.contains('\nmsg-0 = Message 0\n')
	last := 'msg-${large_catalog_size - 1} = Message ${large_catalog_size - 1}\n'
	assert text.ends_with(last)
}

fn test_all_locales_files_shape() {
	files := all_locales_files()
	assert files.len == cldr.tags().len
	for tag in cldr.tags() {
		assert files['${tag}.ftl'].contains('hello = Hello')
	}
}

fn test_many_files_shape() {
	files := many_files()
	assert files.len == many_files_count
	first := files['en/part0.ftl'] or {
		assert false, 'en/part0.ftl is missing'
		return
	}
	assert first.starts_with('shared = Shared text\n')
	assert first.contains('msg-0-0 = Message 0 0 {shared}\n')
	last := files['en/part${many_files_count - 1}.ftl'] or {
		assert false, 'the last file is missing'
		return
	}
	assert last.contains('msg-${many_files_count - 1}-${many_files_entries - 1} = Message')
}

fn test_long_message_has_every_chunk() {
	text := long_message()
	assert text.starts_with('long = {msg-0} ')
	assert text.count(long_message_chunk) == long_message_chunks
	assert text.count('{msg-0}') == long_message_chunks
}

fn test_large_catalog_loads_and_renders() {
	env := load_env() or {
		assert false, 'load_env: ${err.msg()}'
		return
	}
	large := load_large_env(env.load_input.data) or {
		assert false, 'load_large_env: ${err.msg()}'
		return
	}
	check_large_sanity(large) or {
		assert false, 'check_large_sanity: ${err.msg()}'
		return
	}
}

fn test_large_catalog_budget_accepts_an_indexed_lookup() {
	ratio := check_large_catalog_budget(100.0, 150.0) or {
		assert false, 'unexpected error: ${err.msg()}'
		return
	}
	assert ratio == 1.5
}

fn test_large_catalog_budget_rejects_a_linear_lookup() {
	check_large_catalog_budget(100.0, 500.0) or {
		assert err.msg().contains('budget')
		return
	}
	assert false, 'expected a budget error'
}

fn test_large_catalog_budget_without_a_baseline() {
	ratio := check_large_catalog_budget(0, 10.0) or {
		assert false, 'unexpected error: ${err.msg()}'
		return
	}
	assert ratio == 0
}

fn test_negotiate_input_shape() {
	input := negotiate_input()
	assert input.available.len == negotiate_tags_count
	assert input.available[0] == 'en-032'
	assert input.available[negotiate_tags_count - negotiate_ranges_count] == 'en-001'
	assert input.available[negotiate_tags_count - 1] == 'en'
	entries := input.header.split(',')
	assert entries.len == negotiate_ranges_count
	assert entries[0].trim_space() == 'en-001;q=0.9'
	assert entries[negotiate_ranges_count - 1].trim_space() == '*;q=0.1'
}

fn test_negotiate_workload_ranks_every_tag() {
	input := negotiate_input()
	assert negotiate_rank(input) == input.available.len
}
