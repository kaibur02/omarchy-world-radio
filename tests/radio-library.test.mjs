import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const source = readFileSync(new URL('../RadioLogic.js', import.meta.url), 'utf8')
    .replace(/^\.pragma library\r?\n/, '');
const logic = await import(`data:text/javascript;base64,${Buffer.from(
    source + '\nexport { LIBRARY_BYTES, MAX_FAVORITES, MAX_RECENTS, readLibrary, rememberStation, toggleFavorite };',
).toString('base64')}`);

function station(number) {
    return {
        uuid: `434a4675-ffe5-4c4f-b17c-${number.toString().padStart(12, '0')}`,
        name: `Station ${number}`,
        url: `https://radio.example.test/${number}`,
    };
}

const file = (favorites, recents, lastStation) => JSON.stringify({ version: 1, favorites, recents, lastStation });
const ids = stations => stations.map(item => item.uuid);

test('favorites toggle by UUID and keep the latest 200 in insertion order', () => {
    let favorites = [];
    for (let i = 0; i <= logic.MAX_FAVORITES; i++)
        favorites = logic.toggleFavorite(favorites, station(i));
    assert.equal(favorites.length, 200);
    assert.equal(favorites[0].uuid, station(200).uuid);
    assert.equal(favorites.at(-1).uuid, station(1).uuid);
    favorites = logic.toggleFavorite(favorites, { ...station(100), name: 'Renamed' });
    assert.equal(favorites.length, 199);
    assert.ok(!ids(favorites).includes(station(100).uuid));
    favorites = logic.toggleFavorite(favorites, station(100));
    assert.equal(favorites[0].uuid, station(100).uuid);
});

test('recents deduplicate and move a replay to the front without losing the next newest', () => {
    let recents = [];
    for (let i = 0; i <= logic.MAX_RECENTS; i++)
        recents = logic.rememberStation(recents, station(i), logic.MAX_RECENTS);
    const replay = { ...station(10), name: 'Updated name' };
    recents = logic.rememberStation(recents, replay, logic.MAX_RECENTS);
    assert.equal(recents.length, 30);
    assert.equal(recents[0], replay);
    assert.equal(recents[1].uuid, station(30).uuid);
    assert.equal(recents.at(-1).uuid, station(1).uuid);
    assert.equal(new Set(ids(recents)).size, 30);
});

test('saved station data is normalized and validated without replacing the first duplicate', () => {
    const one = { ...station(1), name: '  <Station>  ', tags: ' jazz ', geo_lat: 0, geo_long: 180, injected: true };
    const duplicate = { ...station(1), name: 'Duplicate', uuid: station(1).uuid.toUpperCase() };
    const invalid = { ...station(2), url: 'file:///etc/passwd' };
    const last = { ...station(3), geo_lat: 1000, geo_long: 0, countrycode: 'au' };
    const saved = logic.readLibrary(file([one, duplicate, invalid, last], [last, one, duplicate], last));
    assert.deepEqual(ids(saved.favorites), ids([one, last]));
    assert.deepEqual(ids(saved.recents), ids([last, one]));
    assert.equal(saved.favorites[0].name, '<Station>');
    assert.equal(saved.favorites[0].tags, 'jazz');
    assert.equal(saved.favorites[0].geo_lat, 0);
    assert.equal(saved.favorites[0].geo_long, 180);
    assert.ok(!('injected' in saved.favorites[0]));
    assert.ok(!('geo_lat' in saved.lastStation));
    assert.equal(saved.lastStation.countrycode, 'AU');
    assert.equal(logic.readLibrary(file([], [], invalid)).lastStation, null);
});

test('corrupt, unsupported and oversized files yield an empty library', () => {
    const empty = { favorites: [], recents: [], lastStation: null };
    for (const input of ['{"version":', '[]', '{"version":2,"favorites":[],"recents":[]}',
        '{"version":1,"favorites":{},"recents":[]}', file([], [], null) + ' '.repeat(logic.LIBRARY_BYTES)]) {
        assert.deepEqual(logic.readLibrary(input), empty);
    }
    const rows = Array.from({ length: 250 }, (_, i) => station(i));
    const bounded = logic.readLibrary(file(rows, rows, null));
    assert.equal(bounded.favorites.length, 200);
    assert.equal(bounded.recents.length, 30);
});
