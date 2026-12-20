# Noema Godot WATCH

A public 3D spectator for Noema's hosted Worker. The client draws the public graph from `watch-live/1.0` and makes no world decisions. This is an integration build. It has no authentication material, command path or bundled test world.

## Build and verify

CI pins Godot 4.8 stable and matching standard export templates. The current local qualification is Godot 4.7.2; until the 4.8 workflow passes, use 4.7.2 locally. Set `NOEMA_GODOT_VERSION` to require an exact stable version prefix. Also requires Bash, Node.js 22, Python 3 and unzip on Linux x86-64.

```sh
./check.sh
NOEMA_GODOT_VERSION=4.7.2.stable ./check.sh
./check.sh /absolute/path/start.json /absolute/path/contribute.json /absolute/path/recover.json
godot --path . -- --snapshot /absolute/path/start.json
build/linux/noema.x86_64 -- --replay /absolute/path/start.json /absolute/path/contribute.json /absolute/path/recover.json
build/linux/noema.x86_64 -- --feed https://isolated-gateway.example
build/linux/noema.x86_64 -- --follow-file /absolute/path/to/public.json
```

The optional inputs are bounded public snapshots in chronological order from one world. The script runs model, scene and offline replay tests, produces single-thread Web, Linux, Windows and macOS artifacts in `build/`, tests the macOS archive, and compares source and Linux replay summaries when snapshots are supplied. The macOS check stages the app bundle on the build volume and validates it before writing `build/macos/noema.zip`. Artifacts are unsigned. For native launch without a selected feed, the client stays offline. To inspect a snapshot with the Linux binary, pass `-- --snapshot /absolute/path/file.json`.

## Continuous integration

`.github/workflows/ci.yml` pins Godot 4.8 stable and its matching export templates from the official download host, verifies both SHA-256 digests, then runs the same `check.sh` used locally. The workflow validates GDScript suites, the JavaScript adapter, Web export settings and Linux/Windows/macOS export artifacts. It does not claim that a browser rendered the Web build or that the native exports have been exercised on each operating system.

Use `./check.sh` to package the browser adapter alongside the Godot export. A bare editor export omits the script and the client stays offline. Serve `build/web/` under an HTTPS origin whose `GET /v1/watch/live` serves only the isolated public Worker. Use application/wasm for WASM, application/octet-stream for PCK, Brotli or gzip on transport, and versioned directories with a revalidating HTML entry point. Keep the public endpoint uncached. The [Godot JavaScript bridge](https://docs.godotengine.org/en/stable/tutorials/platform/web/javascript_bridge.html) calls `watch-feed.js`, which pins the page origin, rejects redirects, omits credentials and caps the decoded response stream at 4 MiB. Plain HTTP is restricted to local development. Node tests use simulated fetch responses. The candidate CI workflow runs the exported Web build in Chromium against a schema-valid public fixture and uploads a rendered canvas screenshot; this does not qualify the hosted Worker, live reconnection or release visual quality. The browser uses WebGL 2 and Compatibility without threads. The current network adapter requests a full frame every five seconds after a successful response, with a ten-second timeout, no redirects and capped exponential retries. Test offline, timeout, resumption and stale response behavior against the host before enabling public access.

## Inspect a recorded public sequence

Native `--replay` opens in **HISTORY** mode, paused at the first frame. The viewer never starts its network adapter in this mode. Supply chronological public JSON files from a single world. Invalid ordering, mixed worlds or inconsistent states at the same sequence invalidate the entire recording. Repeated captures at an unchanged head remain separate frames so reconnects can be inspected.

Press **P** to play or pause, **J** for the previous frame, and **L** for the next. The buttons and slider also support keyboard focus. Scrubbing pauses playback. At the end, Play becomes Replay. Each step displays a recorded public snapshot, including the selected site when it still exists. The two-second cadence is for reading and does not reflect elapsed world time. Events between snapshots may be missing.

Use `--verify-history` with the same file list for native playback qualification. The client accelerates the replay timer to 100 ms per frame, steps backwards through the Previous control, and reports `WATCH_REWOUND` after checking the initial public room graph, sequence and deck set. This checks timeline behavior independently of rendering speed.

The recording is kept in memory, up to 1024 files and 32 MiB total. Local files are not authenticated. Only load trusted public exports. Use `--verify` for noninteractive ordered validation and `--snapshot` for a still view.

## Follow an isolated trial

The native `--follow-file` mode polls a single local public `watch-live/1.0` snapshot every 250 ms. The file can be missing at startup. Write a new file alongside the destination, close it, and atomically replace the destination. The client never writes that file, starts a process or opens a network connection in this mode. Publish only the public projection. Keep operator credentials, commands, and private state elsewhere.

Choose a regular file of at most 4 MiB on a trusted local filesystem. Use an absolute normalized path without symlinks. Keep the file and all parent directories under trusted control. Godot's path checks and open are separate operations. They cannot prevent a local attacker from swapping a path or a mount between checks. Network mounts and directories writable by untrusted users are unsuitable.

The viewer skips byte-identical content and labels the display STALE after 15 seconds without a file timestamp refresh or when the timestamp is more than a second in the future. This timer measures publication age. A stalled author can keep rewriting old data, so check cycle and sequence as well. Missing, unreadable, malformed, regressing and wrong-world snapshots hide the scene. They preserve the last accepted world and revision fence. Republishing a valid current or newer frame restores the view. Restart WATCH to switch worlds. A new publication can refresh public presence at the same sequence. Faster writes can skip frames. Use the archived snapshots with `--replay` for a full recorded timeline.

For a headless test after export on Linux, run `python3 tests/follow_test.py build/linux/noema.x86_64 ../integration/annex-replay` from this repository. This requires Python 3 and a directory of chronological public JSON frames from an isolated Worker trial with distinct sequences. The test watches the exported process while replacing a disposable file. It checks publication, duplicates, stale and fresh timestamps, presence refresh, rejection, and recovery. The process reports accepted sequence and room count on stdout. It never prints the payload or path.

## Read the scene

Choose a site from the list or click its deck. Use Q and E for orientation, plus and minus for zoom, and H to return to the overview. The panel shows outgoing public links and the selected site's objects and agents. Orange scaffold frames indicate an explicit `in_progress` flag. A solid form indicates that flag is absent or false. It does not prove commissioning, ownership or service availability. Public events are supplied by the Worker. A resident's last verb is historical.

The **Inspect or navigate** menu lists active sites, public agents, visible work, outgoing links and objects at the current site. **A** cycles active sites. **R** cycles public agents. **W** cycles projects with a build flag or a recent matching build deed. **X** follows the first listed public exit. Select a deck, then click a model to inspect it. A gold pointer marks the selected model. The viewer follows a unique public resident ID across frames, even after a move or display name change. Without that ID, selection lasts for one frame. Agent deeds must name that resident ID explicitly. Nearby agents receive no inferred credit.

Press **D** or choose **Delivery** from **Inspect or navigate** to focus a producer with a public delivery report. The readout gives the cycle and material units delivered to three decimal places. WATCH divides the Worker’s integer `delivered_milli` by 1,000. Reports can recur across frames of one cycle. The viewer never sums them. The shortcut skips producers without a current public report. A missing report leaves output unknown. Only the public condition band is shown.

Run `godot --headless --path . --script tests/industry_test.gd -- "$PWD"/../integration/industry-replay/*.json` to inspect a Worker history with workshop deliveries. This checks the focused producer, the material amount, and withdrawal on rewind. Synthetic checks also exercise malformed and conflicting reports.

Press **I** to cycle institutions or choose **Institution** in the **Inspect or navigate** menu. **Page Up** and **Page Down** scroll the institution details. **H** returns to the overview. The panel shows the public charter, notice, active agreement count, and office rows. The displayed count can be lower than the reported total. An occupied office may omit its holder. WATCH shows a name only when its public row supplies `holder_label`. It makes no location or service claim from the charter, and it clears the selection if the institution disappears.

Run `godot --headless --path . --script tests/institution_test.gd -- "$PWD"/../integration/cooperative-replay/*.json` against the cooperative trial. At sequence 14 select Annex Cooperative. At 22 its Works office is vacant. At 24 it is occupied without a public name. Seek back before 14 to clear it.

Use **Page Up** or **Page Down** from a selected site to follow the first outgoing public exit in that direction. The navigation menu lists each exit with its supplied direction. A newly discovered deck reached via an up or down link is offset vertically. Amber edges mark inclined connections. The layout preserves existing decks even when later links imply conflicting elevations. A click selects the nearest intersected deck at its displayed height. These controls move the observation camera only.

For an annex recording, inspect the gantry while its construction flag is set. A steel portal replaces the scaffold once that flag clears on a PROJECT object. Select Civic Exchange and follow UP to inspect the workshop when the public topology includes that exit. Rewind to the build to withdraw the upper deck. To validate those transitions against a chronological Worker capture, run `godot --headless --path . --script tests/elevation_test.gd -- "$PWD"/../integration/annex-replay/*.json`.

In the isolated workshop capture, move to sequence 10 and press W to inspect the scaffold and its public history. Advance to sequence 12 to see the new collaborative deed and the solid bay. The inspector relates project deeds by site and unique object label. Duplicate labels suppress that association. **Project** here means a public work observed at a site. The read model supplies no project contract, crew roster or completion percentage. Teal landing lights and the ACTIVE suffix reflect the site's public activity flag. Orange indicates construction. Strapped cargo, paired vessels, shuttered bays and broken columns distinguish resource nodes, production, infrastructure and ruins.

Run the targeted checks against the isolated workshop recording with `godot --headless --path . --script tests/inspect_test.gd -- "$PWD"/../integration/replay/*.json`. The basic build runs the same suite against synthetic malformed and disclosure-sensitive frames without depending on that recording.

The graph uses client-local, session-stable deck locations. Lines show public connections, with direction in the inspector. They can cross and convey no traversal cost or geographic scale. The public entity contract has no persistent object ID. Placement is deterministic by label and type within the six visible slots, with priority for work sites on larger decks. Twelve agents per deck are drawn, with identity color derived from the optional public resident ID or a nonunique label fallback. The inspector lists all accepted rows. Models are procedural primitives with no third-party artwork.

In the browser, Reduce motion starts with the browser preference. Use the toggle to change it during a session. The Left and Right buttons rotate the view. On compact windows, **Show controls** opens a scrollable inspector below the scene. Closing it restores the available camera area. On wider windows the inspector stays at the left. The camera centers and fits the scene in the portion of the window outside the controls. The layout tests exercise portrait, short landscape, and a resized root viewport.

## Recent public events

The overview shows recent events newest first. One world sequence contributes at most one ordinary row. Ambient pulses use their separate synthetic IDs, so a pulse cannot hide a deed at the same sequence. Ties retain their incoming order. Older recordings with unnumbered lines keep those lines together after the numbered events. A malformed or future event sequence rejects the frame before the accepted state changes.

Run `godot --headless --path . --script tests/projection_test.gd` to exercise the reader. This candidate consumes the existing public frame and introduces no new projection field.

## Trust and qualification

The adapter validates the public contract, bounded collections, complete graph references, world continuity and sequence before replacing the view. A newer sequence cannot regress the cycle. At the same sequence, presence and freshness may change while cycle, room descriptions, exits, and facilities must agree independent of row ordering. Optional fields used by the viewer must have the expected types. Frames can skip sequences. A failed update hides the scene and clears the inspector until a valid frame at the current head or later arrives. A different world requires a fresh session. Private data filtering remains the Worker's responsibility.

Current limits are 4 MiB per frame, 256 public sites, 128 exits, 256 activity rows and 256 entities per site, 2048 agents, 256 recent events and 256 public institutions with up to 128 disclosed offices each. Rebuilds batch solid and emissive box and cylinder instances. Profiling, incremental updates, audio, live WebSocket delivery, signed native packaging, browser execution, rendered quality review, and human interaction contracts are outstanding. Retain the portal's accessible text path. Rollback consists of removing the new viewer route and restoring the existing portal link. This viewer writes no world data.

Press **F** or select a **Fabrication** entry to inspect the workshop with the latest visible completion. Further presses cycle through reported workshops. The hydraulic press has a jade check and top beacon only while the current public frame reports completions. The count covers the current cycle within the visible event window. It can fall or disappear as events leave that window. An unlit press gives no evidence about earlier work.

The optional workshop `fabrication` object contains only `cycle`, `completed` and the latest completion `sequence`. The viewer rejects unexpected fields, invalid timestamps, duplicate latest sequences and totals above 40. It associates no actor, item, cost or inventory with this report. Replay a chronological capture using `godot --headless --path . --script tests/fabrication_test.gd -- /path/to/public/frame-*.json`.

Press **U** or select an Unclaimed entry to inspect assets whose public flag is set. Two yellow rails across a darkened bay identify unclaimed infrastructure independently of condition. A healthy asset can still be unclaimed. Clearing that flag removes the rails. Only a new delivery report supplies a measured output amount.

## Public history CPU benchmark

Run `python3 profile-history.py /absolute/path/to/integration/record` against an extracted Mill study. The harness compares baseline 5ef0de3 with the current working tree in alternating order (baseline, candidate, candidate, baseline). Each process drops a warmup replay and retains three full passes. The outer median summarizes six recorded passes per build. See profile-results.json for the input digest, engine, timings and scene checks.

The timed interval includes parsing each in-memory JSON string, accepting a complete snapshot, updating controls and applying the scene. It excludes disk reads, process startup, waits, presentation, rendering and GPU work. This is a Linux x86-64 headless observation on a shared host. It cannot establish frame rate. The fingerprint covers public anchors, placements, slot assignment, instance counts, inspector choices and text. It cannot substitute for visual review.

The scene tracks room geometry and resident placement independently. Changes to room names, active state, topology, entity order, ownership, public condition, construction or fabrication rebuild the room geometry. Changes confined to residents update the resident instances in the existing MultiMesh groups. Instance capacity can grow and is retained until room geometry changes. Departed residents are removed from the visible instance range and picking targets. Prose and other changes still refresh the inspector, selection and camera.

## Static study export

The standard build has no bundled study. To package the separate recorded edition, run `./study-web.sh /absolute/path/to/integration/record` with the reviewed 162-frame directory from the Linux study. The tool verifies the digest in profile-results.json, uses an isolated project copy, and writes Noema-Mill-web.zip one directory above this repository. It validates WebAssembly and plays the actual exported Web data pack using headless Godot. It does not run a browser.

Extract the files together at a static HTTPS origin or local development server. Use the MIME types given above. Open index.html through the server. The study build loads only the included public history and has no live fallback. P plays or pauses, J and L step, D locates current delivery and U finds unclaimed assets. The guest and comparison commands are available in the separate Linux lab.

## Workshop activity

On a visible report, press **F** to focus the workshop press. Each count covers recent confirmed completions visible in the current cycle. Repeated snapshots can show the same result. The **Sound** checkbox enables a short spatial completion tone synthesized locally. Muting stops playback. Initial snapshots and reverse seeks are silent. Repeated sequences do not retrigger a completion. Multiple completions in a single forward jump yield one cue at the most recent workshop. A separate listener follows the orthographic view near the point of interest.

The isolated Foundry recording contains 64 public frames. Completions first appear on frames 23 and 34. Export it with `./study-web.sh /absolute/path/to/reviewed/public foundry`. The script checks the recording digest before embedding it and exercises the resulting pack headlessly. Actual WebGL, browser audio, spatial balance and graphical legibility need device testing.
