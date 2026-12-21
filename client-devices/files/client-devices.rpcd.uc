// SPDX-License-Identifier: MIT
//
// rpcd plugin, installed as /usr/share/rpcd/ucode/client-devices.uc
//
//   ubus call client-devices list
//   ubus call client-devices list '{"all":true}'
//   ubus call client-devices lookup_vendors '{"macs":["aa:bb:cc:dd:ee:ff"]}'
//   ubus call client-devices set_alias '{"mac":"aa:bb:cc:dd:ee:ff","name":"TV"}'

'use strict';

import { collect, start_vendor_lookup, set_alias } from 'clientdevices';

const methods = {
	list: {
		args: { all: true },
		call: function(req) {
			try {
				return collect({ all: req.args.all ?? true });
			}
			catch (e) {
				return { error: `${e}` };
			}
		}
	},

	lookup_vendors: {
		args: { macs: [ 'aa:bb:cc:dd:ee:ff' ] },
		call: function(req) {
			if (type(req.args.macs) != 'array')
				return { error: 'Expecting an array of MAC addresses' };

			try {
				return start_vendor_lookup(req.args.macs);
			}
			catch (e) {
				return { error: `${e}` };
			}
		}
	},

	set_alias: {
		args: { mac: 'aa:bb:cc:dd:ee:ff', name: 'name' },
		call: function(req) {
			try {
				return set_alias(req.args.mac, req.args.name);
			}
			catch (e) {
				return { error: `${e}` };
			}
		}
	}
};

return { 'client-devices': methods };
