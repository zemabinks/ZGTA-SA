# ZGTA:SA development status

Reviewed **9 December 2026** against public main and retained physical-device evidence.
The [README](../README.md) is the player overview; [the parity checklist](development/CORE_GAMEPLAY_PARITY.md) records detailed verification and remaining differences.

## Available development functionality

- **Native Swift/Metal iOS client:** build from source; iOS/iPadOS 16+ is the deployment target. No public packaged IPA is currently released.
- **Original PC ISO installation on iPhone:** a compatible classic 1.0 US installer image converts supported resources on-device. Original-world offline play and cold reopening have been tested without a Mac asset server. A fresh complete import is not rerun on every build.
- **Persistent local resources:** matching app updates and selected automatic saved-source upgrades preserve recorded resources/saves/preferences. This does not establish every future migration or signing arrangement.
- **Multiplayer:** selected independent browser/native cases, owned stock 0.3.7/0.3.DL server cases and actual rendered PC/iPhone open.mp driving, passenger and combat scenarios are tested. Arbitrary public servers, plugins and full synchronization remain unverified. The original browser service is a separate, externally controlled destination.
- **Controls and mods:** Modern/Classic controller presets, scoped physical PlayStation acceptance and automatic touch-control switching are implemented. The native ZIP library supports selected offline resource replacements, priority and Safe Mode. Broader remapping, controller coverage and personal per-server profiles remain in development.
- **Roleplay:** independent-server foundations exist, but expanded native character creation, proximity voice, ZPhone and the full roleplay experience remain planned/in progress. Essential original gameplay is the current priority.

## Current integration checkpoint

Public main includes PR95's combined original camera-waterline/underwater environment and pedestrian COL-lighting work. Its whole exact-head workflow and both whole jobs passed; the merged tree matches the tested tree. Physical build 744/748 tests cover normal diving/ascent/above-water return and a rendered PC 0.3.7-R5/native 0.3.DL midnight sprint/jump session with restored test state.

Original scene-colour passes also have scoped build 752 device rendering and normal-movement acceptance with retained resources. [PR96](https://github.com/zemabinks/ZGTA-SA/pull/96) records their source and integration review. The documentation revision includes that implementation; check the linked PR and selected source revision when comparing an older checkout. These device results do not establish a packaged public release or full photometric parity.

**Complete 1:1 accuracy has not been verified.** Original point lights, remaining post effects, matched movement/animation/camera/physics timings, broader vehicles/combat, performance and crossplay coverage remain active work. The original comparison executable is an owner-local qualified comparison copy, not a pristine-certified retail reference. Original assets and private captures stay out of GitHub.

## Earlier development checkpoints

The notes below preserve historical evidence and the limits recorded at that time. Old build numbers or statements that CI was pending are not the current release/status summary.

Build 688 completes normal takeoff, flight, landing and idle on iPhone 12Pro
alongside original PC SA-MP 0.3.7R 5 on owned open.mp. The complete launch clip,
retained momentum, stable heading and rendered native peer pass scoped review.
All 569 recorded resource/save entries and four preference domains survive the
in-place update, and exact test state restores. Focused gates pass, including
95 support/gravity/fall/walk-off cases. Source CI on the final head is required
before merge. Native jump height/travel still exceed this original-PC trial;
stat and frame timing are not matched. See the [matrix](development/CORE_GAMEPLAY_PARITY.md).

Build 668 passes the focused iPhone/native 0.3.DL versus original PC 0.3.7 R5
sprint-to-run comparison on owned open.mp. The gradual handoff, rendered native
peer and restored test state are verified. PR82 and PR83 are merged after both
complete CI jobs pass on their exact final heads. Short-tap input now has focused
regressions, a historical failure witness and subsequent scoped build680 device
acceptance. See the [journal](development/CORE_GAMEPLAY_JOURNAL.md).

Build 663 restores original WALK_START, proportional 4/s walk/run coasting,
ordinary 3.5/s input preparation, and the separate 4/s run association before
2/s sprint entry. Fixed/jittered actual-owner regressions, historical negative
witnesses, the optimized SDK and preserving iPhone update pass. Normal short
sprint cancellation, ordinary run and full sprint/skid are observed with native
0.3.DL and actual PC 0.3.7 R5 on owned open.mp. Test state restores completely.
PR81 is merged after both complete CI jobs pass on its final head. Complete
stat/tap behavior, matched timing, pose trajectories and broader fidelity remain
unfinished; see the [journal](development/CORE_GAMEPLAY_JOURNAL.md).

Build 635 preserves held keyboard glances through normal driver entry and keeps
original-world car side glances at the ordinary solved eye height. The first
vehicle-camera glance is no longer absorbed by its transition baseline. Focused
regressions, the optimized SDK and normal touch entry/glance/release/exit on iPhone
12 Pro pass. A bounded original-PC comparison confirms this stationary car's
relative glance height and pitch within 1 mm and 0.0001 radians. Resources and
preferences are preserved, test state restored and owned services closed. Full
original pitch/history and controller/passenger handoffs remain open; see the
[journal](development/CORE_GAMEPLAY_JOURNAL.md).

Build 629 corrects original-world car entry to the measured original-PC
750 ms eye and 600 ms target phases. Entry/exit now blend physical subject focus
separately from the far render look point. Focused camera and clearance checks,
the optimized SDK and normal touch entry/exit on iPhone 12 Pro pass. The complete
45-second trace has zero drops, and test state is restored. Full original camera
pitch/history and broader gameplay parity remain open; see the
[journal](development/CORE_GAMEPLAY_JOURNAL.md).

Build627 removes the forced90-degree car-camera turn during normal entry and
exit on iPhone12Pro. Original-world car follow retains the incoming view direction;
explicit resets and server seating keep their policy. The complete bounded camera
trace and normal touch/server-admission checks pass. Exact original framing,
entry timing and broader scenarios remain open; see the [journal](development/CORE_GAMEPLAY_JOURNAL.md).

Actual original-PC SA-MP0.3.7/native iPhone0.3.DL crossplay now passes scoped
owned-server driver aiming, normal passenger boarding,69.707m passenger travel
and passenger-side exit. Matched initial on-foot weapon selection agrees.
All original resources remain local. Full animation/gameplay and public-server
parity remain incomplete; see [scope](development/CORE_GAMEPLAY_PARITY.md).

Build620 removes measured iPhone gunshot audio stalls: setup falls from about
204ms to0.05ms per driver shot, and matching1.8-second holds now fire23/24 rounds
rather than9. Original-resource driver poses, empty-clip reload, release,
on-foot touch fire, normal exit and exact test restoration pass. The SDK and
actual PCM/volume regressions pass; source CI is required on the final head.
Owned0.3.7 and0.3.DL received-driver aiming/release rendering pass scoped against
the owned server; test relay slot exhaustion/expiry are reproduced. No1:1 retail
or full crossplay claim is made. See [evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Build618 passes scoped physical driver-animation acceptance: the original
Infernus uses its low-car PED driver clips, aim-only spends no ammo and release
stops firing. The preserving update and exact test restoration pass. Live firing
cadence remains slow; passive stage timing is being built to locate its cost.
Remote driver-pose receipt/rendering is under physical testing. The supplied PC
replacement executable now reaches original on-foot gameplay in the isolated
HDD CrossOver reference bottle, with the installed original executable preserved.
No1:1 timing or full combat/crossplay completion is claimed. PR74 and PR75 passed
complete same-head CI and merged. See [evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Build617 respects the server’s player-animation policy for local and network
players while preserving original ambient pedestrian gaits. On iPhone12Pro,
original skin99 retains its skating clips with the policy off on owned0.3.7,
and uses the original player walk with it on on owned0.3.DL. The server receives
the walk modifier; release stops movement. Exact test state is restored, and
focused protocol, lifecycle, animation-cache and physics regressions pass.
Broader skin/remote-render, weapon-pose and classic-PC timing acceptance remain
open. PR73 passed both complete CI jobs on its final head and merged; PR74 and
this checkpoint still require complete same-head CI. See
[evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Build616 passes scoped iPhone plane-rudder input on owned0.3.7 and0.3.DL.
Actual server callbacks receive both directions and neutral release while bank
and pitch stay separate. Normal touch entry/exit and the preserving update pass;
exact test state is restored. The preceding build614 Dodo short hop now includes
verified touchdown, stopping and exit on0.3.DL. Matched classic-PC comparison,
full circuits, physical-pad flight and wider crossplay remain open. The camera
and plane checkpoints require complete CI on their final heads. See
[evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Build614 passes scoped iPhone helicopter landing/exit-camera acceptance: normal
touch flight and exit return to the player’s prior on-foot pitch, with a reviewed
continuous rendered handoff. Existing resources and exact prior test state are
preserved. Automatic flight-camera tracking, matched classic-PC comparison and
broader gameplay/crossplay remain open. PR71’s saved-source repair and PR72’s
aircraft controls passed both complete CI jobs on their final heads and merged.
The camera checkpoint still needs complete same-head CI. See
[evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Build 612 adds driver-only aircraft touch rudders and corrects outgoing helicopter
yaw input flags. The original Maverick completed normal touch boarding, takeoff,
both yaw directions, landing and exit on iPhone 12 Pro with installed local
resources. Both owned open.mp 0.3.7 and 0.3.DL sessions received left/right flags 256/64,
neutral release and opposite physical yaw while retaining full vehicle health.
Focused wire, actual polling and touch-handler regressions pass. Broader aircraft,
physical-controller flight, retail comparison and the reproduced steep helicopter
exit camera remain open. See [evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Build 610 passes scoped iPhone saved-source recovery, targeted local conversion
and offline cold reopening. The original 4.23 GB image selected through Files in 609
survives the preserving update in the same generation. Captured metadata-only
change is repaired after a full native digest check. With the selected ISO path
unavailable, manual and automatic weather/CULL updates regenerate all 1,180 zones
with exactly matching original data; original textured gameplay renders and
reopens with unchanged source receipts. Exact test save, four preferences,
weather sidecar and source filename are restored. Storage/binding/transaction
and actual owned-ISO host regressions pass. PR68–70 passed both complete jobs on
their final heads and merged. Full same-head CI on this source repair, fresh
full-world import and broader gameplay/retail/crossplay acceptance remain open.
See [evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Build608 passes its optimized SDK, preserving iPhone update and scoped stationary Infernus touch entry/exit camera acceptance on owned open.mp0.3.7. The handoff retains the rendered view across foot-mode and legacy seat resets; reviewed private footage includes the settled on-foot result. Exact test state is restored and owned services close. Classic-PC timing/curve comparison, broader vehicle/seat cases and the steep helicopter pitch remain open. The owner reports another working PC installation; its path/version are pending. Full CI remains required on the published checkpoint. Retained original-source upgrades remain the next foundation gap. See [the scoped evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Build606 passes its optimized SDK, preserving iPhone update and scoped touch-sensitivity/persistence acceptance with original resources on owned open.mp0.3.7. Separate aim/scope preferences retain unchanged defaults. Build605 also verifies touch/keyboard zoom and correct HUD/control layering; an intermittent earlier radar capture omission remains unqualified. Lighting/time, live weather and original ISO weather-zone PRs #65–67 passed both complete jobs and merged into main. PR68 retains scope integration with its test-priority repair under full CI. Complete gameplay, retail, physical-controller and wider crossplay acceptance remain open. See [the scoped evidence and limits](development/CORE_GAMEPLAY_PARITY.md).

Camera direction at zero and near-zero collision clearance now has focused native and literal view-matrix regression coverage, including aim release and held look-behind. Final SDK585 passed the preserving iPhone update, retained-original-world touch entry/drive/exit and camera checks, plus cold reopen with the ISO unavailable. Exact test state was restored. The prior final-eye clearance fix passed both full CI jobs in PR #59 and merged as `17a734d`. Native camera clearance advanced through SDK583. Exterior vehicle views now check the final rendered eye after entry interpolation and shake, using the existing vehicle collision exclusions. The iPhone passed retained-original-world movement, Infernus entry, six camera modes, glances, orbit, short driving and exit; foot look resumed with unchanged feet. A clean static zoom-distance comparison was interrupted by ambient traffic and remains unverified. The separate rendered LAN test carried a browser passenger 4.346 m with the native iPhone driver and completed both exits. Exact isolated state was restored. Physical controller checks, exact retail camera response and full gameplay parity remain open. See [the scoped acceptance](development/CORE_GAMEPLAY_PARITY.md). Touch routing PR #58 passed both complete CI jobs and merged as `930feac6`.

## 7 December 2026 — remote player exit continuity checkpoint 577

Remote driver and passenger rendering now retain the last observed normal exit
pose before rider caches are filtered out. A dedicated presentation owner rebases
the full visual root once at the authoritative on-foot position and heading, then
blends into the current foot animation. It never writes network movement or
converts an already-authoritative human heading again. Identity/rig changes,
expiry, discontinuities, death/ineligible motion and connection resets discard
stale captures.

The original-resource gate passes 4,484 checks, including 64 remote front-seat
handoffs at 15/30/60/120 Hz and 18 rejection cases. Maximum initial world-vertex
difference is 0.000442 m; 43 cases distinguish the former hard cut. All 195 actual
connection-owner regressions pass. Optimized SDK 577 and its same-identity iPhone
update pass, preserving the recorded original files and preferences.

One actual rendered browser client and one actual rendered iPhone 12 Pro shared
the independent test server. Normal browser entry used the right door for the
driver seat, drove 5.665 m, then exited on the left; server observations recorded
action 3 → 0 → 2 → foot and health 100. Reviewed private continuous iPhone footage
shows the remote original character, entry, moving Infernus and completed exit.
The phone endpoint served authenticated game APIs only, with zero original-asset
requests; retained local resources were used. Exact isolated state was restored,
the task browser group closed and all test services stopped.

This is scoped LAN driver acceptance. Live passenger handoffs, latency/jitter,
other vehicles, retail timing and numeric hardware vertex readback remain open.
The apparent clock mismatch in earlier images was capture-time skew; the adjacent
browser/native video clocks agree. No complete gameplay or 1:1 parity is claimed.
PR #55 passed both complete CI jobs at `32d2f14` and merged as `bfaf3dc`.

## 7 December 2026 — boarding camera and collision checkpoint 575

The on-foot camera query now includes the original owned-chassis collision group,
which differs from parked/ambient vehicles. A real original Infernus ray replay
keeps the correctly clear centre ray and catches the previously missed lower
probe. Exterior views start a seeded follow transition at accepted entry; body
mounted views wait for the cabin. Pre-cabin foot framing retains an outside-door
anchor bound to the actual vehicle and entry lifetime. Read-only diagnostics are
restricted to isolated QA installations.

The optimized iPhone SDK and matching-identity update passed. Normal retained-
resource iPhone play completed passenger-side entry into the driver seat, left-
driver exit, then driver-side re-entry and exit. Health remained 100 and the car
root stayed unchanged. Reviewed continuous footage shows the earlier clear follow
framing and completed doors; it does not establish exact retail camera timing.
All 561 recorded resource/save entries and four preference domains survived the
update, and exact isolated state was restored. No new ISO import was required.

Focused gates pass 372 camera-entry/anchor, 457 original physics/exit/ray and
11,680 camera-policy checks, plus actual camera-role and lifecycle regressions.
PR #54 passed both complete CI jobs at `a3a075a` and merged as `331647a`, including
the entry-pose and ambient handoff fixes. Camera source CI remains a separate
gate. Volume-based camera collision, exit framing,
remote-human pose handoffs and rendered multiplayer acceptance remain open.
This is an intermediate checkpoint; 1:1 gameplay is not claimed.

Installed on-foot zoom now uses the PC 1.0 US offsets also present in the owned
browser table: clear-space near/middle/far ranges are 1.45/3.5/5.6 m. The former
middle fallback was 4.5 m. The focused real-motor/camera gate passes 4,277 checks,
including all three installed-versus-browser zooms at 15/30/60/120 Hz; the entry
camera/anchor gate still passes 372. SDK 576 and actual iPhone normal camera
cycling pass with unchanged feet/full health; exact prior isolated state was
restored. This calibrates zoom distances, not the complete retail camera solver.

## 7 December 2026 — native vehicle transition checkpoints

Completed player and traffic-driver exits preserve the original limb pose and
full visual root at collision-checked feet. Heading conversion no longer applies
the idle ROOT turn twice. Native foot/boarding cameras include nearby vehicle
hulls. The earlier cabin-only framing policy is superseded by checkpoint 575;
door closing still owns input. The first look input is preserved.

Normal installed gameplay walks toward the original entry-root door point before
requesting a seat. The approach side stays stable, and the latest seat/door is
rechecked if another player takes the intended seat. A closer bumper start exposed
the direct path pressing against the hull. Build 570 routes around the original
vehicle bounds before approaching the door; the ordinary motor still owns world
collision and support. This is independent navigation, not verified PC task timing.

SDK 570, its matching-identity update and the actual closer-bumper retry passed
on iPhone 12 Pro. Twenty-four on-foot samples span 3.89 seconds, with a largest
sampled step of 0.374 m and the parked Infernus root unchanged. Reviewed continuous
footage shows the approach, entry, cabin camera transition and driver-side exit.
Original BMX boarding and dismount also passed, with full health. All recorded
resources/preferences survived, exact isolated state was restored and owned test
services stopped. Existing resources were reused without another ISO import.

Original-resource pose tests pass 3,628 checks across four car families, both front
seats and 15/30/60/120 Hz; the largest initial exit world-vertex difference is
0.000442 m. Focused gates pass 452 physics/exit, 323 entry-camera, 4,229 walking-camera,
40 authored-bound routes, 18,666 approach-task and 42 controller-request checks.
Both complete CI jobs passed for final source `912a96d`; PR #53 is merged into
`main` as `65db320`. It remains an intermediate gameplay checkpoint.

The owner's 72-second Definitive Edition recording guides visual comparison. The
.8-second camera pullback is capture-guided, not verified PC timing. General world
route finding, broader vehicles/terrain/NPC/multiplayer and exact retail timing
remain open. Build 571 integrates actual on-foot pose capture before the original entry
blend: 96 original-resource cases preserve every tested initial world vertex
within 0.000346 m, with 12 lifetime rejection cases and a held-phase suspension
case. SDK and actual iPhone entry/exit pass; reviewed footage shows the walking,
entry, cabin and exit sequence. Existing files/preferences and exact isolated
state were preserved. Broader remote transitions remain open. No 1:1 completion
is claimed.

Network ambient ejections and fallen-rider arrivals now retain the original
vehicle model, convert the foot heading once and rebase the visual root at
adoption. Subsequent movement stays with the existing pedestrian motor. The
expanded original-resource gate passes 4,209 checks, including 64 car handoffs
and 28 actual bicycle/motorcycle fall-owner handoffs at 15/30/60/120 Hz. Maximum
initial world-vertex error is 0.000442 m; 43 old raw-root cases distinguish the
fix. Rig replacement, expiry, discontinuities and repeated pose queries are
covered. The device SDK passes; live multiplayer rendering of these ambient handoffs remains pending.

## 6 December 2026 — native controller checkpoints 562–563

Modern (default) and Classic now share semantic gameplay frames. Options saves
the profile, radial deadzone and Auto/Always Show touch preference. A common
physical-controller owner filters snapshots and virtual/unsupported devices,
handles replacement and retains neutral rearming. One gameplay touch container
hides and disables all gameplay regions while preserving informational HUD and
normal menu/Files/text interfaces. Pause has controller selection/confirm/back;
map, options, chat and contextual actions remain accessible there.

The optimized iPhone SDK and focused binding, actual-poll/presentation,
settings, action-gating, original-world dispatch and connection-owner tests pass.
The 1,050 legacy client/adapter lifecycle regressions and actual independent
HTTP/WebSocket passive round trip also pass. Checkpoint 561's native CI failure
was a transport-test compile dependency on the concrete legacy adapter; authority
now dispatches through the existing connection protocol with a conservative
unknown-adapter default. Both complete CI jobs passed for source `bddaec0`; PR #51 is merged into `main` as `f1aff50`.

On iPhone 12 Pro, build 562 loaded the retained original world through normal
menus, accepted touch movement and camera input, and persisted the real controller
settings across a cold restart. With the owner’s physical PlayStation controller,
touch controls disappeared while the HUD remained; BMX movement and dismounting
were observed, and the owner confirmed Pause → Options using Options/D-pad/Cross.
The earlier automated hidden-touch check is provisional: its helper lacked the
media session required to deliver actual touch. The corrected helper has positive
touch acceptance on 567; physical-controller blocking must be repeated with it.
The owner confirmed touch restoration after physical controller disconnection. All recorded resource/save entries and four
preference domains survived the matching-identity update; iOS changed the data
container path, so preservation is a content/entitlement result.

A focused regression caught a canceled aim being treated as a fresh trigger press
on return from an incompatible movement task. The raw held-target edge now stays
continuous across those tasks. Aim, foreground, binding and actual-poll tests and
the corrected 563 optimized device SDK pass. Build 563 was installed in place,
preserved the latest autosave and resource/preference inventory, and loaded the
retained original world. Complete optional-button fallback coverage, other physical
controllers, controller-specific/remapped prompts and individual remapping remain
open. Vehicle entry/exit pose continuity is the next gameplay audit.
See the [current bindings](research/ui/CORE_INPUT_BINDINGS.md). This checkpoint
is part of ongoing development, not complete gameplay or controller parity.

## 6 December 2026 — native unoccupied physics checkpoint 561

Real native parked-body motion now reaches the legacy adapter with exact pose,
model-origin conversion and momentum. Local syncer eligibility follows actual
queued role/position; attached trailers keep cab ownership and packet 210.
All three owned server distributions passed handoffs, callback denial, valid
passenger seating and retained towing. The real Rapier regression passed.

Normal touch on iPhone 12 Pro moved and turned the original Infernus after a
nearer peer relinquished eligibility, then entered and exited it on the driver's
side. The peer was a passive headless observer. Final SDK, matching-identity
update and exact saved-state preservation passed; all test services stopped.
Continuous moving-owner pickup, wider vehicles/combat, rendered PC crossplay
and retail fidelity remain incomplete. See the [gameplay matrix](development/CORE_GAMEPLAY_PARITY.md).
The next broad usability priority is the existing controller system: Modern
and Classic profiles, centralized Auto/Always Show touch presentation, complete
action coverage and honest physical-controller acceptance boundaries.

## 6 December 2026 — unoccupied vehicle reception checkpoint 560

The legacy client now decodes packet209 and updates the normal native vehicle
adapter. Physical basis vectors retain their original orientation, including
vertical poses. Syncers keep their independent player lifetime: a known roster
identity need not have a visible or living pedestrian. Active drivers retain
authority, and stream-out/reuse clears the motion state.

All 1,000 lifecycle assertions and both actual owned stock 0.3.7/0.3.DL tests
passed. Server logs independently confirmed callback rejection, passenger motion
with 850 vehicle health, and driver handoff. On iPhone 12 Pro build 560, the
original empty Infernus visibly followed 20 admitted poses through a scripted
5 m/0.6-radian move and return while native player samples stayed fixed. Normal
touch then boarded and exited it. Final optimized SDK, same-identity upgrade
and exact save/settings preservation passed; all test services stopped.

Only the phone was rendered. These scripted poses do not establish native
physics syncer election, outbound pushes/velocity integration or retail timing.
At checkpoint 560, that runtime integration remained open; checkpoint 561 above adds scoped native acceptance. Source 560 subsequently passed both complete CI jobs.

## 6 December 2026 — vehicle camera input checkpoint 559

Mouse input now reaches the vehicle camera for drivers and passengers. The
local Game Files viewer also routes its driving drag to that camera, rather
than changing the saved on-foot orientation. Modal, spectator and scripted
camera ownership still suppress input; control resets clear queued movement.
Actual-source host/iPhone SDK gates and the optimized device build passed.

On iPhone 12 Pro, normal touch boarded the original Rumpo as driver and rear
passenger, operated horizontal/vertical camera movement and exited normally.
Peer-observed car and seat transforms stayed unchanged. The update preserved
560 recorded original/save entries and four preference domains; after gameplay,
the exact isolated save/settings and 559 other entries were restored. Test
services stopped. The peers were headless. This does not verify physical mouse
hardware or retail camera sensitivity, collision and recenter timing.

## 6 December 2026 — original van seat checkpoint 558

The native vehicle builder now supplies the original rear-van offset and
quarter turns. Rendering and passenger synchronization use the same seated
placement while boarding plans keep the raw entry/exit anchors. Actual original
resources passed 179 pose/playback assertions across three vans and a standard
car at 30/60/120 FPS; all 14 seats agreed with the archived browser metadata.

SDK 558 and the existing-identity iPhone update passed. Normal touch on the
rendered original Rumpo selected rear 2 and rear 3 around occupied peers, sent
exact original seat roots, and exited behind the van. The stock server recorded
the voluntary entry/exit requests. The exact save/preferences and 559 other
recorded entries were preserved; all test services stopped. Three native peers
were headless. Retail timing, approach paths, full camera behavior and broader
vehicle/transition coverage remain open. Source 557's complete CI passed;
558 CI is separate. The full project is not complete.

## 6 December 2026 — original seated-player combat checkpoint 557

Drivers and passengers retain player hit identities, and ordinary-car passenger
sync now uses the original seat transform. Original posed occupants and vehicle
meshes determine whether a forwarded shot reaches a person or is blocked.
Only the driver can mutate chassis health.

Both actual owned stock profiles passed the seated/hull/team/foot assertions;
876 lifecycle checks and optimized SDK 557 passed. On iPhone 12 Pro, original
Infernus 411 and skin 7 verified friendly and opaque-door protection, one
exposed-head injury per front seat, exact passenger position and touch exits
on the proper sides. The separate driver and chassis stayed undamaged. Exact
save/preferences and 559 other recorded entries were preserved; test services
stopped. The peers were headless native clients. Source 556's full CI passed;
557 CI is separate. Its earlier original hull-health acceptance remains intact.

Other vehicles/seats and transitions, moving reconciliation, unoccupied syncers,
other weapon paths and direct retail comparisons remain unfinished. This is
scoped gameplay acceptance, not full San Andreas parity.

## 6 December 2026 — native combat checkpoint 555

The iPhone now respects ordinary SA-MP team protection while retaining remote
shot presentation. Owned stock 0.3.7 and 0.3.DL tests passed. A separate rendered
iPhone test kept 100 health for a teammate shot, then received 8.25 damage after
the server assigned enemy teams. The normal menus used cached original game
resources; the exact prior isolated save and server preferences were restored.
Optimized SDK 555 passed with the existing developer identity and preserved data.
The published 554 repair also passed both complete CI jobs.

This remains a partial native reconstruction. Seated incoming gunfire, shotgun
and non-lag-compensated replay, stealth-knife behavior and essential retail
comparisons remain open. See the [gameplay matrix](development/CORE_GAMEPLAY_PARITY.md)
for the distinction between protocol, rendered-device and retail evidence.

## Original weapons on legacy multiplayer servers

A fresh ISO-only installation now supplies the inventory definitions needed for
server grants. On the owned open.mp server, the native inventory and transport
reported the pistol in slot 2 with 51 rounds, then 50 after a server-counted
shot. Switching to a knife preserved the pistol's remaining rounds. Both 0.3.7
and 0.3.DL passed that test.

The 0.3.7 Simulator joined through the multiplayer menu and rendered the
original pistol, a peer, and the HUD. Holding FIRE reduced the magazine from
17 to 5 and the server counted 12 shots. This run used the earlier client
without slot reporting. It later disconnected and rejoined. With revised slot
reporting, the 0.3.7 Simulator and server both started at 51 rounds. The server
counted 11 shots from the touch control and both ended at 40. The 0.3.DL
Simulator joined and spawned with a peer and the pistol. It timed out waiting
for the scenery at the spawn point, before the FIRE test could run.

The runtime now uses player-specific skill thresholds and animation profiles
from the installed PC table. A server skill change keeps carried rounds intact
and sets the capacity for subsequent loads. Control, muzzle placement and
second-hand drawing use the selected profile for each character. Focused tests
used all 37 original firearm rows and the retained installed clip library.
In the 0.3.7 Simulator, the local player and peer independently switched between
one and two drawn pistols. The local pistol kept 6 loaded and 34 in reserve.
Physical-device and direct retail comparisons remain open.

The renderer now gets its local player ID directly when the server initializes
the game. It previously expected the raw packet after the network client had
already handled it. The corrected path retains class and downloaded-model state
and clears the ID on disconnect. Both protocol profiles passed an initialization,
spawn and disconnect regression.

On the same owned server, a second native network client received aim changes,
release and a shot from each protocol profile. The native app samples camera
position, direction and projection from the same displayed frame. Tests cover
the installed on-foot, pistol and scoped camera. Confirming touch input against
the receiving peer and observing its return shot on screen are still open.

Transport errors now distinguish running out of reliable-send attempts from a
failed retransmission. Real local sockets exercised both paths. The earlier
Simulator disconnect still needs a trace with the revised transport.

On both open.mp profiles, the native client's ordinary-shot path reported a
contact on a streamed Infernus as vehicle ID 1. The server received the
offset from the vehicle's origin, the absolute position for a scenery
impact, and zero for a shot into the air. These tests supplied the contact
points. Hitting the same car through the touch controls and installed
collision geometry remains a separate test.

The renderer now registers the visible surfaces of an installed vehicle after
a successful draw. A CPU test using the original Infernus matched 77 rays
against an independent triangle walk, including six rays through empty space
inside its bounding box. A shot starting beyond the nearest surface can hit a
deeper one. A streamed vehicle losing its model also loses its hit target.

The same server granted 20,000 rounds at spawn and an additional 45,535
afterward. Both native profiles retained the full total. The local inventory
can hold 99,999 rounds, while the slot report and absolute ammo RPC carry
only 16 bits. At 65,536 local rounds the server read zero, and at 99,999
it read 34,463. Exact stock SA-MP behavior above 65,535 remains unverified.

## Saved world startup

The world loader now checks each newly declared model against the installed
model index. Reopening the observed 1,672-sector installation requires 6,945
membership checks for overlap validation, down from 5,162,179. Shared placement
groups are validated once and each sector's path is still checked. These counts
measure this validation step. End-to-end startup time also includes disk I/O,
decoding and Metal preparation.

One cold Simulator reopen reached the last sector at 536 seconds and began
connecting at 755 seconds. A subsequent sample on the DL profile found the
loader waiting on reads of model manifest headers. Multiplayer now defers the
initial scenery upload until the server supplies a camera or player position,
or class selection exposes the starting view. A warm reopen can also reuse
verified model manifest headers from the same installed pack. On five original
headers it needed zero nested source reads, down from ten on the first pass.
The next full reopen will measure the effect on player wait time.

## Offline hospital recovery and pickups

The original disc supplied eight hospital restarts in six files totaling
3.2 MB. The updated population table reopened with all eight locations,
244 weapon declarations and 46 armour declarations. Offline death can now trigger
recovery after three seconds of active play. Once collision admits the new
location, recovery clears carried weapons and advances the world clock by
twelve game hours. A failed placement preserves the inventory and vitals.
Hospital fees, scripted exceptions and hardware acceptance remain open.

The jetpack now permits a pistol pickup and refills for a carried shotgun.
It rejects a new shotgun while worn. The original weapon table and installed
pickup coordinates passed that sequence at 15, 30, 60 and 120 Hz.
Sector header reuse also eliminated 96 source reads on a warm pass through
32 original sectors. End-to-end startup timing remains under measurement.

## November 30 remote minigun presentation and control cancellation

Remote characters now own barrel state advanced by their actual gun-association
substeps. Metal selects that state by player identity. Focused checks cover four
display rates, independent owners, suspension, coasting and the literal draw
selection; packet/reaction regressions pass. Both SDKs pass.

Through the normal native Multiplayer menu, an isolated copy of our independent
backend and a real second WebSocket peer joined. The native app rendered the
original remote character and minigun; actual barrel draws reached the spin cap,
coasted after peer aim release and retained phase while further draws continued.
Local ammo remained unarmed. No ISO argument, import, conversion or asset request
was used; resources, source installation, regular app and save were preserved.
Server spawn/peer aim were assisted. This is one rendered native client observing
a second socket peer, not two rendered apps or SA-MP/open.mp acceptance. Docker
returned HTTP 500 and a bounded compatibility query timed out; it was not reset.

Control reset and normal menu presentation now cancel the independent minigun
audio task. The actual controller-owner negative control failed before the fix;
99 navigation cases pass after it. A missing audio-spy callback caused the
preceding checkpoint's native CI failure; its updated dispatch fixture now
passes 185 cases across original, legacy and independent connection policies.
Current-head CI remains separate. Remote audio, retail comparison and current
physical-device acceptance remain open.

## November 30 original minigun audio ownership

The minigun now retains an accepted firing event when consuming its last round
selects unarmed. Its own audio task handles firing layers, stereo tails, the
non-firing motor and stop sample, with admitted-time inactivity and cancellation.
The sound supplement adds six original samples, preserves all 150 earlier
records and retains frozen older receipt selectors. Native mixer levels remain
our existing balance; matched retail mix and fade timing are unverified.

Focused tests pass for all 156 authenticated original PCM/format/loop records,
final-round dispatch, association eligibility, four display rates, pause and
resource replacement. Both SDK builds pass. Normal Simulator FIRE consumed a
seeded final round, selected unarmed, and actually started all six firing voices
plus the original stop sound. The ISO update used the normal native converter
through a private source-URL hook. Cold reopen retained the bank without an ISO argument or sound replay. Normal
movement collected the original 200-round minigun, aiming started its motor, and
release started the stop without spending ammunition. The supplement matched the
PC-source gold; all prior samples, world resources, regular app and old save were
preserved. Starting position/vitals/one round were assisted. No Mac asset server
was available. Original assets and test evidence remain private.

## November 30 natural minigun pickup and barrel rotation

The original minigun barrel now rotates in its own model frame, driven by the
actual gun association and admitted gameplay ticks. Spin-up, capped speed and
coast use a fixed clock; drawing only samples its angle. Focused controls cover
15/30/60/120 Hz, association removal, other weapons, invalid time and local-pivot
math. All 37 retained original firearm skill rows remain compatible.

Both SDKs pass. A read-only original-collision probe found a clear approach to
one original 200-round pickup and confirmed resolved model textures. Starting
with empty inventory, normal Simulator touch controls collected that rendered
pickup and played both original weapon-pickup voices. FIRE consumed 57 rounds;
actual Metal barrel draws reached the spin cap and recorded changing angles.
After release they coasted to zero, then additional draws kept the same angle
and ammunition. The existing resources were reused without ISO access arguments,
conversion, import or a Mac server. Position/vitals were assisted; no weapon was
granted. Source resources, the regular app and prior save were preserved.

Reviewed captures show the original world pickup and carried textured model.
Continuous visual comparison, exact retail phase/grip, current hardware, remote
barrel motion, full minigun audio and runtime skill selection remain separate.
Both GitHub jobs passed at the preceding `fcaf3b6` checkpoint.

## November 30 original minigun and firearm movement flags

The ISO combat update now installs the original minigun model, texture, HUD icon
and source firing row. Its original single-clip `flame` association binds to the
native gun task. Installed firearm profiles also retain arm, heavy, move-aim and
move-fire flags. Poor/pro/cop association names now resolve their actual retained
clips; runtime selection still uses the standard skill level.

Focused authored controls and all 37 original skill rows across 14 firearms pass,
including mobility gates at 15/30/60/120 Hz. The owner-ISO update preserves all 32
prior held pairs, their configuration tail, avatar and unrelated world payloads,
and adds a 192,683-byte minigun pair. Original resources reopen and upload to Metal;
an unchanged repeat update reuses the receipt. Both SDK builds pass.

Normal Simulator Game Files performed the same conversion using a private ISO-URL
hook. The receipt matched the host result. Normal FIRE consumed 67 of 500 seeded
rounds and submitted original muzzle flashes. Release, walking and menu pause kept
ammo stable; cold reopen retained the rendered model and 433 rounds without an ISO
argument or Mac server, and a fresh press consumed another round. Prior resources,
the regular app and isolated save were preserved. The reviewed capture shows the
textured original model and icon; precise firing pose, grip, barrel rotation,
natural acquisition, vehicle/victim damage, hardware and matched retail behavior
remain separate. Four original minigun declarations are retained for subsequent
natural-pickup acceptance. Both GitHub jobs passed at the preceding `604ca58`.

## November 30 original pickup stereo audio

Accepted offline weapon and vital pickups now play their original stereo pairs.
A shared five-frame reference cadence uses admitted gameplay time at a nominal
30 Hz, independent of display rate. Rejected collections remain silent. The
original sound supplement adds four frontend samples, retains all 146 earlier
records and keeps older receipt formats readable.

Focused authored checks and 150 authenticated original PCM/format/loop comparisons
pass, including stereo routing, cadence at 15/30/60/120 Hz and rejected swaps or
full vitals. Both SDK builds pass. In the isolated Simulator, Game Files converted
the actual ISO sound supplement through a private source-URL hook. Its payload
matched the PC-source result. Normal touch collection of original armour started
both actual playback voices, changed armour 0→100 with health at 65, then cold
reopened the bank and vitals without an ISO argument or sound replay. All earlier
sound records, world resources, source installation, regular app and prior save
were preserved. Starting injury, position and empty inventory were assisted;
armour ownership was not seeded. No Mac asset server was used.

Native weapon-pair playback, listening/mix quality, exact retail timing, current
system Files selection and physical-device acceptance remain separate. The
cadence and sample identities use supplementary source references, not a matched
retail trial. Both GitHub jobs passed at the preceding `59afdca` checkpoint.

## November 30 pickup origin and airborne transitions

Offline weapon and goodie pickup volumes now use the pedestrian origin one unit
above the native feet anchor. Ordinary jumping/falling no longer requires a
grounded frame before collection. Respawn waits until strictly after its
deadline and the required distance, while live destinations retain their prior
anchor, grounded eligibility and deadline rules.

Focused actual-owner checks reproduce the previous coordinate, airborne and
exact-deadline discrepancies and pass at 15/30/60/120 Hz after correction,
including existing pause/cold-state and other task gates. Both SDK products pass.
In the isolated Simulator, normal jump and joystick controls naturally collected
an original armour pickup while airborne. Observation at actual acceptance
recorded the pickup origin inside its original volume; armour rose from 0 to 100.
Only initial position, empty inventory and starting vitals were seeded. Original
resources, the regular app and prior save stayed unchanged, with no ISO argument,
Mac asset server, conversion or import. Weapon-specific native jump trials,
swimming/climbing/flight pickup rules, line-of-sight policy, interior semantics,
hardware and matched PC retail behavior remain separate requirements.

## November 30 installed melee sound integration

Native melee callbacks now retain the selected weapon identity for swings and
accepted impacts. Offline installation fills these routes from the original
sound banks, clears stale routes on resource replacement and keeps live-session
configuration separate. The sound receipt adds 25 samples while preserving the
previous 121, with older formats still readable and upgrades tied to the original
table identities. The chainsaw no longer emits a generic swing whoosh; its motor
and continuous cutting audio remain separate work.

Authored conversion, old-pack upgrade, route replacement and actual controller
dispatch tests passed. All 146 original sample formats, PCM payloads and loop
metadata matched authenticated local reference WAVs. One WAV includes additional
C2PA metadata: the first whole-file comparison rejected it, and the corrected
test authenticates that complete file before separately comparing audio chunks.

The isolated Simulator updated only the original sound supplement from the owned
ISO through Game Files, using a private source-URL hook. Its payload matched the
PC-source conversion. Normal HIT and weapon selection played distinct knife and
brass-knuckle samples, then cold-reopened the saved bank and played the knife
again without an ISO argument or Mac asset server. The original world files,
regular app and prior test save were preserved; inventory and position were
seeded. Both SDK builds pass. Victim impact listening, exact retail mixes and
timings, system Files selection and physical-device acceptance remain separate.
Both GitHub jobs passed at the preceding chainsaw checkpoint `a78ec70`.

## November 30 original chainsaw controls

The installed PC chainsaw combo and original idle/walk/run clips now bind to the
native animation task. Held-input cancellation no longer restarts attacks without
a release or new press. Authored controls cover 15/30/60/120 Hz; the actual source
configuration and retained animation library also pass a focused runtime replay.

Normal Simulator controls passed held/released attacks, walking, camera input,
menu pause, cold reopen and a fresh attack afterwards. The existing original
model and animations were reused, with no ISO argument or Mac asset server.
Inventory and starting position were seeded. The regular app, original resources
and prior isolated save were preserved. Both SDK products pass; this is not a
physical-device run. Exact grip, continuous cutting/contact, original audio and
matched retail behavior remain open. Both GitHub jobs passed for the preceding
armour checkpoint `e612ead`.

## November 30 original armour pickup integration

The installed offline world now reads bounded symbolic pickup models from the
original SCM used-object table. The owned disc supplies 46 unconditional armour
placements in INITIAL. Their original body-armour model and texture dictionary,
and the original health model and dictionary, extend the existing resource
transaction. All 188,958,557 earlier payload bytes were retained; only 189,861
model bytes and the relevant catalogue metadata were added. Older pickup
receipts remain readable and can be upgraded without a fresh world import.

A normal Simulator Game Files update performed that extraction/conversion from
the actual ISO inside the app using a private source-URL hook. Normal touch input
collected a rendered original armour pickup, raised armour from 0 to 100 while
preserving 65 health, held its countdown through a 45-second menu pause, and
cold-reopened the same vitals and positive countdown without an ISO argument or
Mac asset server. The source position and initial injury were assisted; armour
was not seeded. The native receipt matched the separately verified host update,
and earlier resources, the isolated save and regular app were preserved. Both
SDK builds and focused parser, clock, vitals, population and zone regressions pass.
Both GitHub jobs passed at the preceding published checkpoint `2b0fcbd`.

This pickup path currently operates on foot in the exterior and uses the
runtime's existing 100-point vitals ceiling. Interior area ownership, vehicle
and swimming collection, original pickup audio and variable stat-based maxima
remain open. INITIAL supplies no health placements; health refill eligibility
has authored tests, with original model compatibility checked separately.
Current normal system Files selection, physical-device execution and matched
PC retail behavior remain separate acceptance requirements.

## November 29 essential gameplay and resource checkpoint

The current development branch contains the standalone ISO conversion/runtime
and subsequent native rendering, population and pause fixes. Original offline
M4 gameplay now loads embedded flash resources from the retained installation;
the normal-button recording shows its original muzzle flash. This is scoped
Simulator evidence, not retail 1:1 or current physical-device acceptance.

The macOS CI compiler exposed a type-checking limit in the legacy rail-coordinate
loader. Splitting that conversion into typed components preserves its Float32
rounding and axes; the focused installed-resource Swift/Metal regression passes
locally. Both GitHub jobs passed at the published original-pickup checkpoint `9692157`.

The current development batch adds original melee model/texture conversion, PC combat
configuration, shared animations and persistent ammo-free inventory. An isolated
owned-ISO upgrade and normal Simulator bat/flowers controls with cold reopen
passed; inventory was seeded for that native trial. Chainsaw contact, complete combat effects and retail timing remain open. The
upgrade retains unrelated world data and handles older optional-metadata receipts.

The literal original pickup reader now includes the ammo-free melee form.
A focused owned-disc update retained all 136 earlier records and added 108 melee
records. The Simulator's Game Files update independently extracted and published
the same table using a private document-URL hook, preserving all 188,958,557
resource payload bytes. Current combat models and animations are reused; an
unchanged update preserves the receipt's identity. Both SDK builds and focused
parser/population regressions passed.

Normal Simulator touch input now acquires the original knife, renders the held
model, switches between knife and brass knuckles, delivers the knife HIT marker,
and cold-reopens the saved inventory with a positive pickup countdown. Only the
starting position and brass ownership were assisted; knife ownership was not
seeded. The Mac asset server and ISO were unavailable to the app. The previous
approximate start was under original building geometry; a measured clear approach
replaced that fixture without weakening saved-position validation.

Offline pickup respawn and rotation now use admitted gameplay time. A 45-second
normal-menu hold left the countdown unchanged; cold-load time also stayed outside
it. The last short countdown then expired during admitted play after reopening,
consistent with the saved world clock. Slot zero now exposes brass knuckles in
the chooser without also offering fists, cycles the occupied weapon correctly,
and selects a new pickup from that unarmed slot. Authored actual-owner checks
cover pause/resume, cold restoration, inventory changes and 15/30/60/120 Hz.
Both current SDK builds pass. Normal Files selection, current physical-device
acceptance, pickup interior behavior and matched retail timings remain separate
requirements. The slow Simulator cold load is not a performance acceptance.

Essential PC gameplay and standard multiplayer characters remain the priority.
Native ZIP mod management and separate original/personal/server resource layers
are required development work; optional CJ activities and campaign progression
are not crossplay blockers. Consult the [gameplay matrix](development/CORE_GAMEPLAY_PARITY.md),
[mod matrix](development/MOD_COMPATIBILITY.md) and [server status](development/SERVER_COMPATIBILITY.md)
for partial support and remaining verification. Earlier sections below are
historical checkpoints, including their then-current build labels.

## November 28 native development checkpoint

The native installer reads a compatible original PC disc from Files and builds
a persistent Metal free-roam installation. Saved exterior sectors reopen
without a Mac asset server. The source batch includes streamed interiors,
pedestrians, vehicle physics and audio, the original-resource HUD and the
local add-on import for SA-MP objects.

The focused Simulator Files import saved 108 retail texture dictionaries for
SA-MP. All 68 dictionaries in the independent original-archive comparison
matched their expected hashes. After removing the test ISO, the normal native
app rendered an object that required the saved pack in separate owned open.mp
0.3.7 and 0.3.DL sessions. In both sessions, Metal rendered a second client,
the player stood on the object's original collision surface and the player
dropped back to the runway when the server removed the object.

The newest exporter fixes were verified with actual add-on sources through
the native decoder and Metal upload on the Mac. The iPhone 12 Pro ran the
installed world through the ordinary Play Offline menu with the Mac asset
server unavailable. The isolated save was byte-identical afterward. The
original campaign, retail gameplay comparison, multiplayer on the physical
iPhone and additional server compatibility remain open.

## Core209: successful climb poses follow the completion cause

At this historical checkpoint, Build 209 verified that successful top and vault
completion select their corresponding finish clips. An abort during either
phase retires the existing action. Held roots, cause-specific release velocity
and uninterrupted phase timing remain in use.

Actual unchanged owners reproduce twenty wrong finish selections across thirty
cases. Current first-completion snapshots pass all thirty cases, including ten
successful controls at five display rates. The shared test carrier captures
the actual completion clips; successful-case assertions and explicit abort
controls replace the previous phase-only finish assumption. All six retained
movement gates pass, and twelve static phase/root traces exactly match the
accepted preceding build.

Both fresh SDK products and the uninterrupted current physics/audio/transport
chain pass. A normal-SDK Simulator case climbs at original static geometry.
The owned server reacts to an actual published stand-phase packet with a
production equipment grant; normal native removal and reclimb/finish follow.
The initial acknowledged spawn and reactive grant are explicit test boundaries.
Saved captures are reviewed after all owned apps and services close, with
installed resources and preferences preserved. Gear acknowledgements belong
to the native self connection; the second protocol peer records position and
action rows.

The outgoing stand packet does not establish the native phase at grant arrival.
The precise completion-tick pose is a separate CPU check; static app captures
do not establish every intermediate GPU frame or a later safe landing. The
pinned community classic-source reference separates abort association removal
from successful finish selection. Exact original-PC fade/caller timing, grip
and sole contact, shadows, materials, remaining resources and sandbox systems
remain open. No rendered-browser, physical-device, campaign or1:1 claim.
Original resources, raw evidence, reference source and private ancestry stay local.

## Core208: persistent equipment ownership retires climbing

Build 208 is the latest verified source batch. A jetpack grant now retires
an active climb from persistent equipment state, even when focus/input
cancellation clears its queued drop. Ordinary cancelled Let go input keeps
a valid hang; granting then revoking equipment before the physical tick does
not invent a permanent drop. Normal climb release roots and velocities remain
in use.

Actual unchanged owners reproduce the missing retirement. Current selected
native owners, original animation tracks and Rapier checks cover six actual
climb phases and five display rates, with first-receiving-fixed-tick ownership
observations. Separate retained release, climb, task-handoff, archived flight
motion and flight-animation checks pass. A moved helper in the older flight
replay is corrected without changing its numerical assertions.

Both fresh SDK products and the uninterrupted current physics/audio/transport
chain pass. A normal-SDK Simulator case uses ordinary touch menus to equip a
jetpack while hanging at original static geometry, return to grounded control,
remove the equipment and reclimb, pull up, finish and resume foot input.
Actual equipment commands and self gear acknowledgements are observed on
the native connection. A second protocol peer receives position publications. Saved captures are reviewed after every owned app and
service closes, with installed resources and preferences held.

The exact grant/input-loss ordering is isolated by the CPU regression; the
normal UI case is not a deterministic reproduction of that race. An authored
initial acknowledged spawn remains a fixture boundary. Moving-handhold
rendering, hand/sole placement, shadows, exact original-PC caller timing,
remaining resources and sandbox systems remain open. No actual browser-renderer,
physical-device, campaign or1:1 claim. Original data, raw evidence, community
reference source and private Git ancestry stay local.

## Core207: climb release and fixed-tick foot handoff

Build 207 is the latest verified source batch. A finished climb now supplies
its exit velocity once to the receiving foot physics tick while retaining
the final held root on the completion tick. Ordinary abort and a missing
owner clear horizontal motion; the timeout alone has its distinct backward
impulse. Stand and vault exits retain their separate forward/downward motion.
An abort no longer inherits generic carrier momentum.

Actual preceding-source checks reproduce the release differences. Current
native controller, animation, selected Renderer methods and Rapier checks
cover five release causes, several headings and display rates, with separate
timeout controls. Existing carrier, jump, fall and hit checks pass. Shared
test carriers include the new optional release storage. A swim-effort replay
now observes completion before charging the outgoing task; deliberately
omitting that completion order is rejected by its unchanged budget checks.

Both fresh SDK products pass and remain byte-identical through subsequent
test-only corrections. The complete current physics/audio/transport chain
passes in one uninterrupted run. A normal-SDK Simulator case uses original
static world collision and ordinary touch controls to hang, let go, land,
reclimb, pull up and resume foot input. Saved captures are reviewed only after
all owned apps and services close; installed resources and preferences remain
intact. A second protocol peer observes the production position publications.

The initial acknowledged server spawn, CPU test inputs and protocol observer
are explicit fixture boundaries. This is not an actual browser rendering or
original-PC runtime comparison. Exact retail caller ordering, moving-handhold
rendering, foot planting, remaining assets, AI and other sandbox systems remain
open. No physical-device, campaign or 1:1 claim. Original game data, raw
evidence, community reference source and private Git ancestry stay local.

## Core206: entity-relative native climb handholds

Build 206 is the latest verified source batch. An admitted physical handhold
now retains entity-local position and heading, follows the current pose and
point velocity, and ends when its owner disappears. A vehicle's live entity
can retain a replacement solver; a despawned/recreated vehicle ID or imported
object generation cannot inherit its task. Heading stays continuous through
the angle wrap. Static phase timing and the existing initial query policy
are retained.

Actual unchanged owners reproduce the moving/removal failures. Current native
physics checks cover translation, rotation, point velocity, query-to-task
resolver replacement and moving phase completion at several display rates.
Static stand/vault phase traces exactly match the preceding controller.
Separate real Renderer/scene checks exercise vehicle solver replacement and
imported-object generation lifetime; retained jump admission checks pass.

Both fresh SDK builds and the uninterrupted current physics/audio/transport
chain pass. A normal-SDK Simulator case covers crouching, three jetpack cycles,
ground handoff, an ordinary jump and subsequent walking. The exact compiled
UI runner is reused with the actual SDK app. Captures are reviewed after every
owned app and service closes, with installed resources and preferences held.
This general input regression does not establish rendered moving-climb parity.

Already-admitted authored carriers are a fixture boundary. Original train,
boat and surface eligibility, exact exit velocity/caller ordering, rendered
foot planting and moving-handhold presentation remain open. Original-PC and
physical-device fidelity, other resources and remaining sandbox systems are
also incomplete. No campaign or 1:1 claim. Original resources, raw evidence,
account data and private Git history stay local.

## Core203–205: target admission, jump clearance and reload ownership

Build 205 is the latest verified source batch. Passive-player metadata stays
independent of buffered movement. Living-target queries require positive
current and displayed life and an on-foot role. Normal strikes exclude fallen
bodies; ground strikes retain them. Rendering and radar keep the full roster.

Native jump launch checks raised body clearance after testing an accepted
climb. Blocked jumps do not enter airborne motion; both animated and fallback
input paths use the check. Existing launch force and local animation timing
are retained. The independent server no longer broadcasts temporary reload
progress as a persistent status message. Inventory state and the action reply
still report the real reload, while durable action notes and errors remain.

Both fresh native SDK builds pass. A later presentation-test API correction
changes only independent test scaffolding; exact native, build and dependency
inputs establish that those SDK products remain current. The uninterrupted
current physics/audio/transport chain passes. Real native physics and local
animation fixtures cover jump clearance and climb precedence at multiple
frame rates, with actual preceding-owner differences retained separately.

Retained normal-SDK actor cases cover join, reactions/fire, crouching and
restoration. The new normal-control pistol/shotgun case covers aimed and hip
fire, crouched hull claims, reload completion, grouped hits, actual target
health loss and single ammunition/acknowledgement ownership. The previously
observed persistent reload notice is checked in this run. Saved captures are
reviewed after every owned app and service closes. The compiled UI runner is
reused with the actual SDK app; no private menu constructor or binary state
injection is used.

These results have explicit fixture boundaries: authored inventory, calibrated
targets, compact vehicle hull rows and compatibility-state projections. Tracer
submission does not prove GPU completion or audible effects. Original special
jump exceptions, all climb surfaces, moving handholds, foot planting, ambient
and police systems, remaining resources, external-server acceptance, device
performance and original-PC fidelity remain open. No campaign or 1:1 claim.
Original data, raw measurements, captures, accounts and private history stay
local.

# ZGTA:SA project status

## Core202 precise armour reactions and authoritative NPC fire

Native build 202 is the latest verified source batch.

Remote armour retains finite fractions, with zero for missing or invalid
primitive values and no life-style upper cap. The literal renderer snapshot
and existing remote animation controller preserve fractional hit reactions
without local input stun. The legacy adapter converts its integer armour
explicitly. Local and server damage authority remain separate.

Non-dead submitted NPC occurrences reach the existing data-driven fire
particle owner at their displayed feet. Down posture lowers the origin;
the dead bit separately excludes emission. The shared origin parameter now
describes posture for both human and NPC callers. This adds no new ignition,
damage, task goal, run-over prediction or multiplayer ownership authority.

Actual preceding-source witnesses reproduce eighteen admission discrepancies
across thirty-two selected records, a suppressed 0.5 to 0.25 armour reaction
through the real row/snapshot/animation owners, and missing NPC fire through
the actual append/occurrence/particle path. Current default authored armour
checks cover both foot and driver admission, invalid primitives, missing
columns and actual damage/no-damage reactions at 30/60/120 Hz. Optional private
scalar comparisons and all 179 occurrence checks pass. The retained movement,
contact, connection, frame and project gates pass. Both SDK builds pass
against 269 frozen native inputs, and the full current physics/audio/transport
chain passes in one uninterrupted run with 1,572 frozen inputs.

The first full-chain attempt stops at an existing rider-pose compiler's
240-second timeout with no diagnostic. Its generated input is byte-identical
to the preceding passing build. The unchanged gate passes under its original
limit, and the full current chain is rerun. The failure remains recorded.
All tracked and native inputs remain identical, so the verified SDK products
are reused by exact input identity without another app build.

Three normal-SDK Simulator UI cases cover join, actor checks and normal
restoration. There is no private menu constructor or altered app binary.
A real independent backend and source-admitted NPC use production codecs,
normal touch controls, supported teleport and actual server NPC damage.
Private fractional row and scripted NPC burning projections are explicit
compatibility-fixture boundaries; the production independent backend still
does not simulate NPC ignition. Saved captures are reviewed after owned
apps and services close. The exact normal SDK app, installed resources and
meaningful preferences are verified after the cases.

The authored CLP tests establish controller behavior, not full rendered-rig
or retail fidelity. NPC run-over prediction, complete protection/ghost and
contagion admission, per-actor spatial fire audio, full original assets,
ambient/police behavior, world materials, traffic handling, external-server
acceptance, classic-PC comparison and physical-device performance remain
open. No campaign or 1:1 claim. Original resources, raw private evidence
and private Git ancestry stay local.

## Core201 remote actor life, fire and frame heat

Native build 201 is the latest verified source batch.

Remote actor life preserves finite fractions and its protocol upper bound;
booleans, strings and nonfinite values use the existing default. Foot animation
uses the same alive state. The legacy adapter explicitly converts its existing
integer health. Vehicle health and local/server damage authority stay separate.

Remote foot flames enter the existing data-driven particle owner only after
the actual occurrence submits geometry, using its displayed feet and alive/dead
height. Co-located bodies keep separate state. Drivers, passengers and explicit
own-body occurrences do not gain this emitter. Vehicle heat points are replaced
at each draw boundary; an absent occurrence cannot linger until the age limit.

The actual old row decoder reproduces sixteen discrepancies across twenty-six
controlled selected-admission records. Its small positive life values can select
death. A separate actual old draw-boundary witness retains a removed heat point.
Current actual-owner health, contact, occurrence, movement and connection tests
pass. The first private driver used an incorrect connection-test filename;
that failure is retained, with a corrected passing follow-up. The first full
chain stopped at an older draw-plan carrier missing the heat-cache storage used
by the actual frame statements. That failed run is retained. The corrected
carrier includes the real storage and asserts retirement of its old point.
All 269 native inputs remain unchanged, so the existing verified SDK products
are reused by exact input identity. Both SDK products pass against those inputs. The full current physics/audio/transport
chain passes in one uninterrupted run with 1,569 frozen inputs.

Five Simulator cases exercise normal touch gameplay, original-protocol traffic
entry/re-entry, actual vehicle ignition/repair, separated remote fire on/off,
and restoration. A distinct private menu-constructor overlay selects the existing
loopback original-world adapter. The independent server provides an explicit
original inventory baseline from its production inventory. Normal production
teleport and vehicle-condition messages control the engine-contact scenario;
ordinary browser peer movement/action messages control the remote flame case.
The observer is placed at a separately supported nearby point. A stale private
stock-provider configuration path is corrected, with exact existing catalogs
verified and successful native HTTP replies recorded. This establishes the
catalog routes, not complete raw-model conversion or rendering coverage.
All five UI cases pass. The primary acceptance script then fails at an inherited
selfhost-only walking/parked exit predicate. That raw failure is preserved.
A separate checker verifies the original adapter's explicit exit messages and
all remaining guards against the unchanged records. The first remote-clear
capture leaves the character outside the view. Three additional UI cases reuse
the exact same private app, with normal camera orbits before and after clearing
the peer's fire flag, to establish a visible extinguished remote body. Their
separate acceptance and saved captures are checked after shutdown.
Saved captures are reviewed after owned apps and services close. The normal SDK
app is restored and verified; installed resources and preferences remain intact.

This controlled entry product is separate from the normal public sign-in flow
and an authenticated original-site session. The observer is protocol-only;
SDK compilation is not physical iPhone acceptance. Remote fire contagion still
needs the complete protection/ghost and presented-life filters. Per-character
spatial burning audio, precise fire scale/blending, traffic handling/contact,
world materials, complete NPC/police behavior, external servers, original-PC
comparison and physical-device performance remain open. These are selected
archived-browser compatibility corrections, not verified retail equivalence.
No story campaign or1:1claim. Original resources, raw private evidence and
private Git ancestry stay local.

## Core200 vehicle fire contact

Native build 200 is the latest verified source batch.

The original-world fire query now recognises fresh rendered vehicle heat points
at the actor body centre in GTA Z-up coordinates. Smoke cannot ignite an actor.
Repair or physical burning suppression removes the point. The existing original
controller owns ignition, fractional damage and water extinguish; vehicle,
protocol and readiness guards remain intact. Other multiplayer protocols gain
no local damage authority. Fire duration, damage amount and forces are unchanged.

Two preceding-source runtime failures reproduce the missing query and ignition.
The focused actual-owner test passes 113 checks, including 36 hot-only records
from an unchanged selected archived predicate. The default asset-free gate and
retained original gameplay, reconnect and project/layout checks pass. The first
authored Swift fixture compilation failure remains recorded with its outcome.
The initial private test-project build also failed on two relocated installer
paths; correcting those paths left production sources unchanged.

Both SDK products pass against 269 fixed App/build inputs. The full current
physics/audio/transport chain passes in one uninterrupted run with 1,566 frozen
inputs. Four Simulator cases exercise actual gameplay, rendering and protocol
updates. A distinct private menu-constructor overlay selects the existing
loopback original-world adapter. Its local server explicitly projects the real
inventory into the original guns baseline. Ordinary production teleport and
condition messages place the actor beside the registered engine and apply
vehicle conditions 500/249/1000. Actual native burning state, player health loss,
its publication to a protocol observer and clearing after repair are recorded.
The historical run failed an inherited LAN-only parking-report assertion. A
separate post-run validator checked the original adapter's explicit exits,
released foot ownership, re-entry claims and shared roster against the same
unchanged records. The failed receipt was preserved. Saved captures are reviewed
only after all owned apps and services close.
The normal SDK app is then restored and verified; resources/preferences remain
intact. This controlled entry build is not the normal release payload, the
public sign-in flow or an authenticated original-site test. The observer is not
a rendered browser, and neither SDK compilation is a physical iPhone test.

The 200 ms heat-cache cutoff is a local presentation safety policy, not verified
original frame-buffer lifetime. Per-frame replacement/removal and moving-fire
contact timing remain open. Remote burning-actor visualization and contagion
still need their original rendered-pose, life, riding, passive/ghost and lifetime
rules. The test observer overlaps the local avatar, so these captures cannot establish
character-pose fidelity; a separate observer position is needed. A visible stock
asset catalog HTTP 404 also needs route/fixture diagnosis. Near-camera fire
scale/blending, prior vehicle tilt, traffic ride height,
world materials, complete NPC/police behavior, external servers, retail comparison
and physical-device performance remain unverified. No story campaign or 1:1
claim. Original resources, private evidence and private Git ancestry stay local.

## Core199 vehicle thermal presentation

Native build199 is the latest verified source batch.

Normal vehicle rig draws now send engine attachment positions and actual draw
matrices to the existing original-resource particle engine. Overheat, electric
overheat, car/motorcycle fire, boat attachments and aircraft smoke use the
existing systems; aircraft large fire retains its selected visible clock.
Driven and promoted parked owners supply their existing burning state, including
drowning suppression. Passive replicas retain their health presentation policy;
compact road traffic requests overheat only. Physics, damage and multiplayer
authority are unchanged. Missing optional systems have no custom sprite fallback.

The unchanged selected archived helper and named-system effect methods cover212
controlled authored cases. The complete actual policy, rig decoder and particle
pool pass17782checks against those records. Actual rig callsite75checks,
presentation and99connection/reset checks pass. The RC smoke tint uses linear
color conversion. Earlier failures remain recorded with their actual outcomes.

Both native SDK products pass against269fixed App/build inputs. The complete
current physics/audio/transport chain passes in one uninterrupted run against
1563frozen inputs. Four actual Simulator cases verify normal entry, driving,
foot exit, reentry, disconnect and preservation of resources/preferences. A
registered Taxi receives ordinary production condition updates500/249/1000;
saved captures show gray smoke, orange fire and their removal after repair.
Original effect-resource HTTP consumption is recorded separately from preflight.
All17saved captures were reviewed after owned apps and services closed.

Visibility does not establish faithful fire appearance: the near-camera orange
billboards/glow occupy much of the screen. Scale, blending and original GPU/
retail appearance remain unaccepted. No arbitrary size retune was inferred from
the images. The observer is protocol-only; the retained bumper view also limits
camera/rider conclusions. The private Simulator product targets this Mac's
x86_64 architecture; the unsigned device product targets arm64. Public build
defaults are unchanged. No physical-device performance claim is made.

Character contact with vehicle fire and burning remote actors remains missing.
Original PC offscreen heat timing, ownership transfer, effect cancellation,
aircraft status eligibility, complete family rendering, traffic ride height,
prior tilted-car contacts, purple untextured geometry, external-server coverage
and original retail comparisons remain open. No campaign work is included.
Original resources, private evidence and private Git ancestry remain local.

## Core198 submerged vehicle fire state

Native build198 is the latest verified source batch.

The existing non-boat buoyancy drowning state now reaches the driven and parked
damage owners. Submerged owners suppress both their logical burning state and
fire clock. Emerging starts a fresh burn interval; conditions and repairs retain
the physical environment. Boat/seaplane floating flags remain separate. No force
equations, water thresholds, damage amount or multiplayer authority rules change.

Two preceding-source runtime failures and60current authored checks pass through
the complete real driven/parked/damage/force/Rapier owners. Equal-duration
15/30/60/120Hz inputs, condition/repair/emergence transitions and boat/seaplane
force classification are covered. The isolated exact five-file proposal also
passes the retained685appearance,35health and67condition checks; the retained
89parked phase gate passes on current integrated source.

Both SDK products and the complete current physics/audio/transport chain pass.
Three normal Simulator cases verify entry, driving, foot exit, reentry, disconnect
and preservation of resources/preferences without reimport. Saved captures were
reviewed after all owned apps and services closed. The second observer is
protocol-only and the retained bumper view limits camera/rider conclusions.
The private Simulator product targets this Mac's x86_64 architecture; the unsigned
device product targets arm64. Public build defaults are unchanged. The new
runtime gate needs the prebuilt host physics archive and --with-physics; default
portable CI skips that additional runtime gate.
This fixes a state/clock defect; native engine-fire rendering is still missing.
The generic undamaged traffic scene cannot visually verify the new water/fire
transitions. Traffic ride height, prior tilted-car observations, contact/camera
fidelity, full vehicle-family water behavior, original retail measurements,
external-server coverage and physical-device performance remain open. No story
campaign is included. Original resources, private evidence and private Git ancestry
remain local.

## Core197 full appearance and physical lifetime

Native build197 is the latest verified source batch.

A full authoritative appearance observation now replaces logical parts without
initializing a new physics lifetime. Continuous fire and inverted-body timers,
pending contacts and queued physical events survive. Door hinge motion survives
only when the authoritative logical state and appearance are unchanged. A changed
closed or torn door still takes its authoritative state. Health and full appearance
remain independently admitted; explicit initialization and repairs retain their rules.

Four preceding-source runtime failures and 685 current authored checks pass
through the complete parked/damage/force/Rapier owners. Authored profiles and wire
strings verify retained logical initialization semantics, subsequent physical
damage and explicit repair. The retained 35 health, 67 condition and 89 parked
phase gates pass separately. No force equation or simulation step is changed.

Both SDK products and the complete current physics/audio/transport chain pass.
Three normal Simulator cases verify registered entry, driving, foot exit, reentry
and disconnect release with a protocol-only observer. Saved images were reviewed
after closing all owned apps and services. Installed resources and preferences
remain intact without reimport. The private Simulator product targets this Mac's
x86_64 architecture; the unsigned device product targets arm64. Public build
defaults are unchanged. The new runtime gate needs the prebuilt host physics
archive and --with-physics; default portable CI does not run it. The generic
traffic scene does not visually verify the new continuous-phase effects or fix
the retained vehicle tilt. Cumulative acknowledgements, parked explosion delivery,
water/fire integration, exact contact, original retail timing, physical-device
performance, full camera/rider/ambient simulation and external-server coverage
remain separate open items. No story campaign is included. Original resources,
private evidence and private Git ancestry remain local.

## Core196 partial vehicle condition

Native build196 is the latest verified source batch. Health-only observations
preserve the existing parked damage owner, continuous burn phase, physical doors,
punctures and independent events. Appearance-only observations preserve pending
health. Initialization, full appearance snapshots, combined repairs and authority
transfers retain their separate loading rules. No force equation or physics step
is changed.

Four preceding-source runtime failures and 35 current authored checks pass with
the actual native parked/damage/force/Rapier classes. Coverage includes repeated
15/30/60/120 Hz observations on the fixed 60 Hz damage grid, threshold recovery,
terminal health, authority transfers and registry lifetimes. The retained 67
condition checks and 89 parked vehicle handoff checks also pass. Read-only test introspection
observes real owner state; this is separate from physical contact or rendering.

Both SDK products and the complete current physics/audio/transport chain pass.
The private acceptance Simulator product targets this Mac's x86_64 architecture;
the unsigned device product targets arm64. Public build defaults are unchanged.
A normal Simulator traffic case verifies registered entry, driving, foot exit,
reentry and disconnect release with a protocol-only observer. Saved images are
reviewed after cleanup. The authority/input flow passes, while a visible vehicle
orientation difference remains under investigation; handling/contact fidelity is
not accepted. This case does not visually verify the new partial-damage effects.
Controlled roadblock/placement and the retained bumper preference limit camera/rider/AI conclusions. Installed resources
and preferences remain intact without reimport; owned test services close.

The new runtime gate requires the existing host physics archive and
`--with-physics`; default portable CI does not run that additional case.
Full appearance replacements can still reset continuous physical phases.
Cumulative condition acknowledgements, parked explosion delivery, exact contact,
original retail timing, full camera/rider/ambient simulation, external-server
coverage and physical-device performance remain open. No story campaign is
included. Original resources, private evidence and private Git ancestry remain
local.

## Core194–195 HUD recovery and parked vehicle condition

Native build195 is the latest verified source batch. Position and working-part
observations no longer reset pending parked damage, door motion or fire-clock
state. Genuine condition updates and authority handoffs remain effective.
Changed punctures reach the existing car/bike force solver at the next step.
Existing force equations and physics steps are unchanged.

Idle HUD updates also call the existing weapon-icon retry owner. A failed icon
can recover without another weapon/inventory event. A normal Core194 UIKit/Metal
case recovers the original font, radar and fist icon after real transient failures;
closed images show the recovered HUD after normal input and pause/resume.

Validation includes three preceding-source vehicle failures, 67 actual owner
checks, 89 retained parked handoff checks, both Core195 SDK products and the full
current physics/audio/transport chain. The private acceptance binary targets
this Mac's x86_64 Simulator; the unsigned device binary targets arm64. The public
build script retains its existing architecture defaults.

A normal Core195 Simulator traffic case covers source-admitted original traffic,
registered driver permission, reverse/park, foot exit, reentry and disconnect
release. A protocol-only observer receives consistent transitions. Saved images
are reviewed after cleanup. The controlled roadblock, acknowledged observer
placement and retained bumper preference limit that scene; it does not verify
full camera/rider fidelity or ambient AI. Installed resources/preferences are
preserved and all owned test services close. No asset reimport is required.

The additional parked runtime test requires the existing host physics archive
and `--with-physics`; default portable CI does not execute that additional case.
Original retail comparisons, full cumulative damage acknowledgements, parked
explosion delivery, complete camera/contact/AI behavior, external-server coverage
and physical-device performance remain open. Original resources, private
measurements/captures and private Git history stay local. No story campaign is
included.

This is an independently developed native iOS client and multiplayer server.
It is unfinished. Public source does not include original game resources or a
packaged public iPhone release. Users must supply their own supported game files.

## Current implementation

| Area | Available foundation | Remaining work |
| --- | --- | --- |
| Native iOS | Swift/UIKit/Metal scene, streaming, character and vehicle controls, physics, animations, HUD and audio | Complete original gameplay fidelity, resource coverage and hardware performance verification |
| Game files | Persistent prepared-resource storage, verification and raw ISO extraction tools | Complete native conversion from a selected original ISO to a playable standalone installation |
| Development resources | Mac-hosted resources and reusable local caches | Broader installation and repair coverage |
| Independent multiplayer | Guest access, shared players, vehicles and gameplay systems | Complete server systems and cross-client consistency |
| Pedestrians | Server-owned population, original character resources, navigation, animation tasks and nearby contacts | Original density, social behavior, full events and AI |
| Traffic and police | Typed traffic records, original road/vehicle presentation, seated actors, lamp inputs, spatial audio candidates and bounded nearby contacts | Original simulation, authority, density, police and complete behavior |
| SA-MP/open.mp | Separate experimental compatibility adapter | Full server, extension and content compatibility |
| Original browser service | Separate account/protocol integration | Complete world and gameplay interoperability |

## Latest verified source

Native application build192 and independent server changes throughCore193 form
an earlier verified source batch.

Original font/sprite batches and radar requests now belong to bounded, cancellable source epochs.
Late responses cannot overwrite a newer join, an A/B/A return or a changed
resource admission at the same address. A batch becomes ready after decoding;
transient failures retry with capped backoff through the existing visible HUD
update. Successful resources stay cached. No additional polling timer or gameplay
parameter is introduced. Three executed previous-source witnesses reproduce the
old request failures; 84 authored owner/binding checks cover lifetime, transport
bounds, decode decisions, backoff and reentry with explicit test boundaries.

Both native SDK builds pass. The complete selected Core193 physics, audio and
transport regression chain passes with every frozen input held. Normal Simulator
joining, movement, pause/resume and resource/menu restoration complete with the
same verified native product and current independent backend. The private asset
provider deliberately returns one HTTP503 for an original font and the radar;
actual subsequent requests recover both original files, and closed captures were
reviewed. Installed resources and meaningful settings remain intact. This is a
scoped Simulator test, not a hardware, continuous-frame, audio or retail-fidelity
measurement. The first private HUD fixture omitted the separate weapon-icon
route, so it is not accepted as a weapon-icon recovery test. The same native
binary displays that original icon in the independently reviewed traffic scene.
Original traffic entry, driving, exit and reentry reach the current server, with
a protocol-only observer receiving the shared state sequence. A controlled
roadblock, supported observer placement and one obstructed initial driver view
remain explicit boundaries; complete chase-camera and rider-pose fidelity are
not established. The earlier validation-driver selection error remains recorded as
an intentionally aborted incomplete run; it is not counted as a current pass.

The shared traffic clock also retains its physical sample and pending fixed-step
fraction across backward timestamps. Repeated observations cannot rewind that
sample or replay movement when time catches up. The previous manager fails the
new source requirement. Current task/packet checks cover fractional intervals,
clock rebound, cadence, wire-clock wrap, catch-up and invalid clocks; retained
traffic routes, obstacles, spawn admission and lifetime checks pass. Existing
independent speed/AI policy and the catch-up cap remain explicit. This does not
establish complete cross-client wall-clock correction or original traffic AI.

Original NPC/traffic/police behavior, density/model-group rules, coordinated
traffic signals, cumulative vehicle damage authority, full external-server and
resource/runtime coverage and comprehensive original-game comparisons remain
open. Only independently written source and qualified notes are public. Original
resources, derived data, measurements, recordings and private ancestry stay local.

## Development priorities

Continue improving original movement, animation, cameras, physics, vehicles and
combat before expanding roleplay features. Complete original-resource support,
pedestrians, traffic, police and shared world state remain major priorities.
Original single-player campaign missions are outside this project's scope.

Different server protocols do not automatically share a world. Native and
browser players need the same compatible destination, resources and server
support. Compatibility with every SA-MP/open.mp server is not guaranteed.

## Guides

- [Start here](START-HERE.md)
- [Game files](GAME-FILES.md)
- [Multiplayer](MULTIPLAYER.md)
- [Troubleshooting](TROUBLESHOOTING.md)
- [Development](DEVELOPMENT.md)
- [Feature matrix](development/FEATURE_MATRIX.md)
- [Core gameplay checklist](development/CORE_GAMEPLAY_PARITY.md)
- [Server compatibility](development/SERVER_COMPATIBILITY.md)

Detailed private captures, original-resource observations and development
measurements remain local. Public documentation distinguishes implemented source
from tested scenarios and unfinished work.

[← All guides](README.md)
