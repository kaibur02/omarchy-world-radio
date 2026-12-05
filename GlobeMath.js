.pragma library

var DEG = Math.PI / 180;
var TURN = 2 * Math.PI;
var EPSILON = 1e-10;

function wrapLon(lon) {
    return ((lon + 180) % 360 + 360) % 360 - 180;
}

function unitVector(lat, lon) {
    var phi = lat * DEG, lambda = lon * DEG;
    var cosLat = Math.cos(phi);
    return {
        x: cosLat * Math.cos(lambda),
        y: cosLat * Math.sin(lambda),
        z: Math.sin(phi)
    };
}

// Angles are degrees. All projected points are in pixels relative to the
// globe center, with y increasing down. Depth z stays in unit-sphere space.
function createProjection(centerLat, centerLon, radius, zoom) {
    var phi = centerLat * DEG, lambda = centerLon * DEG;
    var sinLat = Math.sin(phi), cosLat = Math.cos(phi);
    var sinLon = Math.sin(lambda), cosLon = Math.cos(lambda);
    var scale = radius * (zoom === undefined ? 1 : zoom);
    return {
        radius: scale,
        eastX: -sinLon, eastY: cosLon,
        southX: sinLat * cosLon, southY: sinLat * sinLon, southZ: -cosLat,
        frontX: cosLat * cosLon, frontY: cosLat * sinLon, frontZ: sinLat
    };
}

function projectVector(view, x, y, z) {
    return {
        x: view.radius * (view.eastX * x + view.eastY * y),
        y: view.radius * (view.southX * x + view.southY * y + view.southZ * z),
        z: view.frontX * x + view.frontY * y + view.frontZ * z
    };
}

function project(view, lat, lon) {
    var vector = unitVector(lat, lon);
    return projectVector(view, vector.x, vector.y, vector.z);
}

function inverseProject(view, x, y) {
    if (view.radius <= 0 || !isFinite(x) || !isFinite(y))
        return null;
    var east = x / view.radius, south = y / view.radius;
    var distanceSquared = east * east + south * south;
    if (distanceSquared > 1 + EPSILON)
        return null;
    var front = Math.sqrt(Math.max(0, 1 - distanceSquared));
    return {
        lat: Math.asin(Math.max(-1, Math.min(1, south * view.southZ + front * view.frontZ))) / DEG,
        lon: Math.atan2(east * view.eastY + south * view.southY + front * view.frontY,
                        east * view.eastX + south * view.southX + front * view.frontX) / DEG
    };
}

// Prepare once: cache the unit vectors for paint and an unwrapped ring for
// geographic hit tests. Keep an explicit polar closure only for hit testing.
function prepareRing(ring) {
    var world = [], geographic = [];
    var firstLon = ring[0] / 10, previousLon = firstLon;
    for (var i = 0; i < ring.length; i += 2) {
        var lon = ring[i] / 10, lat = ring[i + 1] / 10;
        var vector = unitVector(lat, lon);
        world.push(vector.x, vector.y, vector.z);
        previousLon += wrapLon(lon - previousLon);
        geographic.push(previousLon, lat);
    }

    var endLon = previousLon + wrapLon(firstLon - previousLon);
    var minLon = Infinity, maxLon = -Infinity, minLat = Infinity, maxLat = -Infinity;
    var polar = Math.abs(endLon - firstLon) > 180;
    if (polar) {
        // A ring winding around the world closes through the nearer pole.
        var sumLat = 0;
        for (var k = 1; k < geographic.length; k += 2)
            sumLat += geographic[k];
        var pole = sumLat < 0 ? -90 : 90;
        geographic.push(endLon, geographic[1], endLon, pole, firstLon, pole);
    }

    var area = 0;
    for (var j = 0, last = geographic.length - 2; j < geographic.length; last = j, j += 2) {
        var x = geographic[j], y = geographic[j + 1];
        minLon = Math.min(minLon, x);
        maxLon = Math.max(maxLon, x);
        minLat = Math.min(minLat, y);
        maxLat = Math.max(maxLat, y);
        area += geographic[last] * y - x * geographic[last + 1];
    }

    return {
        world: world, geographic: geographic, ccw: area > 0, polar: polar,
        minLon: minLon, maxLon: maxLon, minLat: minLat, maxLat: maxLat
    };
}

function projectRing(view, ring) {
    var world = ring.world;
    var points = new Array(world.length / 3);
    for (var i = 0, j = 0; i < world.length; i += 3, j++)
        points[j] = projectVector(view, world[i], world[i + 1], world[i + 2]);
    return points;
}

function limbPoint(a, b, radius) {
    var t = Math.abs(a.z) <= EPSILON ? 0 : Math.abs(b.z) <= EPSILON ? 1 : a.z / (a.z - b.z);
    var x = (1 - t) * a.x + t * b.x, y = (1 - t) * a.y + t * b.y;
    var angle = Math.atan2(y, x);
    return { x: radius * Math.cos(angle), y: radius * Math.sin(angle), z: 0 };
}

function limbAngle(point, ccw) {
    var angle = Math.atan2(point.y, point.x);
    return ccw ? -angle : angle;
}

// Limb crossings closer than this (radians, about a tenth of a pixel on a
// 100 px globe) are numerically ambiguous: a narrow spike of a ring can cross
// the limb twice within it, in either order.
var LIMB_TOLERANCE = 0.05;

function limbArc(exitAngle, entryAngle, ccw) {
    var sweep = ((entryAngle - exitAngle) % TURN + TURN) % TURN;
    // A tangent vertex can be both an exit and an entry, and a spike resolved
    // within the tolerance can leave an almost full turn. Skip those arcs:
    // a straight close is invisible, a wrong-way sweep floods the disc.
    if (sweep < LIMB_TOLERANCE || TURN - sweep < LIMB_TOLERANCE)
        return null;
    return { start: ccw ? -exitAngle : exitAngle, end: ccw ? -entryAngle : entryAngle, ccw: ccw };
}

// Total limb length covered by the arcs that would join each exit to the
// entry that follows it.
function limbSpan(crossings) {
    var span = 0, count = crossings.length;
    for (var i = 0; i < count; i++) {
        var exit = crossings[i], entry = crossings[(i + 1) % count];
        if (exit.entry || !entry.entry)
            continue;
        var sweep = ((entry.angle - exit.angle) % TURN + TURN) % TURN;
        if (sweep < LIMB_TOLERANCE || TURN - sweep < LIMB_TOLERANCE)
            continue;
        span += sweep;
    }
    return span;
}

function limbGap(a, b) {
    var gap = Math.abs(a.angle - b.angle);
    return Math.min(gap, TURN - gap);
}

// All chain endpoints on the limb, in winding order, with near-coincident
// pairs reordered so entries and exits alternate wherever a swap within the
// tolerance makes them do so.
function limbCrossings(chains, ccw) {
    var crossings = [];
    for (var c = 0; c < chains.length; c++) {
        var line = chains[c];
        crossings.push({ chain: c, entry: true, angle: limbAngle(line[0], ccw) },
                       { chain: c, entry: false, angle: limbAngle(line[line.length - 1], ccw) });
    }
    crossings.sort(function(a, b) { return a.angle - b.angle; });

    var count = crossings.length;
    for (var pass = 0; pass < count; pass++) {
        var swapped = false;
        for (var i = 0; i < count; i++) {
            var p = (i + count - 1) % count, q = i, r = (i + 1) % count;
            if (crossings[q].entry !== crossings[r].entry)
                continue;
            // Either end of the violation may be the misplaced crossing. Try
            // each swap that stays within the tolerance and keep the one that
            // leaves the least land along the limb.
            var swap = -1, least = Infinity;
            for (var side = 0; side < 2; side++) {
                var low = side === 0 ? p : r, high = (low + 1) % count;
                var a = crossings[low], b = crossings[high];
                if (a.entry === b.entry || limbGap(a, b) >= LIMB_TOLERANCE)
                    continue;
                crossings[low] = b;
                crossings[high] = a;
                var cost = limbSpan(crossings);
                crossings[low] = a;
                crossings[high] = b;
                if (cost < least) {
                    least = cost;
                    swap = low;
                }
            }
            if (swap < 0)
                continue;
            var other = (swap + 1) % count, held = crossings[swap];
            crossings[swap] = crossings[other];
            crossings[other] = held;
            swapped = true;
            break;
        }
        if (!swapped)
            break;
    }
    return crossings;
}

function alternate(crossings) {
    for (var i = 0; i < crossings.length; i++) {
        if (crossings[i].entry === crossings[(i + 1) % crossings.length].entry)
            return false;
    }
    return true;
}

// Fallback for crossings that cannot be made to alternate: sorted entries and
// exits matched by index. Always a valid permutation, so tracing terminates.
function pairBySortedIndex(chains, ccw, links, arcs) {
    var entries = [], exits = [];
    for (var c = 0; c < chains.length; c++) {
        var line = chains[c];
        entries.push({ index: c, angle: limbAngle(line[0], ccw) });
        exits.push({ index: c, angle: limbAngle(line[line.length - 1], ccw) });
    }
    entries.sort(function(a, b) { return a.angle - b.angle; });
    exits.sort(function(a, b) { return a.angle - b.angle; });

    var offset = 0;
    while (offset < entries.length && entries[offset].angle < exits[0].angle - EPSILON)
        offset++;

    for (var e = 0; e < exits.length; e++) {
        var exit = exits[e], entry = entries[(offset + e) % entries.length];
        links[exit.index] = entry.index;
        arcs[exit.index] = limbArc(exit.angle, entry.angle, ccw);
    }
}

// Returns an array of closed contours. Each contour is an ordered array of
// { points, arc } chains. Draw each chain's points, then its arc to the next
// chain (if present). Arc fields are Canvas radians: { start, end, ccw }.
// Fill each country with the even-odd rule so interior rings cut holes.
// ccw comes from prepareRing and radius is createProjection(...).radius.
function clipRing(points, radius, ccw) {
    var hidden = -1;
    for (var i = 0; i < points.length; i++) {
        if (points[i].z <= EPSILON) {
            hidden = i;
            break;
        }
    }
    if (hidden < 0)
        return points.length >= 3 ? [[{ points: points, arc: null }]] : [];

    var chains = [], chain = null;
    var previous = points[hidden];
    for (var step = 1; step <= points.length; step++) {
        var point = points[(hidden + step) % points.length];
        if (point.z > EPSILON) {
            if (!chain)
                chain = [limbPoint(previous, point, radius)];
            chain.push(point);
        } else if (chain) {
            chain.push(limbPoint(previous, point, radius));
            chains.push(chain);
            chain = null;
        }
        previous = point;
    }
    if (!chains.length)
        return [];

    // Entry and exit angles alternate around the limb of a simple ring.
    // Pair each exit with the next entry in winding order. Traversing those
    // links produces one contour per connected visible part of the ring.
    var links = [], arcs = [];
    var crossings = limbCrossings(chains, ccw);
    if (alternate(crossings)) {
        var count = crossings.length;
        for (var k = 0; k < count; k++) {
            var exit = crossings[k];
            if (exit.entry)
                continue;
            var entry = crossings[(k + 1) % count];
            links[exit.chain] = entry.chain;
            arcs[exit.chain] = limbArc(exit.angle, entry.angle, ccw);
        }
    } else {
        pairBySortedIndex(chains, ccw, links, arcs);
    }

    var contours = [];
    for (var s = 0; s < chains.length; s++) {
        if (!chains[s])
            continue;
        var contour = [], index = s;
        do {
            contour.push({ points: chains[index], arc: arcs[index] });
            chains[index] = null;
            index = links[index];
        } while (index !== s);
        contours.push(contour);
    }
    return contours;
}

function prepareCountries(countries) {
    return countries.map(function(country) {
        return { country: country, rings: country.rings.map(prepareRing) };
    });
}

function ringContainment(ring, lat, lon) {
    if (lat < ring.minLat - EPSILON || lat > ring.maxLat + EPSILON)
        return 0;
    var midpoint = (ring.minLon + ring.maxLon) / 2;
    var x = midpoint + wrapLon(lon - midpoint);
    if (x < ring.minLon - EPSILON || x > ring.maxLon + EPSILON)
        return 0;
    var points = ring.geographic, inside = false;
    for (var i = 0, j = points.length - 2; i < points.length; j = i, i += 2) {
        var ax = points[j], ay = points[j + 1], bx = points[i], by = points[i + 1];
        if (Math.abs((bx - ax) * (lat - ay) - (by - ay) * (x - ax)) <= EPSILON
                && x >= Math.min(ax, bx) - EPSILON && x <= Math.max(ax, bx) + EPSILON
                && lat >= Math.min(ay, by) - EPSILON && lat <= Math.max(ay, by) + EPSILON)
            return ring.polar ? 1 : 2;
        if ((ay > lat) !== (by > lat) && x < ax + (bx - ax) * (lat - ay) / (by - ay))
            inside = !inside;
    }
    return inside ? 1 : 0;
}

// Returns the ISO code, or null for ocean and points outside the projected disk.
function hitCountry(view, countries, x, y) {
    var location = inverseProject(view, x, y);
    if (!location)
        return null;
    for (var i = 0; i < countries.length; i++) {
        var candidate = countries[i], inside = false;
        for (var j = 0; j < candidate.rings.length; j++) {
            var result = ringContainment(candidate.rings[j], location.lat, location.lon);
            if (result === 2)
                return candidate.country.iso;
            if (result === 1)
                inside = !inside;
        }
        if (inside)
            return candidate.country.iso;
    }
    return null;
}

// Interpolate over a shortest great-circle arc, with deterministic eastward
// travel when the endpoints are exactly antipodal.
function greatCircle(latA, lonA, latB, lonB, progress) {
    if (progress <= 0)
        return { lat: latA, lon: lonA };
    if (progress >= 1)
        return { lat: latB, lon: lonB };

    var a = unitVector(latA, lonA), b = unitVector(latB, lonB);
    var dot = a.x * b.x + a.y * b.y + a.z * b.z;
    var nx = a.y * b.z - a.z * b.y, ny = a.z * b.x - a.x * b.z, nz = a.x * b.y - a.y * b.x;
    var length = Math.sqrt(nx * nx + ny * ny + nz * nz);
    var tx, ty, tz;
    if (length < 1e-14) {
        if (dot > 0)
            return { lat: latA, lon: lonA };
        tx = -Math.sin(lonA * DEG);
        ty = Math.cos(lonA * DEG);
        tz = 0;
    } else {
        tx = (ny * a.z - nz * a.y) / length;
        ty = (nz * a.x - nx * a.z) / length;
        tz = (nx * a.y - ny * a.x) / length;
    }
    var angle = progress * Math.atan2(length, dot);
    var cos = Math.cos(angle), sin = Math.sin(angle);
    var x = a.x * cos + tx * sin, y = a.y * cos + ty * sin, z = a.z * cos + tz * sin;
    return { lat: Math.atan2(z, Math.sqrt(x * x + y * y)) / DEG, lon: Math.atan2(y, x) / DEG };
}
