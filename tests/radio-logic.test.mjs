import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const source = readFileSync(new URL('../RadioLogic.js', import.meta.url), 'utf8')
    .replace(/^\.pragma library\r?\n/, '');
const exports = [
    'DAY_MS', 'CACHE_BYTES', 'MAX_COUNTRIES', 'claimDiscovery', 'countryList',
    'isCurrent', 'isFresh', 'mirrorList', 'mirrorOrder', 'nextStation', 'nextToken', 'previousStation',
    'parseJson', 'readCountryCache', 'readMirrorCache', 'restoreDiscovery',
    'safeTooltip', 'shouldAutoplay', 'stationId', 'streamUrl', 'trackTitle',
];
const logic = await import(`data:text/javascript;base64,${Buffer.from(
    `${source}\nexport { ${exports.join(', ')} };`,
).toString('base64')}`);

test('each request rotates its own snapshot and tries every distinct mirror once', () => {
    const de1 = 'https://de1.api.radio-browser.info';
    const de2 = 'https://de2.api.radio-browser.info';
    const nl1 = 'https://nl1.api.radio-browser.info';
    const builtIn = [de1, de2, nl1];
    const first = logic.mirrorOrder([de2], builtIn, 1);
    const second = logic.mirrorOrder([], builtIn, 2);

    assert.deepEqual(first, [de1, nl1, de2]);
    assert.deepEqual(second, [nl1, de1, de2]);
    assert.deepEqual(builtIn, [de1, de2, nl1]);
});

test('mirror discovery validates exact hosts, deduplicates addresses, and is rate-limited', () => {
    const de1 = 'https://de1.api.radio-browser.info';
    assert.deepEqual(logic.mirrorList([
        { name: 'de1.api.radio-browser.info', ip: '192.0.2.1' },
        { name: 'DE1.api.radio-browser.info', ip: '2001:db8::1' },
        { name: 'de1.api.radio-browser.info.evil.test' },
        { name: 'de2.api.radio-browser.info:443' },
        { name: 'evil.test/api.radio-browser.info' },
    ], true), [de1]);
    assert.equal(logic.mirrorList(Array(33).fill({ name: 'de1.api.radio-browser.info' }), true), null);

    const now = 1800000000000;
    const cached = JSON.stringify({ attemptedAt: now, mirrors: [de1] });
    logic.restoreDiscovery(logic.readMirrorCache(cached, now));
    assert.equal(logic.claimDiscovery(now + logic.DAY_MS - 1), false);
    assert.equal(logic.claimDiscovery(now + logic.DAY_MS), true);
    assert.equal(logic.claimDiscovery(now + logic.DAY_MS + 1), false);
    assert.equal(logic.readMirrorCache(cached, now - 1), null);
    assert.equal(logic.readMirrorCache(JSON.stringify({ attemptedAt: now, mirrors: ['http://evil.test'] }), now), null);
});

test('only bounded absolute HTTP(S) station URLs pass through', () => {
    assert.equal(logic.streamUrl(' https://radio.example.test/live?channel=2 '),
        'https://radio.example.test/live?channel=2');
    assert.equal(logic.streamUrl('http://[2001:db8::1]:8000/live'), 'http://[2001:db8::1]:8000/live');
    for (const value of [
        'file:///etc/passwd', 'ftp://radio.example.test', 'javascript:alert(1)',
        '//radio.example.test/live', 'https:///live', 'https://trusted.test@other.test/live',
        'https://radio.example.test:65536/live', 'http://radio.example.test:0/live',
        'https://radio.example.test/stream\nheader', 'http://radio.example.test/a\\b',
        'https://radio.example.test/' + 'a'.repeat(2048), { url: 'https://radio.example.test' },
    ]) assert.equal(logic.streamUrl(value), '', String(value));

    assert.equal(logic.stationId('9654298A-9E36-4F41-BF2A-1EB7DB59F210'), '9654298a-9e36-4f41-bf2a-1eb7db59f210');
    assert.equal(logic.stationId('../../countries'), '');
    assert.equal(logic.safeTooltip('<img src="https://example.test/a">'), '‹img src="https://example.test/a"›');
});

test('country cache is bounded, validated, and kept for offline display after 24 hours', () => {
    const now = 1800000000000;
    const countries = [
        { name: 'Côte d’Ivoire', iso: 'CI', count: 2 },
        { name: 'Australia', iso: 'AU', count: 90 },
    ];
    const cached = JSON.stringify({ savedAt: now, countries });
    assert.deepEqual(logic.readCountryCache(cached, now), {
        savedAt: now, countries: [countries[1], countries[0]],
    });
    assert.equal(logic.isFresh(now, now + logic.DAY_MS - 1), true);
    assert.equal(logic.isFresh(now, now + logic.DAY_MS), false);
    assert.ok(logic.readCountryCache(cached, now + logic.DAY_MS));
    assert.equal(logic.readCountryCache(cached, now - 1), null);
    assert.equal(logic.readCountryCache(cached + ' '.repeat(logic.CACHE_BYTES), now), null);
    assert.equal(logic.parseJson('"éé"', 5), null);
    assert.equal(logic.readCountryCache(JSON.stringify({ savedAt: now, countries: [countries[0], countries[0]] }), now), null);
    assert.equal(logic.readCountryCache(JSON.stringify({ savedAt: now, countries: [{ name: 'x', iso: '../', count: 1 }] }), now), null);
    assert.equal(logic.countryList(Array(logic.MAX_COUNTRIES + 1).fill({}), true), null);
    assert.deepEqual(logic.countryList([{ name: 'Australia', iso_3166_1: 'au', stationcount: '90' }], true), [countries[1]]);
});

test('directory response arriving after Stop cannot play the selected station', () => {
    const requestIntent = logic.nextToken(0);
    assert.equal(logic.shouldAutoplay(requestIntent, requestIntent, true, false, false), true);
    const stoppedIntent = logic.nextToken(requestIntent);
    assert.equal(logic.shouldAutoplay(requestIntent, stoppedIntent, true, false, true), false);
    assert.equal(logic.shouldAutoplay(requestIntent, requestIntent, false, false, true), false);
    assert.equal(logic.shouldAutoplay(requestIntent, requestIntent, true, true, false), false);
    assert.equal(logic.shouldAutoplay(0, 0, true, false, true), false);
});

test('reload mid-flight invalidates the old mirror chain and its autoplay intent', () => {
    const originalRequest = logic.nextToken(8);
    const newRequest = logic.nextToken(originalRequest);
    assert.equal(logic.isCurrent(originalRequest, newRequest), false);
    assert.equal(logic.isCurrent(newRequest, newRequest), true);
    const originalIntent = logic.nextToken(0);
    const reloadedIntent = logic.nextToken(originalIntent);
    assert.equal(logic.shouldAutoplay(originalIntent, reloadedIntent, true, true, true), false);
});

test('Next uses the order captured when tuning and stops at the end of the list', () => {
    const queue = [{ uuid: 'a' }, { uuid: 'b' }, { uuid: 'c' }];
    assert.equal(logic.nextStation(queue, { uuid: 'a' }), queue[1]);
    assert.equal(logic.nextStation(queue, { uuid: 'c' }), null);
    assert.equal(logic.nextStation(queue, { uuid: 'unknown' }), null);
});

test('Previous walks older stations from a captured recent history', () => {
    const history = [{ uuid: 'a' }, { uuid: 'b' }, { uuid: 'c' }];
    assert.equal(logic.previousStation(history, history[0]), history[1]);
    assert.equal(logic.previousStation(history, history[1]), history[2]);
    assert.equal(logic.previousStation(history, history[2]), null);
    assert.equal(logic.previousStation(history, { uuid: 'tuning' }), history[0]);
    assert.equal(logic.previousStation(history, null), null);
});

test('ICY title is bounded, plain, and drops duplicate station branding', () => {
    assert.equal(logic.trackTitle(' World FM — <Artist> - Track ', 'World FM'), '<Artist> - Track');
    assert.equal(logic.trackTitle('World FM', 'World FM'), '');
    assert.equal(logic.trackTitle('Broken\nTitle', 'World FM'), '');
    assert.equal(logic.trackTitle('a'.repeat(300), '').length, 240);
});
