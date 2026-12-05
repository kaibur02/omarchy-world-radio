import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const readQmlScript = name => readFileSync(new URL(`../${name}`, import.meta.url), 'utf8')
    .replace(/^\.(pragma|import) .*\r?\n/gm, '');
const model = await import(`data:text/javascript;base64,${Buffer.from(
    readQmlScript('RadioLogic.js') + '\nconst Logic = { boundedString, cleanStationRecord, streamUrl, countryIso };\n'
    + readQmlScript('Model.js')
    + '\nexport { SEARCH_FIELDS, cleanStationList, encodeSearchTerm, rankSearchResults, stationSearchUrl };',
).toString('base64')}`);

test('station search builds an independent, encoded request for each supported field', () => {
    const base = 'https://de1.api.radio-browser.info';
    const text = 'Café & jazz=東京?#';
    assert.deepEqual(model.SEARCH_FIELDS, ['name', 'tag', 'country', 'state']);
    for (const field of model.SEARCH_FIELDS) {
        const url = new URL(model.stationSearchUrl(base, field, model.encodeSearchTerm(` ${text} `)));
        assert.equal(url.origin, base);
        assert.equal(url.pathname, '/json/stations/search');
        assert.deepEqual(Object.fromEntries(url.searchParams), {
            [field]: text, order: 'votes', reverse: 'true', limit: '40', hidebroken: 'true',
        });
    }
});

test('station search rejects short or malformed terms and keeps a Unicode truncation boundary', () => {
    for (const term of ['', ' a ', 'a\nname', 'x\uD800y', '😀', null])
        assert.equal(model.encodeSearchTerm(term), '');
    const prefix = 'a'.repeat(119);
    assert.equal(decodeURIComponent(model.encodeSearchTerm(prefix + '😀')),
        prefix);
    assert.equal(decodeURIComponent(model.encodeSearchTerm('😀😀')), '😀😀');
});

test('search validates rows, breaks vote ties by clicks and keeps 40 unique stations', () => {
    const rows = Array.from({ length: 40 }, (_, i) => ({
        stationuuid: `434a4675-ffe5-4c4f-b17c-${i.toString().padStart(12, '0')}`,
        name: `Station ${i}`, url: 'https://radio.example.test/', votes: 5, clickcount: i,
    }));
    const more = [
        { ...rows[0], votes: 10 }, { ...rows[39], votes: 1 },
        { ...rows[20], stationuuid: '434a4675-ffe5-4c4f-b17c-000000000040', votes: 7 },
        { ...rows[20], stationuuid: 'invalid', votes: 100 },
    ];
    const validated = [...model.cleanStationList(rows, 40), ...model.cleanStationList(more, 40)];
    const results = model.rankSearchResults(validated);
    assert.equal(results.length, 40);
    assert.equal(new Set(results.map(row => row.uuid)).size, 40);
    assert.deepEqual(results.slice(0, 3).map(row => row.votes), [10, 7, 5]);
    assert.deepEqual(results.slice(2, 4).map(row => row.clicks), [39, 38]);
    assert.equal(model.cleanStationList(rows.concat(more), 40), null);
});
