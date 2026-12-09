# Native mods and server resources

## Start with an offline resource mod

1. Install your original game resources first.
2. Open **Game → Mod Library → Import ZIP** and select a compatible package in Files.
3. Review its supported resources and preview where available. Imported packages begin disabled.
4. Choose **Enable in offline play**, then start a new offline session.
5. To troubleshoot, disable the package or use **Safe Mode** for the next offline session. **Replace ZIP**, **Remove package** and **Move to highest priority** manage the package and load order.

Selected pedestrian, vehicle, weapon and scenery DFF/TXD replacements, textures,
named COL collision, compatible PC ANP3 character animations and base
`handling.cfg` rows are supported. These replace compatible installed resources;
they do not automatically add new world placements. The original installation
stays separate. Personal per-server profiles are still in development, and
multiplayer uses its own supported server-resource pipeline. ASI/DLL plugins
and arbitrary CLEO/Lua scripts are not executable native iOS mods.

The following format notes describe the supported subset, not universal PC mod
compatibility. See [installation](../GAME-FILES.md) and [multiplayer](../MULTIPLAYER.md)
for the separate base-game and server workflows.

## Supported formats and resolution

Open **Game → Mod Library → Import ZIP** to add local static models. Put each
DFF beside a same-named TXD anywhere inside the ZIP. Names are matched without
regard to case. The library lists package size and opens each model in the
native Metal preview. Use **Replace ZIP** or **Remove package** to manage it.
The installed files live in a separate Application Support directory. To use
a package in the world, open it and choose **Enable in offline play**. The next
offline session matches compatible static scenery by model filename. It uses
the original placement, collision and level-of-detail rules.

Standalone TXDs in the same archive can recolor compatible installed scenery.
Name each TXD after the original scenery dictionary. Only matching material
textures are replaced, so a ZIP can contain a partial dictionary. The original
mesh, placement, collision and material sampling are retained. This works
with paged scenery and distant models whose installation records contain
their original dictionary name. Older distant records without that name
still draw their installed textures. Supplemental textures keep their own
dictionary binding.

Vehicle texture ZIPs can target the vehicle's original dictionary or the
common `vehicle.txd`. A vehicle can use matching rasters from both, with the
original common-dictionary priority preserved. Vehicle geometry, paint slots,
rigs and handling come from the installed game. The offline profile also
applies to vehicles streamed from the installed catalog on demand.

A vehicle DFF can also replace a stock vehicle with the matching model name.
Place its TXD beside the DFF when the model supplies its own textures. A
DFF-only pack resolves its textures from the installed vehicle and common
dictionaries. The replacement uses its own mesh, pivots, seat locations and
embedded collision with the installed vehicle's identity and handling table.
If texture resolution or native vehicle binding fails, the installed model
stays available. This applies to resident and streamed vehicles in offline
play. Compatible boat models use their replacement hull and seat markers with
the installed vehicle's buoyancy parameters.

A ZIP can include a full or partial `handling.cfg` with supported base vehicle
rows. The offline profile selects rows by handling identifier, including when
several stock models share one identifier. This changes supported driving
parameters such as mass, acceleration, steering and suspension. The installed
vehicle supplies its animation group and class-specific handling. The chosen
model supplies the geometry. If the modified setup cannot bind to the vehicle's
native physics, the game uses its installed handling.

Pair a compatible skinned pedestrian DFF with a same-named TXD to replace
the installed pedestrian with that model name in offline play. The renderer
loads the replacement's mesh, skeleton and materials using the installed
pedestrian's identity and animation group. Resident and streamed pedestrians
use the same override. The installed model is used if the replacement cannot
be loaded. CJ's component-based clothing system uses a separate resource format.

For character animation replacements, include a PC ANP3 IFP named after its
original block, such as `ped.ifp`. A partial block can replace individual
clips. Each replacement must match the installed clip's animated bone IDs and
translation track layout. The game uses the first compatible clip in offline
priority order, then the original clip if no replacement fits. Safe Mode
restores the original animations for the next offline session.

Pair a compatible handheld weapon DFF with a same-named TXD to replace its
installed model in offline play. The held model and world pickup use the same
replacement. An embedded muzzle flash is rendered only when firing. Inventory,
weapon behaviour, HUD icons and audio use the installed weapon definitions.

ZIPs can also contain COL archives. Named collision entries replace matching
installed scenery collision in offline play. The game uses the original
placement transform and derives its physics footprint from the replacement.
Safe mode restores the installed collision, including in interiors.

Import starts with a package disabled. Where several active packages target
the same scenery, the highest-priority package with a unique match wins. Open
a package and choose **Move to highest priority** to change the order. The
offline **Safe Mode** control temporarily skips personal modifications while
keeping the saved order. Multiplayer uses its own resource pipeline.

| Area | Current boundary | Remaining |
| --- | --- | --- |
| DFF/TXD | Files import validates static pairs, vehicle models, skinned pedestrian pairs and standalone dictionaries. Offline play supports compatible replacement pedestrian, vehicle and handheld weapon models, static scenery models and texture overrides for paged scenery, named distant models and installed vehicles. Missing, oversized or damaged replacements fall back to installed resources. | Shared dictionaries across folders, older distant records without dictionary names, composite CJ components, additional animated model classes and new placements. |
| COL, IDE/IPL, IMG and IFP | Offline ZIP packs can replace named collision and compatible PC ANP3 character animation clips. Existing native readers support selected original world and animation paths. | New collision placements, IDE/IPL and IMG replacement packs, and other IFP formats. |
| Audio and configuration | Offline ZIP packs can override supported base `handling.cfg` rows. The original installation provides selected audio and environment readers. | Class-specific handling overrides and per-profile audio and environment configuration. |
| Standard server downloads | Build 455 on iPhone 12 Pro joined the owned open.mp 0.3.DL server and visibly switched authored models across worlds 1 → 2 → 1. The Mac native client also exercised eviction under a one-world cache limit. | Larger servers, broader custom resource support and complete profile switching. |
| Independent server scenery | Build 457 on iPhone 12 Pro joined an access-code-protected room using its installed map. Both authored props rendered on two separate launches. The first downloaded two DFFs and one shared TXD. The second authenticated and checked the current manifest with zero asset downloads. The Mac native client also verified single-file corruption recovery and incremental downloads. The production browser route authenticated, verified and visibly rendered the same two textured props. See [hosting instructions](../../HOSTING.md#sharing-decorative-scenery-on-the-independent-server). | The compatible browser renderer uses a bounded static subset and a page-session cache. Persistent browser caching, wider format coverage and other resource families remain open. |
| Native Mod Library | Files-selected ZIP import, progress, persistent storage, model preview, transactional replacement, removal, and an offline profile with priority and safe mode. | Per-server profiles and server-authorized manual archives. |
| Windows plugins and scripts | No general ASI/DLL/CLEO execution support. | Investigate safe, useful native equivalents or restricted interfaces; do not execute incompatible Windows payloads on iOS. |

## SA-MP Essentials review

The [SA-MP Essentials README](https://github.com/ins1x/samp-essentials#readme)
describes a Windows dependency bundle, explicitly excluding fix mods. Reviewing
this pack does not establish support for its loaders or prove visual/gameplay
parity. No pack binaries are bundled with ZGTA:SA or installed into the PC
comparison reference.

| Pack component | Native implementation and boundary |
| --- | --- |
| ModLoader | The native Mod Library supplies the compatible resource replacements listed above. It does not interpret ModLoader plugins or implement every load-order rule. |
| ASI loader, CLEO/CLEO+, MoonLoader, SAMPFUNCS and Lua extensions | Windows process hooks and script APIs are not implemented. Supported resource files in an archive do not make its scripts functional. Useful script-driven behavior needs a defined native interface and separate compatibility work. |
| DirectX 9 and Windows C/C++ runtimes | The renderer uses Metal and the application uses iOS libraries. These Windows DLLs are not iOS rendering fixes. |
| BASS and audio extensions | The existing native audio pipeline supplies game sounds and radio for supported resources. BASS plugin/API compatibility is not provided. |
| curl, TLS, JSON and compression helpers | Native networking, parsing and bounded archive readers cover the app's implemented resource paths. They do not expose the pack's Lua/FFI interfaces. |

Prioritize observable rendering, streaming and gameplay defects in the native
runtime. Evaluate an actual fix mod against its own source, behavior and license
when one is identified; installing this dependency pack alone supplies none of
those fixes.

The separately reviewed [III.VC.SA.WindowedMode](https://github.com/ThirteenAG/III.VC.SA.WindowedMode#readme)
supports classic PC San Andreas 1.0 US through an ASI loader. Its window sizing
and focus controls may help the CrossOver development reference. Version 3.0.8
has been used in scoped windowed PC comparison sessions. It is development
reference tooling, not native iOS functionality. Its display/focus changes are
recorded separately and test-owned changes are restored after the session.

## Required integration design

Keep the ISO-derived installation as the immutable base. Store personal mods,
server-required resources, server overrides and temporary session data
separately. Reuse the existing resource store, verified leases, decoders and
server-generation guards instead of duplicating the installation per profile.

Resource resolution needs an explicit context and deterministic load order.
Its identity must include the selected content/version and profile so stale
imports or GPU caches cannot cross a server or profile change. Disabling or
removing an override must reveal the previous compatible resource without
rewriting the base. This general resolver is still implementation work.

The ZIP reader bounds archive paths, file counts, expansion sizes and resource
budgets. It installs supported resources and skips unmatched ZIP members.
Replacement commits after every selected resource passes validation. Shared physics,
collision, damage, movement and visibility changes must follow server rules.
Personal visual overrides must not silently replace server-required resources.

Use authored or authorized test packs. Verify import, native rendering,
animations/collision where applicable, cold persistence, removal/restoration
and actual server switching separately. Decoder success alone does not verify
a mod pack or universal PC mod compatibility.
