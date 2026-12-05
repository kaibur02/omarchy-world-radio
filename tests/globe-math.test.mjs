import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { performance } from 'node:perf_hooks';

function loadLibrary(file, names) {
    const source = readFileSync(new URL(`../${file}`, import.meta.url), 'utf8')
        .replace(/^\.pragma library\r?\n/, '');
    const module = `${source}\nexport { ${names.join(', ')} };`;
    return import(`data:text/javascript;base64,${Buffer.from(module).toString('base64')}`);
}

const mathNames = [
    'createProjection', 'project', 'inverseProject', 'prepareCountries',
    'projectRing', 'clipRing', 'hitCountry', 'greatCircle', 'wrapLon',
];
const {
    createProjection, project, inverseProject, prepareCountries,
    projectRing, clipRing, hitCountry, greatCircle, wrapLon,
} = await loadLibrary('GlobeMath.js', mathNames);
const { countries } = await loadLibrary('CountryData.js', ['countries']);
const turn = 2 * Math.PI;

function near(actual, expected, tolerance = 1e-8) {
    assert.ok(Math.abs(actual - expected) < tolerance, actual + ' ≈ ' + expected);
}

var view = createProjection(34, 179, 100, 1.7);
var origin = project(view, 34, 179);
near(origin.x, 0);
near(origin.y, 0);
near(origin.z, 1);
var sample = project(view, 48, -170);
var inverse = inverseProject(view, sample.x, sample.y);
near(inverse.lat, 48);
near(inverse.lon, -170);
assert.ok(project(view, -34, -1).z < 0);
assert.equal(view.radius, 170);
assert.equal(inverseProject(view, 171, 0), null);
assert.ok(inverseProject(view, 170, 0));

var radius = 100;
function point(angle, depth) {
    var distance = radius * Math.sqrt(1 - depth * depth);
    return { x: distance * Math.cos(angle), y: distance * Math.sin(angle), z: depth };
}
function clip(coordinates, ccw = false) {
    return clipRing(coordinates.map(([a, z]) => point(a, z)), radius, ccw);
}
function verifyContours(contours) {
    for (const contour of contours) {
        for (let i = 0; i < contour.length; i++) {
            const chain = contour[i];
            const from = chain.points.at(-1);
            const to = contour[(i + 1) % contour.length].points[0];
            assert.ok(chain.points.every(p => p.z >= 0));
            if (chain.arc) {
                near(Math.hypot(from.x, from.y), radius);
                near(Math.hypot(to.x, to.y), radius);
                near(radius * Math.cos(chain.arc.start), from.x);
                near(radius * Math.sin(chain.arc.start), from.y);
                near(radius * Math.cos(chain.arc.end), to.x);
                near(radius * Math.sin(chain.arc.end), to.y);
            } else if (contour.length > 1) {
                near(from.x, to.x);
                near(from.y, to.y);
            }
        }
    }
}

const visible = clip([[0, .1], [.1, .1], [.1, .2], [0, .2]]);
assert.equal(visible.length, 1);
assert.equal(visible[0][0].points.length, 4);
assert.equal(visible[0][0].arc, null);
assert.deepEqual(clip([[0, -.1], [.1, -.1], [.1, -.2], [0, -.2]]), []);

// The polygon starts visible. Its exit and entry straddle atan2's seam.
const two = [[3.25, .2], [3.05, .2], [3.05, -.2], [3.25, -.2]];
for (const [coordinates, ccw] of [[two, false], [two.slice().reverse(), true]]) {
    const contours = clip(coordinates, ccw);
    assert.equal(contours.length, 1);
    assert.equal(contours[0].length, 1);
    const arc = contours[0][0].arc;
    assert.equal(arc.ccw, ccw);
    near(((ccw ? arc.start - arc.end : arc.end - arc.start) + turn) % turn, .2);
    verifyContours(contours);
}

// Four limb crossings on a U. The hidden bridge leaves two visible pieces.
const split = [[0, -.3], [.6, -.3], [.6, .3], [.45, .3],
               [.45, -.1], [.15, -.1], [.15, .3], [0, .3]];
const pieces = clip(split);
assert.deepEqual(pieces.map(contour => contour.length), [1, 1]);
verifyContours(pieces);
for (const [start, end] of [[.45, .6], [0, .15]]) {
    assert.ok(pieces.some(([{ arc }]) => Math.abs(arc.start - start) < 1e-8
        && Math.abs(arc.end - end) < 1e-8));
}

// Six crossings. The bridge is visible, so three chains form one contour.
const joined = [[0, -.2], [.1, -.2], [.1, .15], [.2, .15], [.2, -.2],
                [.3, -.2], [.3, .15], [.4, .15], [.4, -.2], [.5, -.2],
                [.5, .4], [0, .4]];
for (const coordinates of [joined, joined.slice(4).concat(joined.slice(0, 4))]) {
    const contours = clip(coordinates);
    assert.deepEqual(contours.map(contour => contour.length), [3]);
    verifyContours(contours);
    for (const { arc } of contours[0])
        near(arc.end - arc.start, .1);
}

const tangentShape = [[0, -.2], [.5, -.2], [.5, .4], [.25, 0], [0, .4]];
for (const offset of [0, Math.PI - .25]) {
    const tangent = clip(tangentShape.map(([angle, depth]) => [angle + offset, depth]));
    assert.deepEqual(tangent.map(contour => contour.length), [1, 1]);
    assert.ok(tangent.every(([chain]) => chain.arc));
    verifyContours(tangent);
}

const baked = prepareCountries(countries);
function hit(lat, lon, centerLat = lat, centerLon = lon) {
    var camera = createProjection(centerLat, centerLon, radius, 1.6);
    var point = project(camera, lat, lon);
    assert.ok(point.z > 0);
    return hitCountry(camera, baked, point.x, point.y);
}
for (const [lat, lon, iso] of [
    [51.5074, -.1278, 'GB'], [35.6762, 139.6503, 'JP'], [-33.8688, 151.2093, 'AU'],
    [38.9072, -77.0369, 'US'], [-23.5505, -46.6333, 'BR'], [-29.61, 28.23, 'LS'],
    [67.5, -179.4, 'RU'], [67.5, 179.4, 'RU'], [67.5, 180, 'RU'],
    [-17.76, 178.45, 'FJ'], [-16.32, -179.96, 'FJ'], [-16.32, 179.75, 'FJ'],
    [-16.32, 180, 'FJ'], [-89.8, 179, 'AQ'], [-89.8, -179, 'AQ'],
    [-90, 180, 'AQ'], [-81, 0, 'AQ'], [-25, -140, null]
]) {
    assert.equal(hit(lat, lon, lat + 2, lon - 20), iso, lat + ', ' + lon);
}
assert.equal(hitCountry(view, baked, 171, 0), null);

var seam = prepareCountries([{ iso: 'XX', rings: [[
    1790, -10, -1790, -10, -1790, 10, 1790, 10
]] }]);
assert.equal(hitCountry(createProjection(0, 180, radius), seam, 0, 0), 'XX');
assert.equal(hitCountry(createProjection(0, 0, radius), seam, 0, 0), null);
var polarView = createProjection(-60, 170, radius);
var antarctica = baked.find(item => item.country.iso === 'AQ').rings.find(ring => ring.polar);
assert.ok(antarctica);
var antarcticContours = clipRing(projectRing(polarView, antarctica), radius, antarctica.ccw);
assert.equal(antarcticContours.length, 1);
assert.equal(antarcticContours[0][0].arc, null);
var equatorialView = createProjection(0, 0, radius);
var clippedAntarctica = clipRing(projectRing(equatorialView, antarctica), radius, antarctica.ccw);
assert.ok(clippedAntarctica.some(contour => contour.some(chain => chain.arc)));
verifyContours(clippedAntarctica);

let vertices = 0;
for (const country of countries) {
    for (const ring of country.rings) {
        vertices += ring.length / 2;
        for (let i = 0; i < ring.length; i += 2) {
            const next = (i + 2) % ring.length;
            assert.ok(Number.isInteger(ring[i]) && Number.isInteger(ring[i+1]));
            const dx = wrapLon((ring[next] - ring[i]) / 10);
            const dy = (ring[next+1] - ring[i+1]) / 10;
            assert.ok(Math.hypot(dx, dy) <= 3, 'long edge in ' + country.iso);
        }
    }
}
assert.ok(vertices <= 5000);

const midpoint = greatCircle(0, 170, 0, -170, .5);
near(midpoint.lat, 0);
near(Math.abs(midpoint.lon), 180);
const high = greatCircle(45, -45, 45, 45, .5);
near(high.lon, 0);
near(high.lat, 54.735610317245346);
near(greatCircle(0, 0, 0, 180, .5).lon, 90);
assert.deepEqual(greatCircle(20, 10, 20, 10, .5), { lat: 20, lon: 10 });
assert.deepEqual(greatCircle(12, 13, 14, 15, 1), { lat: 14, lon: 15 });

const rings = baked.flatMap(item => item.rings);
const frames = 1000;
let contourCount = 0;
const start = performance.now();
for (let frame = 0; frame < frames; frame++) {
    const camera = createProjection(70 * Math.sin(frame / 67), frame * 1.37, 220, 1.5);
    for (const ring of rings)
        contourCount += clipRing(projectRing(camera, ring), camera.radius, ring.ccw).length;
}
const elapsed = performance.now() - start;
assert.ok(contourCount > 0);
console.log('Globe math checks passed (' + countries.length + ' countries, ' + vertices + ' vertices).');
console.log((elapsed / frames).toFixed(3) + ' ms/frame over ' + frames
            + ' frames (' + rings.length + ' rings/frame, projection + clipping).');
