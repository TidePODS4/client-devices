// SPDX-License-Identifier: MIT
//
// rpcd plugin, installed as /usr/share/rpcd/ucode/client-devices.uc
//
//   ubus call client-devices list
//   ubus call client-devices list '{"all":true}'
//   ubus call client-devices lookup_vendors '{"macs":["aa:bb:cc:dd:ee:ff"]}'
//   ubus call client-devices set_alias '{"mac":"aa:bb:cc:dd:ee:ff","name":"TV"}'
//   ubus call client-devices version
//   ubus call client-devices check_update '{"job":"abc123"}'
//   ubus call client-devices update_status
//   ubus call client-devices apply_update '{"job":"abc123"}'

'use strict';

import { collect, start_vendor_lookup, set_alias, get_version, update_status, start_update } from 'clientdevices';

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
	},

	version: {
		call: function(req) {
			return { version: get_version() };
		}
	},

	check_update: {
		args: { job: '' },
		call: function(req) {
			try {
				return start_update('check', req.args.job);
			}
			catch (e) {
				return { error: `${e}` };
			}
		}
	},

	update_status: {
		call: function(req) {
			try {
				return update_status();
			}
			catch (e) {
				return { error: `${e}` };
			}
		}
	},

	apply_update: {
		args: { job: '' },
		call: function(req) {
			try {
				return start_update('apply', req.args.job);
			}
			catch (e) {
				return { error: `${e}` };
			}
		}
	}
};

return { 'client-devices': methods };
