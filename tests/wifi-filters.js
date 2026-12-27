'use strict';

// Run with node tests/wifi-filters.js; no LuCI installation required.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname,
	'../luci-app-client-devices/htdocs/luci-static/resources/view/client-devices/overview.js'), 'utf8');
let saved;
function E(tag, attrs, children) {
	return { tag, attrs, children, dataset: {}, addEventListener(event, fn) { this[event] = fn; } };
}
const view = new Function('view', 'rpc', 'ui', 'dom', 'document', 'window', 'E', '_', source)(
	{ extend: v => v }, { declare: () => null }, { createHandlerFn: () => null },
	{ content: (el, children) => { el.children = children; } }, { createTextNode: text => ({ text }) },
	{ localStorage: { getItem: () => saved, setItem: (key, value) => { saved = value; } } }, E, s => s.includes('%d') ? { format: n => s.replace('%d', n) } : s);
for (const key of ['renderCards', 'renderHead', 'renderBody', 'renderFooter', 'setPolling', 'requestVendors'])
	view[key] = () => [];

const data = {
	aps: [{ dev: 'ap0', ssid: 'Home', band: '2g' }, { dev: 'ap1', ssid: 'Home', band: '5g' },
		{ dev: 'ap2', ssid: '<Guest,1>', band: '5g' }],
	devices: [
		{ wifi: { ssid: 'Home', band: '2g' } }, { wifi: { ssid: 'Home', band: '5g' } },
		{ wifi: { ssid: 'home', band: '5g' } }, { port: 'ap1' }, { conn: 'wired' }, {}
	].map((d, id) => ({ id, conn: 'wifi', state: 'online', iface: id === 3 ? 'iot' : 'lan',
		ipv4: ['10.0.0.' + (id + 1)], ...d }))
};
const ids = () => view.filtered().map(d => d.id);
function select(el, value) {
	assert.ok(el.children.some(o => o.attrs.value === value));
	el.value = value;
	el.change();
}
view.render(data);
assert.deepEqual(ids(), [0, 1, 2, 3, 4, 5]);
assert.deepEqual(view.ssidSelect.children.slice(1).map(o => o.children[0].text).sort(), ['<Guest,1>', 'Home', 'home']);
select(view.ssidSelect, 'Home');
assert.deepEqual(ids(), [0, 1, 3]);
select(view.bandSelect, '5g');
assert.deepEqual(ids(), [1, 3]);
view.render(data);
assert.equal(view.ssidSelect.value, 'Home');
assert.equal(view.bandSelect.value, '5g');
select(view.ifaceSelect, 'iot');
assert.deepEqual(ids(), [3]);
select(view.ifaceSelect, '');
select(view.ssidSelect, '');
assert.deepEqual(ids(), [1, 2, 3]);
select(view.bandSelect, '2g');
assert.deepEqual(ids(), [0]);
select(view.connSelect, 'wired');
assert.deepEqual(ids(), [4]);
select(view.ssidSelect, 'Home');
assert.deepEqual(ids(), [0, 1, 3]);
view.data = { devices: [] };
view.update();
assert.equal(view.ssidSelect.value, 'Home');
select(view.ssidSelect, '');
view.data = data;
view.update();
assert.deepEqual(ids(), [0, 1, 2, 3, 4, 5]);
console.log('Wi-Fi filters OK');
