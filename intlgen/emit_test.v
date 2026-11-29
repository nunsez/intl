module intlgen

fn test_identifier_tag_sanitizes_hyphens() {
	assert identifier_tag('en') == 'en', 'identifier_tag(en)'
	assert identifier_tag('pt-PT') == 'pt_pt', 'identifier_tag(pt-PT)'
	assert identifier_tag('zh-Hant-TW') == 'zh_hant_tw', 'identifier_tag(zh-Hant-TW)'
}

fn test_render_plural_function_uses_a_valid_identifier() {
	lines := render_plural_function(LocaleRules{
		tag: 'pt-PT'
	})
	text := lines.join('\n')
	assert text.contains('fn plural_pt_pt('), 'expected plural_pt_pt, got "${text}"'
	assert !text.contains('plural_pt-PT'), 'unexpected hyphenated identifier in "${text}"'
}
