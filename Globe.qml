import QtQuick
import qs.Commons as Commons
import "CountryData.js" as CountryData
import "GlobeMath.js" as GlobeMath

Item {
  id: root

  enum RotationKey { RotateLeft = 1, RotateRight = 2, RotateUp = 4, RotateDown = 8 }

  property real centerLon: 15
  property real centerLat: 22
  property real zoom: 1
  property var points: []
  property var stations: []
  property string hoveredIso: ""
  property string selectedIso: ""
  property string playingIso: ""
  property bool autoSpin: false
  property bool showTerminator: false
  property bool popupOpen: true
  property bool surfActive: false
  property string surfDwellKey: ""
  property var hoveredPoint: null
  readonly property string hoveredKey: !hoveredPoint ? ""
    : hoveredPoint.uuid ? "globe:station:" + hoveredPoint.uuid : "globe:" + hoveredPoint.iso

  // Kept for callers of the original globe. Motion is now owned here.
  property bool spinning: false
  property real pulse: 0

  signal pointHovered(var point)
  signal pointSelected(var point)

  readonly property bool active: visible && popupOpen && !!Window.window && Window.window.visible
  readonly property bool motionAllowed: active && Commons.Style.duration(1) > 0
  readonly property var countries: GlobeMath.prepareCountries(CountryData.countries)
  readonly property var view: GlobeMath.createProjection(centerLat, centerLon, Math.min(width, height) * 0.44, zoom)
  readonly property var pointByIso: indexPoints()
  readonly property var countryMarkers: projectMarkers(points, false)
  readonly property var stationMarkers: zoom >= 1.8 ? projectMarkers(stations, true) : []
  readonly property bool playingMarkerVisible: playingIso !== ""
    && countryMarkers.some(marker => marker.point.iso === playingIso)

  property var sun: null
  property var hoverPosition: null
  property real dwellProgress: 0
  property double lastInteraction: 0
  property bool spinExpired: false
  property real coastX: 0
  property real coastY: 0
  property int heldArrows: 0
  property real keyVelocityX: 0
  property real keyVelocityY: 0
  property real keyStepProgress: 0
  property real keyStepStartLon: 0
  property real keyStepStartLat: 0
  property real keyStepLon: 0
  property real keyStepLat: 0
  property var flightStart: null
  property var flightEnd: null
  property real flightProgress: 0
  property real phase: 0

  onActiveChanged: {
    if (active) noteInteraction();
    else {
      stopCamera();
      clearHover();
    }
    updateSun();
  }
  onMotionAllowedChanged: if (!motionAllowed) {
    stopCamera();
    dwellAnimation.stop();
  }
  onAutoSpinChanged: if (autoSpin) noteInteraction()
  onShowTerminatorChanged: updateSun()
  onSurfActiveChanged: clearHover()
  onSurfDwellKeyChanged: {
    dwellAnimation.stop();
    dwellProgress = 0;
    if (surfActive && motionAllowed && surfDwellKey !== "" && surfDwellKey === hoveredKey)
      dwellAnimation.start();
  }
  onFlightProgressChanged: {
    if (!flightEnd) return;
    const next = GlobeMath.greatCircle(flightStart.lat, flightStart.lon,
                                       flightEnd.lat, flightEnd.lon, flightProgress);
    centerLat = next.lat;
    centerLon = next.lon;
  }
  onKeyStepProgressChanged: {
    centerLon = GlobeMath.wrapLon(keyStepStartLon + keyStepLon * keyStepProgress);
    centerLat = keyStepStartLat + keyStepLat * keyStepProgress;
  }

  function indexPoints() {
    const index = Object.create(null);
    for (const point of points) {
      if (point && typeof point.iso === "string" && point.iso !== "") index[point.iso] = point;
    }
    return index;
  }

  function projectMarkers(entries, isStation) {
    const markers = [];
    const halfWidth = width / 2;
    const halfHeight = height / 2;
    const limit = isStation ? 400 : entries.length;
    for (const point of entries) {
      if (!point || !Number.isFinite(point.lat) || Math.abs(point.lat) > 90
          || !Number.isFinite(point.lon) || Math.abs(point.lon) > 180) continue;
      const projected = GlobeMath.project(view, point.lat, point.lon);
      const margin = isStation ? 4 : 24;
      if (projected.z <= 0 || Math.abs(projected.x) > halfWidth + margin
          || Math.abs(projected.y) > halfHeight + margin) continue;
      projected.point = point;
      const count = Number(point.count);
      projected.radius = isStation ? 1.8 + 0.9 * projected.z
        : Math.min(4.8, 2.0 + Math.log10(1 + (Number.isFinite(count) ? Math.max(0, count) : 0)) * 1.1);
      markers.push(projected);
      if (markers.length === limit) break;
    }
    return markers;
  }

  function pointAt(px, py, includeStations) {
    const x = px - width / 2;
    const y = py - height / 2;
    if (x * x + y * y > view.radius * view.radius) return null;

    let closest = null;
    let bestDistance = Infinity;
    const markers = includeStations ? stationMarkers.concat(countryMarkers) : countryMarkers;
    for (const marker of markers) {
      const distance = Math.hypot(marker.x - x, marker.y - y);
      if (distance <= marker.radius + 4 && distance < bestDistance) {
        bestDistance = distance;
        closest = marker.point;
      }
    }
    if (closest) return closest;
    return pointByIso[GlobeMath.hitCountry(view, countries, x, y)] || null;
  }

  function noteInteraction() {
    lastInteraction = Date.now();
    spinExpired = false;
  }

  function clearHover() {
    dwellAnimation.stop();
    dwellProgress = 0;
    hoverPosition = null;
    hoveredIso = "";
    hoveredPoint = null;
  }

  function moveHover(x, y) {
    const hit = pointAt(x, y, surfActive);
    hoverPosition = hit ? Qt.point(x - width / 2, y - height / 2) : null;
    const last = hoveredPoint;
    if (last === hit || (last && hit && (last.uuid || last.iso) === (hit.uuid || hit.iso))) return;

    hoveredIso = hit ? hit.iso : "";
    hoveredPoint = hit;
    if (surfActive && hit) pointHovered(hit);
  }

  function rotate(dx, dy) {
    rotateDegrees(-dx * 0.26, dy * 0.26);
  }

  function rotateDegrees(lon, lat) {
    if (lon !== 0) centerLon = GlobeMath.wrapLon(centerLon + lon / zoom);
    if (lat !== 0) centerLat = Math.max(-78, Math.min(78, centerLat + lat / zoom));
  }

  function pressRotationKey(key) {
    if (!active || pointer.pressed || (heldArrows & key)) return;
    const wasMoving = keysMoving;
    if (heldArrows === 0 && !wasMoving && !keyStepAnimation.running) stopCamera();
    clearHover();
    noteInteraction();
    const x = Number(key === Globe.RotateRight) - Number(key === Globe.RotateLeft);
    const y = Number(key === Globe.RotateUp) - Number(key === Globe.RotateDown);
    heldArrows |= key;
    if (motionAllowed) {
      // A tap may be pressed and released between animation frames.
      if (!wasMoving) {
        keyVelocityX = 24 * x;
        keyVelocityY = 24 * y;
      }
      return;
    }

    // Reduced motion uses one short nudge per physical press. Preserve any
    // remaining travel when another nudge arrives before this one finishes.
    const remaining = keyStepAnimation.running ? 1 - keyStepProgress : 0;
    const step = 10 / zoom;
    const lon = keyStepLon * remaining + step * x;
    const lat = keyStepLat * remaining + step * y;
    keyStepAnimation.stop();
    keyStepStartLon = centerLon;
    keyStepStartLat = centerLat;
    keyStepLon = 0;
    keyStepLat = 0;
    keyStepProgress = 0;
    keyStepLon = lon;
    keyStepLat = lat === 0 ? 0 : Math.max(-78, Math.min(78, centerLat + lat)) - centerLat;
    keyStepAnimation.start();
  }

  function stopKeyRotation() {
    heldArrows = 0;
    keyVelocityX = 0;
    keyVelocityY = 0;
    keyStepAnimation.stop();
  }

  readonly property bool keysMoving: motionAllowed
    && (heldArrows !== 0 || keyVelocityX !== 0 || keyVelocityY !== 0)

  function advanceKeyRotation(dt) {
    const x = Number(!!(heldArrows & Globe.RotateRight)) - Number(!!(heldArrows & Globe.RotateLeft));
    const y = Number(!!(heldArrows & Globe.RotateUp)) - Number(!!(heldArrows & Globe.RotateDown));
    const directionLength = Math.hypot(x, y);
    const speed = directionLength ? 78 / directionLength : 0;
    const duration = Commons.Style.duration(directionLength ? 150 : 180);
    const weight = 1 - Math.exp(-4000 * dt / duration);
    keyVelocityX += (x * speed - keyVelocityX) * weight;
    keyVelocityY += (y * speed - keyVelocityY) * weight;
    if (!directionLength && Math.hypot(keyVelocityX, keyVelocityY) < 1) {
      keyVelocityX = 0;
      keyVelocityY = 0;
    }
    rotateDegrees(keyVelocityX * dt, keyVelocityY * dt);
    noteInteraction();
  }

  function stopCamera() {
    stopKeyRotation();
    coastX = 0;
    coastY = 0;
    flightAnimation.stop();
    flightEnd = null;
    zoomAnimation.stop();
  }

  function zoomTo(target) {
    zoomAnimation.stop();
    target = Math.max(0.85, Math.min(8, target));
    if (target === zoom) return;
    if (!motionAllowed) {
      zoom = target;
      return;
    }
    zoomAnimation.from = zoom;
    zoomAnimation.to = target;
    zoomAnimation.start();
  }

  function flyTo(lat, lon) {
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) return;
    stopCamera();
    clearHover();
    noteInteraction();
    const target = { lat: Math.max(-90, Math.min(90, lat)), lon: GlobeMath.wrapLon(lon) };
    if (zoom < 1.3) zoomTo(1.6);
    if (!motionAllowed) {
      centerLat = target.lat;
      centerLon = target.lon;
    } else if (target.lat !== centerLat || target.lon !== centerLon) {
      flightStart = { lat: centerLat, lon: centerLon };
      flightProgress = 0;
      flightEnd = target;
      flightAnimation.start();
    }
  }

  function updateSun() {
    if (!active || !showTerminator) {
      sun = null;
      return;
    }
    const now = new Date();
    const day = (now.getTime() - Date.UTC(now.getUTCFullYear(), 0, 0)) / 86400000;
    const utcHours = now.getUTCHours() + now.getUTCMinutes() / 60 + now.getUTCSeconds() / 3600;
    sun = GlobeMath.unitVector(23.44 * Math.sin(2 * Math.PI * (day - 81) / 365), 15 * (12 - utcHours));
  }

  Component.onCompleted: if (active) noteInteraction()

  GlobeMap {
    id: map

    anchors.fill: parent
    view: root.view
    countries: root.countries
    zoom: root.zoom
    sun: root.sun
    inMotion: pointer.dragging || zoomAnimation.running || flightAnimation.running
      || cameraFrames.running || keyStepAnimation.running
  }

  GlobeOverlay {
    light: map.light
    anchors.fill: parent
    radius: root.view.radius
    zoom: root.zoom
    countryMarkers: root.countryMarkers
    stationMarkers: root.stationMarkers
    hoveredIso: root.hoveredIso
    selectedIso: root.selectedIso
    playingIso: root.playingIso
    phase: root.phase
    animatePulse: root.motionAllowed
    hoverPosition: root.hoverPosition
    dwellProgress: root.dwellProgress
  }

  Timer {
    interval: 60000
    repeat: true
    running: root.active && root.showTerminator
    onTriggered: root.updateSun()
  }

  NumberAnimation {
    id: zoomAnimation
    target: root
    property: "zoom"
    duration: Commons.Style.duration(180)
    easing.type: Easing.Bezier
    easing.bezierCurve: Commons.Style.easeOut
  }

  NumberAnimation {
    id: flightAnimation
    target: root
    property: "flightProgress"
    from: 0
    to: 1
    duration: Commons.Style.duration(280)
    easing.type: Easing.Bezier
    easing.bezierCurve: Commons.Style.easeOut
    onFinished: root.flightEnd = null
  }

  NumberAnimation {
    id: keyStepAnimation
    target: root
    property: "keyStepProgress"
    from: 0
    to: 1
    // This animation is specifically the reduced-motion alternative to gliding.
    duration: 150
    easing.type: Easing.Bezier
    easing.bezierCurve: Commons.Style.easeOut
  }

  NumberAnimation {
    id: sonarAnimation
    target: root
    property: "phase"
    from: 0
    to: 1
    duration: Commons.Style.duration(1600)
    loops: Animation.Infinite
    running: root.motionAllowed && root.playingMarkerVisible
  }

  NumberAnimation {
    id: dwellAnimation
    target: root
    property: "dwellProgress"
    from: 0
    to: 1
    duration: Commons.Style.duration(450)
  }

  FrameAnimation {
    id: cameraFrames

    readonly property bool coasting: root.coastX !== 0 || root.coastY !== 0
    readonly property bool spinning: root.autoSpin && !root.spinExpired && root.playingIso === "" && !root.keysMoving
      && !pointer.containsMouse && !pointer.pressed && !coasting && !flightAnimation.running && !zoomAnimation.running

    running: root.motionAllowed && (root.keysMoving || coasting || spinning)
    onTriggered: {
      const dt = Math.min(frameTime, 0.05);
      if (root.keysMoving) {
        root.advanceKeyRotation(dt);
      } else if (coasting) {
        root.rotate(root.coastX * dt, root.coastY * dt);
        const decay = Math.pow(0.04, dt);
        root.coastX *= decay;
        root.coastY *= decay;
        if (Math.hypot(root.coastX, root.coastY) < 8) {
          root.coastX = 0;
          root.coastY = 0;
        }
      } else if (Date.now() - root.lastInteraction >= 20000) {
        root.spinExpired = true;
      } else {
        root.centerLon = GlobeMath.wrapLon(root.centerLon + 0.18 * dt / 0.033);
      }
    }
  }

  MouseArea {
    id: pointer

    anchors.fill: parent
    enabled: root.active
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    preventStealing: true
    cursorShape: dragging ? Qt.ClosedHandCursor
      : root.hoveredIso !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor

    property bool dragging: false
    property real startX: 0
    property real startY: 0
    property real lastX: -1
    property real lastY: -1
    property double lastSample: 0
    property real velocityX: 0
    property real velocityY: 0

    onEntered: root.noteInteraction()
    onExited: {
      if (!pressed) {
        lastX = -1;
        lastY = -1;
      }
      root.clearHover();
    }
    onPressed: function(mouse) {
      root.stopCamera();
      root.clearHover();
      root.noteInteraction();
      dragging = false;
      startX = lastX = mouse.x;
      startY = lastY = mouse.y;
      lastSample = Date.now();
      velocityX = velocityY = 0;
    }
    onReleased: function(mouse) {
      root.noteInteraction();
      if (dragging) {
        const age = Date.now() - lastSample;
        const speed = Math.hypot(velocityX, velocityY);
        if (root.motionAllowed && age <= 80 && speed >= 120) {
          const scale = Math.min(1, 2200 / speed);
          root.coastX = velocityX * scale;
          root.coastY = velocityY * scale;
        }
      } else {
        const hit = root.pointAt(mouse.x, mouse.y);
        if (hit) root.pointSelected(hit);
      }
      dragging = false;
    }
    onCanceled: {
      dragging = false;
      root.clearHover();
    }
    onPositionChanged: function(mouse) {
      if (lastX === mouse.x && lastY === mouse.y) return;
      root.noteInteraction();
      if (pressed) {
        if (!dragging && Math.hypot(mouse.x - startX, mouse.y - startY) < 6) return;
        dragging = true;
        const now = Date.now();
        const elapsed = Math.max(1, now - lastSample);
        const weight = 1 - Math.exp(-elapsed / 80);
        const dx = mouse.x - lastX;
        const dy = mouse.y - lastY;
        velocityX += (dx * 1000 / elapsed - velocityX) * weight;
        velocityY += (dy * 1000 / elapsed - velocityY) * weight;
        root.rotate(dx, dy);
        lastSample = now;
      } else if (!zoomAnimation.running && !flightAnimation.running && !cameraFrames.coasting
                 && !root.keysMoving && !keyStepAnimation.running) {
        root.moveHover(mouse.x, mouse.y);
      }
      lastX = mouse.x;
      lastY = mouse.y;
    }
    onWheel: function(wheel) {
      const steps = wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y / 120 : wheel.angleDelta.y / 120;
      if (steps === 0) {
        wheel.accepted = false;
        return;
      }
      const from = zoomAnimation.running ? zoomAnimation.to : root.zoom;
      root.stopCamera();
      root.clearHover();
      root.noteInteraction();
      root.zoomTo(from * Math.pow(1.25, steps));
      wheel.accepted = true;
    }
  }
}
