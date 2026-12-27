// SPDX-License-Identifier: MIT
//
// client-devices: collect every client known to the router, whatever the
// connection type (wired, Wi-Fi, DHCP or static).
//
// Installed as /usr/share/ucode/clientdevices.uc and shared by the rpcd
// plugin (ubus object "client-devices") and the list-clients CLI.
//
// NOTE: this module is also loaded inside rpcd. rpcd is single threaded, so
// it must never call ubus objects served by rpcd itself (iwinfo, file, uci,
// luci-rpc ...), otherwise the call would dead-lock until it times out.
// Wireless data is therefore read through nl80211/hostapd and netifd.

'use strict';

import { readfile, popen, open, access, mkdir, unlink, stat } from 'fs';
import { cursor } from 'uci';
import { connect } from 'ubus';

let rtnl = null, nl80211 = null;
try { rtnl = require('rtnl'); } catch (e) { rtnl = null; }
try { nl80211 = require('nl80211'); } catch (e) { nl80211 = null; }

const CONFIG = 'client-devices';
const DEFAULT_CACHE = '/etc/client-devices/vendors.db';
const LEGACY_CACHE = '/etc/mac-vendors.db';
const LOOKUP_LOCK = '/var/run/client-devices-lookup.lock';

const STATE_RANK = {
	REACHABLE: 7, DELAY: 6, PROBE: 5, STALE: 4, PERMANENT: 3,
	INCOMPLETE: 2, FAILED: 1, NONE: 0
};

/* ---------------------------------------------------------------- helpers */

function nud_name(state) {
	state = state ?? 0;
	if (state & 0x02) return 'REACHABLE';
	if (state & 0x08) return 'DELAY';
	if (state & 0x10) return 'PROBE';
	if (state & 0x04) return 'STALE';
	if (state & 0x80) return 'PERMANENT';
	if (state & 0x20) return 'FAILED';
	if (state & 0x01) return 'INCOMPLETE';
	if (state & 0x40) return 'NOARP';
	return 'NONE';
}

function norm_mac(s) {
	if (type(s) != 'string')
		return null;

	const h = lc(replace(s, /[^0-9a-fA-F]/g, ''));

	if (length(h) != 12)
		return null;

	const m = match(h, /^(..)(..)(..)(..)(..)(..)$/);
	const r = join(':', [ m[1], m[2], m[3], m[4], m[5], m[6] ]);

	return (r == '00:00:00:00:00:00' || r == 'ff:ff:ff:ff:ff:ff') ? null : r;
}

// "aa:bb:cc:dd:ee:ff", "AABBCC", "aa-bb-cc" ... -> "AA:BB:CC"
function to_oui(s) {
	if (type(s) != 'string')
		return null;

	const h = uc(replace(s, /[^0-9a-fA-F]/g, ''));

	if (length(h) < 6)
		return null;

	return sprintf('%s:%s:%s', substr(h, 0, 2), substr(h, 2, 2), substr(h, 4, 2));
}

// Locally administered bit set -> randomised / private MAC address
function is_random(mac) {
	return mac ? ((hex(substr(mac, 0, 2)) & 0x02) != 0) : false;
}

function is_multicast(mac) {
	return mac ? ((hex(substr(mac, 0, 2)) & 0x01) != 0) : false;
}

function is_ipv4(s) {
	return type(s) == 'string' && match(s, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) != null;
}

function ip4_key(ip) {
	const p = split(ip, '.');
	return int(p[0]) * 16777216 + int(p[1]) * 65536 + int(p[2]) * 256 + int(p[3]);
}

function ip6_rank(ip) {
	if (match(lc(ip), /^fe80:/)) return 2;   // link-local last
	if (match(lc(ip), /^f[cd]/)) return 1;   // ULA
	return 0;                                // global first
}

function push_uniq(arr, v) {
	if (v != null && v !== '' && index(arr, v) < 0)
		push(arr, v);
}

function clean_text(s) {
	if (type(s) != 'string')
		return null;

	s = trim(replace(s, /[[:cntrl:]]/g, ' '));

	return (s == '' || s == '*') ? null : s;
}

function netdev_base(dev) {
	return dev ? replace(dev, /\.[0-9]+$/, '') : dev;
}

function is_bridge(dev) {
	return dev ? access(`/sys/class/net/${dev}/bridge`) : false;
}

function is_wireless_dev(dev) {
	return dev ? (access(`/sys/class/net/${dev}/phy80211`) || access(`/sys/class/net/${dev}/wireless`)) : false;
}

// Extract the MAC address from a DUID-LLT / DUID-LL (Ethernet only)
function duid_mac(duid) {
	if (type(duid) != 'string')
		return null;

	const h = lc(replace(duid, /[^0-9a-fA-F]/g, ''));

	if (length(h) == 28 && substr(h, 0, 8) == '00010001')
		return norm_mac(substr(h, 16, 12));

	if (length(h) == 20 && substr(h, 0, 8) == '00030001')
		return norm_mac(substr(h, 8, 12));

	return null;
}

function band_of(radio) {
	const cfg = radio?.config ?? {};

	if (cfg.band)
		return cfg.band;                       // 2g / 5g / 6g / 60g

	if (cfg.hwmode == '11a')
		return '5g';

	if (cfg.hwmode)
		return '2g';

	const ch = int(cfg.channel);

	return (ch > 0 && ch <= 14) ? '2g' : ((ch > 14) ? '5g' : null);
}

function settings(c) {
	c = c ?? cursor();

	const s = c.get_all(CONFIG, 'settings') ?? {};

	return {
		vendor_lookup: s.vendor_lookup != '0',
		vendor_cache: s.vendor_cache || DEFAULT_CACHE,
		api_key: (type(s.api_key) == 'string' && match(s.api_key, /^[A-Za-z0-9_-]+$/)) ? s.api_key : null
	};
}

/* ------------------------------------------------------------ data sources */

function read_neighbors() {
	const res = [];

	// 1) netlink (ucode-mod-rtnl) - fast, gives IPv4 + IPv6 with states
	if (rtnl) {
		let ok = false;

		for (let fam in [ rtnl.const.AF_INET, rtnl.const.AF_INET6 ]) {
			const r = rtnl.request(rtnl.const.RTM_GETNEIGH, rtnl.const.NLM_F_DUMP, { family: fam });

			if (type(r) != 'array')
				continue;

			ok = true;

			for (let n in r) {
				const st = nud_name(n.state);

				if (!n.dst || !n.dev || n.dev == 'lo' || st == 'NOARP')
					continue;

				push(res, {
					ip: n.dst,
					family: (fam == rtnl.const.AF_INET6) ? 6 : 4,
					dev: n.dev,
					mac: norm_mac(n.lladdr),
					state: st,
					router: ((n.flags ?? 0) & 0x80) != 0
				});
			}
		}

		if (ok)
			return res;
	}

	// 2) `ip neigh` (ip-full / ip-tiny / busybox)
	const p = popen('ip neigh show 2>/dev/null');
	const out = p ? p.read('all') : null;

	p?.close();

	for (let line in split(out ?? '', '\n')) {
		const t = split(trim(line), /[[:space:]]+/);

		if (length(t) < 3)
			continue;

		const e = { ip: t[0], family: (index(t[0], ':') >= 0) ? 6 : 4, dev: null, mac: null, state: 'NONE', router: false };

		for (let i = 1; i < length(t); i++) {
			if (t[i] == 'dev')
				e.dev = t[++i];
			else if (t[i] == 'lladdr')
				e.mac = norm_mac(t[++i]);
			else if (t[i] == 'router')
				e.router = true;
			else if (exists(STATE_RANK, t[i]) || t[i] == 'NOARP')
				e.state = t[i];
		}

		if (e.dev && e.dev != 'lo' && e.state != 'NOARP')
			push(res, e);
	}

	if (length(res))
		return res;

	// 3) /proc/net/arp - IPv4 only, no real state information
	for (let line in split(readfile('/proc/net/arp') ?? '', '\n')) {
		const t = split(trim(line), /[[:space:]]+/);

		if (length(t) < 6 || !is_ipv4(t[0]))
			continue;

		const complete = (hex(t[2]) & 0x02) != 0;

		push(res, {
			ip: t[0], family: 4, dev: t[5],
			mac: complete ? norm_mac(t[3]) : null,
			state: complete ? 'REACHABLE' : 'INCOMPLETE',
			router: false
		});
	}

	return res;
}

// Bridge forwarding database: which bridge port (lan1, phy0-ap0 ...) a MAC was seen on
function read_fdb() {
	const res = {};

	if (!rtnl)
		return res;

	const r = rtnl.request(rtnl.const.RTM_GETNEIGH, rtnl.const.NLM_F_DUMP, { family: rtnl.const.AF_BRIDGE });

	if (type(r) != 'array')
		return res;

	for (let n in r) {
		const mac = norm_mac(n.lladdr);

		if (!mac || !n.dev || is_multicast(mac) || ((n.state ?? 0) & 0x80))
			continue;                          // skip local / permanent / multicast

		if (n.dev == n.master || is_bridge(n.dev))
			continue;                          // entry on the bridge device itself

		if (res[mac]?.master && !n.master)
			continue;                          // prefer software bridge entries

		res[mac] = { port: n.dev, master: n.master, vlan: n.vlan };
	}

	return res;
}

function read_interfaces(u) {
	const map = {}, upstream = {};
	const d = u ? u.call('network.interface', 'dump') : null;

	for (let i in (d?.interface ?? [])) {
		for (let dev in [ i.l3_device, i.device ])
			if (dev && !map[dev])
				map[dev] = i.interface;

		for (let r in (i.route ?? []))
			if ((r.target == '0.0.0.0' || r.target == '::') && int(r.mask) == 0)
				upstream[i.interface] = true;
	}

	return { map, upstream };
}

function read_wireless(u) {
	const aps = {}, clients = {};
	const st = u ? u.call('network.wireless', 'status') : null;

	for (let rname, radio in (st ?? {})) {
		for (let wif in (radio.interfaces ?? [])) {
			const cfg = wif.config ?? {};

			if (!wif.ifname || (cfg.mode && cfg.mode != 'ap'))
				continue;

			aps[wif.ifname] = {
				dev: wif.ifname,
				radio: rname,
				ssid: cfg.ssid,
				band: band_of(radio),
				channel: radio.config?.channel
			};
		}
	}

	// Station statistics straight from the driver
	if (nl80211) {
		for (let dev, ap in aps) {
			const r = nl80211.request(nl80211.const.NL80211_CMD_GET_STATION, nl80211.const.NLM_F_DUMP, { dev: dev });

			for (let s in (type(r) == 'array' ? r : [])) {
				const mac = norm_mac(s.mac);
				const si = s.sta_info ?? {};

				if (!mac)
					continue;

				const rate = (b) => b ? ((b.bitrate32 ?? b.bitrate ?? 0) * 100) : null;   // kbit/s

				clients[mac] = {
					dev: dev, ssid: ap.ssid, band: ap.band, channel: ap.channel,
					signal: si.signal ?? si.signal_avg,
					connected: si.connected_time,
					inactive: si.inactive_time,
					rx_rate: rate(si.rx_bitrate),
					tx_rate: rate(si.tx_bitrate),
					rx_bytes: si.rx_bytes64 ?? si.rx_bytes,
					tx_bytes: si.tx_bytes64 ?? si.tx_bytes
				};
			}
		}
	}

	// Fallback: hostapd ubus objects (separate process, safe to call from rpcd)
	if (!length(keys(clients)) && u) {
		for (let obj in (u.list() ?? [])) {
			const m = match(obj, /^hostapd\.(.+)$/);

			if (!m)
				continue;

			const dev = m[1];
			const ap = aps[dev] ?? { dev: dev };
			const r = u.call(obj, 'get_clients');

			for (let addr, c in (r?.clients ?? {})) {
				const mac = norm_mac(addr);

				if (!mac || c.assoc === false)
					continue;

				clients[mac] = {
					dev: dev, ssid: ap.ssid, band: ap.band, channel: ap.channel,
					signal: c.signal,
					rx_rate: c.rate?.rx,
					tx_rate: c.rate?.tx,
					rx_bytes: c.bytes?.rx,
					tx_bytes: c.bytes?.tx
				};
			}
		}
	}

	return { aps, clients };
}

function lease_entry(leases, mac) {
	if (!leases[mac])
		leases[mac] = { ipv4: [], ipv6: [], hostname: null, expires: null };

	return leases[mac];
}

function read_leases(c, u, now) {
	const leases = {};
	const file = c.get_first('dhcp', 'dnsmasq', 'leasefile') ?? '/tmp/dhcp.leases';

	// dnsmasq: "<expiry> <mac> <ip> <hostname> <client-id>"
	//          "<expiry> <iaid> <ip6> <hostname> <duid>" (DHCPv6)
	for (let line in split(readfile(file) ?? '', '\n')) {
		const t = split(trim(line), /[[:space:]]+/);

		if (length(t) < 4)
			continue;

		const v6 = (index(t[2], ':') >= 0);
		const mac = v6 ? duid_mac(t[4]) : ((index(t[1], ':') > 0) ? norm_mac(t[1]) : null);

		if (!mac)
			continue;

		const e = lease_entry(leases, mac);
		const exp = int(t[0]);

		push_uniq(v6 ? e.ipv6 : e.ipv4, t[2]);
		e.hostname = e.hostname ?? clean_text(t[3]);

		if (!v6)
			e.expires = (exp > 0) ? (exp - now) : -1;    // -1 = infinite
	}

	// odhcpd (DHCPv4 server in recent releases and DHCPv6)
	const v4 = u ? u.call('dhcp', 'ipv4leases') : null;

	for (let dev, d in (v4?.device ?? {})) {
		for (let l in (d.leases ?? [])) {
			const mac = norm_mac(l.mac);

			if (!mac)
				continue;

			const e = lease_entry(leases, mac);

			push_uniq(e.ipv4, l.address);
			e.hostname = e.hostname ?? clean_text(l.hostname);
			e.expires = e.expires ?? ((l.valid != null) ? int(l.valid) : null);
		}
	}

	const v6 = u ? u.call('dhcp', 'ipv6leases') : null;

	for (let dev, d in (v6?.device ?? {})) {
		for (let l in (d.leases ?? [])) {
			const mac = duid_mac(l.duid);

			if (!mac)
				continue;

			const e = lease_entry(leases, mac);

			for (let a in (l['ipv6-addr'] ?? []))
				push_uniq(e.ipv6, a.address);

			e.hostname = e.hostname ?? clean_text(l.hostname);
		}
	}

	return leases;
}

function read_static_hosts(c) {
	const hosts = {};

	c.foreach('dhcp', 'host', (s) => {
		let macs = s.mac;

		if (type(macs) == 'string')
			macs = split(macs, /[[:space:],]+/);

		for (let m in (macs ?? [])) {
			const mac = norm_mac(m);

			if (mac)
				hosts[mac] = { name: clean_text(s.name), ip: is_ipv4(s.ip) ? s.ip : null };
		}
	});

	return hosts;
}

function read_ethers() {
	const ethers = {};

	for (let line in split(readfile('/etc/ethers') ?? '', '\n')) {
		const t = split(trim(replace(line, /#.*$/, '')), /[[:space:]]+/);
		const mac = norm_mac(t[0]);

		if (!mac || !t[1])
			continue;

		ethers[mac] = is_ipv4(t[1]) ? { ip: t[1] } : { name: clean_text(t[1]) };
	}

	return ethers;
}

function read_aliases(c) {
	const aliases = {};

	c.foreach(CONFIG, 'alias', (s) => {
		const mac = norm_mac(s.mac);

		if (mac && clean_text(s.name))
			aliases[mac] = clean_text(s.name);
	});

	return aliases;
}

/* ----------------------------------------------------------- vendor cache */

function load_vendor_cache(path) {
	const map = {};

	for (let f in [ LEGACY_CACHE, path ?? DEFAULT_CACHE ]) {
		for (let line in split(readfile(f) ?? '', '\n')) {
			const m = match(line, /^([0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f])=(.*)$/);

			if (m)
				map[uc(m[1])] = trim(m[2]);
		}
	}

	return map;
}

function cache_append(path, entries) {
	if (!length(keys(entries)))
		return;

	const dir = replace(path, /\/[^\/]*$/, '');

	if (dir != '' && !access(dir))
		mkdir(dir, 0755);

	const f = open(path, 'a');

	if (!f)
		return;

	for (let p, v in entries)
		f.write(`${p}=${v}\n`);

	f.close();
}

// Look a single OUI up online. Returns the vendor, '' when unknown, null on error.
// Only the OUI (first three octets) leaves the router, never the full MAC address.
function fetch_vendor(oui, cfg) {
	let url = 'https://api.maclookup.app/v2/macs/' + replace(oui, /:/g, '');

	if (cfg.api_key)
		url += '?apiKey=' + cfg.api_key;

	const tool = access('/bin/uclient-fetch') ? 'uclient-fetch' : 'wget';
	const p = popen(`${tool} -q -T 4 -O - '${url}' 2>/dev/null`);
	const out = p ? p.read('all') : null;

	p?.close();

	let j = null;

	try { j = json(out ?? ''); } catch (e) { j = null; }

	if (type(j) != 'object')
		return null;

	if (j.found === false)
		return '';

	if (j.success === false)
		return null;

	return clean_text(j.company) ? replace(clean_text(j.company), /=/g, '-') : '';
}

// Resolve vendors for the given MACs/OUIs. Synchronous: never call it from
// rpcd, use start_vendor_lookup() there instead.
function lookup_vendors(list, opts) {
	opts = opts ?? {};

	const cfg = settings();
	const cache = load_vendor_cache(cfg.vendor_cache);
	const todo = [], result = {};
	const max = opts.max ?? 16, budget = opts.budget ?? 10;

	for (let s in (list ?? [])) {
		const oui = to_oui(s);

		if (!oui || is_random(lc(oui)))
			continue;

		if (exists(cache, oui))
			result[oui] = cache[oui];
		else if (index(todo, oui) < 0)
			push(todo, oui);
	}

	if (!cfg.vendor_lookup)
		return { vendors: result, pending: 0, disabled: true };

	const start = time(), found = {};
	let done = 0;

	for (let oui in todo) {
		if (done >= max || (time() - start) >= budget)
			break;

		if (done > 0)
			sleep(550);                        // free API tier: ~2 requests/s

		const v = fetch_vendor(oui, cfg);

		if (v == null)
			break;                             // offline / rate limited: try later

		found[oui] = result[oui] = v;
		done++;
	}

	cache_append(cfg.vendor_cache, found);

	return { vendors: result, pending: length(todo) - done };
}

function lookup_lock(acquire) {
	if (acquire) {
		const f = open(LOOKUP_LOCK, 'w');

		if (f) {
			f.write(`${time()}\n`);
			f.close();
		}
	}
	else {
		unlink(LOOKUP_LOCK);
	}
}

// Non-blocking variant for rpcd: answers from the cache and resolves the
// rest in a detached `list-clients --resolve-vendors` process.
function start_vendor_lookup(list) {
	const cfg = settings();
	const cache = load_vendor_cache(cfg.vendor_cache);
	const todo = [], result = {};

	for (let s in (list ?? [])) {
		const oui = to_oui(s);

		if (!oui || is_random(lc(oui)))
			continue;

		if (exists(cache, oui))
			result[oui] = cache[oui];
		else if (index(todo, oui) < 0)
			push(todo, oui);
	}

	let running = false;

	if (cfg.vendor_lookup && length(todo)) {
		const st = stat(LOOKUP_LOCK);

		if (st && (time() - st.mtime) < 120)
			running = true;                    // a lookup is already in progress
		else {
			const batch = slice(todo, 0, 32);  // OUIs are validated hex, safe for the shell

			lookup_lock(true);

			const p = popen(`/usr/bin/list-clients --resolve-vendors ${join(' ', batch)} </dev/null >/dev/null 2>&1 &`);

			p?.close();
			running = true;
		}
	}

	return { vendors: result, pending: length(todo), running: running, disabled: !cfg.vendor_lookup };
}

/* ------------------------------------------------------------------ alias */

function set_alias(mac, name) {
	mac = norm_mac(mac);

	if (!mac)
		return { error: 'Invalid MAC address' };

	name = (type(name) == 'string') ? trim(replace(name, /[[:cntrl:]]/g, '')) : '';

	if (length(name) > 96)
		return { error: 'Name is too long' };

	const c = cursor();
	let sid = null;

	c.foreach(CONFIG, 'alias', (s) => {
		if (norm_mac(s.mac) == mac) {
			sid = s['.name'];
			return false;
		}
	});

	if (name == '') {
		if (sid)
			c.delete(CONFIG, sid);
	}
	else {
		if (!sid) {
			sid = c.add(CONFIG, 'alias');
			c.set(CONFIG, sid, 'mac', mac);
		}

		c.set(CONFIG, sid, 'name', name);
	}

	c.save(CONFIG);
	c.commit(CONFIG);

	return { result: true, mac: mac, name: (name != '') ? name : null };
}

/* ---------------------------------------------------------------- update */

const VERSION_FILE = '/usr/lib/client-devices/version';
const RUN_DIR = '/var/run/client-devices-update';
const UPDATE_STATUS = `${RUN_DIR}/status.json`;
const UPDATE_SH = '/usr/lib/client-devices/update.sh';
const UPDATE_LOCK = `${RUN_DIR}/lock`;

// Installed version, written by the package Makefile at install time.
function get_version() {
	return trim(readfile(VERSION_FILE) ?? '') || 'unknown';
}

// The updater locks with a mkdir()-ed directory holding the pid of the
// running script. True while that process is alive — or while a young
// lock has no pid yet (the holder is still starting up).
function update_lock_running() {
	const st = stat(UPDATE_LOCK);

	if (!st)
		return false;

	let pid = '';

	try { pid = trim(readfile(`${UPDATE_LOCK}/pid`) ?? ''); }
	catch (e) { pid = ''; }

	if (pid != '' && access(`/proc/${pid}`))
		return true;

	return (time() - st.mtime) < 120;
}

// Last result of "update.sh check/apply", plus the installed version.
function update_status() {
	let st = null;

	try { st = json(readfile(UPDATE_STATUS) ?? ''); }
	catch (e) { st = null; }

	if (type(st) != 'object')
		st = {};

	st.running = update_lock_running();
	st.version = get_version();

	return st;
}

// Spawn update.sh in the background (same pattern as start_vendor_lookup).
// "job" is an opaque id from the caller; the script echoes it into the
// status file so the page can match its own result and ignore stale ones.
function start_update(action, job) {
	if (action != 'check' && action != 'apply')
		return { error: 'Unknown action' };

	job = (type(job) == 'string' && match(job, /^[A-Za-z0-9_-]{1,32}$/)) ? job : '';

	if (update_lock_running())
		return { running: true };

	const suffix = job ? ` ${job}` : '';
	const p = popen(`${UPDATE_SH} ${action}${suffix} </dev/null >/dev/null 2>&1 &`);

	p?.close();

	return { started: true, action: action, job: job };
}

/* ---------------------------------------------------------------- collect */

function new_device(mac) {
	return {
		mac: mac,
		name: null, alias: null, hostname: null,
		vendor: null, random: false,
		ipv4: [], ipv6: [],
		iface: null, dev: null, port: null,
		conn: 'unknown',          // wifi | wired | unknown
		upstream: false,          // seen on an interface holding the default route (WAN side)
		router: false,            // announced itself as an IPv6 router
		method: 'unknown',        // dhcp | static-lease | static | unknown
		lease_expires: null,      // seconds left, -1 = infinite
		state: 'offline',         // online | idle | failed | offline
		neigh: 'NONE',            // best raw neighbour state
		wifi: null
	};
}

function collect(opts) {
	opts = opts ?? {};

	const now = time();
	const c = cursor();
	const u = connect();
	const cfg = settings(c);

	const neighbors = read_neighbors();
	const fdb = read_fdb();
	const ifs = read_interfaces(u);
	const wl = read_wireless(u);
	const leases = read_leases(c, u, now);
	const hosts = read_static_hosts(c);
	const ethers = read_ethers();
	const aliases = read_aliases(c);
	const vendors = load_vendor_cache(cfg.vendor_cache);

	u?.disconnect();

	const devices = {};
	const get = (key, mac) => {
		if (!devices[key])
			devices[key] = new_device(mac);

		return devices[key];
	};

	const dev4 = {};

	for (let n in neighbors) {
		const key = n.mac ?? ('ip:' + n.ip);
		const d = get(key, n.mac);

		push_uniq((n.family == 6) ? d.ipv6 : d.ipv4, n.ip);

		if ((STATE_RANK[n.state] ?? 0) > STATE_RANK[d.neigh])
			d.neigh = n.state;

		// the IPv4 neighbour entry tells best on which network the device lives
		if (!d.dev || (n.family == 4 && !dev4[key])) {
			d.dev = n.dev;

			if (n.family == 4)
				dev4[key] = true;
		}

		if (n.router)
			d.router = true;
	}

	for (let mac, w in wl.clients) {
		const d = get(mac, mac);

		d.wifi = w;
		d.conn = 'wifi';
		d.port = w.dev;
		d.dev = d.dev ?? w.dev;
	}

	// Known but currently absent devices (active leases, static leases)
	for (let mac, l in leases)
		get(mac, mac);

	for (let mac, h in hosts)
		get(mac, mac);

	for (let key, d in devices) {
		const mac = d.mac;

		if (mac) {
			const l = leases[mac], h = hosts[mac], e = ethers[mac];

			if (l) {
				d.method = 'dhcp';
				d.hostname = l.hostname;
				d.lease_expires = l.expires;

				if (!length(d.ipv4))
					for (let ip in l.ipv4) push_uniq(d.ipv4, ip);

				for (let ip in l.ipv6) push_uniq(d.ipv6, ip);
			}

			if (h) {
				d.method = 'static-lease';
				d.hostname = d.hostname ?? h.name;

				if (!length(d.ipv4) && h.ip)
					push(d.ipv4, h.ip);
			}

			if (e) {
				if (d.method == 'unknown')
					d.method = 'static';

				d.hostname = d.hostname ?? e.name;

				if (!length(d.ipv4) && e.ip)
					push(d.ipv4, e.ip);
			}

			d.alias = aliases[mac];
			d.random = is_random(mac);

			const oui = to_oui(mac);

			d.vendor = (!d.random && length(vendors[oui])) ? vendors[oui] : null;

			if (!d.wifi && fdb[mac])
				d.port = fdb[mac].port;
		}

		if (d.dev) {
			d.iface = ifs.map[d.dev] ?? ifs.map[netdev_base(d.dev)];

			if (!d.port && !is_bridge(netdev_base(d.dev)))
				d.port = d.dev;
		}

		if (d.iface && ifs.upstream[d.iface])
			d.upstream = true;

		if (!d.wifi && d.port)
			d.conn = (wl.aps[d.port] || is_wireless_dev(d.port)) ? 'wifi' : 'wired';

		if (d.wifi || d.neigh == 'REACHABLE' || d.neigh == 'DELAY' || d.neigh == 'PROBE')
			d.state = 'online';
		else if (d.neigh == 'STALE' || d.neigh == 'PERMANENT')
			d.state = 'idle';
		else if (d.neigh == 'FAILED' || d.neigh == 'INCOMPLETE')
			d.state = 'failed';
		else
			d.state = 'offline';

		d.name = d.alias ?? d.hostname;

		sort(d.ipv4, (a, b) => ip4_key(a) - ip4_key(b));
		sort(d.ipv6, (a, b) => (ip6_rank(a) - ip6_rank(b)) || ((a < b) ? -1 : ((a > b) ? 1 : 0)));
	}

	let list = values(devices);

	if (!opts.all)
		list = filter(list, (d) => d.state != 'offline' && d.state != 'failed');

	sort(list, (a, b) => {
		const ka = length(a.ipv4) ? ip4_key(a.ipv4[0]) : 0xffffffff;
		const kb = length(b.ipv4) ? ip4_key(b.ipv4[0]) : 0xffffffff;

		if (ka != kb)
			return (ka < kb) ? -1 : 1;

		const sa = a.mac ?? a.ipv6[0] ?? '', sb = b.mac ?? b.ipv6[0] ?? '';

		return (sa < sb) ? -1 : ((sa > sb) ? 1 : 0);
	});

	return {
		generated: now,
		hostname: trim(readfile('/proc/sys/kernel/hostname') ?? ''),
		vendor_lookup: cfg.vendor_lookup,
		version: get_version(),
		aps: values(wl.aps),
		devices: list
	};
}

export { norm_mac, to_oui, is_random, settings, load_vendor_cache, lookup_vendors, lookup_lock, start_vendor_lookup, set_alias, get_version, update_status, start_update, collect };
