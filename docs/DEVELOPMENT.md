# Developer documentation — ZGTA:SA

This page is for contributors, advanced testers and anyone who wants to understand how the project is built. **If you just want to try the game, start with the [beginner guide](START-HERE.md).**

## First steps

- [Build the native iOS app in Xcode](development/BUILD-IOS.md)
- [Understand the repository's current source layout](development/PROJECT-MAP.md)
- [Repository cleanup and validation record](development/REPOSITORY-CLEANUP.md)
- [Regression tests by subsystem](../tests/README.md)
- [Resource and development tools](../tools/README.md)
- [Prepare/host the browser and native resources](../HOSTING.md)
- [Full native build details](../NATIVE_BUILD.md)
- [Source license and third-party notices](../LICENSE)

## Maintain the player guides with meaningful milestones

Update the [public README](../README.md), relevant installation/multiplayer/modding/
troubleshooting guides and [project status](PROJECT-STATUS.md) when a meaningful
player-facing milestone changes their instructions or availability. Keep the
README player-friendly and capability-based; put build-specific evidence in
the status and parity documents. Distinguish public main, tested development
branches and planned work, and preserve the limits of each verification.
Do not describe a successful build, decoder test or selected crossplay case as
complete original-game fidelity or universal server/mod compatibility.

## Systems and compatibility

For development on an external drive, put its mount path in the ignored
`local-only/build-volume` file. Run tests and development commands with
`python3 tools/development/run_external.py -- COMMAND ...`. The launcher refuses
an absent or internal volume and paths escaping through symlinks. It puts
temporary files and common Python, Go, Node and compiler caches on that drive,
then removes the command's temporary directory. Keep explicit output paths,
browser profiles and Xcode derived data/result bundles there too.
The host-side Swift pack-header cache also follows the launcher's
`ZGTA_DEVELOPMENT_CACHE_DIRECTORY`; an invalid explicit destination disables
that optional cache instead of falling back to the Mac's Library folder.
It does not relocate macOS-managed Simulator installations or service caches.
Verify an external Simulator's boot, app installation and saved state before
retiring its internal copy. Close task-owned browsers after QA and avoid
unbounded recordings or repeated ISO imports for unchanged resources.

| Area | Main technical reference |
| --- | --- |
| Overall feature and test coverage | [FEATURE_MATRIX.md](development/FEATURE_MATRIX.md) |
| Original GTA SA free-roam parity | [CORE_GAMEPLAY_PARITY.md](development/CORE_GAMEPLAY_PARITY.md) |
| Current core development records | [CORE_GAMEPLAY_JOURNAL.md](development/CORE_GAMEPLAY_JOURNAL.md) |
| Original 1.0 game comparisons | [CORE_RETAIL_REFERENCE.md](development/CORE_RETAIL_REFERENCE.md) |
| Native modifications and server resource layers | [MOD_COMPATIBILITY.md](development/MOD_COMPATIBILITY.md) |
| SA-MP/open.mp/browser-world compatibility | [SERVER_COMPATIBILITY.md](development/SERVER_COMPATIBILITY.md) |
| Local resource installation | [CORE_NATIVE_RESOURCES_107.md](research/resources/CORE_NATIVE_RESOURCES_107.md) |
| ISO raw extraction | [CORE_NATIVE_RAW_ISO_108.md](research/resources/CORE_NATIVE_RAW_ISO_108.md) |
| Game files interface | [CORE_GAME_FILES_107.md](research/gameplay/CORE_GAME_FILES_107.md) |
| Native backend build and toolchain | [NATIVE_BUILD.md](../NATIVE_BUILD.md) |
| Independent multiplayer server | [HOSTING.md](../HOSTING.md) |

## Focused original combat and pickup acceptance

Authored parser, inventory, chainsaw cancellation, pickup-clock and vitals regressions run without game files:

```sh
python3 tests/combat/smoke_native_original_melee.py
python3 tests/combat/smoke_native_installed_firearms.py
python3 tests/audio/smoke_native_installed_melee_audio.py
python3 tests/resources/smoke_native_original_pickups.py
python3 tests/resources/smoke_native_pickup_clock.py
python3 tests/combat/smoke_native_weapon_slot_zero.py
```

On macOS with Xcode and Metal, the owner-data acceptance creates a distinct APFS
clone of a complete `Resources-v1` folder and updates only that test installation:

```sh
python3 tests/resources/smoke_native_iso_melee.py /path/to/owned.iso /path/to/Resources-v1
```

An optional `--legacy-archive /path/to/gta3.img` also checks recovery of older
held-model receipts without combat metadata. Original inputs stay unchanged;
clones, converted resources and reports remain in ignored `local-only/`. This is
resource/update acceptance, including original weapon and symbolic armour pickup metadata, health/armour model texture uploads, and unchanged-update reuse. Normal iOS controls, Files selection, physical-device
behavior and retail gameplay comparisons remain separate checks.

The installed-firearm check accepts optional `--owned-table` and `--owned-clips`
inputs for original weapon.dat and installed CLP1 compatibility. Its default uses
authored rows and checks the actual renderer binding and movement gates. It also
checks the minigun association, fixed spin clock and model-local pivot without
opening a renderer or audio device.

Historical CORE reports are organized in [docs/research](research/README.md). Living gameplay and compatibility records remain under `docs/development/`. Preserve earlier failed results and scope limitations when updating them.

The combat and pickup sound check uses authored PCM and an inert playback boundary by
default. Optional `--owned-audio`, `--reference-manifest` and `--reference-wavs`
inputs compare an owner's original PC banks with authenticated local WAVs.
Converted data and reports remain in ignored `local-only/`; no output device is
opened. It also checks pickup stereo routing, admitted-time cadence, accepted
minigun events after final-round selection changes, motor/firing layers, source
inactivity and cancellation. Frozen older receipt selectors remain readable.
Native playback, listening and retail behavior are separate checks.

The remote-foot clock check uses authored tracks and the actual animation owner
and renderer barrel-selection expression. It covers per-player barrel time,
coasting, suspension and independent draw ownership. It does not open Metal or
establish live-server/retail parity; named native trials remain separate.

[← All guides](README.md)
