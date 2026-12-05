import QtQuick
import "Model.js" as Model

// Country and station directory (radio-browser.info) with an in-memory
// station cache. Owns the mirror rotation and the selected country. It never
// plays anything: when a station list arrives it emits stationsReady and the
// owner decides whether to start playback.
QtObject {
  id: root

  property var countries: []          // {name, iso, count}
  property var stations: []           // cleaned stations of the selected country
  property var stationCache: ({})     // iso -> stations[]
  property string selectedIso: ""
  property string selectedName: ""
  property bool loadingCountries: false
  property bool loadingStations: false
  property int mirrorIndex: 0

  // A station list for `iso` is available (from the cache or the network).
  // `autoplay` and `isHover` echo what the caller asked for; the owner applies
  // its own conditions (hover-play still on, still the pending country).
  signal stationsReady(string iso, var list, bool autoplay, bool isHover)
  // One-line status and error for the UI. An empty error clears it.
  signal statusMessage(string text)
  signal errorMessage(string text)

  function apiBase() { return Model.MIRRORS[mirrorIndex % Model.MIRRORS.length]; }

  function rotateMirror() {
    mirrorIndex = (mirrorIndex + 1) % Model.MIRRORS.length;
  }

  function ensureData() {
    if (countries.length === 0 && !loadingCountries) fetchCountries();
  }

  function cachedStations(iso) {
    return stationCache[iso] || null;
  }

  function fetchCountries() {
    loadingCountries = true;
    errorMessage("");
    statusMessage("Loading countries…");
    var xhr = new XMLHttpRequest();
    var base = apiBase();
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== XMLHttpRequest.DONE) return;
      if (xhr.status === 200) {
        try {
          var arr = JSON.parse(xhr.responseText);
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var c = arr[i] || {};
            if (!c.name) continue;
            out.push({ name: String(c.name), iso: String(c.iso_3166_1 || "").toUpperCase(), count: Number(c.stationcount) || 0 });
          }
          out.sort(function (a, b) { return b.count - a.count; });
          root.countries = out;
          root.statusMessage(out.length + " countries · hover the globe to tune in");
          if (root.selectedIso === "" && out.length > 0) selectCountry(out[0].iso, out[0].name, false);
        } catch (e) {
          root.errorMessage("Could not parse country list");
        }
        root.loadingCountries = false;
      } else {
        rotateMirror();
        if (mirrorIndex === 0) {
          root.loadingCountries = false;
          root.errorMessage("Radio directory unreachable — check connection, then ↻");
          root.statusMessage("Offline");
        } else {
          fetchCountries();
        }
      }
    };
    try {
      xhr.open("GET", Model.countriesUrl(base));
      xhr.send();
    } catch (e) {
      root.loadingCountries = false;
      root.errorMessage("Radio directory unreachable");
    }
  }

  // Select a country and load its stations (cache first). isHover marks
  // hover-armed requests: their play-on-arrival is honored by the owner only
  // while hover-play is still on. Clicks pass false and always play.
  function selectCountry(iso, name, autoplay, isHover) {
    root.selectedIso = iso;
    root.selectedName = name;
    if (stationCache[iso]) {
      root.stations = stationCache[iso];
      stationsReady(iso, stationCache[iso], autoplay === true, isHover === true);
      return;
    }
    fetchStations(iso, name, autoplay === true, isHover === true);
  }

  function fetchStations(iso, name, autoplay, isHover) {
    loadingStations = true;
    var xhr = new XMLHttpRequest();
    var base = apiBase();
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== XMLHttpRequest.DONE) return;
      if (xhr.status === 200) {
        try {
          var arr = JSON.parse(xhr.responseText);
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var st = Model.cleanStation(arr[i]);
            if (st.url !== "") out.push(st);
          }
          var cache = root.stationCache;
          cache[iso] = out;
          root.stationCache = cache;
          if (root.selectedIso === iso) root.stations = out;
          root.stationsReady(iso, out, autoplay, isHover);
        } catch (e) {}
        root.loadingStations = false;
      } else {
        rotateMirror();
        if (mirrorIndex === 0) {
          root.loadingStations = false;
        } else {
          fetchStations(iso, name, autoplay, isHover);
        }
      }
    };
    try {
      xhr.open("GET", Model.stationsByCountryUrl(base, name, 30));
      xhr.send();
    } catch (e) {
      root.loadingStations = false;
    }
  }

  // Tell radio-browser this stream was clicked (ranking feedback).
  function reportClick(station) {
    if (!station || !station.uuid) return;
    var xhr = new XMLHttpRequest();
    try {
      xhr.open("GET", Model.clickUrl(Model.MIRRORS[mirrorIndex], station.uuid));
      xhr.send();
    } catch (e) {}
  }
}
