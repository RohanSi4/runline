# Symposium plan: December 15

Eleven days (Friday December 4 to Monday December 15). The goal is a demo
that shows RunLine as a product a runner would actually use, not a route
algorithm with a web page on it.

## The product in one line

Tell RunLine how far you want to go; it hands you a loop worth running, and
the loop is on your wrist when you start.

Everything we build before the 15th has to shorten or complete that loop:

**Plan** (where, how far, what kind) **→ Pick** (three honest options and why
they rank) **→ Run** (follow it without looking at a phone) **→ Done** (the run
is recorded where the runner already keeps runs).

Today we cover Plan and Pick well and Run weakly (a foreground browser tab
that pauses when the screen locks). Done does not exist. The watch closes
both gaps, and it is the thing people at a booth remember.

## Rules for adding a feature

- It serves one step of the loop above, or the demo cannot happen without it.
- No accounts, no server-side user data, no social. The backend stays
  stateless; anything personal stays on the device.
- Reuse the existing `/api/routes` contract. The apps are new clients, not a
  new backend. (`routes[].feature` is a GeoJSON line with the route's metrics;
  `routes[].gpx` is the same route as GPX.)
- If it is not working end to end on real devices by **December 12**, it is
  cut, not demoed half-done.

## What we build

### P0: must ship

**1. Apple Watch app (the centerpiece).** SwiftUI watchOS app in a new `ios/`
folder of this repo (one Xcode project, iPhone app + watch app).

- Receives the selected route from the phone (WatchConnectivity
  `transferUserInfo`, plus `updateApplicationContext` so the watch always has
  the latest route even if it was asleep).
- Run screen: map with the route line and your position, then large
  distance, time and current pace. Digital Crown scrolls between map and
  numbers.
- Off-route haptic: a distinct tap when you are more than about 35 m from the
  line for two fixes in a row, and a different tap when you are back on it.
  This is the feature that makes it a route app rather than a stopwatch.
- Runs as an `HKWorkoutSession` (outdoor run), so GPS keeps working with the
  wrist down, and on Finish the run is saved to Apple Health with its route
  (`HKLiveWorkoutBuilder` + `HKWorkoutRouteBuilder`). It shows up in the
  Fitness app like any other run. That is our "Done" step, with no backend.
- Demo replay (debug builds only): plays a recorded run along the route at
  a set pace, with one deliberate detour, so the off-route tap can be shown
  indoors at the booth. Clearly labeled as a replay on screen.

**2. iPhone app (thin).** Same project.

- Plan: current location or tap the map, distance (quick 3 / 5 / 8 / 12 and
  a stepper), surface, elevation, loop or start → finish.
- Pick: three cards over one MapKit map with distance, gain, signals,
  crossings, and the existing "why this rank" breakdown.
- **Send to Watch** and **Share** (the share link from item 3).
- No run recording on the phone for now; the watch is the recorder, and the
  web app's Run mode still covers phone-only runners.

**3. Web: share link and QR.**

- **Share** puts the selected route in the URL fragment (encoded polyline,
  metrics, and the request), so the link opens the exact route with no
  server state and no replanning. The fragment never reaches the server.
- **Open on phone** shows that link as a QR code. At the booth: plan on the
  laptop, a visitor scans it, and the same route is on their own phone.
- One small vendored QR library; no other dependencies.

**4. Demo reliability.**

- Backend freeze from December 12: no deploys after that except a fix to
  something broken, and the current good backend deployment recorded as the
  rollback target. Do not redeploy the backend at all without
  reading the Vercel `pyproject.toml` trap in [handoff.md](handoff.md)
  first.
- A warm-up checklist run 30 minutes before the session: `/api/warm` for the
  demo starts, then the four rehearsed requests, all from pools.
- A recorded video of a real watch run on Grounds (planned on the phone, sent
  to the watch, run, saved to Fitness) as the fallback for every live step.
- Our own hotspot; venue Wi-Fi is not part of the plan.

### P1: if P0 is done by December 10

- **Quick loop from the wrist.** Pick 3 / 5 / 8 miles on the watch, it plans
  from where you stand (the watch calls `/api/routes` directly) and starts.
  The whole product on one device. Only after the phone → watch path is solid.
- **Recent routes** on the phone (last five, on device), so "run that loop
  again" is one tap.

### Not doing before December 15

Accounts and sync, social or leaderboards, turn-by-turn voice, Android,
background recording in the browser, new metros, an AI chat planner, and the
compact-tile VM migration (issue #47; it is about scaling past the next
batches, not the demo). Each is either a different product or a risk to the
one we are showing.

## Booth layout

Three stations, one story, about two minutes per visitor:

1. **Laptop (Plan and Pick).** Plan a loop from the symposium building,
   compare the three cards, open "why this rank", then show the QR code.
2. **Phone (Pick and send).** The visitor's own phone opens the link; ours
   shows the native app and taps Send to Watch.
3. **Watch (Run and Done).** The route appears on the watch, the replay
   starts, it taps when the replay leaves the route, and a finished run is
   already in the Fitness app with its map.

Poster: the loop diagram, the three numbers that matter (distance accuracy,
about 77% fewer signals and crossings than the distance-only baseline, and
pool latency), the coverage map of the ten areas, and the QR code to the
live app. Numbers come from `docs/acceptance.md` and the validation report,
not from memory.

## Schedule

| Date | Milestone |
|---|---|
| Fri Dec 4 | Plan agreed, owners set. Xcode project with iPhone + watch targets builds and installs on the real devices. |
| Sat Dec 5 to Sun Dec 6 | Phone: plan and results against the live API. Web: share link and QR. |
| Mon Dec 7 to Tue Dec 8 | Watch: receive a route, draw it, follow position. Send to Watch works end to end. |
| Wed Dec 9 | Watch: workout session, save to Health with route, off-route haptics. |
| Thu Dec 10 | Real run on Grounds with the full flow; record the fallback video. P0 complete or cut. |
| Fri Dec 11 | P1 if there is room, otherwise polish and bugs. Poster draft. |
| Sat Dec 12 | **Freeze.** Backend and web deployed and recorded; app builds tagged. |
| Sun Dec 13 to Mon Dec 14 | Two full rehearsals, including one with every fallback used on purpose. Reinstall the builds on Dec 14 so signing cannot expire during the demo. |
| Mon Dec 15 | Symposium. |

## Owners (proposed)

| Area | Owner |
|---|---|
| iPhone + watch app, real-run video | Rohan (has the watch and the iOS experience) |
| Backend freeze, warm-up checklist, rollback target, web share link + QR | Krish |
| Poster, booth script, rehearsal timing, screenshots | Adithya |

Swap freely; the point is that each area has exactly one owner.

## Risks

| Risk | Plan |
|---|---|
| Watch app slips | Phone app + web share link + video still tell the whole story. Watch is cut on Dec 10 if the run flow does not work, not on Dec 14. |
| GPS does not move indoors | Debug replay at the booth; the real run is on video. |
| Signing profile expires | Reinstall on Dec 14. A free provisioning profile lasts 7 days. |
| Cold tiles or slow live planning | Demo from Charlottesville (served directly, fastest path); warm-up checklist; rehearsed starts. |
| Address search rate limits | Use current location or a map tap at the booth, not typed addresses. |
| Network | Our own hotspot; the video works offline. |

## Done means

- A route planned on the phone is on the watch in under 5 seconds.
- A real run started from that route is saved to Apple Health with its map.
- The off-route tap fires within about 10 seconds of leaving the route and
  stops when back on it.
- A shared web link opens the identical route on another phone.
- Two complete rehearsals under the time limit with no unplanned fallbacks.
