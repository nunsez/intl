module version

import intl.cldr.en

fn test_version_matches_the_generated_data() {
	assert cldr_version == en.cldr_version, 'cldr/version must match cldr/en/version.v: update both together'
}
