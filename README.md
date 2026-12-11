# RunLine

RunLine helps runners find routes that finish where they start. Choose a
starting location, a distance in miles, and your preferences for roads,
trails and hills. It suggests up to three routes, favoring fewer traffic
lights, major-road crossings and repeated sections. Download a route as a
GPX file, the route format compatible watches and navigation apps import.

**Current coverage:** Charlottesville, Virginia, the Washington, DC pilot,
New York, Los Angeles, Chicago, Houston, Miami, Atlanta, Boston and Phoenix
are available through one app. The rebuilt
Charlottesville graph and pools are served directly; the metros use the
existing Oracle regional backend. All use saved routes with live planning
when none fit. The top 50 US metro areas remain the goal.

**Try it:** [runline-nine.vercel.app](https://runline-nine.vercel.app)
— Charlottesville and the nine metro areas above in one app. No account needed.

CS 4971 capstone, Team Orange 03 · [Team](#team) · [Builds](#builds) ·
[Installation](#installation) · [Test accounts](#test-accounts) ·
[Usage](#how-to-use-it) · [Sources](#sources)

## Team

| Name | Computing ID |
|---|---|
| Adithya Balasubramaniam | rfb3mg |
| Krish Patel | vaq5gp |
| Rohan Singh | psw2uw |

## Builds

| Build | Where |
|---|---|
| Website (main URL) | [runline-nine.vercel.app](https://runline-nine.vercel.app) |
| Website (alternate URL, same app) | [runline-capstone.vercel.app](https://runline-capstone.vercel.app) |
| Validation report (PDF) | [`docs/validation-report/main.pdf`](docs/validation-report/main.pdf) |
| iPhone and Apple Watch app | Source in [`ios/`](ios/); built and installed from Xcode (see [iPhone and Apple Watch](#iphone-and-apple-watch)). There is no App Store or TestFlight build. |
| Command-line planner | Installed with the Python package (see [Installation](#installation)) |

## Test accounts

None are needed. RunLine has no sign-in: open the website and plan a route.
Your browser or phone will ask for location permission only if you use
**My location** or **Run this route**, and the iPhone app asks for Health
access only to save a finished watch run.

<img src="docs/readme/app.webp" alt="RunLine shows three loops for a five-mile request from the UVA Rotunda, with the selected 5.18-mile loop highlighted on the map and buttons to record a run or download the GPX" width="100%">

## How to use it

On the website:

1. **Pick a start.** Type a street or place, click the map, or use your
   location.
2. **Set a distance** in miles, a **surface** (road, mixed or trail) and
   **elevation** (flat, balanced or hilly).
3. Optionally, under **Better starts**, let RunLine compare starting from
   nearby trailheads, parks and public parking within a 1, 3 or 5 mile drive.
4. **Generate routes**, compare the cards, and download the one you like as
   **GPX**.

You can also choose **Start → finish** for a direct route (on the public app
this is Charlottesville only; the regional server that serves the metros does
not offer it yet), or select **Run this route** to record a foreground GPS
session on your phone.
See [phone Run mode](docs/run-mode.md) for controls, coverage and limits.

On iPhone, plan a loop or a start → finish route from your location, a map
tap or a search, then **Send to Watch**, **Share** or export **GPX**. On the
Apple Watch, run a route sent from the phone or choose **Loop from here**;
the finished run is saved to Health.

## A real example

<img src="docs/readme/real-loops.svg" alt="The three loops RunLine returns for 5 miles from the Charlottesville map centre, 5.06, 4.98 and 5.12 miles, with a start and finish marker and a scale bar" width="100%">

<sub>Actual output for a 5 mile request from the Charlottesville map centre.
All three routes start and finish at the marker.</sub>

## Installation

The website needs no installation. To run RunLine yourself:

You need **Git** and **Python 3.11 or newer**.

```bash
git clone https://github.com/RohanSi4/runline.git
cd runline
python3 -m venv .venv
.venv/bin/pip install -e '.[dev]'
```

On Windows, use `py -3.11 -m venv .venv` and `.venv\Scripts\pip install -e ".[dev]"`,
and `.venv\Scripts\` in place of `.venv/bin/` below.

**Start the website.** It keeps running in that terminal; stop it with
Ctrl+C, and open another terminal for anything else.

```bash
.venv/bin/runline-web
```

Then open <http://127.0.0.1:8765>.

**Or plan from the command line.** This writes `option-1.gpx` to
`option-3.gpx`, `routes.geojson`, `routes.json` (each route's numbers and
score) and `preview.html` (a map to compare them) into `output/rotunda-5/`.

```bash
.venv/bin/runline generate --address "Rotunda, Charlottesville" --distance 5 \
    --surface mixed --elevation balanced --output output/rotunda-5
```

**Run the tests.**

```bash
.venv/bin/python -m pytest -q
```

**Coverage when you run it yourself.** Both public URLs serve all ten areas
through the combined backend; other starts receive a coverage error. A local
copy serves Charlottesville from the repository graph, and can also
download OpenStreetMap data for a start elsewhere, which takes from seconds to
minutes, and caches it under `cache/`. Set `RUNLINE_ALLOW_OSM_DOWNLOAD=0` to
turn that off.

### iPhone and Apple Watch

You need a Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
cd ios
xcodegen generate
open RunLine.xcodeproj
```

Pick the `RunLine` scheme and your iPhone, set your own signing team, and
Run; the watch app installs with it. [`ios/README.md`](ios/README.md) covers
signing, Developer Mode and tests.

## How routing works

RunLine plans on a **walk graph**: a network of walkable streets and paths
from OpenStreetMap. Each **node** is an intersection or a dead end, and each
**edge** is the street or path segment between two of them.

<img src="docs/readme/loop.svg" alt="Three steps: choose two waypoints on a ring around the start; connect start, A, B and back along streets, which here runs up a dead end at A; remove that backtracking, leaving a loop whose enclosed area is shaded" width="100%">

1. **Choose waypoints.** Two points about a third of the target distance from
   the start, tried at 12 directions, 2 widths and 4–5 sizes.
2. **Connect streets.** The best path from the start to A, A to B, and B back
   to the start, then remove any dead end the route ran up and back down.
3. **Measure and rank.** Measure each loop's distance, traffic signals,
   major-road crossings, trail share, repeated sections, climb and roundness.
   For narrow routes that mostly retrace their outward journey, try a
   different return path. Then return up to three.

**Matching your distance.** Waypoints are tried widely, so the planner keeps
any loop between 55% and 150% of your target as raw material, not as an
answer. Ranking puts routes within **±0.25 mi** of the request first. If none
are, it returns the closest ones and says so.

### Avoiding busy roads

The planner looks for the *cheapest* path, not the shortest. **Cost** is a
preference score measured in equivalent meters, not extra distance you run:
every street costs its length, plus

| Penalty | Added cost |
|---|---|
| A traffic signal | +450 m |
| A major road | +1.8 × its length, at least +120 m |
| Arriving where a major road meets the route on two sides | +300 m |
| The wrong surface for your choice | +65% (want trail) or +80% (want road) of its length |

<img src="docs/readme/costs.svg" alt="Two ways from A to B: the shortest, 0.94 km and 83% on a major road with one signal, costs 4.49 km; RunLine's pick, 1.15 km on quiet parallel streets, costs 1.15 km" width="100%">

<sub>Two real paths between the same points. The shortest way is 0.94 km but
mostly on a major road, so it costs 4.49 km. The quiet parallel route is 1.15
km and costs only its length, so RunLine takes it.</sub>

**What it searches.** OpenStreetMap draws a street with every bend. The
planner only needs the intersections: the bends stay on each edge, so lengths
and the drawn route are unchanged, but there are far fewer points to search.

<img src="docs/readme/graph.svg" alt="The same few blocks twice with the same curved streets: on the left 206 mapped points including shape points between intersections, on the right only the 70 intersections the planner searches" width="100%">

### Ranking

Among routes within ±0.25 mi of your distance, round loops come before
**slivers** (loops so narrow they are nearly an out-and-back), then the lowest
weighted score wins. The score adds these penalties:

| Distance off | Signals | Repeats | Shape | Crossings | Surface | Hills |
|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| 7.0 | 6.0 | 5.0 | 4.0 | 4.0 | 2.5 | 1.5 |

*Shape* is roundness, 4π × area ÷ length², the shaded area in step 3: a circle
scores 1 and the planner's triangles about 0.6. Below 0.2 a loop counts as a
sliver. Two options that share over 70% of their length count as one.

## Architecture

<img src="docs/readme/architecture.svg" alt="The browser loads runline-nine.vercel.app, whose /api rewrite reaches FastAPI on runline-capstone.vercel.app with the rebuilt Charlottesville graph and complete pool. On a coverage miss it forwards the request through RUNLINE_REMOTE_API to the Oracle VM, which serves Washington, DC, New York and Los Angeles from their tile graphs and pools." width="100%">

The capstone backend is released from a committed SHA with
`scripts/release_capstone.py`, which verifies its data against
`deploy/capstone-artifacts.json`; see [unified deployment](docs/unified-deployment.md).

| Part | What it does | Where |
|---|---|---|
| Browser | Map, form, route comparison, GPX download (HTML/JS + Leaflet) | `web/` |
| Route planner | Finds, measures and ranks loops (FastAPI on Vercel, regional metro API on Oracle) | `src/runline/` |
| Saved map data | Charlottesville graph and metro tile graphs, built ahead of time | `graphs/`, metro run directories |
| Precompute | Generates saved routes on the UVA CS cluster | `scripts/precompute_pools.py`, `slurm/` |
| Serving | Answers from saved routes, or hands back to the planner | `src/runline/serving.py` |

## Precomputed routes

To cover more cities and answer faster, RunLine generates a collection of
candidate loops ahead of time for each starting area and surface. A request
filters these saved routes by distance and ranks them by the runner's
preferences. The collection does not include every possible route, so when a
start has no good answer saved, the planner searches live instead.

<img src="docs/readme/precompute.svg" alt="Four steps: generate and save candidate loops ahead of time on the cluster, then filter to the requested distance and rank by preferences when a request arrives" width="100%">

- A **cell** is a 200 m square starting area. Every start in a cell shares
  its saved routes.
- A **route pool** is one cell's saved collection for one surface: loops at
  whole-mile targets from 1 to 12, up to ten per target, with near-duplicates
  removed.
- A **tile** is a 13.8 km map region. Each metro area is split into tiles
  that overlap, so every cell's longest loop fits inside one tile's map.

<img src="docs/readme/pool.svg" alt="One cell's route pool turned into an answer: all 113 saved loops, the 10 within a quarter mile of 5 miles, and the top 3 after ranking" width="100%">

<sub>One real route pool, from the Charlottesville map centre: all 113 saved
loops, the 10 within ±0.25 mi of 5 miles, and the 3 that ranking picks.</sub>

| Complete rebuilt Charlottesville pool check | Result |
|---|---:|
| Requests answered from pools | 548 / 600 (91.3%) |
| Local median pooled time | 64 ms |
| Local p95 pooled time | 129 ms |
| Mixed / road / trail hit rates | 92.0% / 90.5% / 91.5% |

<sub>40 seeded starts × five 3–12 mile distances × three surfaces. Twenty hits
returned two qualifying routes; other requests plan live. This check skipped
live timing. A later fix that retries misses from the connected network and a
wider ring answers 582 of the same 600 (97%) on the benchmark data; it is
deployed, but the production check has not been rerun. The historical paired
study on the original graph measured 76 ms pooled versus 1.41 s live; see [validation](docs/validation.md) for that study
and [presentation release](docs/presentation-release.md) for the new dataset
and public deployment checks.</sub>

**To try it locally,** put a pool file at `pools/charlottesville-va.sqlite`.
The API's `source` field then says `pool` or `live`.

**Metros** are served from their tiles. Each metro run is a directory under
`metros/` (or `RUNLINE_METROS_DIR`) holding the merged `pools.sqlite` and a
`tile-graphs/` directory of that run's tile graphs. A start finds its tile
from its cell, loads that tile's graph on first use, and keeps at most
`RUNLINE_TILE_GRAPHS_CACHE` (default 2) graphs in memory. A start with no
usable pool plans live on the same tile graph. `/api/areas` lists the served
metros after the shipped areas. Optionally, `RUNLINE_TILE_GRAPHS_URL` fetches
missing tile graphs from object storage on first use, hash-checked, into a
disk cache bounded by `RUNLINE_TILE_DISK_CACHE_GB`; see the
[handoff](docs/handoff.md#how-the-app-fits-together). Tile graphs converted
with `scripts/compact_graphs.py` load from flat arrays instead, and answer
pool hits without building the graph; see [compact tiles](docs/compact-tiles.md).

**Status:**

- **Charlottesville:** the rebuilt graph and complete 95 MB pool file are
  hosted directly on Vercel behind both public URLs. Its ten-scenario rehearsal
  returned 30 closed in-band routes with matching GPX exports.
- **Unified hosting:** the original frontend proxies to the combined API.
  Starts outside its local graph use the direct Oracle regional service.
  See [unified deployment](docs/unified-deployment.md).
- **Washington, DC:** Krish's Oracle deployment now serves the pilot
  (72,237 cells, 2.3 GB of pools, 230 tile graphs). A live five-mile request
  returned three closed in-band pool routes with matching GPX. Its
  storage now uses main's indexed run layout (see `docs/handoff.md`).
- **New York and Los Angeles:** batch `b1` finished (278,729 cells with pools,
  9.7 GB, 906 tile graphs) and is served from the Oracle backend.
- **Atlanta, Boston and Phoenix:** batch `b4` finished on the new
  signal-preserving graphs (276,580 cells with pools, 7.5 GB, 963 tile graphs)
  and is served from the Oracle backend.
- **Chicago, Houston and Miami:** batch `b2` finished on the same pipeline
  (283,540 cells with pools, 9.2 GB, 945 tile graphs) and is served from the
  Oracle backend.
- **Top 50 metro areas:** the other batches have not started.

`docs/handoff.md` lists the remaining work, and `slurm/README.md` is the
cluster runbook.

## Validation

The validation report for the course is
[`docs/validation-report/main.pdf`](docs/validation-report/main.pdf) (LaTeX
source alongside; build with `tectonic main.tex`). It checks RunLine against
the eleven acceptance criteria in our proposal using the routing benchmark,
the deployed-system scripts, the automated tests and manual checklists run by
the team.

- **10 of 11 criteria met.** US4 (displayed metrics) and US6 (hilly routes
  climb more than flat) only after the fixes of 18 November; US7 (GPX import), US8 (browser
  checklist) and US9 (nearby starts) after the team's manual checks on
  30 November.
- **US11 (additional areas) partly met.** Every scripted check passes in all
  six areas tested, but the browser checklist in Washington, DC passed 8 of 10
  steps: landmark search gave no suggestions, and start-to-finish is
  Charlottesville-only.
- **Open findings** are ranked with an owner and a decision in Section 4 of
  the report. The largest: half of the reviewed precomputed routes visibly
  double back (3.1–8.8% repeated), the first request in a new city takes
  4–23 s, and GPX files carry no elevation.

How to rerun each measurement is in Appendix B of the report and in
[acceptance](docs/acceptance.md), [deployed validation](docs/deployed-validation.md)
and [validation](docs/validation.md).

## How it was built

| Stage | Change |
|---|---|
| 1 · Prototype | Command-line loop generator on live OpenStreetMap downloads, scored and exported to GPX |
| 2 · Ship it | Saved Charlottesville map data, drive-to starts and address suggestions, so the deployed app never waits on a download |
| 3 · Better loops | Major-road crossings counted from road directions; dead ends removed; narrow loops re-routed and ranked last |
| 4 · Faster | Faster path search, cached crossing checks and bounded searches: an 8 mile route went from 2.5 s to 0.7 s |
| 5 · Scale out | Metro tiling, a map builder for the US extract, a compact pool format and the cluster precompute |
| 6 · Serve | Requests answered from saved route pools, falling back to live planning |

Every routing change is checked against a 32-case benchmark
(`scripts/bench.py`) and a shape audit (`scripts/shape_audit.py`). The maps in
this README are rendered from real output by `scripts/readme_figures.py`.

## Limitations

Traffic signals and surfaces are only as complete as OpenStreetMap's tags,
and the 90 m elevation data describes terrain, not curbs. Check a route
before you run it. Map data © OpenStreetMap contributors (ODbL); elevation
© Copernicus DEM GLO-90.

## Sources

**Data**

- Streets, paths, traffic signals, surfaces, place search and map tiles:
  [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (ODbL),
  through the [Nominatim](https://nominatim.org) search service and the
  standard tile server; the US extract from
  [Geofabrik](https://download.geofabrik.de).
- Elevation: [Copernicus DEM GLO-90](https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM)
  (ESA and Airbus).
- Metro boundaries and populations: US Census Bureau 2020 urban areas
  (TIGER/Line) and the 2020 Census Data API.

**Software and services**

- Python: FastAPI, Uvicorn, NetworkX, OSMnx, NumPy, SciPy, Shapely,
  GeoPandas, pyosmium, Rasterio, Requests, pytest.
- Web: [Leaflet](https://leafletjs.com) 1.9.4 and qrcode-generator 1.4.4.
- iPhone and Watch: SwiftUI, MapKit, Core Location, HealthKit,
  WatchConnectivity, XcodeGen.
- Hosting and compute: Vercel, an Oracle Cloud VM, and the UVA CS SLURM
  cluster for precomputing routes. [gpx.studio](https://gpx.studio) was used
  to check GPX imports.

**References** (cited in the validation report)

- Boeing, G. (2017). OSMnx: New methods for acquiring, constructing,
  analyzing, and visualizing complex street networks. *Computers, Environment
  and Urban Systems*, 65, 126–139.
- Hagberg, A., Schult, D. and Swart, P. (2008). Exploring network structure,
  dynamics, and function using NetworkX. *Proceedings of SciPy 2008*, 11–15.
- Dijkstra, E. W. (1959). A note on two problems in connexion with graphs.
  *Numerische Mathematik*, 1, 269–271.
- Polsby, D. and Popper, R. (1991). The third criterion: compactness as a
  procedural safeguard against partisan gerrymandering. *Yale Law & Policy
  Review*, 9(2), 301–353.
- TopoGrafix. GPX 1.1 Schema Documentation (2004).
- Cáceres, M. and Grant, R. (eds.) (2026). Geolocation. W3C Candidate
  Recommendation Draft, 5 November 2026.

**Generative AI**

- **Claude** (Anthropic), through Claude Code (Claude Opus 5 and 5.5): code,
  tests, documentation and analysis scripts throughout the project, and help
  drafting and checking the validation report. Commits it contributed to
  carry a `Co-Authored-By: Claude` line.
- **OpenAI Codex**: code on the branches named `codex/…` (the unified app,
  the interface refresh, the run and destination modes, the planner
  simplification and presentation preparation).

The team reviewed, tested and is responsible for all AI-assisted work.
