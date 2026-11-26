module sub

import intl

fn helper(l &intl.Localizer) {
	_ = l.tr('nested', {})
}
