# Regression tests

Run commands from the repository root. Python runners add that root to their import path, so direct invocation also works from other working directories. Swift and JavaScript companions belong beside their corresponding runner.

| Directory | Scope |
| --- | --- |
| `core/` | Versioned core chains and aggregate gameplay checks |
| `hosting/` | Public-source safety, host setup, origin policy and project generation |
| `resources/` | Resource admission, extraction, conversion and installation |
| `movement/` | Character tasks, locomotion, swimming and physics handoffs |
| `vehicles/` | Vehicle dynamics, occupants, rigs and synchronization |
| `combat/` | Weapons, damage, inventory and animation ownership |
| `network/` | Connection recovery, protocol adapters and remote state |
| `server/` | Independent backend gameplay and persistence |
| `browser/` | Archived-client compatibility patches and recovery |
| `audio/` | Radio, audio delivery and native sound behavior |
| `rendering/` | Native scene, material and rendering checks |
| `ui/` | Input ownership, camera, menus and settings |

Common checks:

```sh
python3 tests/hosting/smoke_public_source.py
python3 tests/hosting/smoke_native_project.py
python3 tests/hosting/smoke_host.py
python3 tools/development/verify_repository_layout.py
python3 tests/core/smoke_core_148.py
```

Some tests require Xcode, native dependencies or owner-provided local resources; inspect each runner's requirements. Passing authored fixtures does not establish retail accuracy, rendered gameplay or physical-device acceptance. Runtime receipts stay in ignored local storage.

`python3 tests/vehicles/smoke_native_surface_contacts.py --owned-game /path/to/installed/SA`
checks original surface groups and wetness against the owner's table, then
passes selected original COL faces through Rapier and the actual tyre-contact
adapter. It also checks the production solver's lateral grip response. It
reuses selected archive members without importing an ISO; original files,
hashes and runtime results remain local. Modified surfinfo overrides and retail
driving feel require separate acceptance.

For external development storage, set `local-only/build-volume` to the mounted
volume and run commands through `python3 tools/development/run_external.py -- COMMAND`.
It refuses a missing or internal volume and routes temporary files and common
package/compiler caches externally. `build_native.sh` uses this launcher
automatically when a volume is configured. Legacy Swift runners share
`local-only/swift-modules` instead of hardcoding a boot-disk temporary path.
This does not relocate macOS service data or existing Simulator installations.

`python3 tests/rendering/smoke_native_simple_shadows.py --projection-only` checks
clipped ground projection, weather strength, optional Metal output and depth
ownership without a native physics archive. Omit `--projection-only` to include
the source-stamped Rapier COL owner. Local acceptance can require Metal and use
`--owned-models` for an original `models` directory and `--owned-timecycle` for
the original timecycle table. It reuses existing resources; no ISO import is needed.

`python3 tests/rendering/smoke_native_animated_shadows.py --owned-game /path/to/installed/SA`
uses original VER2 pedestrian members and ANP3 tracks with the actual skeletal
and Metal shadow renderers. It requires the host installer bridge and a Metal
device, reads only selected original resources, and keeps captures and hashes
under `local-only`. It checks posed silhouettes, world alignment, elapsed-time
fade and the real ground blend/depth pass. This does not establish exact retail
shadow bounds, receiver mapping, or normal iOS gameplay; those are separate gates.

[Developer documentation](../docs/DEVELOPMENT.md)

Core 143: add `--require-gpu` locally to require actual offscreen world/pedestrian Metal sampling. The default source chain includes bounded native texture-plan checks and records GPU availability separately. Original game assets are not required for these authored fixtures.

Core 144: `--with-physics` also executes the actual C/Rapier gravity/force-owner regressions; `--with-transport` includes real Client/adapter/NMP wire ownership against the local host transport. The default chain includes authored spawn/lifetime and pure gravity/camera checks. SDKs, live server acceptance and retail comparison remain distinct.
