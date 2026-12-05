import QtQuick
import Quickshell.Io
import "Model.js" as Model
import "RadioLogic.js" as Logic

// Directory requests and caches never initiate playback.
QtObject {
  id: root

  property var countries: []
  property var stations: []
  property string selectedIso: ""
  property string selectedName: ""
  property bool loadingCountries: false
  property bool loadingStations: false
  property string countryError: ""
  property string stationError: ""
  property string unknownStationName: ""

  property var stationCache: ({})
  property double countriesSavedAt: 0
  property bool cacheRead: false
  property int generation: 0
  property var requests: ({})
  property var pendingWrites: ({})

  // Omarchy's recursive plugin watcher ignores __pycache__. The cache still
  // lives inside the plugin, so an ordinary plugin removal cleans it up.
  readonly property string cachePath: decodeURIComponent(
    String(Qt.resolvedUrl("__pycache__/.cache")).replace(/^file:\/\//, ""))
  readonly property string discoveryUrl: "https://all.api.radio-browser.info/json/servers"

  signal stationsReady(string iso, var list, int intent, bool preview)

  property Component commandRunner: Component {
    Process {
      id: process
      property var finished
      stdout: StdioCollector { id: output }
      stderr: StdioCollector {}
      onExited: function (code, status) {
        const callback = process.finished;
        process.destroy();
        if (callback) callback(code === 0 && status === 0 ? output.text : null);
      }
    }
  }

  function beginRequest(key) {
    cancelRequest(key);
    generation = Logic.nextToken(generation);
    const job = { token: generation, process: null };
    requests[key] = job;
    return job;
  }

  function currentRequest(key, job) {
    return requests[key] && Logic.isCurrent(job.token, requests[key].token);
  }

  function cancelRequest(key) {
    const job = requests[key];
    delete requests[key];
    if (job && job.process) {
      job.process.finished = null;
      job.process.running = false;
      job.process.destroy();
    }
  }

  function runCommand(key, job, args, finished) {
    const process = commandRunner.createObject(root, { command: args, finished: function (text) {
      if (!currentRequest(key, job)) return;
      job.process = null;
      finished(text);
    } });
    job.process = process;
    process.running = true;
  }

  function requestJson(key, job, url, maxBytes, finished) {
    // Qt XHR cannot cap received bytes. Stock curl caps even a chunked body
    // (and the whole transfer time) before it reaches the QML collector.
    runCommand(key, job, ["curl", "--disable", "--silent", "--fail", "--globoff",
      "--proto", "=https", "--connect-timeout", "3", "--max-time", "5",
      "--max-filesize", String(maxBytes), "--user-agent", Model.UA,
      "--write-out", "\n%{http_code}", "--url", url], function (output) {
      if (!output || !output.endsWith("\n200")) { finished(null); return; }
      finished(Logic.parseJson(output.slice(0, -4), maxBytes));
    });
  }

  function queryMirrors(key, job, makeUrl, maxBytes, validate, finished) {
    const mirrors = Logic.mirrorOrder(Logic.discoveredMirrors, Model.MIRRORS, Math.floor(Math.random() * 1024));
    let index = 0;
    function tryNext() {
      requestJson(key, job, makeUrl(mirrors[index++]), maxBytes, function (payload) {
        const result = payload === null ? null : validate(payload);
        if (result === null && index < mirrors.length) { tryNext(); return; }
        delete requests[key];
        finished(result);
      });
    }
    tryNext();
  }

  function readCacheFile(job, name, finished) {
    runCommand("cache", job, ["timeout", "2", "head", "-c", String(Logic.CACHE_BYTES + 1),
      "--", cachePath + "/" + name], finished);
  }

  function saveCacheFile(name, value) {
    const data = JSON.stringify(value);
    if (Logic.utf8Size(data) > Logic.CACHE_BYTES) return;
    const key = "write:" + name;
    if (requests[key]) { pendingWrites[name] = value; return; }
    const job = beginRequest(key);
    // Pass data as an argument to a fixed script, and replace the cache
    // atomically so simultaneous widget instances never read a partial file.
    runCommand(key, job, ["sh", "-c",
      'set -eu; umask 077; mkdir -p -- "$1"; tmp=$(mktemp -- "$1/.tmp.XXXXXXXX")\n'
      + 'trap \'rm -f -- "$tmp"\' EXIT; printf "%s" "$3" > "$tmp"; mv -fT -- "$tmp" "$1/$2"',
      "radio-cache", cachePath, name, data], function () {
      delete requests[key];
      if (!(name in pendingWrites)) return;
      const pending = pendingWrites[name];
      delete pendingWrites[name];
      saveCacheFile(name, pending);
    });
  }

  function ensureData(force) {
    // A preview can supply its own sample directory.
    if (!force && !cacheRead && countries.length > 0 && countriesSavedAt === 0) return;
    if (cacheRead) { refresh(force); return; }
    if (requests.cache) return;
    const job = beginRequest("cache");
    readCacheFile(job, "countries.json", function (text) {
      const cache = Logic.readCountryCache(text, Date.now());
      if (cache) {
        countries = cache.countries;
        countriesSavedAt = cache.savedAt;
      }
      readCacheFile(job, "mirrors.json", function (mirrorText) {
        delete requests.cache;
        cacheRead = true;
        Logic.restoreDiscovery(Logic.readMirrorCache(mirrorText, Date.now()));
        refresh(force);
      });
    });
  }

  function refresh(force) {
    refreshMirrors();
    if (countries.length > 0 && !requests.stations) loadSelection();
    if (!requests.countries && (force || !Logic.isFresh(countriesSavedAt, Date.now()))) fetchCountries();
  }

  function refreshMirrors() {
    const now = Date.now();
    if (!Logic.claimDiscovery(now)) return;
    saveCacheFile("mirrors.json", { attemptedAt: now, mirrors: Logic.discoveredMirrors });
    const job = beginRequest("discovery");
    requestJson("discovery", job, discoveryUrl, 16 * 1024, function (payload) {
      delete requests.discovery;
      const mirrors = Logic.mirrorList(payload, true) || [];
      Logic.discoveredMirrors = mirrors;
      saveCacheFile("mirrors.json", { attemptedAt: now, mirrors: mirrors });
    });
  }

  function fetchCountries() {
    const job = beginRequest("countries");
    loadingCountries = true;
    countryError = "";
    queryMirrors("countries", job, Model.countriesUrl, 256 * 1024,
      function (payload) { return Logic.countryList(payload, true); }, function (list) {
        loadingCountries = false;
        if (!list) { countryError = "directory.countriesError"; return; }
        countriesSavedAt = Date.now();
        countries = list;
        saveCacheFile("countries.json", { savedAt: countriesSavedAt, countries: list });
        if (!selectedIso) loadSelection();
      });
  }

  function loadSelection() {
    const country = countries.find(function (item) { return item.iso === selectedIso; }) || countries[0];
    if (country) selectCountry(country.iso, country.name, 0, false);
  }

  function selectCountry(iso, name, intent, preview) {
    iso = Logic.countryIso(iso);
    if (!iso || !name) return;
    const pending = requests.stations;
    if (pending && pending.iso === iso) {
      pending.intent = intent;
      pending.preview = preview;
      return;
    }

    cancelRequest("stations");
    selectedIso = iso;
    selectedName = name;
    stationError = "";
    const cached = stationCache[iso];
    stations = cached || [];
    loadingStations = !cached;
    if (cached) { stationsReady(iso, cached, intent, preview); return; }

    const job = beginRequest("stations");
    job.iso = iso;
    job.intent = intent;
    job.preview = preview;
    queryMirrors("stations", job, function (base) {
      return Model.stationsByCountryUrl(base, iso, Logic.MAX_STATIONS);
    }, 256 * 1024, function (payload) {
      if (!Array.isArray(payload) || payload.length > Logic.MAX_STATIONS) return null;
      const seen = new Set();
      return payload.map(function (row) { return Model.cleanStation(row, iso, root.unknownStationName); })
        .filter(function (station) {
          if (!station || seen.has(station.uuid)) return false;
          seen.add(station.uuid);
          return true;
        });
    }, function (list) {
      loadingStations = false;
      if (!list) {
        stationError = "directory.stationsError";
        stationsReady(iso, [], job.intent, job.preview);
        return;
      }
      stationCache[iso] = list;
      stations = list;
      stationsReady(iso, list, job.intent, job.preview);
    });
  }

  function cancelBrowse() {
    cancelRequest("cache");
    cancelRequest("discovery");
    cancelRequest("countries");
    cancelRequest("stations");
    loadingCountries = false;
    loadingStations = false;
  }

  function reload() {
    cancelBrowse();
    cancelRequest("click");
    stationCache = ({});
    stations = [];
    ensureData(true);
  }

  function reportClick(station) {
    const uuid = station && Logic.stationId(station.uuid);
    if (!uuid) return;
    const job = beginRequest("click");
    queryMirrors("click", job, function (base) { return Model.clickUrl(base, uuid); }, 16 * 1024,
      function (payload) { return payload; }, function () {});
  }
}
