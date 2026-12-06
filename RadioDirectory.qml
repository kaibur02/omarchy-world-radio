import QtQuick
import Quickshell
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
  property var searchResults: []
  property bool searching: false
  property string searchError: ""

  property var stationCache: ({})
  property double countriesSavedAt: 0
  property bool cacheRead: false
  property int generation: 0
  property var requests: ({})
  property bool cacheStarted: false
  property int cacheReadsRemaining: 2
  property bool refreshAfterCache: false
  property bool forceAfterCache: false

  readonly property string stateDir: {
    const home = Quickshell.env("HOME");
    return home && home.startsWith("/") ? home + "/.local/state/omarchy/world-radio" : "";
  }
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

  property BoundedStateRead countryCacheReader: BoundedStateRead {
    onFinished: function (code, text) { root.loadCountryCache(text); }
  }

  property BoundedStateRead mirrorCacheReader: BoundedStateRead {
    onFinished: function (code, text) { root.loadMirrorCache(text); }
  }

  // These are disposable caches; the readers above are the only read path.
  property FileView countryCacheFile: FileView {
    id: countryFile
    path: root.cacheStarted ? root.stateDir + "/countries.json" : ""
    preload: false
    atomicWrites: true
    printErrors: false
  }

  property FileView mirrorCacheFile: FileView {
    id: mirrorFile
    path: root.cacheStarted ? root.stateDir + "/mirrors.json" : ""
    preload: false
    atomicWrites: true
    printErrors: false
  }

  function loadCountryCache(text) {
    const cache = Logic.readCountryCache(text, Date.now());
    if (cache) {
      countries = cache.countries;
      countriesSavedAt = cache.savedAt;
    }
    cacheFileLoaded();
  }

  function loadMirrorCache(text) {
    Logic.restoreDiscovery(Logic.readMirrorCache(text, Date.now()));
    cacheFileLoaded();
  }

  function cacheFileLoaded() {
    if (--cacheReadsRemaining !== 0) return;
    Qt.callLater(finishCacheRead);
  }

  function finishCacheRead() {
    cacheRead = true;
    if (!refreshAfterCache) return;
    const force = forceAfterCache;
    refreshAfterCache = false;
    forceAfterCache = false;
    refresh(force);
  }

  function saveCacheFile(file, value) {
    if (!file.path) return;
    const data = JSON.stringify(value);
    if (Logic.utf8Size(data) <= Logic.CACHE_BYTES) file.setText(data);
  }

  function ensureData(force) {
    // A preview can supply its own sample directory.
    if (!force && !cacheRead && countries.length > 0 && countriesSavedAt === 0) return;
    if (cacheRead || !stateDir) { refresh(force); return; }
    refreshAfterCache = true;
    forceAfterCache = forceAfterCache || force;
    if (cacheStarted) return;
    cacheStarted = true;
    countryCacheReader.read(stateDir + "/countries.json", Logic.CACHE_BYTES);
    mirrorCacheReader.read(stateDir + "/mirrors.json", Logic.CACHE_BYTES);
  }

  function refresh(force) {
    refreshMirrors();
    if (countries.length > 0 && !requests.stations) loadSelection();
    if (!requests.countries && (force || !Logic.isFresh(countriesSavedAt, Date.now()))) fetchCountries();
  }

  function refreshMirrors() {
    const now = Date.now();
    if (!Logic.claimDiscovery(now)) return;
    saveCacheFile(mirrorFile, { attemptedAt: now, mirrors: Logic.discoveredMirrors });
    const job = beginRequest("discovery");
    requestJson("discovery", job, discoveryUrl, 16 * 1024, function (payload) {
      delete requests.discovery;
      const mirrors = Logic.mirrorList(payload, true) || [];
      Logic.discoveredMirrors = mirrors;
      saveCacheFile(mirrorFile, { attemptedAt: now, mirrors: mirrors });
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
        saveCacheFile(countryFile, { savedAt: countriesSavedAt, countries: list });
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
      return Model.cleanStationList(payload, Logic.MAX_STATIONS, iso, root.unknownStationName);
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

  function cancelSearch() {
    for (const field of Model.SEARCH_FIELDS) cancelRequest("search:" + field);
    searchResults = [];
    searching = false;
    searchError = "";
  }

  function searchStations(query) {
    cancelSearch();
    const term = Model.encodeSearchTerm(query);
    if (!term) return;

    // The endpoint combines filters with AND. Query each field independently
    // so a plain search also matches tags and locations.
    searching = true;
    let remaining = Model.SEARCH_FIELDS.length;
    let received = false;
    let matches = [];
    for (const field of Model.SEARCH_FIELDS) {
      const key = "search:" + field;
      const job = beginRequest(key);
      queryMirrors(key, job, function (base) {
        return Model.stationSearchUrl(base, field, term);
      }, 256 * 1024, function (payload) {
        return Model.cleanStationList(payload, Model.SEARCH_LIMIT, "", root.unknownStationName);
      }, function (list) {
        if (list) {
          received = true;
          matches = matches.concat(list);
        }
        if (--remaining !== 0) return;
        searchResults = Model.rankSearchResults(matches);
        searchError = received ? "" : "directory.searchError";
        searching = false;
      });
    }
  }

  function cancelBrowse() {
    refreshAfterCache = false;
    forceAfterCache = false;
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
