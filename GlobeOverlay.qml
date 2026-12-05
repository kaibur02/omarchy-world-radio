import QtQuick
import qs.Commons as Commons

Canvas {
  id: overlay

  required property bool light
  required property real radius
  required property real zoom
  required property var countryMarkers
  required property var stationMarkers
  required property string hoveredIso
  required property string selectedIso
  required property string playingIso
  required property real phase
  required property bool animatePulse
  required property var hoverPosition
  required property real dwellProgress

  readonly property color foreground: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color hoverFill: Commons.Util.mix(accent, foreground, 0.20)

  antialiasing: true
  onLightChanged: requestPaint()
  onRadiusChanged: requestPaint()
  onZoomChanged: requestPaint()
  onCountryMarkersChanged: requestPaint()
  onStationMarkersChanged: requestPaint()
  onHoveredIsoChanged: requestPaint()
  onSelectedIsoChanged: requestPaint()
  onPlayingIsoChanged: requestPaint()
  onPhaseChanged: requestPaint()
  onAnimatePulseChanged: requestPaint()
  onHoverPositionChanged: requestPaint()
  onDwellProgressChanged: requestPaint()
  onForegroundChanged: requestPaint()
  onAccentChanged: requestPaint()
  onAvailableChanged: if (available) requestPaint()

  function circle(ctx, marker, size) {
    ctx.beginPath();
    ctx.arc(marker.x, marker.y, size, 0, 2 * Math.PI);
  }

  function drawCountry(ctx, marker) {
    const base = marker.radius;
    const hovered = hoveredIso !== "" && marker.point.iso === hoveredIso;
    const selected = selectedIso !== "" && marker.point.iso === selectedIso;
    const playing = playingIso !== "" && marker.point.iso === playingIso;
    let size = base;
    const opacity = light ? (zoom >= 1.8 ? 0.30 : 0.22 + 0.36 * marker.z)
      : (zoom >= 1.8 ? 0.38 : 0.32 + 0.48 * marker.z);
    let fill = Commons.Util.alpha(foreground, opacity);

    if (selected) {
      size = base + 1.5;
      fill = accent;
    }
    if (hovered) {
      size = base + 2.2;
      fill = hoverFill;
    }
    if (playing) {
      size = Math.max(size, 4.2, base + 1.5);
      fill = accent;
    }

    ctx.lineWidth = 1.5;
    if (playing) {
      if (animatePulse) {
        for (let i = 0; i < 2; ++i) {
          const age = (phase + i * 0.5) % 1;
          circle(ctx, marker, size + 2 + 14 * age);
          ctx.strokeStyle = Commons.Util.alpha(accent, (1 - age) * 0.70);
          ctx.stroke();
        }
      } else {
        circle(ctx, marker, size + 6);
        ctx.strokeStyle = Commons.Util.alpha(accent, 0.50);
        ctx.stroke();
      }
    }
    if (selected && !playing && !hovered) {
      circle(ctx, marker, base + 4.5);
      ctx.strokeStyle = Commons.Util.alpha(foreground, 0.85);
      ctx.stroke();
    }
    circle(ctx, marker, size);
    ctx.fillStyle = fill;
    ctx.fill();
  }

  onPaint: {
    const ctx = getContext("2d");
    ctx.clearRect(0, 0, width, height);
    if (radius <= 0) return;

    ctx.save();
    ctx.translate(width / 2, height / 2);
    ctx.beginPath();
    ctx.arc(0, 0, Math.max(0, radius - 1), 0, 2 * Math.PI);
    ctx.clip();

    ctx.fillStyle = Commons.Util.alpha(foreground, 0.40);
    ctx.beginPath();
    for (const marker of stationMarkers) {
      ctx.moveTo(marker.x + marker.radius, marker.y);
      ctx.arc(marker.x, marker.y, marker.radius, 0, 2 * Math.PI);
    }
    ctx.fill();

    const active = [];
    let hoveredMarker = null;
    for (const marker of countryMarkers) {
      const iso = marker.point.iso;
      if (iso === hoveredIso || iso === selectedIso || iso === playingIso) active.push(marker);
      else drawCountry(ctx, marker);
      if (hoveredIso !== "" && iso === hoveredIso) hoveredMarker = marker;
    }
    for (const marker of active) drawCountry(ctx, marker);

    const reticle = hoverPosition || hoveredMarker;
    if (hoveredIso !== "" && reticle) {
      const size = hoveredMarker ? Math.max(10, hoveredMarker.radius + 4.5) : 10;
      circle(ctx, reticle, size);
      ctx.strokeStyle = Commons.Util.alpha(accent, 0.55);
      ctx.lineWidth = 1.2;
      ctx.stroke();
      if (dwellProgress > 0) {
        ctx.beginPath();
        ctx.arc(reticle.x, reticle.y, size, -Math.PI / 2, -Math.PI / 2 + dwellProgress * 2 * Math.PI);
        ctx.strokeStyle = accent;
        ctx.lineWidth = 1.5;
        ctx.stroke();
      }
    }
    ctx.restore();
  }
}
