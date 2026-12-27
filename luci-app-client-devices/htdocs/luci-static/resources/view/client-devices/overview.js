'use strict';
'require view';
'require rpc';
'require ui';
'require poll';
'require dom';

/* SPDX-License-Identifier: MIT */

const callList = rpc.declare({
	object: 'client-devices',
	method: 'list',
	params: [ 'all' ],
	expect: { '': {} }
});

const callLookup = rpc.declare({
	object: 'client-devices',
	method: 'lookup_vendors',
	params: [ 'macs' ],
	expect: { '': {} }
});

const callSetAlias = rpc.declare({
	object: 'client-devices',
	method: 'set_alias',
	params: [ 'mac', 'name' ],
	expect: { '': {} }
});

const callCheckUpdate = rpc.declare({
	object: 'client-devices',
	method: 'check_update',
	params: [ 'job' ],
	expect: { '': {} }
});

const callUpdateStatus = rpc.declare({
	object: 'client-devices',
	method: 'update_status',
	expect: { '': {} }
});

const callApplyUpdate = rpc.declare({
	object: 'client-devices',
	method: 'apply_update',
	params: [ 'job' ],
	expect: { '': {} }
});

const PREFS_KEY = 'luci-app-client-devices';
const STATE_RANK = { online: 0, idle: 1, failed: 2, offline: 3 };
const BANDS = { '2g': '2.4 GHz', '5g': '5 GHz', '6g': '6 GHz', '60g': '60 GHz' };

const CSS = `
:root { --cd-line: rgba(127,127,127,.25); --cd-soft: rgba(127,127,127,.12);
	--cd-on: #2e9e5b; --cd-idle: #d39e00; --cd-fail: #d9534f; --cd-off: #9a9a9a; --cd-acc: #3d7fd6; }
.cd-cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(130px, 1fr)); gap: .6em; margin: 1em 0; }
.cd-version { font-size: .5em; font-weight: normal; opacity: .55; margin-left: .5em; vertical-align: middle; }
.cd-card { border: 1px solid var(--cd-line); border-radius: 8px; padding: .65em .9em; cursor: pointer;
	background: transparent; color: inherit; text-align: left; font: inherit; transition: border-color .15s, background .15s; }
.cd-card:hover { background: var(--cd-soft); }
.cd-card.active { border-color: var(--cd-acc); box-shadow: inset 0 0 0 1px var(--cd-acc); }
.cd-card .cd-num { display: block; font-size: 1.7em; font-weight: 600; line-height: 1.2; font-variant-numeric: tabular-nums; }
.cd-card .cd-lbl { display: block; font-size: .85em; opacity: .75; }
.cd-toolbar { display: flex; flex-wrap: wrap; gap: .5em; align-items: center; margin-bottom: .8em; }
.cd-toolbar .cd-search { flex: 1 1 220px; min-width: 180px; }
.cd-toolbar select, .cd-toolbar input[type="search"] { width: auto; margin: 0; }
.cd-toolbar select { max-width: 100%; }
.cd-toolbar .cd-search input { width: 100%; box-sizing: border-box; }
.cd-toolbar label.cd-check { display: inline-flex; gap: .35em; align-items: center; white-space: nowrap; margin: 0; }
.cd-spacer { flex: 1 1 auto; }
.cd-table { width: 100%; }
.cd-table th.cd-sortable { cursor: pointer; user-select: none; white-space: nowrap; }
.cd-table th.cd-sortable:hover { text-decoration: underline; }
.cd-table th .cd-arrow { opacity: .6; font-size: .8em; margin-left: .25em; }
.cd-table tr.cd-row { cursor: pointer; }
.cd-table tr.cd-row:hover > td { background: var(--cd-soft); }
.cd-table tr.cd-dim > td { opacity: .6; }
.cd-table td { vertical-align: top; }
.cd-dot { display: inline-block; width: .65em; height: .65em; border-radius: 50%; margin-right: .45em; vertical-align: baseline; background: var(--cd-off); }
.cd-dot.online { background: var(--cd-on); box-shadow: 0 0 0 3px rgba(46,158,91,.18); }
.cd-dot.idle { background: var(--cd-idle); }
.cd-dot.failed { background: var(--cd-fail); }
.cd-status { white-space: nowrap; }
.cd-name { font-weight: 600; word-break: break-word; }
.cd-name.cd-unknown { font-weight: normal; font-style: italic; opacity: .65; }
.cd-sub { display: block; font-size: .85em; opacity: .7; word-break: break-word; }
.cd-mono { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: .92em; }
.cd-badge { display: inline-block; padding: 0 .45em; border-radius: 4px; font-size: .8em; line-height: 1.6;
	background: var(--cd-soft); border: 1px solid var(--cd-line); white-space: nowrap; margin: 0 .25em .15em 0; }
.cd-badge.cd-wan { border-color: rgba(217,83,79,.5); }
.cd-badge.cd-rand { border-style: dashed; }
.cd-bars { display: inline-flex; align-items: flex-end; gap: 2px; height: 12px; margin-right: .35em; vertical-align: -1px; }
.cd-bars i { display: block; width: 3px; background: var(--cd-line); border-radius: 1px; }
.cd-bars i.on { background: currentColor; }
.cd-bars i:nth-child(1) { height: 25%; } .cd-bars i:nth-child(2) { height: 50%; }
.cd-bars i:nth-child(3) { height: 75%; } .cd-bars i:nth-child(4) { height: 100%; }
.cd-q4 { color: var(--cd-on); } .cd-q3 { color: var(--cd-on); } .cd-q2 { color: var(--cd-idle); } .cd-q1, .cd-q0 { color: var(--cd-fail); }
.cd-edit { padding: 0 .5em !important; min-width: 0 !important; line-height: 1.6 !important; }
.cd-empty { text-align: center; padding: 2em 1em !important; opacity: .7; }
.cd-footer { margin-top: .6em; font-size: .85em; opacity: .7; display: flex; flex-wrap: wrap; gap: .3em 1.2em; }
.cd-details { display: grid; grid-template-columns: minmax(9em, max-content) 1fr; gap: .35em 1.2em; margin: .5em 0 1em; }
.cd-details dt { opacity: .7; margin: 0; }
.cd-details dd { margin: 0; word-break: break-word; }
.cd-alias { display: flex; gap: .5em; flex-wrap: wrap; align-items: center; }
.cd-alias input { flex: 1 1 200px; margin: 0; }
@media (max-width: 800px) {
	.cd-toolbar .cd-spacer { display: none; }
	.cd-table thead { display: none; }
	.cd-table, .cd-table tbody { display: block; width: 100%; }
	.cd-table tr.cd-row { display: grid; grid-template-columns: 1fr auto; gap: .25em .8em;
		grid-template-areas: "name status" "ip ip" "net conn" "addr act";
		border: 1px solid var(--cd-line); border-radius: 8px; margin: 0 0 .6em; padding: .6em .75em; }
	.cd-table tr.cd-row > td { display: block; padding: 0 !important; border: 0 !important; background: none !important; min-width: 0; }
	.cd-table tr.cd-row > td::before { content: none !important; display: none !important; }
	.cd-table td.cd-c-status { grid-area: status; text-align: right; }
	.cd-table td.cd-c-name { grid-area: name; }
	.cd-table td.cd-c-ip { grid-area: ip; }
	.cd-table td.cd-c-mac { display: none !important; }
	.cd-table td.cd-c-net { grid-area: net; }
	.cd-table td.cd-c-conn { grid-area: conn; text-align: right; }
	.cd-table td.cd-c-addr { grid-area: addr; }
	.cd-table td.cd-c-act { grid-area: act; text-align: right; align-self: end; }
	.cd-table td.cd-empty { display: block; }
}
`;

// LuCI's E()/dom.content() put a bare string child into innerHTML and do not
// flatten nested arrays. Device data (hostnames, vendors ...) comes from the
// network, so it must only ever be inserted as text nodes.
function T(v) {
	return document.createTextNode((v == null) ? '' : String(v));
}

function loadPrefs() {
	try {
		return JSON.parse(window.localStorage.getItem(PREFS_KEY)) || {};
	}
	catch (e) {
		return {};
	}
}

function savePrefs(p) {
	try {
		window.localStorage.setItem(PREFS_KEY, JSON.stringify(p));
	}
	catch (e) { /* private mode / storage disabled */ }
}

function ip4Key(ip) {
	if (!ip || ip.indexOf('.') < 0)
		return Infinity;

	return ip.split('.').reduce((acc, oct) => acc * 256 + (+oct), 0);
}

function fmtDuration(sec) {
	sec = Math.max(0, Math.floor(+sec || 0));

	const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600),
	      m = Math.floor(sec % 3600 / 60), s = sec % 60;

	if (d > 0) return _('%dd %dh').format(d, h);
	if (h > 0) return _('%dh %dm').format(h, m);
	if (m > 0) return _('%dm %ds').format(m, s);

	return _('%ds').format(s);
}

function fmtRate(kbit) {
	if (kbit == null || kbit <= 0)
		return null;

	const mbit = kbit / 1000;

	return String(mbit < 10 ? mbit.toFixed(1) : Math.round(mbit));
}

function signalQuality(dbm) {
	if (dbm == null) return null;
	if (dbm >= -55) return 4;
	if (dbm >= -67) return 3;
	if (dbm >= -75) return 2;
	if (dbm >= -85) return 1;

	return 0;
}

function signalBars(dbm) {
	const q = signalQuality(dbm);

	if (q == null)
		return '';

	return E('span', { 'class': 'cd-bars cd-q' + q, 'title': _('Signal: %d dBm').format(dbm) },
		[ 1, 2, 3, 4 ].map(i => E('i', { 'class': i <= q ? 'on' : '' })));
}

function stateLabel(st) {
	switch (st) {
	case 'online':  return _('Online');
	case 'idle':    return _('Idle');
	case 'failed':  return _('Unreachable');
	default:        return _('Offline');
	}
}

function methodLabel(m) {
	switch (m) {
	case 'dhcp':         return _('DHCP');
	case 'static-lease': return _('Static lease');
	case 'static':       return _('Static (ethers)');
	default:             return _('Static / unknown');
	}
}

return view.extend({
	handleSave: null,
	handleSaveApply: null,
	handleReset: null,

	load() {
		return callList(true).catch(err => ({ error: err.message || String(err) }));
	},

	/* ------------------------------------------------------------ state */

	initState(data) {
		const p = loadPrefs();

		this.data = data;
		this.vendorCache = {};
		this.lookupTries = 0;
		this.lastLookup = 0;
		this.updateState = null;
		this.prefs = {
			q: '',
			status: [ 'present', 'online', 'idle', 'wifi', 'wired', 'offline', 'failed', 'all' ].includes(p.status) ? p.status : 'present',
			conn: p.conn || '',
			iface: p.iface || '',
			ssid: typeof p.ssid == 'string' ? p.ssid : '',
			band: Object.keys(BANDS).includes(p.band) ? p.band : '',
			ipv6: !!p.ipv6,
			interval: (p.interval != null) ? +p.interval : 10,
			sortKey: p.sortKey || 'ip',
			sortDir: (p.sortDir === -1) ? -1 : 1
		};
	},

	persist() {
		const p = Object.assign({}, this.prefs);

		delete p.q;
		savePrefs(p);
	},

	/* ---------------------------------------------------------- helpers */

	vendorOf(d) {
		if (d.vendor)
			return d.vendor;

		if (!d.mac || d.random)
			return null;

		const v = this.vendorCache[d.mac.substr(0, 8).toUpperCase()];

		return v ? v : null;
	},

	isPresent(d) {
		return d.state == 'online' || d.state == 'idle';
	},

	matchesStatus(d, status) {
		switch (status) {
		case 'present': return this.isPresent(d);
		case 'online':  return d.state == 'online';
		case 'idle':    return d.state == 'idle';
		case 'offline': return d.state == 'offline';
		case 'failed':  return d.state == 'failed';
		case 'wifi':    return this.isPresent(d) && d.conn == 'wifi';
		case 'wired':   return this.isPresent(d) && d.conn == 'wired';
		default:        return true;
		}
	},

	matchesQuery(d, q) {
		if (!q)
			return true;

		const hay = [
			d.name, d.hostname, d.alias, this.vendorOf(d), d.mac, d.mac ? d.mac.replace(/:/g, '') : null,
			d.iface, d.port, d.dev, d.wifi ? d.wifi.ssid : null
		].concat(d.ipv4, d.ipv6).filter(Boolean).join('\n').toLowerCase();

		return q.toLowerCase().split(/\s+/).filter(Boolean).every(t => hay.indexOf(t) >= 0);
	},

	matchesWifi(d, p) {
		if (!p.ssid && !p.band)
			return true;

		if (d.conn != 'wifi')
			return false;

		// Bridge-only clients may have an AP port but no station statistics.
		const w = d.wifi || {};
		const dev = w.dev || d.port;
		const ap = dev && (!w.ssid || !w.band) && (this.data.aps || []).find(a => a.dev === dev);

		return (!p.ssid || (w.ssid || (ap && ap.ssid)) === p.ssid) &&
			(!p.band || (w.band || (ap && ap.band)) === p.band);
	},

	filtered() {
		const p = this.prefs;
		const list = (this.data.devices || []).filter(d =>
			this.matchesStatus(d, p.status) &&
			(!p.conn || d.conn == p.conn) &&
			(!p.iface || (d.iface || '') == p.iface) &&
			this.matchesWifi(d, p) &&
			this.matchesQuery(d, p.q));

		const key = p.sortKey, dir = p.sortDir;
		const cmpStr = (a, b) => (a == null) - (b == null) || (a == null ? 0 : String(a).localeCompare(String(b), undefined, { numeric: true, sensitivity: 'base' }));
		const getters = {
			status: d => STATE_RANK[d.state],
			name:   d => d.name ? d.name : null,
			ip:     d => ip4Key(d.ipv4[0]),
			mac:    d => d.mac,
			iface:  d => (d.iface || '~') + ' ' + (d.port || ''),
			conn:   d => d.wifi && d.wifi.signal != null ? -d.wifi.signal : (d.conn == 'wired' ? 1000 : 2000),
			method: d => d.method
		};
		const get = getters[key] || getters.ip;

		return list.sort((a, b) => {
			const va = get(a), vb = get(b);
			let r = (typeof va == 'number' && typeof vb == 'number') ? (va - vb) : cmpStr(va, vb);

			if (!r || isNaN(r))
				r = ip4Key(a.ipv4[0]) - ip4Key(b.ipv4[0]) || cmpStr(a.mac, b.mac);

			return (r || 0) * dir;
		});
	},

	/* ---------------------------------------------------------- refresh */

	refresh() {
		return callList(true).then(data => {
			if (!data || data.error)
				throw new Error(data && data.error ? data.error : _('No data'));

			this.data = data;
			this.update();
			this.requestVendors();
		}).catch(err => {
			this.setError(err.message || String(err));
		});
	},

	requestVendors() {
		if (!this.data.vendor_lookup)
			return;

		const now = Date.now();
		const macs = (this.data.devices || [])
			.filter(d => d.mac && !d.random && !d.vendor && !(d.mac.substr(0, 8).toUpperCase() in this.vendorCache))
			.map(d => d.mac);

		if (!macs.length || this.lookupTries >= 12 || now - this.lastLookup < 12000)
			return;

		this.lastLookup = now;
		this.lookupTries++;

		callLookup(macs).then(res => {
			let changed = false;

			for (const oui in (res.vendors || {})) {
				if (this.vendorCache[oui] !== res.vendors[oui]) {
					this.vendorCache[oui] = res.vendors[oui];
					changed = true;
				}
			}

			if (changed)
				this.update();

			// results arrive in the background - pick them up a bit later
			if (res.pending > 0 && res.running && !this.prefs.interval)
				window.setTimeout(() => this.refresh(), 8000);
		}).catch(() => {});
	},

	/* ---------------------------------------------------------- update */

	syncUpdateBtn() {
		const btn = this.updateBtn, st = this.updateState;

		if (!btn)
			return;

		const busy = st && (st.running || [ 'starting', 'downloading', 'installing' ].includes(st.phase));

		let label = _('Check for updates');

		if (busy)
			label = st.phase == 'installing' ? _('Installing…')
				: st.phase == 'downloading' ? _('Downloading…')
				: _('Checking…');

		dom.content(btn, [ label ]);
		btn.disabled = !!busy;
	},

	// Opaque id for one check/apply run. The updater echoes it back in
	// the status file, so we can match our own result and ignore stale
	// ones — no comparison of browser and router clocks involved.
	newJobId() {
		return 'j' + Date.now().toString(36) + Math.random().toString(36).slice(2, 8);
	},

	// Poll update_status until the status carries our job id and the
	// updater is idle, or give up. Resolves with { st, completed }.
	// Busy polls run every second (up to ~5 min — downloads can be
	// slow); idle polls every 500 ms (up to ~10 s) — a job that never
	// shows up means the script failed to start. Transient rpc errors
	// are retried: rpcd restarts itself at the end of an update.
	pollUpdate(job) {
		return new Promise((resolve, reject) => {
			let busyTries = 0, idleTries = 0;

			const tick = () => {
				callUpdateStatus().then(st => {
					if (!st)
						throw new Error(_('No update status'));

					const busy = st.running || [ 'starting', 'downloading', 'installing' ].includes(st.phase);

					this.updateState = st;
					this.syncUpdateBtn();

					if (st.job === job && !busy)
						resolve({ st: st, completed: true });
					else if (busy && busyTries < 300) {
						busyTries++;
						window.setTimeout(tick, 1000);
					}
					else if (!busy && idleTries < 20) {
						idleTries++;
						window.setTimeout(tick, 500);
					}
					else {
						resolve({ st: st, completed: false });
					}
				}).catch(() => {
					if (busyTries + idleTries < 300) {
						busyTries++;
						window.setTimeout(tick, 2000);
					}
					else {
						reject(new Error(_('The router did not answer')));
					}
				});
			};

			window.setTimeout(tick, 500);
		});
	},

	// Wait until no update operation is in flight any more.
	waitForIdle(tries) {
		return callUpdateStatus().then(st => {
			if (st && st.running && (tries || 0) < 300)
				return new Promise(res => window.setTimeout(res, 1000))
					.then(() => this.waitForIdle((tries || 0) + 1));

			return st;
		});
	},

	// Start a check/apply with a job id. If the updater reports that
	// another operation is in flight, wait for it and retry (up to
	// twice) — we never treat "running" as "started".
	runUpdate(action, job, retries) {
		const call = action == 'check' ? callCheckUpdate : callApplyUpdate;

		return call(job).then(res => {
			if (res && res.error)
				throw new Error(res.error);

			if (res && res.running) {
				if ((retries || 0) >= 2)
					throw new Error(_('The router is busy with another update'));

				ui.addNotification(null, E('p', {}, [
					T(_('An update is already running — waiting for it to finish…'))
				]), 'info');

				return this.waitForIdle().then(() => this.runUpdate(action, job, (retries || 0) + 1));
			}

			return this.pollUpdate(job);
		});
	},

	checkForUpdates() {
		const btn = this.updateBtn;
		const job = this.newJobId();

		btn.disabled = true;
		dom.content(btn, [ _('Checking…') ]);

		this.runUpdate('check', job).then(({ st, completed }) => {
			if (!completed)
				throw new Error(_('The update check did not finish in time'));

			if (st.error)
				throw new Error(st.error);

			this.syncUpdateBtn();

			if (st.available)
				this.offerUpdate(st);
			else
				ui.addNotification(null, E('p', {}, [
					T(_('You are using the latest version (%s).').format(st.version || '?'))
				]), 'info');
		}).catch(err => {
			this.updateState = null;
			this.syncUpdateBtn();
			ui.addNotification(null, E('p', {}, [
				T(_('Update check failed: %s').format(err.message))
			]), 'danger');
		});
	},

	offerUpdate(st) {
		ui.addNotification(null, E('div', {}, [
			E('p', {}, [
				T(_('Update available: %s → %s').format(st.version || '?', st.latest || '?'))
			]),
			E('div', { 'class': 'right' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-positive',
					'click': ui.createHandlerFn(this, () => this.applyUpdate())
				}, [ _('Install update') ])
			])
		]), 'info');
	},

	applyUpdate() {
		const btn = this.updateBtn;
		const job = this.newJobId();

		btn.disabled = true;
		dom.content(btn, [ _('Downloading…') ]);

		this.runUpdate('apply', job).then(({ st, completed }) => {
			if (!completed)
				throw new Error(_('The update did not finish in time'));

			if (st.phase == 'done') {
				ui.addNotification(null, E('p', {}, [
					T(_('Update installed (%s). Reloading…').format(st.latest || ''))
				]), 'info');

				window.setTimeout(() => window.location.reload(), 2500);
				return;
			}

			// update.sh found nothing newer while we were applying
			if (!st.error && st.phase == 'idle') {
				this.syncUpdateBtn();
				ui.addNotification(null, E('p', {}, [
					T(_('You are using the latest version (%s).').format(st.version || '?'))
				]), 'info');
				return;
			}

			throw new Error(st.error || _('Update failed'));
		}).catch(err => {
			this.updateState = null;
			this.syncUpdateBtn();
			ui.addNotification(null, E('p', {}, [
				T(_('Update failed: %s').format(err.message))
			]), 'danger');
		});
	},

	setPolling() {
		if (this.pollFn)
			poll.remove(this.pollFn);

		this.pollFn = null;

		if (this.prefs.interval > 0) {
			this.pollFn = L.bind(this.refresh, this);
			poll.add(this.pollFn, this.prefs.interval);
		}
	},

	setError(msg) {
		if (!this.errorNode)
			return;

		dom.content(this.errorNode, msg ? E('div', { 'class': 'alert-message warning' }, [
			E('strong', {}, _('Could not load the device list:')), ' ', msg,
			E('br'), E('small', {}, _('Make sure the "client-devices" package is installed and rpcd was restarted (/etc/init.d/rpcd restart).'))
		]) : '');
	},

	/* ------------------------------------------------------------ render */

	renderCards() {
		const all = this.data.devices || [];
		const present = all.filter(d => this.isPresent(d));
		const cards = [
			[ 'present', present.length, _('Connected') ],
			[ 'online', all.filter(d => d.state == 'online').length, _('Online now') ],
			[ 'wifi', present.filter(d => d.conn == 'wifi').length, _('Wi-Fi') ],
			[ 'wired', present.filter(d => d.conn == 'wired').length, _('Wired') ],
			[ 'offline', all.filter(d => d.state == 'offline').length, _('Known, offline') ]
		];

		const failed = all.filter(d => d.state == 'failed').length;

		if (failed > 0)
			cards.push([ 'failed', failed, _('Unreachable') ]);

		return cards.map(([ key, num, label ]) => E('button', {
			'type': 'button',
			'class': 'cd-card' + (this.prefs.status == key ? ' active' : ''),
			'title': _('Show only these devices'),
			'click': () => {
				this.prefs.status = (this.prefs.status == key && key != 'present') ? 'present' : key;
				this.resolveWifiFilters('status');
				this.persist();
				this.syncToolbar();
				this.update();
			}
		}, [ E('span', { 'class': 'cd-num' }, [ String(num) ]), E('span', { 'class': 'cd-lbl' }, [ label ]) ]));
	},

	renderHead() {
		const cols = [
			[ 'status', _('Status'), '' ],
			[ 'name', _('Device'), '' ],
			[ 'ip', _('IP address'), '' ],
			[ 'mac', _('MAC address'), '' ],
			[ 'iface', _('Network'), '' ],
			[ 'conn', _('Connection'), '' ],
			[ 'method', _('Address'), '' ]
		];

		return E('tr', { 'class': 'tr table-titles' }, cols.map(([ key, title, cls ]) => {
			const active = this.prefs.sortKey == key;

			return E('th', {
				'class': 'th cd-sortable ' + cls,
				'title': _('Sort'),
				'click': () => {
					if (active)
						this.prefs.sortDir = -this.prefs.sortDir;
					else {
						this.prefs.sortKey = key;
						this.prefs.sortDir = 1;
					}

					this.persist();
					this.update();
				}
			}, [ title, active ? E('span', { 'class': 'cd-arrow' }, [ this.prefs.sortDir > 0 ? '▲' : '▼' ]) : '' ]);
		}).concat([ E('th', { 'class': 'th cbi-section-actions' }) ]));
	},

	renderRow(d) {
		const vendor = this.vendorOf(d);
		const w = d.wifi;

		const nameCell = [
			d.name ? E('span', { 'class': 'cd-name' }, [ T(d.name) ]) : E('span', { 'class': 'cd-name cd-unknown' }, [ d.mac ? _('Unknown device') : _('Unresolved neighbour') ]),
			(d.alias && d.hostname && d.alias != d.hostname) ? E('span', { 'class': 'cd-sub' }, [ T(d.hostname) ]) : '',
			d.random ? E('span', { 'class': 'cd-sub' }, E('span', { 'class': 'cd-badge cd-rand', 'title': _('Locally administered (randomised / private) MAC address') }, _('Private MAC')))
			         : (vendor ? E('span', { 'class': 'cd-sub' }, [ T(vendor) ]) : '')
		];

		const ipCell = [];

		d.ipv4.forEach((ip, i) => ipCell.push(E('span', { 'class': i ? 'cd-sub cd-mono' : 'cd-mono' }, [ T(ip) ])));

		if (this.prefs.ipv6)
			d.ipv6.forEach(ip => ipCell.push(E('span', { 'class': 'cd-sub cd-mono' }, [ T(ip) ])));
		else if (!d.ipv4.length && d.ipv6.length)
			ipCell.push(E('span', { 'class': 'cd-mono' }, [ T(d.ipv6[0]) ]));

		if (!ipCell.length)
			ipCell.push(T('—'));

		const netCell = [
			d.iface ? E('span', { 'class': 'cd-badge' + (d.upstream ? ' cd-wan' : ''), 'title': d.upstream ? _('Upstream (WAN) side') : _('Network interface') }, [ T(d.iface) ]) : '',
			E('span', { 'class': 'cd-sub' }, [ T(d.dev || '—') ])
		];

		let connCell;

		if (w) {
			const rx = fmtRate(w.rx_rate), tx = fmtRate(w.tx_rate);

			connCell = [
				E('span', { 'style': 'white-space:nowrap' }, [ signalBars(w.signal), _('Wi-Fi'), ' ', BANDS[w.band] ? E('span', { 'class': 'cd-badge' }, BANDS[w.band]) : '' ]),
				E('span', { 'class': 'cd-sub' }, [ T([ w.ssid || w.dev, w.signal != null ? ' · %d dBm'.format(w.signal) : '' ].join('')) ]),
				E('span', { 'class': 'cd-sub' }, [ T([
					(rx || tx) ? '↓' + (rx || '?') + ' ↑' + (tx || '?') + ' ' + _('Mbit/s') : '',
					(rx || tx) && w.connected != null ? ' · ' : '',
					w.connected != null ? fmtDuration(w.connected) : ''
				].join('')) ])
			];
		}
		else if (d.conn == 'wired') {
			connCell = [ _('Wired'), d.port ? E('span', { 'class': 'cd-sub' }, [ T(d.port) ]) : '' ];
		}
		else if (d.conn == 'wifi') {
			connCell = [ _('Wi-Fi') ];
		}
		else {
			connCell = [ '—' ];
		}

		let lease = '';

		if (d.lease_expires != null && (d.method == 'dhcp' || d.method == 'static-lease'))
			lease = E('span', { 'class': 'cd-sub' }, [ d.lease_expires < 0 ? _('lease: infinite') : (d.lease_expires > 0 ? _('lease: %s').format(fmtDuration(d.lease_expires)) : _('lease expired')) ]);

		return E('tr', {
			'class': 'tr cd-row' + (this.isPresent(d) ? '' : ' cd-dim'),
			'click': ev => {
				if (!ev.target.closest('button'))
					this.showDetails(d);
			}
		}, [
			E('td', { 'class': 'td cd-status cd-c-status', 'data-title': _('Status') }, [ E('span', { 'class': 'cd-dot ' + d.state }), stateLabel(d.state) ]),
			E('td', { 'class': 'td cd-c-name', 'data-title': _('Device') }, nameCell),
			E('td', { 'class': 'td cd-c-ip', 'data-title': _('IP address') }, ipCell),
			E('td', { 'class': 'td cd-mono cd-c-mac', 'data-title': _('MAC address') }, [ T(d.mac || '—') ]),
			E('td', { 'class': 'td cd-c-net', 'data-title': _('Network') }, netCell),
			E('td', { 'class': 'td cd-c-conn', 'data-title': _('Connection') }, connCell),
			E('td', { 'class': 'td cd-c-addr', 'data-title': _('Address') }, [ methodLabel(d.method), lease ]),
			E('td', { 'class': 'td cbi-section-actions cd-c-act' }, d.mac ? E('button', {
				'class': 'btn cbi-button cd-edit',
				'title': _('Rename'),
				'click': ev => { ev.stopPropagation(); this.showDetails(d, true); }
			}, [ '✎' ]) : '')
		]);
	},

	renderBody() {
		const list = this.filtered();

		if (!list.length)
			return [ E('tr', { 'class': 'tr' }, E('td', { 'class': 'td cd-empty', 'colspan': 8 },
				[ (this.data.devices || []).length ? _('No devices match the current filter.') : _('No devices found.') ])) ];

		return list.map(d => this.renderRow(d));
	},

	renderFooter() {
		const shown = this.filtered().length, total = (this.data.devices || []).length;
		const t = this.data.generated ? new Date(this.data.generated * 1000) : new Date();

		return [
			E('span', {}, [ _('Showing %d of %d').format(shown, total) ]),
			E('span', {}, [ _('Updated %s').format(t.toLocaleTimeString()) ]),
			this.data.hostname ? E('span', {}, [ T(this.data.hostname) ]) : ''
		];
	},

	update() {
		if (!this.tbody)
			return;

		this.updateFilterOptions();
		dom.content(this.cardsNode, this.renderCards());
		dom.content(this.thead, this.renderHead());
		dom.content(this.tbody, this.renderBody());
		dom.content(this.footerNode, this.renderFooter());
		this.setError(null);
	},

	updateFilterOptions() {
		const devices = this.data.devices || [];
		const wifi = (this.data.aps || []).concat(devices.map(d => d.wifi).filter(Boolean));
		const fill = (sel, current, label, values, names) => {
			const options = [ ...new Set(values.filter(Boolean)) ];

			if (current && !options.includes(current))
				options.push(current);

			const sig = JSON.stringify(options);
			if (sel.dataset.sig !== sig) {
				sel.dataset.sig = sig;
				dom.content(sel, [ E('option', { 'value': '' }, label) ].concat(
					options.map(v => E('option', { 'value': v }, [ T(names ? names[v] : v) ]))));
			}
			sel.value = current;
		};

		fill(this.ifaceSelect, this.prefs.iface, _('All networks'), devices.map(d => d.iface).sort());
		fill(this.ssidSelect, this.prefs.ssid, _('All Wi-Fi networks'), wifi.map(w => w.ssid).sort());
		fill(this.bandSelect, this.prefs.band, _('All bands'), Object.keys(BANDS).filter(b =>
			b == '2g' || b == '5g' || wifi.some(w => w.band == b)), BANDS);
	},

	resolveWifiFilters(key) {
		const p = this.prefs;
		if ((key == 'ssid' || key == 'band') && p[key]) {
			if (p.conn != 'wifi')
				p.conn = '';
			if (p.status == 'wired')
				p.status = 'present';
		}
		else if ((key == 'conn' && p.conn && p.conn != 'wifi') || (key == 'status' && p.status == 'wired')) {
			p.ssid = '';
			p.band = '';
		}
	},

	syncToolbar() {
		this.statusSelect.value = this.prefs.status;
		this.connSelect.value = this.prefs.conn;
	},

	showDetails(d, focusAlias) {
		const w = d.wifi, vendor = this.vendorOf(d);
		const rows = [];
		const add = (k, v) => {
			if (v == null || v === '' || (Array.isArray(v) && !v.length))
				return;

			rows.push(E('dt', {}, [ k ]), E('dd', {}, Array.isArray(v) ? v.map(x => (typeof x == 'string') ? T(x) : x) : [ (typeof v == 'string') ? T(v) : v ]));
		};

		add(_('Status'), [ E('span', { 'class': 'cd-dot ' + d.state }), stateLabel(d.state), d.neigh && d.neigh != 'NONE' ? ' (' + d.neigh + ')' : '' ]);
		add(_('Hostname'), d.hostname);
		add(_('Vendor'), d.random ? _('Private (randomised) MAC address') : vendor);
		add(_('MAC address'), d.mac ? E('span', { 'class': 'cd-mono' }, [ T(d.mac) ]) : null);
		add(_('IPv4'), d.ipv4.map(ip => E('div', { 'class': 'cd-mono' }, [ T(ip) ])));
		add(_('IPv6'), d.ipv6.map(ip => E('div', { 'class': 'cd-mono' }, [ T(ip) ])));
		add(_('Network'), d.iface ? d.iface + (d.upstream ? ' (' + _('upstream / WAN') + ')' : '') : null);
		add(_('Device / port'), [ d.dev, d.port && d.port != d.dev ? ' → ' + d.port : '' ].join('') || null);
		add(_('Connection'), w ? _('Wi-Fi') : (d.conn == 'wired' ? _('Wired') : (d.conn == 'wifi' ? _('Wi-Fi') : null)));

		if (w) {
			add(_('SSID'), w.ssid);
			add(_('Band / channel'), [ BANDS[w.band] || w.band, w.channel ? _('channel %s').format(w.channel) : null ].filter(Boolean).join(', ') || null);
			add(_('Signal'), w.signal != null ? [ signalBars(w.signal), '%d dBm'.format(w.signal) ] : null);
			add(_('Rate (RX / TX)'), (w.rx_rate || w.tx_rate) ? (fmtRate(w.rx_rate) || '?') + ' / ' + (fmtRate(w.tx_rate) || '?') + ' ' + _('Mbit/s') : null);
			add(_('Traffic (RX / TX)'), (w.rx_bytes != null || w.tx_bytes != null) ? '%1024.2mB / %1024.2mB'.format(w.rx_bytes || 0, w.tx_bytes || 0) : null);
			add(_('Connected for'), w.connected != null ? fmtDuration(w.connected) : null);
			add(_('Inactive for'), w.inactive != null ? fmtDuration(w.inactive / 1000) : null);
		}

		add(_('Address assignment'), methodLabel(d.method));

		if (d.lease_expires != null)
			add(_('Lease time left'), d.lease_expires < 0 ? _('infinite') : fmtDuration(d.lease_expires));

		if (d.router)
			add(_('Role'), _('IPv6 router'));

		const input = E('input', {
			'type': 'text',
			'class': 'cbi-input-text',
			'maxlength': 64,
			'placeholder': d.hostname || _('Friendly name'),
			'value': d.alias || ''
		});

		const save = (name) => {
			return callSetAlias(d.mac, name).then(res => {
				if (!res || res.error)
					throw new Error(res && res.error ? res.error : _('Unknown error'));

				ui.hideModal();
				return this.refresh();
			}).catch(err => {
				ui.addNotification(null, E('p', {}, [ T(_('Could not save the name: %s').format(err.message)) ]), 'danger');
			});
		};

		input.addEventListener('keydown', ev => { if (ev.key == 'Enter') save(input.value.trim()); });

		ui.showModal(null, [
			E('h4', {}, [ T(d.name || d.mac || d.ipv4[0] || d.ipv6[0] || _('Device')) ]),
			E('dl', { 'class': 'cd-details' }, rows),
			d.mac ? E('div', { 'class': 'cbi-section' }, [
				E('label', { 'style': 'display:block;margin-bottom:.35em' }, [ _('Friendly name (stored on the router, shown instead of the hostname)') ]),
				E('div', { 'class': 'cd-alias' }, [
					input,
					E('button', { 'class': 'btn cbi-button cbi-button-save', 'click': ui.createHandlerFn(this, () => save(input.value.trim())) }, [ _('Save') ]),
					d.alias ? E('button', { 'class': 'btn cbi-button cbi-button-remove', 'click': ui.createHandlerFn(this, () => save('')) }, [ _('Remove') ]) : ''
				])
			]) : '',
			E('div', { 'class': 'right' }, [ E('button', { 'class': 'btn', 'click': ui.hideModal }, [ _('Close') ]) ])
		], 'cd-modal');

		if (focusAlias)
			window.setTimeout(() => { input.focus(); input.select(); }, 50);
	},

	render(data) {
		this.initState(data && !data.error ? data : { devices: [] });

		const p = this.prefs;
		const onChange = (key, el, cast) => {
			el.addEventListener('change', () => {
				p[key] = cast ? cast(el.value) : el.value;
				this.resolveWifiFilters(key);
				this.syncToolbar();
				this.persist();

				if (key == 'interval')
					this.setPolling();

				this.update();
			});

			return el;
		};

		const search = E('input', { 'type': 'search', 'class': 'cbi-input-text', 'placeholder': _('Search: name, IP, MAC, vendor, SSID…') });

		search.addEventListener('input', () => { p.q = search.value; this.update(); });

		this.statusSelect = onChange('status', E('select', { 'class': 'cbi-input-select', 'title': _('Status') }, [
			E('option', { 'value': 'present' }, _('Connected (online + idle)')),
			E('option', { 'value': 'online' }, _('Online now')),
			E('option', { 'value': 'idle' }, _('Idle')),
			E('option', { 'value': 'offline' }, _('Known, offline')),
			E('option', { 'value': 'failed' }, _('Unreachable')),
			E('option', { 'value': 'all' }, _('Everything'))
		]));

		this.connSelect = onChange('conn', E('select', { 'class': 'cbi-input-select', 'title': _('Connection') }, [
			E('option', { 'value': '' }, _('Any connection')),
			E('option', { 'value': 'wifi' }, _('Wi-Fi')),
			E('option', { 'value': 'wired' }, _('Wired')),
			E('option', { 'value': 'unknown' }, _('Unknown'))
		]));

		this.ifaceSelect = onChange('iface', E('select', { 'class': 'cbi-input-select', 'title': _('Network') }));

		this.ssidSelect = onChange('ssid', E('select', { 'class': 'cbi-input-select', 'title': _('SSID') }));
		this.bandSelect = onChange('band', E('select', { 'class': 'cbi-input-select', 'title': _('Wi-Fi band') }));

		const ipv6 = E('input', { 'type': 'checkbox' });

		ipv6.checked = p.ipv6;
		ipv6.addEventListener('change', () => { p.ipv6 = ipv6.checked; this.persist(); this.update(); });

		const interval = onChange('interval', E('select', { 'class': 'cbi-input-select', 'title': _('Auto refresh') },
			[ [ 0, _('Auto refresh: off') ], [ 5, _('Every %d s').format(5) ], [ 10, _('Every %d s').format(10) ],
			  [ 30, _('Every %d s').format(30) ], [ 60, _('Every %d s').format(60) ] ].map(([ v, t ]) =>
				E('option', { 'value': v }, t))), Number);

		interval.value = String(p.interval);

		const refreshBtn = E('button', {
			'class': 'btn cbi-button cbi-button-action',
			'click': ui.createHandlerFn(this, () => this.refresh())
		}, _('Refresh'));

		this.updateBtn = E('button', {
			'class': 'btn cbi-button',
			'title': _('Check GitHub for a newer release and install it'),
			'click': ui.createHandlerFn(this, () => this.checkForUpdates())
		}, _('Check for updates'));

		this.cardsNode = E('div', { 'class': 'cd-cards' });
		this.errorNode = E('div');
		this.thead = E('thead');
		this.tbody = E('tbody');
		this.footerNode = E('div', { 'class': 'cd-footer' });

		const root = E('div', { 'class': 'cd-root' }, [
			E('style', {}, CSS),
			E('h2', {}, [
				_('Client Devices'),
				data && data.version && data.version != 'unknown'
					? E('small', { 'class': 'cd-version' }, [ T('v' + data.version) ])
					: ''
			]),
			E('div', { 'class': 'cbi-map-descr' }, _('All devices the router can see — wired and wireless, with DHCP or static addresses. Click a row for details or to give a device a friendly name.')),
			this.errorNode,
			this.cardsNode,
			E('div', { 'class': 'cd-toolbar' }, [
				E('div', { 'class': 'cd-search' }, search),
				this.statusSelect, this.connSelect, this.ifaceSelect, this.ssidSelect, this.bandSelect,
				E('label', { 'class': 'cd-check' }, [ ipv6, _('IPv6') ]),
				E('span', { 'class': 'cd-spacer' }),
				interval, refreshBtn, this.updateBtn
			]),
			E('div', { 'class': 'cbi-section' }, E('table', { 'class': 'table cd-table' }, [ this.thead, this.tbody ])),
			this.footerNode
		]);

		this.syncToolbar();
		this.update();

		if (data && data.error)
			this.setError(data.error);

		this.setPolling();
		this.requestVendors();

		return root;
	}
});
