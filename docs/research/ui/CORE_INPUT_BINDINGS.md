# San Andreas native bindings audit

Checkpoint 562 extends the existing input path with persistent Modern (default)
and Classic controller presets, configurable radial deadzones and centralized
Auto/Always Show gameplay touch presentation. PC keyboard defaults remain
unchanged. These implementations do not establish complete physical-controller
or original-retail acceptance.

## Evidence and edition boundary

Primary references are the Rockstar PC manual, controls pages 7–10
([archived PDF](https://manuals.plus/m/5380ead53b0aa6aafca6a65464f358a41d8007ddcd5d6c587f0ceb66f7200caf_optim.pdf)),
the official [Xbox 360 manual](https://media-rockstargames-com.akamaized.net/rockstargames-newsite/img/manuals/en_us/GTA_SA_360_MANUAL_ENG.pdf),
and the official [PS3 manual](https://media.rockstargames.com/rockstargames-newsite/img/manuals/en_us/GTA_SA_PS3_MANUAL_ENG.pdf).
These are edition-specific documented bindings, not runtime measurements.
The archived browser's controls screen is secondary evidence; it does not
override original gameplay behaviour. Physical Modern assignments deliberately
use trigger aim/fire and vehicle pedals for usability.

Classic mode-0 action assignments were checked against the public reconstructed
[Pad functions](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Pad.cpp)
and [BMX hop input](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Entity/Vehicle/Bmx.cpp).
This is source research, not an executed retail comparison. The later PS3/360
manuals do not establish the original PS2 shoulder layout. The maintainer's
[GInput description](https://github.com/CookiePLMonster/CookiePLMonster.github.io/blob/master/_mods/gta-sa/ginput.md)
supports retaining separate traditional and modern mappings; no Windows plugin
is imported. Device selection and virtual-controller exclusion follow
[Apple's controller discovery guidance](https://developer.apple.com/documentation/gamecontroller/discovering-game-controllers)
and its [virtual-controller identity guidance](https://developer.apple.com/documentation/gamecontroller/adding-virtual-controls-to-games-that-support-game-controllers-in-ios).

## Keyboard

| Context | Binding |
|---|---|
| On foot | WASD or arrows move; Space sprints; Left Shift/Right Ctrl jump; Left Alt requests walking |
| Enter/exit or climb drop | F or Return |
| Weapons | Q previous / E next, Left Ctrl or keypad 0 fire, Delete/Caps Lock aim |
| Crouch / water | C crouches; in water C or fire input dives; jump input jumps/pulls |
| Driving | W/S throttle/brake, A/D or left/right arrows steer, up/down arrows control pitch/lean |
| Aircraft | A/D rudder; left/right arrows roll; up/down arrows pitch |
| Vehicle camera | Q left, E right, Q+E behind; keypad 1 looks behind on foot; V/Home changes perspective |
| Vehicle secondary controls | Space/Right Ctrl handbrake; H/Caps Lock horn; Insert/4 next radio, R/Delete previous |
| Native extensions | J jobs, T chat, M map, G animations, R reload on foot, L lights; Tab invokes the available context action |
| Active sniper scope | X/Page Up zoom in; Z/Page Down zoom out; mouse wheel up/down changes zoom |

The native walking intent uses the existing original walking animation phase;
it introduces no guessed speed. Walking and sprint inputs remain independent,
matching the archived locomotion control boundary. Jetpack descent uses the
jump-held control and C brakes; parachute opening uses fire. Unsupported
vehicle weapons and gang/skill commands are not fabricated.

## Controller presets and gameplay touch presentation

Options → Camera & Controls persists Modern/Classic, Auto/Always Show and
controller stick deadzone. Existing preference documents default to Modern and
Auto. Invalid preset values recover to Modern. Both profiles feed the same
runtime actions and canonical multiplayer encoder.

Xbox positions below correspond to Cross/Circle/Square/Triangle on PlayStation.

| Action | Modern | Classic |
|---|---|---|
| Move / camera | Left / right stick | Left / right stick |
| Sprint / jump / enter | A / X / Y | A / X / Y |
| Aim / firearm | LT / RT, B attack | RB / B, LB also fires a gun |
| Weapon cycle | LB / RB | LT / RT |
| Gas / brake | RT / LT analog | A / X digital |
| Handbrake | X | RB |
| Road side look | LB / RB | LT / RT |
| Aircraft rudder | LB / RB | LT / RT |
| Bicycle hop | Hold/release A | Hold/release LB |
| Landing gear | Left-stick click | Right-stick click |
| Pause / camera view | Menu / Options where available | Menu / Options where available |

D-pad up/down retains radio or contextual working controls; up reloads on foot.
Left also provides crouch, or lights/gear in eligible vehicle contexts; right
invokes the nearby on-foot action or releases a confirmed coupling. Passenger
entry remains D-pad down where the legacy connection supports it. These are
native extensions. Pause exposes map, options, chat, nearby actions and available
lights/gear/unhitch without requiring a gameplay overlay. Its radio action now
dismisses before invoking the gameplay input owner.

A shared physical-controller selector excludes snapshots, unsupported profiles,
Apple touch/virtual categories and registered application virtual-controller
identities. It prefers an attached pad, otherwise retains the current usable
identity and connection order. Gameplay, the main menu and DE panels use this
same owner. Replacing a controller consumes the old held state.

The full-screen gameplay touch container owns every HUD shortcut, virtual stick,
button and invisible map/camera input region. Auto hides it, disables interaction
and accessibility, cancels tracking and clears held input when a usable pad is
selected. Contextual child updates cannot reveal its hidden parent. Informational
HUD/radar/chat remain outside that container. Always Show restores mixed input;
last disconnect restores contextual touch without reloading the world. The
empty visible container passes hit testing through. Menu/Files/text interfaces
remain separate and accessible.

Physical acceptance on iPhone 12 Pro build 562 used the owner’s PlayStation pad:
Auto-hide preserved the HUD, hidden touch gestures did not move or turn the
character, BMX movement/dismount was observed, and the owner confirmed controller
Pause → Options navigation. This is one hardware pair; it does not establish
Classic gameplay, complete actions or crossplay. The owner confirmed automatic touch restoration after physical disconnection. Host aim-transition regression and corrected SDK 563 pass: contextual
aim eligibility no longer masks the physical held-target release edge.

The 604 candidate connects the existing sniper zoom camera to gameplay input.
While a zoomable sight is active, Modern LB/RB or Classic LT/RT zoom in/out;
Square/Cross (Xbox X/A positions) are alternatives. These face buttons do not
also jump or sprint, and zoom shoulders do not also switch weapons. A
simultaneous target-and-zoom press reserves the sight context before its first
rendered frame. Touch shows only two contextual zoom buttons in the existing
sprint/jump positions. Auto controller hiding still owns their parent layer.
Keyboard holds, touch holds and controller holds use admitted elapsed gameplay
time; opposing zoom inputs cancel. Mouse-wheel events have a separate bounded
step and follow the existing mouse identity, focus and callback generation.
Scope loss, reset, menus and controller ownership changes retire touch holds.

PC bindings follow the original manual above; Classic alternatives follow
[the reconstructed Pad zoom functions](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Pad.cpp).
The elapsed zoom rate retains the existing archived camera response and has
focused 15–144 Hz coverage; it is not a measured original-PC zoom timing.
Actual iPhone touch and Apple HID keyboard zoom pass on build605 with original
resources and owned open.mp 0.3.7. The scope mask now sits below the HUD and touch
container; normal pause/resume and settled high-magnification views retain HUD
and zoom controls. An earlier intermittent radar capture omission remains
unqualified. These HID inputs are not a physical-controller trial; hardware
zoom acceptance remains pending while the owner's controller is unavailable.

Build 606 adds Options multipliers for ordinary aim and scope look. They apply to
the camera's actual aim context across native touch/controller/mouse paths,
preserve the existing FOV response and default to 1×. Actual iPhone scope-pad
gestures at 0.55× produce 0.55023 of default yaw/pitch with unchanged feet; app
reopening retains the setting. The separate aim slider saves 0.75× without
changing scope or global sensitivity. Host camera/mouse and persistence coverage
remain distinct from physical-controller and ordinary-gun handset acceptance.

Remaining: broader physical-controller acceptance across supported hardware,
controller-specific/remapped symbols, full optional-button fallback coverage,
individual custom bindings, separate horizontal/vertical tuning, haptics and wider menu
and multiplayer gameplay acceptance. Modern gamepads generally lack DualShock 2
pressure-sensitive face buttons; Classic uses digital face pedals. No complete
controller, custom-remapping or retail-fidelity claim is made.

## State and integration

`NativeGameBindings` is the context-aware mapping boundary. Its keyboard frame
separates movement, steering, camera look, jump, sprint and aim. Neutral
controllers do not erase keyboard throttle, steering or pitch. Existing
controller neutral rearming is preserved after connection, overlay, background
and vehicle transitions. Gameplay input remains suppressed while a menu is up.

Menu/Escape resume observes a release before accepting a new press, preventing
the button that opened a panel from immediately closing it. Controller menu
handlers are restored on dismissal.

Weapon selection uses the authoritative inventory's slot ordering, rather than
sorting numeric weapon IDs (which incorrectly put grenades ahead of pistols).
Rapid Q/E or shoulder edges advance a requested cursor and serialize real
`weapon.select {weapon:id}` requests. Cancellation drops queued changes while
waiting for the already-sent request; reconnect invalidates the old nonce.
Unknown transport outcomes request authoritative resynchronization. No shop
panel is substituted for weapon cycling.

Radio previous/next uses the actual current station/off ring, including streamed,
local-file and off-only configurations. It does not hard-code an invented new
station count.

## Verification and remaining boundaries

Run `python3 tests/ui/smoke_native_bindings.py`. It compiles the production pure helpers
and executes actual extracted VC context, dispatch and asynchronous equip
methods with controlled HTTP completions. The tests cover opposing keys,
context permissions, held-button edges, cancellation/reconnect/unknown outcomes,
slot ordering, station-ring reversibility, neutral rearming and menu release.
Artifacts/source hashes stay in `local-only/native-physics/tests/bindings`.

The native scene and physical controller still need acceptance checks. Unsupported vehicle weapons and any remaining edition-specific
camera/secondary actions are recorded limitations, not silently remapped to
unrelated jobs or shop UI. Core80 and shared native physics artifacts are not
changed by this audit.

Core82 adds capability-gated melee guard/block and distinct unsupported alternate
intent, plus the modal Escape release handoff; see CORE_INPUT_ACTIONS_82.md.

Native aiming remains the existing free-aim implementation. Retail lock-on
target cycling and gang/conversation commands remain outside this checkpoint.
Crouched and free-aim walking retain the
same documented movement, jump, weapon and crouch bindings; the camera applies
its own aimed-view exclusion to behind-view requests.
