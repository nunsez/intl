module main

import intl.intlcli
import os

fn main() {
	exit(intlcli.run(os.args))
}
