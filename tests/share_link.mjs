import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = fs.readFileSync(new URL("../web/share.js", import.meta.url), "utf8");
const plain = (value) => JSON.parse(JSON.stringify(value));
function share() {
  const window = {};
  vm.runInNewContext(source, { window });
  return window.RunlineShare;
}

// Synthetic coordinates only: tracked files must not hold real starts.
const loop = [[10, 20], [10, 20.004], [10.001, 20.004], [10.002, 20.004], [10.003, 20.004], [10.003, 20], [10, 20]];
const route = {
  feature: {
    geometry: { type: "LineString", coordinates: loop.map(([lat, lon]) => [lon, lat]) },
    properties: { distance_miles: 1.24, elevation_gain_feet: 88.4, traffic_signal_events: 2, major_crossing_events: 1, trail_fraction: 0.4 },
  },
};
// The iPhone app must produce the same string (ios/RunLineTests, matchesTheWebEncoder).
const FIXTURE = "route=1.124.88.2.1.40.gkh9Bgoi6DAgZ4SAA_Y3SA";

test("Google's polyline example encodes and decodes", () => {
  const s = share();
  const points = [[38.5, -120.2], [40.7, -120.95], [43.252, -126.453]];
  assert.equal(s.encodePolyline(points), "_p~iF~ps|U_ulLnnqC_mqNvxq`@");
  assert.deepEqual(plain(s.decodePolyline("_p~iF~ps|U_ulLnnqC_mqNvxq`@")), points);
});

test("a fragment is URL-safe, simplified and round-trips", () => {
  const s = share();
  const fragment = s.fragment(route);
  assert.match(fragment, /^route=[A-Za-z0-9._=-]+$/);
  assert.equal(fragment, FIXTURE);
  const parsed = s.parse("#" + fragment);
  assert.equal(parsed.metrics.distance_miles, 1.24);
  assert.equal(parsed.metrics.trail_fraction, 0.4);
  assert.equal(parsed.points.length, 5, "collinear points on the east leg collapse");
  assert.deepEqual(parsed.points[0], parsed.points.at(-1), "a loop stays closed");
});

test("damaged or foreign fragments are refused", () => {
  const s = share();
  for (const hash of ["", "#top", "#route=2.1.2.3.4.5.abc", "#route=1.124.88.2.1.40.gkh9!", "#route=1.0.1.1.1.1.gkh9Bgoi6DAgZ4SAA_Y3SA", "#route=1.124.88.2.1.400.gkh9Bgoi6DAgZ4SAA_Y3SA", "#route=1.124.88.2.1.40.gkh9Bgoi6"]) {
    assert.equal(s.parse(hash), null, hash);
  }
});

test("a shared loop becomes a response the planner accepts", () => {
  const s = share();
  const payload = s.payload(s.parse(FIXTURE));
  assert.equal(payload.mode, "loop");
  const [only] = payload.routes;
  const coordinates = only.feature.geometry.coordinates;
  assert.deepEqual(coordinates[0], coordinates.at(-1));
  assert.equal(only.feature.properties.distance_miles, 1.24);
  assert.match(only.gpx, /<trkpt lat="10.00000" lon="20.00000" \/>/);
});

test("an open route becomes start to finish with its destination", () => {
  const s = share();
  const open = { feature: { geometry: { coordinates: [[20, 10], [20.01, 10]] }, properties: route.feature.properties } };
  const payload = s.payload(s.parse(s.fragment(open)));
  assert.equal(payload.mode, "point_to_point");
  assert.deepEqual(plain(payload.destination), { latitude: 10, longitude: 20.01 });
});
