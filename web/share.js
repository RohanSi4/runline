// Share links carry the route itself in the URL fragment, so a link opens
// the identical route with no server state, and the fragment never reaches
// the server. Version 1:
//
//   #route=1.<miles*100>.<gain ft>.<signals>.<crossings>.<trail %>.<path>
//
// <path> is a precision-5 Google polyline whose characters (ASCII 63-126,
// exactly 64 values) are mapped one to one onto the base64url alphabet, so
// it needs no percent-encoding. The iPhone app (ios/Shared/RunRoute.swift,
// RouteShareLink) reads and writes the same format.
(function (global) {
  const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
  const EARTH_RADIUS = 6371008.8;

  function encodeValue(value, out) {
    let v = value < 0 ? ~(value << 1) : value << 1;
    while (v >= 0x20) {
      out.push(String.fromCharCode((0x20 | (v & 0x1f)) + 63));
      v >>= 5;
    }
    out.push(String.fromCharCode(v + 63));
  }

  // points: [[latitude, longitude], ...]
  function encodePolyline(points, precision = 5) {
    const factor = 10 ** precision;
    const out = [];
    let lastLat = 0, lastLon = 0;
    for (const [lat, lon] of points) {
      const a = Math.round(lat * factor), b = Math.round(lon * factor);
      encodeValue(a - lastLat, out);
      encodeValue(b - lastLon, out);
      lastLat = a;
      lastLon = b;
    }
    return out.join("");
  }

  function decodePolyline(text, precision = 5) {
    const factor = 10 ** precision;
    const points = [];
    let index = 0, lat = 0, lon = 0;
    function next() {
      let result = 0, shift = 0;
      for (;;) {
        if (index >= text.length) throw new Error("truncated polyline");
        const value = text.charCodeAt(index++) - 63;
        if (value < 0 || value > 63) throw new Error("bad polyline character");
        result |= (value & 0x1f) << shift;
        shift += 5;
        if (value < 0x20) break;
        if (shift > 30) throw new Error("polyline value too large");
      }
      return result & 1 ? ~(result >> 1) : result >> 1;
    }
    while (index < text.length) {
      lat += next();
      lon += next();
      points.push([lat / factor, lon / factor]);
    }
    return points;
  }

  // Meters from p to the segment a-b, in a local flat projection around p.
  function offset(p, a, b) {
    const k = Math.cos(p[0] * Math.PI / 180);
    const ax = (a[1] - p[1]) * k, ay = a[0] - p[0];
    const bx = (b[1] - p[1]) * k, by = b[0] - p[0];
    const dx = bx - ax, dy = by - ay;
    const lengthSquared = dx * dx + dy * dy;
    const t = lengthSquared > 0 ? Math.min(1, Math.max(0, -(ax * dx + ay * dy) / lengthSquared)) : 0;
    const cx = ax + t * dx, cy = ay + t * dy;
    return Math.sqrt(cx * cx + cy * cy) * Math.PI / 180 * EARTH_RADIUS;
  }

  // Douglas-Peucker in meters: about 2.5 m is invisible on a map and keeps a
  // link short enough for a QR code a phone can read off a screen.
  function simplify(points, tolerance = 2.5) {
    if (points.length <= 2) return points.slice();
    const keep = new Array(points.length).fill(false);
    keep[0] = keep[points.length - 1] = true;
    const stack = [[0, points.length - 1]];
    while (stack.length) {
      const [first, last] = stack.pop();
      if (last <= first + 1) continue;
      let worst = 0, index = first;
      for (let i = first + 1; i < last; i++) {
        const d = offset(points[i], points[first], points[last]);
        if (d > worst) { worst = d; index = i; }
      }
      if (worst > tolerance) {
        keep[index] = true;
        stack.push([first, index], [index, last]);
      }
    }
    return points.filter((_point, i) => keep[i]);
  }

  // route: an /api/routes route ({feature: {geometry, properties}}).
  function fragment(route) {
    const m = route.feature.properties;
    const points = route.feature.geometry.coordinates.map(([lon, lat]) => [lat, lon]);
    const path = [...encodePolyline(simplify(points))].map((c) => ALPHABET[c.charCodeAt(0) - 63]).join("");
    return "route=" + [
      1,
      Math.round(m.distance_miles * 100),
      Math.round(m.elevation_gain_feet),
      m.traffic_signal_events,
      m.major_crossing_events,
      Math.round(m.trail_fraction * 100),
      path,
    ].join(".");
  }

  function url(route, origin) {
    return `${origin.replace(/\/$/, "")}/#${fragment(route)}`;
  }

  // Returns {points: [[lat, lon]], metrics} or null for anything else.
  function parse(hash) {
    const text = String(hash || "").replace(/^#/, "");
    if (!text.startsWith("route=")) return null;
    const fields = text.slice("route=".length).split(".");
    if (fields.length !== 7 || fields[0] !== "1") return null;
    const numbers = fields.slice(1, 6).map(Number);
    if (!numbers.every((n) => Number.isInteger(n) && n >= 0)) return null;
    let raw = "";
    for (const c of fields[6]) {
      const index = ALPHABET.indexOf(c);
      if (index < 0) return null;
      raw += String.fromCharCode(index + 63);
    }
    let points;
    try { points = decodePolyline(raw); } catch (_error) { return null; }
    if (points.length < 2 || !points.every(([lat, lon]) => Math.abs(lat) <= 90 && Math.abs(lon) <= 180)) return null;
    const [hundredths, gain, signals, crossings, trail] = numbers;
    if (hundredths <= 0 || trail > 100) return null;
    return {
      points,
      metrics: {
        distance_miles: hundredths / 100,
        elevation_gain_feet: gain,
        traffic_signal_events: signals,
        major_crossing_events: crossings,
        trail_fraction: trail / 100,
      },
    };
  }

  function gpx(points, name) {
    const escape = (s) => s.replace(/[<>&"]/g, (c) => ({ "<": "&lt;", ">": "&gt;", "&": "&amp;", '"': "&quot;" })[c]);
    const rows = points.map(([lat, lon]) => `      <trkpt lat="${lat.toFixed(5)}" lon="${lon.toFixed(5)}" />`).join("\n");
    return `<?xml version="1.0" encoding="utf-8"?>\n<gpx version="1.1" creator="runline" xmlns="http://www.topografix.com/GPX/1/1">\n  <trk>\n    <name>${escape(name)}</name>\n    <trkseg>\n${rows}\n    </trkseg>\n  </trk>\n</gpx>\n`;
  }

  // A shared route in the /api/routes response shape, so the planner renders,
  // downloads and runs it exactly like a planned one.
  function payload(shared) {
    const { points, metrics } = shared;
    const first = points[0], last = points.at(-1);
    const loop = first[0] === last[0] && first[1] === last[1];
    const response = {
      mode: loop ? "loop" : "point_to_point",
      origin: { latitude: first[0], longitude: first[1] },
      discovered_starts: 0,
      source: "shared",
      warnings: [],
      routes: [{
        feature: {
          type: "Feature",
          geometry: { type: "LineString", coordinates: points.map(([lat, lon]) => [lon, lat]) },
          properties: {
            route_id: "shared",
            ...metrics,
            repeated_fraction: 0,
            elevation_coverage: 1,
            drive_distance_miles: 0,
            start: { label: "Shared route", kind: "origin", coordinate: { latitude: first[0], longitude: first[1] }, drive_distance_miles: 0 },
          },
        },
        gpx: gpx(points, `RunLine ${metrics.distance_miles.toFixed(1)} mi`),
      }],
    };
    if (!loop) response.destination = { latitude: last[0], longitude: last[1] };
    return response;
  }

  // Draws a QR code for text onto a canvas with the app's colors.
  function drawQR(canvas, text) {
    if (typeof global.qrcode !== "function") return false;
    const code = global.qrcode(0, "L");
    code.addData(text);
    code.make();
    const count = code.getModuleCount();
    const quiet = 3;
    const scale = Math.max(2, Math.floor(canvas.width / (count + quiet * 2)));
    const size = (count + quiet * 2) * scale;
    canvas.width = canvas.height = size;
    const context = canvas.getContext("2d");
    context.fillStyle = "#f3f4eb";
    context.fillRect(0, 0, size, size);
    context.fillStyle = "#101713";
    for (let row = 0; row < count; row++) {
      for (let column = 0; column < count; column++) {
        if (code.isDark(row, column)) context.fillRect((column + quiet) * scale, (row + quiet) * scale, scale, scale);
      }
    }
    return true;
  }

  global.RunlineShare = { encodePolyline, decodePolyline, simplify, fragment, url, parse, payload, gpx, drawQR };
})(window);
