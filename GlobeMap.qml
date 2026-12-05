import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons
import "GlobeMath.js" as GlobeMath

Canvas {
  id: map

  required property var view
  required property var countries
  required property real zoom
  property var sun: null
  property bool inMotion: false

  readonly property color background: Commons.Color.popups.background
  readonly property color foreground: Commons.Color.popups.text
  readonly property color border: Commons.Color.popups.border
  readonly property color accent: Commons.Color.accent
  readonly property color night: Commons.Color.background
  readonly property color twilight: Commons.Color.warning
  readonly property bool light: Commons.Util.luminance(background) > 0.5
  readonly property color ocean: Qt.rgba(background.r, background.g, background.b, 1)

  readonly property var graticule: makeGraticule()
  readonly property var land: countries.map(country => country.rings.map(boundRing))

  renderTarget: Canvas.Image
  renderStrategy: Canvas.Immediate
  antialiasing: true
  clip: true
  onViewChanged: requestPaint()
  onInMotionChanged: requestPaint()
  onSunChanged: requestPaint()
  onBackgroundChanged: requestPaint()
  onForegroundChanged: requestPaint()
  onBorderChanged: requestPaint()
  onAccentChanged: requestPaint()
  onNightChanged: requestPaint()
  onTwilightChanged: requestPaint()
  onAvailableChanged: if (available) requestPaint()

  // Keep the opaque ocean in the scene graph. A missing or late Canvas
  // texture then reveals ocean instead of the popup behind the globe.
  Shape {
    anchors.centerIn: parent
    width: 200
    height: 200
    scale: map.view.radius / 100
    visible: map.view.radius > 0
    z: -1

    ShapePath {
      strokeWidth: -1
      fillGradient: RadialGradient {
        centerX: 100
        centerY: 100
        centerRadius: 100
        focalX: 70
        focalY: 66
        GradientStop { position: 0; color: Qt.lighter(map.ocean, map.light ? 1.03 : 1.18) }
        GradientStop { position: 0.62; color: map.ocean }
        GradientStop { position: 1; color: Qt.darker(map.ocean, map.light ? 1.20 : 1.52) }
      }
      PathAngleArc {
        centerX: 100
        centerY: 100
        radiusX: 100
        radiusY: 100
        startAngle: 0
        sweepAngle: 360
      }
    }
  }

  function makeGraticule() {
    const lines = [];
    for (let lon = -180; lon < 180; lon += 30) {
      const vertices = [];
      for (let lat = -90; lat <= 90; lat += 6)
        vertices.push(GlobeMath.unitVector(lat, lon));
      lines.push({ vertices: vertices, primary: lon === 0 });
    }
    for (let lat = -60; lat <= 60; lat += 30) {
      const vertices = [];
      for (let lon = -180; lon <= 180; lon += 6)
        vertices.push(GlobeMath.unitVector(lat, lon));
      lines.push({ vertices: vertices, primary: lat === 0 });
    }
    return lines;
  }

  function drawGrid(ctx) {
    const fade = 1 - 0.5 * Math.min(1, Math.max(0, (zoom - 2) / 0.5));
    ctx.lineWidth = 0.8;
    for (const line of graticule) {
      ctx.beginPath();
      let previous = null;
      for (const vertex of line.vertices) {
        const point = GlobeMath.projectVector(view, vertex.x, vertex.y, vertex.z);
        if (previous && (previous.z > 0) !== (point.z > 0)) {
          const edge = GlobeMath.limbPoint(previous, point, view.radius);
          if (point.z > 0) ctx.moveTo(edge.x, edge.y);
          else ctx.lineTo(edge.x, edge.y);
        }
        if (point.z > 0) {
          if (previous) ctx.lineTo(point.x, point.y);
          else ctx.moveTo(point.x, point.y);
        }
        previous = point;
      }
      const opacity = light ? (line.primary ? 0.14 : 0.07) : (line.primary ? 0.16 : 0.09);
      ctx.strokeStyle = Commons.Util.alpha(foreground, opacity * fade);
      ctx.stroke();
    }
  }

  function boundRing(ring) {
    const max = [-1, -1, -1];
    const min = [1, 1, 1];
    const world = ring.world;
    for (let i = 0; i < world.length; i += 3) {
      for (let axis = 0; axis < 3; ++axis) {
        max[axis] = Math.max(max[axis], world[i + axis]);
        min[axis] = Math.min(min[axis], world[i + axis]);
      }
    }
    return { ring: ring, min: min, max: max };
  }

  function drawLand(ctx) {
    const projection = view;
    const radius = projection.radius;
    const detailed = !inMotion;
    const frontX = projection.frontX;
    const frontY = projection.frontY;
    const frontZ = projection.frontZ;
    const visibleRings = [];
    ctx.fillStyle = Commons.Util.mix(background, foreground, light ? 0.13 : 0.15);
    ctx.fillRule = Qt.OddEvenFill;
    for (const rings of land) {
      let visible = false;
      for (const { ring, min, max } of rings) {
        // Skip rings whose entire bounding box is behind the limb.
        const depth = frontX * (frontX < 0 ? min[0] : max[0])
          + frontY * (frontY < 0 ? min[1] : max[1])
          + frontZ * (frontZ < 0 ? min[2] : max[2]);
        if (depth < -1e-10) continue;
        const projected = GlobeMath.projectRing(projection, ring);
        const contours = GlobeMath.clipRing(projected, radius, ring.ccw);
        if (!visible && contours.length) {
          ctx.beginPath();
          visible = true;
        }
        for (const contour of contours) {
          const first = contour[0].points[0];
          ctx.moveTo(first.x, first.y);
          for (const chain of contour) {
            for (const point of chain.points)
              ctx.lineTo(point.x, point.y);
            if (chain.arc) {
              const arc = chain.arc;
              ctx.arc(0, 0, radius, arc.start, arc.end, arc.ccw);
            }
          }
          ctx.closePath();
        }
        if (detailed && contours.length) visibleRings.push(projected);
      }
      if (visible) ctx.fill();
    }

    if (!detailed) return;

    // Stroke original edges in one path so shared borders don't build up
    // opacity and the fill's synthetic limb arcs don't become coastlines.
    ctx.beginPath();
    for (const ring of visibleRings) {
      let previous = ring[ring.length - 1];
      if (previous.z > 0) ctx.moveTo(previous.x, previous.y);
      for (const point of ring) {
        if ((previous.z > 0) !== (point.z > 0)) {
          const edge = GlobeMath.limbPoint(previous, point, radius);
          if (point.z > 0) ctx.moveTo(edge.x, edge.y);
          else ctx.lineTo(edge.x, edge.y);
        }
        if (point.z > 0) ctx.lineTo(point.x, point.y);
        previous = point;
      }
    }
    ctx.lineWidth = 0.8;
    ctx.strokeStyle = Commons.Util.alpha(foreground, light ? 0.20 : 0.22);
    ctx.stroke();
  }

  function drawNight(ctx) {
    if (!sun) return;
    const radius = view.radius;
    const projected = GlobeMath.projectVector(view, sun.x, sun.y, sun.z);
    const x = projected.x / radius;
    const y = projected.y / radius;
    const distance = Math.hypot(x, y);
    ctx.fillStyle = Commons.Util.alpha(night, light ? 0.20 : 0.36);
    ctx.beginPath();
    if (distance < 1e-6) {
      if (projected.z < 0) {
        ctx.arc(0, 0, radius, 0, Math.PI * 2);
        ctx.fill();
      }
      return;
    }

    // The visible half of the solar great circle projects to half of an
    // ellipse. Its endpoints sit at right angles to the projected sun.
    const ux = x / distance;
    const uy = y / distance;
    const edge = [];
    for (let i = 0; i <= 18; ++i) {
      const angle = Math.PI * i / 18;
      const across = Math.cos(angle);
      const along = -projected.z * Math.sin(angle);
      edge.push(Qt.point(radius * (ux * along - uy * across),
                         radius * (uy * along + ux * across)));
    }
    ctx.moveTo(edge[0].x, edge[0].y);
    for (const point of edge) ctx.lineTo(point.x, point.y);
    const theta = Math.atan2(y, x);
    ctx.arc(0, 0, radius, theta + 1.5 * Math.PI, theta + 0.5 * Math.PI, true);
    ctx.closePath();
    ctx.fill();

    ctx.beginPath();
    ctx.moveTo(edge[0].x, edge[0].y);
    for (const point of edge) ctx.lineTo(point.x, point.y);
    ctx.lineWidth = 1.5;
    ctx.strokeStyle = Commons.Util.alpha(twilight, 0.18);
    ctx.stroke();
  }

  onPaint: {
    const ctx = getContext("2d");
    ctx.clearRect(0, 0, width, height);
    const radius = view.radius;
    if (radius <= 0) return;

    ctx.save();
    ctx.translate(width / 2, height / 2);
    if (!inMotion) drawGrid(ctx);
    drawLand(ctx);
    drawNight(ctx);

    ctx.beginPath();
    ctx.arc(0, 0, radius, 0, 2 * Math.PI);
    ctx.lineWidth = 1.5;
    ctx.strokeStyle = Commons.Util.alpha(border, 0.45);
    ctx.stroke();
    if (radius > 2) {
      ctx.beginPath();
      ctx.arc(0, 0, radius - 1.5, 1.05 * Math.PI, 1.65 * Math.PI);
      ctx.lineWidth = 2;
      ctx.strokeStyle = Commons.Util.alpha(accent, 0.35);
      ctx.stroke();
    }
    ctx.restore();
  }
}
