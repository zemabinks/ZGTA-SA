# Existing SA-MP, open.mp and original browser servers

## Availability and verification scope — 9 December 2026

| Destination | Current boundary |
| --- | --- |
| SA-MP 0.3.7 / 0.3.DL / open.mp | Owned stock-server protocol tests and selected actual rendered PC/iPhone open.mp driving, passenger, combat and movement cases pass. This does not qualify every public server, custom client, launcher, voice/CEF plugin or anti-cheat extension. |
| Independent ZGTA:SA server | Selected browser/native shared-world and downloaded-scenery cases pass. Wider synchronization and gameplay coverage remain in development. |
| Original browser service | Guest entry and nearby players/vehicles have scoped iPhone testing. Service availability, authentication and live vehicle/combat/mission coverage are separate, incomplete requirements. |

Install compatible original resources on the iPhone for the native ISO route;
a Mac asset origin is optional development tooling. Server artwork uses its own
supported download/cache path. All clients must join the same destination/server.
See the [player joining guide](../MULTIPLAYER.md) and [resource guide](../GAME-FILES.md).

Public main includes PR95's combined underwater environment and pedestrian
lighting. The native 0.3.DL iPhone build 748 and original PC 0.3.7-R5 session on owned open.mp
renders the original characters through normal sprint/jump/landing and returns
to rest with exact test state restored. This is scoped movement/lighting
integration, not matched retail timing or full crossplay acceptance.

The detailed cases below retain their original profiles and limits. Older
headless-peer cases do not become rendered-client acceptance because a later,
different scenario used a rendered PC client.

### Stopped reciprocal PC/native roles

Physical native build 635 using 0.3.DL and an actual stock PC 0.3.7 R5 client
normally board, drive, stop and exit an original Infernus on owned open.mp.
In the same session they swap driver/passenger roles; the native passenger
follows the PC-driven car for 211.569 m and both exit normally. Reviewed native
capture, sparse selected PC-window frames and server/PC observations support
this scope. Existing local resources and exact test state are preserved.
Continuous moving-owner handoff, full animation/handling parity and arbitrary
public-server compatibility remain open. See the [journal](CORE_GAMEPLAY_JOURNAL.md).

### Scoped live environment acceptance

The native adapter now handles world-time RPC94 and live-weather RPC152 for
both legacy profiles. Actual iPhone598/0.3.7 day/night and iPhone599/0.3.DL
clear/rain/clear cases pass on the owned open.mp server with retained original
resources. Weather uses a session owner rather than local preferences. See
[the evidence and limits](CORE_GAMEPLAY_PARITY.md#legacy-server-weather-ownership):
these one-native-client scenarios do not qualify arbitrary external servers,
a second rendered peer or complete original gameplay.

### Native unoccupied motion and coupled ownership

Build 561 sends actual native parked-body physics through packet 209 only when
its local role/proximity is eligible. Real owned stock 0.3.7, stock 0.3.DL and
open.mp tests cover a nearer peer, callback denial, the Infernus's valid seat 1,
driver takeover and preserved towing through packet 210. Attached vehicles are
excluded from 209 because the server would detach them.

On iPhone 12 Pro, normal touch moved and turned an original Infernus while a
passive headless observer received the native motion, then normal entry/exit
returned to foot on the driver's side. This does not establish a rendered PC
session, continuous moving-owner pickup, broad vehicle classes or retail timing.


### Original van passenger positions and entry

Build 558 shares original shifted rear-seat coordinates between posing and
passenger sync. On an owned stock 0.3.7 server, the rendered iPhone Rumpo chose
rear seats 2 and 3 through normal touch entry around occupied peers. Both roots
matched the original transforms exactly, and both touch exits returned behind
the van. The server logged two voluntary passenger-entry requests and three
exits. The peers were headless native clients; this is not rendered-PC or broad
moving/transition acceptance. Source 557's host/native CI both passed.

### Player and vehicle damage while seated

Build 557 retains player claims for drivers and passengers and uses original
ordinary-car seat transforms for entity-relative endpoints and passenger sync.
Both owned stock profiles passed seated injury and distinct passenger-root
publication alongside the existing hull/team/foot assertions. Chassis mutation
still belongs only to the actual local driver.

On iPhone 12 Pro with original Infernus 411 and skin 7, both front seats rejected
friendly head shots and enemy shots behind an opaque door. Exposed enemy head
shots injured only the player; the stock 0.3.7 server recorded two 8.25/body-9
callbacks. Passenger sync matched the original seat transform exactly. Touch
exits returned driver-left/passenger-right. Firing and driving peers were
headless native clients; this is not rendered-PC or retail-timing acceptance.

Build 556's original driver hull test remains preserved: 1000 health for a
friendly shot, then 975/950 for enemy shots, with player health unchanged.
Other vehicles/seats, moving reconciliation, unoccupied syncers and broader
weapon coverage remain incomplete.

### Legacy combat team rules

Build 555 uses actual stream-in/RPC69 teams for ordinary outgoing damage and
incoming single-bullet foot injury. Neutral team 255 remains damageable;
members of the same other team retain shot presentation without injury.
Both owned stock profiles passed friendly/enemy tests and decoded their actual
InitGame lag-compensation and vehicle-friendly-fire values. iPhone 12 Pro also
verified unchanged 100 health for a teammate shot, then 8.25 damage and 91 synced
health after an enemy-team update. Its attacker was a headless native witness;
original resources and the normal Metal world were rendered on the phone.
Ordinary car paths above do not establish all occupied-vehicle damage behavior.
Stealth-knife, shotgun and non-lag-compensated replay remain incomplete.

### Server placement while seated

Both stock profiles now discard local vehicle ownership when a server moves an
occupied player. The next on-foot update uses the server destination. Queued
boarding, an old driver position and a pending rider exit cannot move the player
back into the vehicle. The normal iOS game routes exact-height and ground-finding
placements separately. The ground request uses the installed collision at the
destination, including when a spawn is waiting for its interior.

Two native clients exercised both commands on an owned open.mp server with
0.3.7 and 0.3.DL. The observing client received the new position and on-foot
state. The server recorded no voluntary exit callback for either relocation.
See the open.mp documentation for [SetPlayerPos](https://open.mp/docs/scripting/functions/SetPlayerPos)
and [SetPlayerPosFindZ](https://open.mp/docs/scripting/functions/SetPlayerPosFindZ).


Core104 continues the physical-device and asset-identity acceptance. It is an independent Swift/Metal
client with separate adapters for our own HTTP/WebSocket server, legacy SA-MP
UDP, and the original browser world's versioned WebSocket protocol. Full server
playability and retail1:1 gameplay have not been established.

## Verified boundaries and remaining acceptance

| Boundary | Evidence | Remaining |
| --- | --- | --- |
| Independent server | On iPhone 12 Pro build 391 and a browser, both screens showed the driver and front passenger in the same original Infernus. They travelled 37.14 m, both exited, and the browser saw the iPhone player walk a further 5.82 m. On build 394 the iPhone drove 30.75 m with the browser guest in seat 1. Both screens showed both characters and both exits. The server and passenger independently measured the same trip within 0.001 m. An earlier stationary browser reconnect required reboarding before measurement. | Render a driver disconnect between the final exit pose and the first on-foot frame. The loopback regression already covers this interval. |
| SA-MP profiles on the owned open.mp server | Both profiles joined, spawned, exchanged chat and synchronized movement. A physical iPhone driver and a Simulator passenger both rendered their seats through a 38.415 m trip and returned to foot. | Broader RPC, combat and long-session coverage. |
| Server vehicle power and native uplink | On iPhone 12 Pro build 407, both profiles drove the installed original Infernus through engine-off throttle, engine-on acceleration, a moving power cut, coasting, braking, restart and normal exit. The server observed driver entry and exit. A current headless native observer matched the final horizontal stop within 4 mm. The previous socket-read pacing backlog is covered by quiet-server burst and reader-handoff regressions; full transport/bridge race tests pass. | Other vehicle families and a second rendered client for power toggles. This acceptance uses the owned open.mp server, not arbitrary public servers or the original browser destination. |
| Stock Windows SA-MP 0.3.7-R2-2-1 and 0.3.DL-R1 | On each password-protected stock Bare server, the iOS Simulator selected skin 265, spawned in Las Venturas using installed disc resources, and rendered a second player. The desktop peer received 3.55 m of ordinary touch-stick travel on each server. On 0.3.DL, entering an incorrect room password displayed the server refusal and Back returned to the server list. Two desktop clients also exchanged chat on each edition. | Repeat with a physical iPhone and a second rendered client. Exercise vehicles, combat and additional game modes. One profiled 0.3.DL run timed out during spawn and reconnected to class selection. Its unprofiled repeat passed. |
| Installed legacy weapons | In separate 0.3.7 and 0.3.DL Simulator runs, 11 touch-fired shots reduced the pistol total from 51 to 40 on both the HUD and the server. Both runs also switched to the server-equipped knife. | Repeat the inventory sequence on iPhone and test longer sessions. |
| Server weapon skills | Both Simulator profiles rendered independent changes to local and remote pistol skill against a separate network peer. Five skill combinations produced the expected single or paired pistols while retaining six loaded and 34 reserve rounds. | Repeat the rendered skill sequence on iPhone and extend coverage to other weapons. |
| Vehicle contacts and ammunition limits | A touch-fired pistol round in the 0.3.DL Simulator struck the installed original Infernus. The server confirmed the vehicle ID, and a 0.3.7 receiver reported the world impact within 0.00005 m of the shooter. Both profiles also processed a 20,000-round spawn grant and a 60,000-round restore after depletion. | Repeat contacts on moving vehicles and compare stock SA-MP reporting above the 16-bit ammunition limit. |
| Camera and shot synchronization | In the 0.3.DL Simulator, five touch-camera states matched the view received by a 0.3.7 peer. The normal Metal scene drew the peer’s upward and downward aim and displayed one marker for its single shot. | Repeat the camera comparison on iPhone and cover passenger drive-by aiming. |
| DL download/import | Actual official nonempty/empty catalogs, CRC32/size HTTP validation, nativeCPU decode and Metal upload precede184/185 then spawn; Core102 actual UIKit scene passed custom Army skin, legible material text, authored collision and driving/exit/spectator transitions | Physical iPhone scene and large-server acceptance |
| Runtime RenderWare | Owner584DFF/547TXD corpus audits, actual animated custom-ped GPU tests, object materials and authored COL physical contacts; Core103 four retail props pass the actual stock Renderer callback/HTTP/Metal/Rapier path | Complete stock/supplemental and animated-object coverage remains unverified; metadata availability is not render acceptance |
| Vehicle coordinate ownership | Core103212-model/full-quaternion calibration plus raw114 and catalog128 actual UDP checks; two profiles, observer conversion, final parking and respawn | New-session164 only carries heading; absent parked pitch/roll cannot be reconstructed until real rotation sync arrives |
| Server camera/control | Exact command fields/authority tests, actual owned server commands and83 pure camera checks | Integrated rendered following/interpolation/spec transitions; retail camera timings remain unverified |
| Legacy local damage |7714 actual math/network checks across037/DL, exact fractional server seeds, environmentalRPC115, cause53/54 deaths and real respawn cache restoration | Complete incoming combat, hitboxes, weapon/skill/range and server policies |
| Original browser world | The physical iPhone 12 Pro joined play.samp.directory through its official Guest flow, rendered the assigned world and walked 4.529 m using the touch stick. | Verify movement from a browser peer, extended sessions, vehicles, combat and live missions. |

For SA-MP 0.3.7 and 0.3.DL, the native renderer reads a remote player's held
fire key and the magazine state reported by aim sync for the current tool.
This controls flamethrower, spray can and extinguisher effects. Release,
reload, empty magazines, seat changes and stale movement samples stop emission.
On an iPhone 12 Pro, build 431 rendered and fired all three installed tools on
the owned open.mp server using both profiles. The server observed ammunition
use during the holds and stable counts after release. Only the spray can
allowed crouching. A separate native observer received every hold and release
without a bullet event. In a separate live 0.3.DL session, a Mac client decoded
the iPhone player's controls and rendered each effect with the installed PC
textures in Metal. That test used a plain backdrop. Two complete game views,
receiver-side audio and a matched PC retail reference remain open.

The installed browser-world renderer can now load a requested character from
disc when its model is absent from memory. The browser
uses skin 149 for OG Loc, whose PC disc page is 293. SA-MP uses 149 for Smoke.
With the original models and textures, a Mac Metal test showed the front and
back of each character walking and idle. Browser 149 and 293 produced identical
frames while the SA-MP rendering path retained Smoke. Comparing the archived browser
catalogue to the installed PC disc identified 298 matching model and texture
pairs. CJ uses the separate composite player model. IDs 300–311 require
supplemental resources. Live browser outfit changes on iPhone still need a
two-client test.

Tests use an unlisted open.mp 1.6.7.3218 server. Loopback supports host-side
pair tests. A separate private LAN run paired a physical 0.3.7 iPhone driver
with a 0.3.DL Simulator passenger in an original Infernus. Each renderer drew
the other player's seat. Both measured the same final position after 38.415 m
of travel, and the server confirmed both players returned to foot.
Core101's accepted checkpoint is not a public release: Core102 corrects the
proven1m distinction between legacy CPed roots and native feet. Its native
contact margin is separately measured, not presented as retail parity.

Core102 integrates verified downloaded DFF/TXD with real native skinned/static
pipelines and actual existing animation tasks. Authored COL1/2/3 physical shapes
are separate from shadow faces and use body-attached kinematic geometry. Material
text uses native CoreText; exact Windows glyph metrics remain unverified.
The importer has a shared192MiB custom/stock GPU budget. Core103 protects active
references during bounded cache eviction; unlimited active models and large RP
server acceptance are not established. Stale downloads/imports cannot
complete a later connection generation.

The per-server DL disk cache makes room for checksum-verified downloads by
removing older files that the current world no longer needs. It keeps shared
textures and waits for active model imports to finish before reclaiming their
files. A local HTTP test exercised two authored worlds under a one-world
cache limit, including a failed checksum that left the previous files intact.

Core103's owner-local IMG index provides18,108 exact DFF/TXD resources without
bulk extraction. Four ambiguous dictionary names and25 unsupported UV-animation
dictionary carriers remain explicit omissions. The stock COL catalog covers
all251 IMG collections and active explicit COL files. Original header IDs are
hints: exact IDE name/ID provenance selects the resource. A collision-free visual
is admitted only when complete inventory evidence proves there is no authored
COL for that exact stock manifest. No substitute collision box is invented.
These are format/inventory boundaries, not a claim that all assets or gameplay
have been tested. Original archives, indexes and converted files stay local.

## Native legacy implementation

The app exposes a real server-address/profile form, class selection, spawn,
chat/commands, weapon/health/interior commands, streamed players/vehicles,
on-foot and driver synchronization, dialogs, basic TextDraws and click replies.
Installed mode verifies the legacy catalogues through the app's local resource
store. When an original ISO installation supplies the active world, the legacy
session loads the installed map and characters. Development mode uses the
configured Mac resource server. Both modes send gameplay to the selected UDP
server. Installed original-resource sessions do not require a Mac asset server.
See [HOSTING.md](../../HOSTING.md) for the optional development-resource
skin/weapon sidecar setup and [NATIVE_BUILD.md](../../NATIVE_BUILD.md) for Go/Rust/SDK
requirements.

When a server requests a stock object outside the installed world packs, the
native client remembers its model ID. **Update Original Gameplay Files** can
install the requested static objects from the compatible original PC disc
through Files. It verifies the original model, texture dictionary and named
collision before publishing each object. The existing map installation is
reused. Rejoin the server to load the newly installed objects.

Legacy skin IDs are mapped by original model names to the converted asset
namespace; browser aliases and retail IDs are not assumed interchangeable.
The Core103 owner archive provided265 mapped pedestrians. The later physical
browser/native comparison exposed incorrect browser-wire IDs in the exporter:
it had enumerated an animation/style list instead of the explicit model-ID
table. Core104 corrects that boundary. A canonical skin-table audit identified46
unresolved SA-MP IDs:11 null mappings plus35 IDs missing from the generated
catalog entirely. The ten story-character slots need SA-MP's explicit names
rather than retail special-slot placeholders. Thirty-three unresolved models
have exact retail DFF/TXD pairs available locally; availability is not native
conversion/registration. CJ needs its segmented player/clothing path, and the
additional300–311 models need their separately supplied resources. Missing
models are reported explicitly. Core104 separately converts and validates Maccer,
bringing the available count to266 and the canonical unresolved count to45.
The corrected266-model namespace has1148 Python,
532 actual server-row/browser-lookup and1067 extracted native-setter checks.
A separate actual NativeMultiplayerClient/backend WebSocket test passes32
bidirectional foot/driver cases. A real Metal four-model test including Maccer
passes30 animated draws. Fresh actual browser/iPhone scenes now agree on s7
male01 and skin2 Maccer; overlapping recordings verify both directions of short
walking and release. These bounded LAN results do not establish every transition
or existing-server destination.
See [character identity evidence and texture limits](../research/characters/CORE_SKIN_IDENTITY_104.md).
The later normal Taxi trial exposed two additional confirmed differences:
native grey versus browser yellow/orange paint, and simultaneous parked/driven
bodies for the same vehicle. Vehicle parity is not accepted. Concurrent human
phone input prevents attributing the later gas/brake/exit sequence to the
scripted controls; stuck-input and broken-exit suspicions are withdrawn.
Authoritative interior changes
select interior streaming; a high outdoor aircraft position is not assumed to
be an interior solely because of its altitude.

The raw UDP bridge vendors only the pinned Apache2 transport from
[SA-MP Pilot](https://github.com/SA-MP-Android/SA-MP-Pilot), with its license and
provenance under `native-samp/`. Its independently authored C ABI has bounded
handles, queues, packets and asynchronous close. Host race tests, actual C ABI
links and iPhone/universal Simulator SDK links are separate gates. No ReSA code
or original website implementation is included in the public source.

Server-assigned and player-initiated passenger seats use the native entry and
exit controls. Two clients rendered the shared vehicle, with an occupant in
the passenger seat, on an owned open.mp server in Simulator. Both legacy
profiles also passed the installed-object checks with a rendered second client.
The mixed-version iPhone and Simulator trip above also verified player-initiated
seating on the private LAN. Standalone SA-MP binaries and arbitrary third-party
server requirements still need separate tests.

On a legacy server, press **G**, press **D-pad down**, or hold the touch
**Enter vehicle** button and choose **Ride as passenger** to request a free
passenger seat. The driver seat can be empty. A normal tap still uses the
existing entry behavior. The keyboard mapping follows the
[open.mp controls reference](https://open.mp/docs/scripting/resources/keys).

On the owned open.mp server, two native clients exchanged all seven swimming
animations on both 0.3.7 and 0.3.DL. The iPhone 12 Pro also rendered a second
player treading, doing breaststroke and crawling on 0.3.DL. The receiving
client independently recorded all three strokes from the phone's touch input.
Exact retail movement timings and visual parity remain open.

Known incomplete areas include drive-by, broader incoming aim and bullet presentation,
complete combat damage and attribution, full server RPC/pickup/checkpoint coverage,
stock and supplemental object assets, sprite/model-preview TextDraws,
all server menus, client-specific anti-cheat/CEF/voice integrations, large-ammo
policies, IPv6/NAT64 and physical input/performance acceptance. Some servers
require their own launcher or extensions. The app does not fabricate PC memory
checks or claim compatibility with those extensions.

Build 402 was updated in place on iPhone 12 Pro with the existing signing team. Its original resources and preferences were preserved. Offline Metal rendering, touch movement, jumping/landing, camera input and cold restoration passed using the existing installation. Separate password-protected open.mp rooms admitted the phone and two native transport peers on both 0.3.7 and 0.3.DL. The phone rendered the original Infernus damage/repair changes. These are one-rendered-client checks; the earlier two-rendered-client seating results remain separate.

Build403 handles lights, locks and six door positions. On both open.mp protocol profiles, the physical phone displayed the original Infernus component changes and “VEHICLE LOCKED,” then boarded the unlocked passenger seat and exited normally. Both SDKs passed, and the same-identity update retained all541 original-resource/save files and four preference hashes. Engine, alarm, objective, siren override and window actuation remain incomplete. The [official parameter definitions](https://open.mp/docs/scripting/functions/SetVehicleParamsEx) and [wire field order](https://github.com/openmultiplayer/open.mp/blob/master/Shared/NetCode/vehicle.hpp) guide independent compatibility work.

On an owned 0.3.7 server, the iPhone's G command selected passenger seat 1 of
an empty Landstalker. The observer saw the passenger and the return to walking.
The server missed the entry callback when a seated update arrived ahead of
the boarding notification. Player-initiated entries now send on-foot updates
through the original entry animation and switch to seat sync upon reaching the
seat. An explicit server placement takes effect immediately. The initial phone
capture and the corrected client checks are separate results.

On the stock adapter, players entering the driver's seat also report their
animated foot position until they reach the seat. A server-directed placement
seats the player immediately, including when a script completes an entry
already in progress. Remotely controlled vehicles have no boarding character.
The host regression exercises these transitions and repeated seat assignments.

On iPhone 12 Pro with the owned 0.3.7 server, the passenger entry callback
preceded seat 1 by 2.61 seconds and 75 on-foot position updates. A second
client saw both the seat and the return to walking. The same run exposed a
driver reporting occupancy after 18 ms, before the visible entry had finished.
On iPhone build 442, the same profile received 87 on-foot updates over 2.92
seconds before driver occupancy, and 76 over 2.50 seconds for the passenger.
Both entry callbacks arrived and the second client observed both returns to foot.

Ordinary exits now notify the server when the local get-out animation starts.
Two native Mac clients tested the driver and passenger separately against an
owned open.mp server on 0.3.7 and 0.3.DL. Each server log recorded one exit
callback for each voluntary exit, another occupied update during the animation
interval and a return to foot. A server-directed removal produced no voluntary
exit callback. These runs used controlled inputs and a network observer.

On the iPhone 12 Pro, the 0.3.DL server received one exit request for each
seat. The phone continued reporting the passenger seat for 1.57 seconds
(46 samples) and the driver seat for 1.87 seconds (57 samples). A second
connected client observed the player return to walking after each exit. In the same room the server seated the passenger during boarding, and the
phone reported the seat 24 ms after receiving that instruction.

When a script removes the local player, the renderer checks space around the
occupied vehicle before releasing its physics body. An enclosed vehicle or
missing collision falls back to the installed world's last foot support or
the boarding position. Despawning a vehicle keeps the player's current
position. The normal and forced removal commands use separate messages in
open.mp. An ordinary removal plays the local rider's exit clip when one is
available. A repeated request continues that clip. A forced removal ends it
immediately. A normal removal leaves an RC driver in control. Clearing another
player's tasks leaves the local seat alone. Two native clients exercised both
server modes with 0.3.7 and 0.3.DL. The rider tests separately exercised clip
completion and an interruption that returned the player to the same seat.
[open.mp vehicle removal](https://open.mp/docs/scripting/functions/RemovePlayerFromVehicle)


The installed game can finish the get-out animation during simulation if Metal
skips the final draw. It samples the same rider pose used for rendering and
checks the exit against collision. The focused test covers delayed and repeated
inputs at 20, 30, 60 and 120 gameplay updates per second. A physical comparison
of the final foot placement and orientation against retail remains open.

Installed passengers now advance their boarding animation on gameplay updates.
The network uses the pedestrian's facing during entry. A host test withheld
all draws at 20, 30, 60 and 120 updates per second and verified that the
passenger still reached the seat. A late-loaded rider also took the occupied
seat without replaying entry. The 0.3.DL physical boarding check remains open.

## Original browser world

The original adapter preserves its own binary snapshots/deltas, protocol/build
checks, client-owned weapons, fractional health/armour/effects, ordered staff
commands and explicit vehicle/death handoffs. Our independent server retains
strict inventory acknowledgements; they are not invented for the original
service or SA-MP. Local input/physics continue to run in the native engine.

The sign-in screen uses the original service's legitimate Guest-name or Discord
flow and an app-owned session. The native Guest form uses the current public
account API; Discord alone opens a web view. URLSession does not inherit a
separately signed-in Chrome profile. Guest restrictions and the service's build
and protocol checks remain authoritative. A successful Guest POST is followed by
account and build verification, with no automatic resubmission. The Metal
renderer can load the player's installed original ISO resources. The separate
development connection can load converted resources from the owner's Mac.
Guest entry appears after the official account check confirms it is available.

On iPhone 12 Pro, build 387 completed Guest admission and rendered a playable
Metal frame from the installed original resources. The frame included 22 remote
actors and seven vehicles. A normal touch-stick gesture moved the player
4.529 m between two grounded positions while the connection remained admitted.
A simultaneous browser observation of that movement remains open.

An earlier Simulator run displayed the original world and a 53-player roster.
The earlier Discord web view failed to display on that Simulator. The physical
Guest test verifies the sign-in route and walking described above. Discord
sign-in, sustained gameplay and performance still require their own checks.

Remaining original-world gaps include complete live gameplay acceptance,
server-specific UI/mission/extended-record mapping, remote projectile/effect
rendering, locally owned projectile explosions/detonation, some fighting styles
and complete hospital/arena/custom-map transitions. Controlled goldens establish
agreement with inspected browser expressions, not retail1:1 gameplay.

## Source references and reuse boundaries

open.mp publishes legacy-network and custom-model definitions suitable for
independent interoperability research. License review is per dependency:
open.mp-network's MIT notice does not license every linked RakNet repository.
The legacy server component carries MPL2.0 notices. No code from the separately
licensed open.mp RakNet fork has been imported into our transport.

- [open.mp compatibility release](https://open.mp/blog/server-beta-9)
- [Network and model-download configuration](https://open.mp/docs/server/config.json)
- [Legacy-network component](https://github.com/openmultiplayer/open.mp/tree/72bf89ce4c8164f7f7b8271ffc7323bc45ea005f/Server/Components/LegacyNetwork)
- [Network definitions and MIT license](https://github.com/openmultiplayer/open.mp-network/tree/f223fbd90e414f6c35f1d20cf916314ea5dcff6f)
- [RakNet fork and its separate notice](https://github.com/openmultiplayer/RakNet)

ReSA's official site advertises iOS,0.3.7/0.3.DL/open.mp, custom downloads,
controls and extensions. Those are its claims; no ReSA interoperability has
been executed here. Its inspected site/API/download/terms do not establish an
engine-source redistribution license. A downloadable IPA does not grant
permission to incorporate its implementation into this public AGPL project.
Public APIs and legitimate behavior comparisons can inform independent work.

- [ReSA features](https://resa-mp.com/features)
- [iOS download](https://resa-mp.com/download?platform=ios)
- [Public Lua API](https://resa-mp.com/al-loader/api-docs.md)
- [Terms](https://resa-mp.com/terms)
