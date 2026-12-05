.pragma library

var DAY_MS = 24 * 60 * 60 * 1000;
var CACHE_BYTES = 96 * 1024;
var MAX_COUNTRIES = 256;
var MAX_STATIONS = 30;
var MAX_MIRRORS = 8;
var MAX_FAVORITES = 200;
var MAX_RECENTS = 30;
var LIBRARY_BYTES = 4 * 1024 * 1024;

var lastDiscoveryAttempt = 0;
var discoveredMirrors = [];
var sharedLibrary = null;
var libraryUsers = 0;

// Omarchy creates a Widget on each bar surface. Share the file owner across
// those instances so their edits never overwrite separate in-memory snapshots.
function acquireLibrary(source, stateDir) {
  if (!sharedLibrary) {
    const component = Qt.createComponent(source);
    sharedLibrary = component.createObject(null, { stateDir: stateDir });
  }
  if (sharedLibrary) libraryUsers++;
  return sharedLibrary;
}

function releaseLibrary(store) {
  if (!store || --libraryUsers !== 0) return;
  store.flush();
  sharedLibrary = null;
  store.destroy();
}

function nextToken(previous) {
  return previous >= 2147483647 ? 1 : previous + 1;
}

function isCurrent(token, current) {
  return token > 0 && token === current;
}

function shouldAutoplay(token, current, opened, preview, hoverEnabled) {
  return opened && isCurrent(token, current) && (!preview || hoverEnabled);
}

function boundedString(value, max) {
  if (typeof value !== "string" || /[\x00-\x1f\x7f]/.test(value)) return "";
  return value.trim().slice(0, max).trim();
}

function stationId(value) {
  return typeof value === "string" && /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(value)
    ? value.toLowerCase() : "";
}

function streamUrl(value) {
  if (typeof value !== "string" || value.length > 2048) return "";
  const url = value.trim();
  // An HTTP(S) URL with a host, no user info, raw controls, or backslashes.
  const match = /^https?:\/\/(\[[a-f0-9:.]+\]|[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?)(?::([0-9]{1,5}))?(?:[/?#][^\s\\]*)?$/i.exec(url);
  if (!match || /[\x00-\x20\x7f]/.test(url) || (match[2] && (+match[2] < 1 || +match[2] > 65535)))
    return "";
  return url;
}

function countryIso(value) {
  return typeof value === "string" && /^[a-z]{2}$/i.test(value) ? value.toUpperCase() : "";
}

function count(value, max) {
  return Number.isSafeInteger(value) && value >= 0 && value <= max ? value : 0;
}

function cleanStationRecord(row) {
  if (!row) return null;
  const uuid = stationId(row.uuid);
  const url = streamUrl(row.url);
  const name = boundedString(row.name, 80);
  if (!uuid || !url || !name) return null;
  const station = {
    uuid: uuid,
    name: name,
    url: url,
    codec: boundedString(row.codec, 16).toUpperCase().slice(0, 16),
    bitrate: count(row.bitrate, 100000),
    country: boundedString(row.country, 120),
    countrycode: countryIso(row.countrycode),
    state: boundedString(row.state, 80),
    language: boundedString(row.language, 24),
    votes: count(row.votes, 1000000000),
    clicks: count(row.clicks, 1000000000),
    favicon: streamUrl(row.favicon),
    tags: boundedString(row.tags, 256)
  };
  if (Number.isFinite(row.geo_lat) && Math.abs(row.geo_lat) <= 90
      && Number.isFinite(row.geo_long) && Math.abs(row.geo_long) <= 180) {
    station.geo_lat = row.geo_lat;
    station.geo_long = row.geo_long;
  }
  return station;
}

function readStationList(rows, limit) {
  const stations = [];
  const seen = new Set();
  for (const row of rows.slice(0, limit)) {
    const station = cleanStationRecord(row);
    if (!station || seen.has(station.uuid)) continue;
    seen.add(station.uuid);
    stations.push(station);
  }
  return stations;
}

function readLibrary(text) {
  const value = parseJson(text, LIBRARY_BYTES);
  if (!value || value.version !== 1 || !Array.isArray(value.favorites) || !Array.isArray(value.recents))
    return { favorites: [], recents: [], lastStation: null };
  return {
    favorites: readStationList(value.favorites, MAX_FAVORITES),
    recents: readStationList(value.recents, MAX_RECENTS),
    lastStation: cleanStationRecord(value.lastStation)
  };
}

function rememberStation(stations, station, limit) {
  return [station].concat(stations.filter(function (item) { return item.uuid !== station.uuid; }))
    .slice(0, limit);
}

function toggleFavorite(stations, station) {
  const remaining = stations.filter(function (item) { return item.uuid !== station.uuid; });
  return remaining.length < stations.length ? remaining : [station].concat(stations).slice(0, MAX_FAVORITES);
}

function apiCountryCount(value) {
  return typeof value === "string" && /^\d{1,7}$/.test(value) ? Number(value) : value;
}

function countryList(rows, fromApi) {
  if (!Array.isArray(rows) || rows.length === 0 || rows.length > MAX_COUNTRIES) return null;
  const result = [];
  const seen = new Set();
  for (const row of rows) {
    const iso = row && countryIso(fromApi ? row.iso_3166_1 : row.iso);
    const name = row && boundedString(row.name, 120);
    const total = row && (fromApi ? apiCountryCount(row.stationcount) : row.count);
    if (!iso || !name || name !== row.name || !count(total, 1000000) || seen.has(iso)) {
      if (!fromApi) return null;
      continue;
    }
    seen.add(iso);
    result.push({ name: name, iso: iso, count: total });
  }
  return result.length ? result.sort(function (a, b) { return b.count - a.count; }) : null;
}

function utf8Size(text) {
  let bytes = 0;
  for (const char of text) {
    const point = char.codePointAt(0);
    bytes += point < 0x80 ? 1 : point < 0x800 ? 2 : point < 0x10000 ? 3 : 4;
  }
  return bytes;
}

function parseJson(text, maxSize) {
  if (typeof text !== "string" || !text.length || text.length > maxSize || utf8Size(text) > maxSize) return null;
  try { return JSON.parse(text); }
  catch (error) { return null; }
}

function timestamp(value, now) {
  return Number.isSafeInteger(value) && value > 0 && value <= now ? value : 0;
}

function isFresh(value, now) {
  return timestamp(value, now) !== 0 && now - value < DAY_MS;
}

function readCountryCache(text, now) {
  const value = parseJson(text, CACHE_BYTES);
  if (!value || !timestamp(value.savedAt, now)) return null;
  const countries = countryList(value.countries, false);
  return countries ? { savedAt: value.savedAt, countries: countries } : null;
}

function mirrorList(rows, fromApi) {
  if (!Array.isArray(rows) || rows.length > MAX_MIRRORS * (fromApi ? 4 : 1)) return null;
  const result = [];
  for (const row of rows) {
    const value = fromApi ? row && row.name : row;
    const host = typeof value === "string" && (fromApi ? value : value.replace(/^https:\/\//, ""));
    if (!host || !/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.api\.radio-browser\.info$/i.test(host)
        || (!fromApi && value !== "https://" + host)) {
      if (!fromApi) return null;
      continue;
    }
    const base = "https://" + host.toLowerCase();
    if (result.indexOf(base) === -1 && result.length < MAX_MIRRORS) result.push(base);
  }
  return result;
}

function readMirrorCache(text, now) {
  const data = parseJson(text, CACHE_BYTES);
  if (!data || !timestamp(data.attemptedAt, now)) return null;
  const mirrors = mirrorList(data.mirrors, false);
  return mirrors ? { attemptedAt: data.attemptedAt, mirrors: mirrors } : null;
}

function restoreDiscovery(cache) {
  if (!cache || cache.attemptedAt <= lastDiscoveryAttempt) return;
  lastDiscoveryAttempt = cache.attemptedAt;
  discoveredMirrors = cache.mirrors;
}

function claimDiscovery(now) {
  if (isFresh(lastDiscoveryAttempt, now)) return false;
  lastDiscoveryAttempt = now;
  return true;
}

function mirrorOrder(discovered, builtIn, start) {
  const unique = Array.from(new Set(discovered.concat(builtIn))).slice(0, MAX_MIRRORS + builtIn.length);
  const offset = start % (unique.length || 1);
  return unique.slice(offset).concat(unique.slice(0, offset));
}

function nextStation(queue, station) {
  const index = queue.findIndex(function (item) { return station && item.uuid === station.uuid; });
  return index >= 0 && index + 1 < queue.length ? queue[index + 1] : null;
}

function previousStation(history, station) {
  const index = history.findIndex(function (item) { return station && item.uuid === station.uuid; });
  return station ? history[index + 1] || null : null;
}

function trackTitle(value, stationName) {
  const title = boundedString(value, 240);
  if (!stationName) return title;
  const name = stationName.toLowerCase();
  const lower = title.toLowerCase();
  if (lower === name) return "";
  for (const separator of [" - ", " – ", " — ", ": "]) {
    if (lower.startsWith(name + separator)) return title.slice(stationName.length + separator.length).trim();
  }
  return title;
}

// Older shell tooltips can interpret markup supplied by a station.
function safeTooltip(text) {
  return text.replace(/</g, "‹").replace(/>/g, "›");
}
