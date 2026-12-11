## Original jetpack near-stop braking: scoped 765/766 integration

Original-mode jetpack braking now derives its near-stop decision from the
current timestep, including the original reduced-impulse branch. The previous
fixed cutoff could stop too early or reverse slow movement at some update rates.
The renderer selects this policy for original gameplay; the prepared-browser
profile retains its existing behaviour.

Actual controller and literal-renderer tests cover seven update rates, slow
vector motion, repeated stopping and profile selection. Both preceding owners
compile and reproduce the new witnesses. The archived-browser flight replay and
native physics-context regressions pass. SDK766 and the preserving iPhone update
pass, retaining 569 resource/save entries and four preference domains. The exact
app/team profile was renewed using the existing signing identity. Normal paired
keyboard input exercises lift, braking and release in the retained original
world. The player reached the ground before the separate descent-key check. Nineteen settled brake-held samples keep the same
reported height; health, released input and exact isolated-state restoration pass.
Fifteen selected frames from 1,194 decoded are clear. One 17-packet capture gap
discards three dependent pictures before a complete recovery picture; this
recording does not qualify uninterrupted motion or exact original timing.

The threshold arithmetic was checked read-only in the owner's qualified PC
comparison executable, alongside the pinned
[jetpack reconstruction](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Tasks/TaskTypes/TaskSimpleJetPack.cpp).
The executable includes a mass multiplication omitted from that reconstruction;
its later division cancels it, preserving the existing braking acceleration.
No proprietary bytes or recovered source are distributed. Matched original-PC
trajectories, collision/gravity ordering and complete flight parity remain open.
Full final-head CI is required before integration. This is scoped normal-input
iPhone integration, not physical-gamepad or matched original-PC flight acceptance.

### Classic PC flight comparison

The stock SA-MP 0.3.7-R5 client ran in the existing classic PC reference
installation on a local open.mp server. With Mouse + Keys selected, Space
produced upward thrust and a measured rise of 1.99 m. Forward input alone
registered for 73 sampled frames with zero upward thrust. In original-resource
mode the native player can now walk with the jetpack equipped and keep moving
on landing. The lift control starts flight from the ground. Q+E activated the
jetpack brake while standing. The same combination never activated it during
the recorded lift and release. A Joypad-mode airborne comparison remains open.

Across 26 consecutive airborne updates after thrust release, the PC character
first accelerated under gravity, then slowed under pedestrian air resistance,
received idle jetpack thrust, and finally slowed under jetpack damping. Using
the recorded incoming velocities and game timesteps, that order predicted the
next vertical velocity within 0.000001 m/s. The native original-resource mode
now uses that order during unbraked airborne flight. This comparison covers a
single coast and excludes ground contact.

## Original jetpack idle pose and grounded walking

A PC 1.0 US multiplayer capture shows the player using the jetpack animation
group while standing, walking and flying. Full forward input on the ground
progressed from the start association to the normal player run. The idle
association remained active during the sampled vertical lift and coast.
The group and association names are listed in the [animation enum reference](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Enums/AnimationEnums.h).

The native original-game animation path now uses the installed jetpack idle,
player walk, run and sprint tracks. Wearing the pack allows the normal ground
start when the player moves. Lift transfers control to flight. Removing the
pack restores the character’s current gait. A library missing the equipped
group retains its available gait. Replaying six locally supplied PC animation
tracks verified the idle, start, run, airborne pose and removal in the native
animation engine. On iPhone 12 Pro build 773, the player walked 5.43 m on the
ground with the pack equipped, then rose 8.81 m. The device reported the
walk-start, walk and run tracks on the ground and the original jetpack idle in
all 41 sampled airborne poses during lift and descent. Matching joint angles
and travel speeds over the same terrain remains open.

Two observations of another player at the same display time now preserve the
last measured velocity while accepting a corrected position. Previously the
second observation reset a steady 2 m/s velocity to zero and disturbed the
jetpack leg swing. After a clock gap or suspension the estimate starts fresh.
The remote animation test passed 2,940 checks. A separate replay of 5,400
archived browser poses preserved the existing behavior at advancing timestamps.
A live two-client comparison of this correction remains open.

On the owned open.mp server, a stock PC 0.3.7-R5 client reported animation
1192 (PED/JETPACK_IDLE), flags 33000, in all 59 samples taken while the
equipped player stood in the same spot. With locally installed resources,
iPhone 12 Pro build 778 rendered the same idle clip. The server received the
same animation and flags through both native join profiles, with 35 matching
samples on 0.3.DL and 27 on 0.3.7/open.mp by the time of capture. In a
two-player session, the stock PC client rendered the named iPhone character
wearing the pack and showed the change in position after a 3.30 m walk.
The phone and server displacement agreed within 1 mm in that run.

Two further runs measured which animations the moving PC client reported.
With the pack equipped, 85 moving ground samples reported PED/RUN_PLAYER
(1231, flags 33000). Releasing forward returned to PED/JETPACK_IDLE with
flags 32772. Lifting straight off from a standing start produced that same
idle and flag combination in 78 rising samples over an 11.52 m ascent.
On iPhone 12 Pro build 783, the player ran 5.77 m and rose 9.13 m through
the 0.3.DL join option, then landed. Through 0.3.7/open.mp the player ran
5.87 m, rose 8.81 m and landed. In each session the server received 26
matching ground-run reports and the blended idle after releasing forward.
Above one metre it received 53 and 47 matching lift reports respectively.
Both sessions used locally installed game resources. Matching individual
joint angles and forward-flight gait timing still requires simultaneous
pose measurements.

When the renderer uses a fallback clip for a remote player, roster updates
now preserve its playback time. Previously an update from another player could
restart a running character's clip. The adapter regression covers both join
profiles, including gait changes, model changes, stream-out, respawn and
reconnection. This correction was tested separately after build 778.

## Original worn jetpack lighting and weapon cutouts: scoped 761/762 integration

The original worn jetpack now inherits its character's ambient, sun and nearby
lamp lighting through both native draw boundaries, including fog/headlights.
Nozzle animation, attachment placement, opacity and luminous exhaust keep their
existing paths. Original held weapons use alpha reference20; world pickups and
preview calls retain their separate threshold. The reference is the original
[pedestrian render order](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Entity/Ped/Ped.cpp)
and the weapon render pass linked below.

Focused actual contact/held/jetpack encoders and call bindings pass 141 checks;
preceding owners compile and reproduce the new witnesses. Installed jetpack
gameplay and remote animation/clock regressions pass. SDK762 and the preserving
iPhone update pass. An original-resource midnight flight/landing run shows the
worn pack, animated nozzles and exhaust: twelve selected frames from 983 decoded
have no packet gaps. Health, released input and exact isolated-state restoration
pass. Sampled descent heading stays stable. Original-PC photometry, matched
takeoff/landing timing and complete flight parity remain open. No jetpack physics
were changed by this rendering milestone. Full final-head CI is required.

## Original held-weapon lighting: scoped 758/759 integration

Both weapon hands now reuse their character's original ambient, sun and nearby
point-light contribution, together with the active fog/headlight environment.
This corrects weapons appearing fully lit beside a dark character. Placement,
opacity, animated minigun barrels and the separate luminous muzzle flash remain
intact. The reference is the original
[weapon render pass](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/VisibilityPlugins.cpp).

The actual contact/held encoder and literal hand-call checks pass; both preceding
owners compile and reproduce the lighting failure. SDK759 and its preserving
iPhone update pass. A short original-resource night check verifies both pistols,
normal walking and exact isolated-state restoration. Eleven selected frames from
847 decoded have no RTP gaps. This is scoped integration, not matched original-PC
photometry, motion timing or complete weapon/material parity. Full final-head CI
is required. Canopy and pickup lighting remain separate audit work.

## Original model point lights: scoped 754/756 integration

Original DFF light metadata, original-table sprite brightness, resident-world
registration and per-object Metal directions are implemented. Authored CPU,
literal streaming and actual static/skinned GPU checks pass; genuine owner-local
model records also pass decoding. The existing original resource installation
is reused. SDK756 and the preserving iPhone update pass. Actual light-state
observations and three clear native screenshots verify night/day/night switching;
normal walking telemetry and exact restoration pass. A packet gap corrupts much
of the separately decoded movie, so continuous motion/transition capture is not
accepted. Full final-head CI remains required. Coronas, light shadows, dynamic
scenery, matched RNG phases and complete visual parity
remain open. See [the scope and references](../research/rendering/ORIGINAL_POINT_LIGHTS.md).

## Original scene colour passes: scoped 751/752 integration

Original ISO rendering now retains the original table's two post-effect colours,
including alpha byte conversion, hour/weather/altitude/interior interpolation
and the camera's underwater blend. The native renderer preserves an offscreen
scene, copies it to the drawable, then performs two additive passes that each
sample the unchanged source. This follows the pinned
[PC post-effect behaviour](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/PostEffects.cpp),
independently implemented in Swift and Metal. The player's retained contact
lighting controls the original timed colour multiplier. Prepared browser tables
without these original fields retain their existing render path.

Actual original-table parsing and authored temporal/contact checks pass. Actual
Metal pixel checks cover both additive passes, unchanged-source sampling,
orientation, saturation, alpha and target resizing. The Mac's discrete GPU needs
an explicit texture-to-buffer readback; direct shared-texture readback produced
an invalid blank test result and was replaced with that supported path.
SDK752 and the preserving iPhone update pass. A short physical midnight-airport check renders the changed original scene colours with unchanged HUD through normal sprint/jump/landing and release; 14 selected frames from 578 decoded have zero RTP gaps, and exact test state restores. The original PC750 recording is reused, not a new two-client acceptance. Full same-head CI is required before integration.
Water ripple/green-depth effects, other original post effects, global display
brightness, generated point lights and complete photometric parity remain open.

## Original pedestrian lighting: scoped 747 integration

Original-mode pedestrians now consume the active environment's object ambient
colour and directional multiplier, instead of the generic native day/night
light. Real bounded static COL queries update each character's contact brightness;
airborne or missing support retains it. New entities use the original physical
constructor's brightness1. A separate eight-query budget prioritizes the local
player and rotates the remaining visible identities, with bounded retained state.
Shared skins do not share contact brightness, and hosted rendering keeps its policy.
The source references are the pinned [physical lighting](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Entity/Physical.cpp)
and [renderer setup](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Renderer.cpp).
Actual contact-owner and literal shader-binding tests, the preceding renderer's
compiled runtime witness, shared vehicle lighting and actual Rapier contact
regressions pass. SDK748 and the physical iPhone/nativeDL-to-rendered-PC037R5
nighttime test pass within their scope: original characters render and exchange
normal sprint/jump/landing movement, with all test state restored. The original
scene and character remain visibly brighter; full same-head CI is still required. Generated
point-light multipliers, seated/vehicle contact transfer, full interior coverage,
matched original contact timing and complete pedestrian lighting parity remain open.

## Original underwater environment: scoped 742 audit

Original-mode rendering now samples waved water 0.4m ahead of the actual camera
and blends across the original 1.2m waterline band. The existing hourly weather20
table supplies underwater sky, fog, draw distance, water and entity lighting,
after interior colours. The player swimming flag does not choose this profile;
hosted movement keeps its existing environment. The camera writer and constants
were examined read-only in the qualified owned PC reference. The table blend
agrees with the pinned [timecycle reconstruction](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/TimeCycle.cpp).
Focused actual-decoder/helper and literal-renderer tests cover boundaries,
hourly/interior lighting, invalid inputs, wave-clock order and hosted isolation.
Original data stays private. SDK744 and physical normal-dive/ascent/above-water
return acceptance pass, preserving the original installation. Complete same-head
CI remains required. Matched original waterline footage, post effects, water
clipping, clouds/particles and full underwater appearance remain open.

## Original underwater root movement: scoped 737 audit

The actual original swim block, read from the existing owned PC animation
archive, converts and samples through the native IFP/CLP implementations.
Its underwater root varies substantially through the cycle; native resistance
previously used only the average. Original underwater motion now consumes the
preceding animation's weighted local root interval, retaining forward/side axes
and a released stroke's fade. Loop seams and completed-stroke restarts preserve
forward displacement. Hosted movement retains its existing policy.

Authored phase, axis, fade and cadence witnesses and a private actual-CLP replay
exercise the actual sampler/controller. The preceding animation and resistance
owners each compile and fail the relevant runtime witness. Original resources
and sampled curves remain local. SDK, physical integration and whole final-head
CI are required before integration. Matched retail trajectories, surface/dive
root displacement, collision edges and complete swimming parity remain open.

## Original swimming hold and stroke clock: scoped 733–734 verification

A normal original-PC surface entry, dive and twelve-second held stroke was
observed with a separate read-only observer. All 450 qualified playing-stroke
samples retain sprint counter1 and association rate1; 42 selected actual game
frames show dive, stroke, glide and surfacing. Health stays100, inputs release,
and the test restores its files/configuration and closes its window/server.
This is a scoped held-input reference, not a matched trajectory comparison.

Native original-mode water controls previously promoted a long hold into the
browser's repeated-tap boost. Original surface/underwater profiles now keep the
base held rate while retaining actual repeated presses. The original underwater
animation also starts at rate1 and samples its next rate only when restarting
a completed cycle. A fading stroke retains its stored rate, which now supplies
oxygen effort. Hosted/browser timing keeps its separate owner.

The actual animation/counter passes53 focused checks; both preceding owners
compile and fail their respective witnesses. The actual remote-foot owner
passes2,883 checks, breath/destination checks pass94, and existing swimming,
controls and88,691 archived-browser comparisons pass. Physical735/736 acceptance
and the whole final-head workflow are required before integration. Actual
stroke-root displacement, repeated-tap retail timing, full diving/turning,
multiplayer pause and matched depletion/drowning timing remain open. The
cycle-boundary policy is cross-checked against the pinned
[TaskSimpleSwim reconstruction](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Tasks/TaskTypes/TaskSimpleSwim.cpp);
its existence alone does not establish complete retail fidelity.

## Original breath budget: scoped 722–723 qualification

The original PC multiplayer client was observed with stamina999, lung999 and
3997.000244 breath units across 616 stable read-only samples, with infinite
oxygen off. Native previously used1150 for every destination. Original modes
now select their stat-derived budget, preserve breath across profile changes,
and test the recovery cap before adding. Original stored units use Float32;
the HUD clamps the displayed percentage, shows full breath underwater, and
exposes its vitals bars to accessibility. Browser/independent-server behavior
keeps its separate1150 budget. Skill progression remains open.

The actual controller and literal destination selection pass94 checks,
including fixed60Hz ticks across seven display schedules. The previous owner
compiles and fails the observed-capacity witness. The archived-browser
comparison passes88,691 checks, and existing stroke/control, recovery and
stamina regressions pass. Native underwater device acceptance and matched
original swimming/depletion/drowning timing are required separately.

## Legacy multiplayer takeoff/contact: scoped 715 verification

Actual original-PC sync sends grounded launch and landing associations as well
as the airborne pose, with nonzero automatic-association flags. Native sync now
publishes those task-owned transitions and a real ground gait to retire the air
pose. Incoming ground IDs remain grounded. The remote animator preserves the
selected takeoff foot, samples contact once, retains sprint input separately
from stopped velocity, and coalesces a late explicit landing with an already
inferred contact. A new takeoff supersedes a flight whose contact packet was
lost. Scripts, special activities and suspended observations retain ownership.

The actual CLP/remote controller passes 2,883 checks including 15/30/60/120 Hz,
duplicate packets, suspension and lost/late contact. The preceding controller
compiles and fails the missing-grounded-launch witness. Both legacy protocol
versions pass 1,144 client/adapter checks including transition IDs and encoded
flags. These are CPU/decoder results; bidirectional rendered physical-device
acceptance is required separately. Complete animation and gameplay parity is open.

## Original launch clock and retained sprint landing: scoped 710–714 verification

Releasing forward during a sprint jump while keeping Sprint held reproduced a
slow native landing. The original PC client retained its sprint movement state
and started `FALL_land` at 2.0105264; the native owner used the current stick
state instead. Ordinary ground sprint state now survives queued launch and air,
and the landing samples the held button once. Task resets and water, flight,
script or death ownership retire that state. Browser behavior remains separate.

Original launch playback also applies the stored body rate. Its queued physical
takeoff uses the same clock, including compatible replacement clips longer than
the browser's half-second delay. The actual CLP owner passes 4,197 launch checks;
the retained-state gate passes 161 checks, including 68 landing cases. Both
preceding owners compile and fail the relevant runtime witnesses. Actual
renderer/controller/Rapier jump, momentum, landing and late-wall checks pass.

The preserving iPhone 713 update retains 569 recorded resource/save entries and
four preference domains. The same normal release-forward/held-Sprint sequence
then completes beside the original PC 0.3.7-R5 client on owned open.mp, with the
native client using 0.3.DL. Reviewed native footage shows the quicker landing
and return to idle; 40 whole-stream selections, 46 dense selections and 27 PC
selections are reviewed. Both peers render, headings remain stable, health is
100, inputs release, RTP has zero sequence gaps and all test state restores.
Installed original resources are reused. Sampled animation-selection intervals
are observational, not exact retail duration or input-latency measurements.
Full move-state, blending, trajectory and remote-animation parity remain open.
Whole final-head CI is required before integration.

## Original air assistance and landing rates: scoped 706–709 verification

Original minimum-forward assistance now spends its budget only when it corrects
forward speed, counting truncated step milliseconds. A long unassisted ascent
therefore retains assistance for a later collision. Ordinary original landings
also apply the body modifier once after selecting their initial sprint rate;
hard-fall and hosted-browser tasks retain their existing owners.

The actual assistance block and CLP landing owner pass 111 focused checks,
including 43 landing-rate cases. Both preceding implementations compile and
fail their respective runtime witnesses. Actual renderer/controller/Rapier
coverage retains 140 jumps, 36 momentum witnesses and six landings, and adds
three long-flight/late-wall cases. Existing landing-gait regressions pass.

The preserving iPhone build 708 update retains 569 recorded resource/save
entries and four preference domains. Normal sprint, jump, landing, continued
sprint and stop complete alongside an original PC SA-MP 0.3.7-R5 client on the
owned open.mp server; the native client uses 0.3.DL. Both clients render the
other player. All 55 selected PC frames, 40 whole-stream native selections and
71 additional dense native selections are reviewed. The native stream has zero
RTP sequence gaps, headings remain stable, and both players stop with health
100 and released inputs. Exact prior test state restores and owned services
close. Existing installed resources are reused without a Mac asset server.

Read-only original observations confirm initial ordinary landing rates of
1.0052632093 and, with sprint, 2.0105264187. They also expose a remaining launch
animation rate difference. Full movement-state ownership at landing, animation
blending, stat progression and matched original trajectories remain open;
similar travel distances are not proof of parity. Whole final-head CI is
required before integration.

## Original body-derived jump: scoped 702–705 verification

Original player takeoff now scales both the horizontal target and vertical
force with the qualified fat/muscle modifier, then converts the stored force
through the original mass and velocity boundaries. The verified initial 0/0
attributes produce 6.103383377 m/s before gravity; hosted-browser impulse remains
6.07. Validated profiles support other attribute values, but progression and
account/stat updates are not connected to this initial profile yet.

The actual profile and literal renderer policy pass 52 numeric/boundary checks;
the preceding renderer compiles and fails the default-force runtime witness.
Actual renderer/local CLP/controller/Rapier retains 140 jumps, 36 momentum
witnesses and six landings, including original-mode force/target checks.
All 95 support/gravity/fall/walk-off contexts pass. The optimized SDK and
preserving physical build 704 update retain 569 resource/save entries and four
preference domains. Normal original-resource takeoff through landing/idle works
on owned open.mp with stable actor/camera headings; 39 full-sequence selected
frames are reviewed and RTP has zero gaps. All test state restores and services
close. No new ISO import is needed. Exact x87 precision, stat progression and
matched original trajectories remain open. Whole final-head CI is required.

## Original airborne drag: scoped 699–701 verification

Original ordinary foot air now applies the same full-vector drag factor to
horizontal and vertical velocity after gravity. The renderer forwards undamped
horizontal speed to the motor; takeoff includes its actual impulse in that
factor. Both input boundaries reject invalid speeds. Explicit vertical and held
owners retain their force timing, and hosted-browser policy remains separate.
Read-only original routines confirm gravity followed by one vector resistance.

The actual renderer block and motor pass 246 vector/force/override checks;
preceding owners compile and fail the horizontal/vertical runtime witnesses.
Actual renderer/local CLP/controller/Rapier retains 140 jumps, 36 momentum
witnesses and six landings. Force and presentation regressions pass; the browser
default still matches 2,100 archived frames across 89,734 comparisons.

The optimized SDK and preserving physical build 700 update retain 569 recorded
resource/save entries and four preference domains. Normal original-resource
takeoff, flight, landing and idle complete on owned open.mp with stable actor
and camera headings. All 39 selected full-sequence frames are reviewed; RTP has
zero gaps. Exact test state restores and owned services close. No new ISO import
or desktop game is needed. This is scoped integration, not original trajectory
parity: the retained PC time steps vary, and body-stat modifiers and complete
frame quantization remain open. Whole final-head CI is required before merge.

## Original sprint energy: scoped 694–698 verification

Original-player worlds now use the original full effort cost, stat-derived
Float32 budget, fresh-start threshold and recovery boundary. The qualified
original SA-MP reference reports stamina 999 and energy 3147.000244; offline
initialization uses stamina 100. Hosted-browser policy retains its existing
budget. World changes transfer remaining effort proportionally and reset the
sprint counter without refilling an exhausted player.

Actual stamina/counter and literal renderer-selection tests cover six fixed or
jittered 20-second schedules, fatigue, recovery overshoot, profile handoffs and
the unchanged browser policy. Existing gait and presentation regressions pass.
The optimized SDK and preserving build 697 update retain 569 resource/save
entries and four preference domains. Normal W+Space on the physical iPhone
completes 25 seconds on the existing original runway, followed by RUN_STOP and
idle. Late samples remain SPRINT_CIVI; 40 uniformly selected frames across the
whole stream are reviewed, with zero RTP sequence gaps. All isolated phone and
server state restores; no new ISO import or desktop game is needed.

This verifies sustained native integration, not matched retail exhaustion
timing or speed. Custom stat progression, swimming/bike fatigue, original tired
animations and complete gameplay parity remain open. Whole final-head CI is
required before integration.

## Original launch gravity: scoped 691–693 verification

An admitted original foot jump now receives gravity on its first movement tick.
The task-owned flag passes through the actual controller to the motor; browser
jumps and explicit vertical overrides retain their force timing. The impulse
constant is unchanged. The motor clock is fixed at 60 Hz; a diagnostic step
counter does not establish that clock or GPU frame rate.

The actual motor gate passes 30 force/order/override checks, including zero and
reversed gravity; the previous algorithm compiles and fails the runtime witness.
Actual renderer/controller/Rapier regressions retain 140 jump cases, 36 momentum
witnesses and six landings. The browser default matches 2,100 archived reference
frames across 89,734 comparisons (maximum error below 7e-10).

The optimized SDK and same-identity build 692 update preserve 569 resource/save
entries and four preference domains. A focused normal-input iPhone jump on the
owned server completes takeoff, flight, landing and idle with stable heading;
31 stream frames are reviewed and RTP has zero sequence gaps. All isolated state
restores and the owned server closes. Existing resources and the prior PC
recording are reused; a second desktop game and fresh ISO import are unnecessary.

Sampled rise is 0.847 m versus the preceding native 0.967 m and retained PC
0.839 m; whole-action travel is 4.611 m versus the retained PC 4.408 m. These
captures have unmatched timing/statistics and sparse samples. Full-vector air
drag, original frame quantization, stat modifiers and complete trajectory parity
remain open. Complete CI on the final source head is required before merge.

## Jump takeoff: scoped 683–690 correction and acceptance

The original short launch now completes before its 8/s airborne handoff.
The original binary squares both speeds in its momentum comparison; correcting
the native unit mismatch preserves both axes instead of replacing existing
takeoff movement. Cancellation, replacement, missing clips and the separate
browser policy retain their ownership.

The production-animation gate passes 1,511 checks. Actual renderer/local CLP/
Rapier execution passes 140 existing jump cases, 36 momentum witnesses and six
landings; preceding sources compile and reproduce their respective failures.
Landing, transition and collision gates pass. The support/gravity carrier now
includes its current path-query dependencies and support-frame member; its
95 actual-owner cases pass after that stale fixture is corrected.

The optimized SDK and preserving physical build 688 update pass. Native 0.3.DL
and actual original PC 0.3.7 R5 join owned open.mp and complete normal standing
jumps. Reviewed native footage shows takeoff through landing/idle with no
heading flip; the named native peer renders on the PC. All 41 selected PC frames,
31 native sequence frames and 15 focused takeoff frames are reviewed; native RTP
has zero sequence gaps. All test state restores and owned services close without
a fresh ISO import. Final-head complete source CI is still required before merge.

Height/travel parity remains open: sampled rises are 0.967/0.839 m and whole-action
travel 4.805/4.408 m for native/PC. Statistics, frame timing and asynchronous samples
are not matched. Original mass/air resistance agree with the force conversion;
launch gravity order and frame quantization need further work. No impulse tuning,
absolute input latency, GPU-FPS or full 1:1 claim follows from these observations.

## Sprint release and tap input: scoped 667–679 findings

Build 668 physically verifies the gradual sprint-to-run handoff alongside the
original PC client on owned open.mp. The original process retains -1/+1 blend
rates; both players render, all test state restores and source CI passes.
Original short taps also decay without the browser's two-tick reservation.
The independently written source correction passes 1,177 actual-owner gait/input
checks, and the previous controller fails the new runtime witness. Scoped physical build680
short-tap integration subsequently passes; PR84 is merged after complete CI. Stamina/stat curves, matched
input timing and full pose parity remain open. See the
[journal](CORE_GAMEPLAY_JOURNAL.md).

## Original start, coast and sprint preparation: scoped 658–665 observations

Original-player ordinary movement now owns WALK_START at full weight before
advancing gait clocks, uses the observed 3.5/s request ramp, and releases to
proportional 4/s walk/run coasting. Held sprint prepares RUN at 4/s before its
2/s sprint blend. Special tasks retire these owners; hosted-browser policy
remains separate. Actual-owner, historical negative, remote-clock and real
physics jump regressions pass, as do the optimized SDK and preserving physical
build 663 update. Native 0.3.DL and actual PC 0.3.7 R5 complete normal short
sprint cancellation, ordinary run and full sprint/skid on owned open.mp.
Original resources are reused locally and exact test state restores. These
are scoped observations; unmatched frame timing/statistics, analog/stat/tap
behavior and complete pose trajectories prevent a 1:1 claim. See the
[journal](CORE_GAMEPLAY_JOURNAL.md).

## Original sprint stop: scoped 654–657 acceptance

Original-player sprint release now acquires RUN_STOP/R from movement intent,
before smoothed speed reaches idle. Its original root track completes before
8/s removal; resumed movement and replacement tasks retire the correct owner.
Stock neutral axes reach remote animation independently of velocity. Focused
actual-owner and negative regressions, the optimized SDK and preserving physical
build 654 update pass. Two normal iPhone releases select the left/right skids
in the first sampled neutral frame; dense visual review and the original PC
association observations support the correction. Actual native 0.3.DL and PC
0.3.7 R5 render together on owned open.mp. Test state restores completely.
Walk-start, ordinary release, stat/tap, matched FPS and complete pose/trajectory
parity remain open. See the [journal](CORE_GAMEPLAY_JOURNAL.md).

## Original player gait timing: scoped 649–653 comparison

Original-player styles use the observed normal rate 1.0, sprint entry at 2/s
after full run, and duration-based mixed-clip synchronization. A held original
sprint remains separate from the browser's tap boost. Actual-owner and negative
regressions, the optimized SDK and preserving physical build 651 update pass.
The repeated runway trial reduces native excess complete-action travel from
about 15% to 3.9% running and 51% to 5.6% sprinting. Walking differs by about
2.3% in this repeat. These are three-second inputs plus release, not steady
speeds or frame-matched original-game parity. Native 0.3.DL and actual PC
0.3.7 R5 render together on owned open.mp; original resources remain local.
The subsequent transition capture exposes late native sprint-stop acquisition.
Full start/stop, stat/tap behavior and matched trajectories remain open.
See the [journal](CORE_GAMEPLAY_JOURNAL.md).

## Foot reticle projection: scoped 645–646 acceptance

Actual PC/native foot combat exposed a mismatch between the native centre dot
and its existing unscoped bullet ray. The HUD now shares the ray's (0.53, 0.40)
screen point; scoped and non-ballistic weapon profiles retain their centre.
The preceding HUD fails the alignment witness. Corrected actual-HUD geometry
and actual local-shot regressions pass across the tested viewports, weapon
changes and FOVs. The optimized SDK and preserving physical build 645 update
pass. Normal native fire produces four actual PC player hits and health 100 → 67;
PC fire reduces native wire health 100 → 58. Selected frames and the continuous
phone stream are retained, and exact test state is restored. Leg hit-part,
broader weapon, pose/cadence and full combat parity remain open.
See the [journal](CORE_GAMEPLAY_JOURNAL.md).

## Driver-entry camera input and height: scoped 635 acceptance

The first discrete vehicle glance is no longer absorbed by the camera-entry
baseline. Normal local driver entry retains admitted held Q/E through its reset;
other keys and forced/blocked/dead handoffs still reset. Installed original-world
car side glances now retain the ordinary solved eye height, correcting the roof
clamp observed against the original PC reference. Entry/exit/volume regressions,
negative witnesses and optimized SDK pass. iPhone 12 Pro verifies normal touch
approach, entry, held Q, release and exit on owned open.mp 0.3.7 with local resources.
The complete trace has 3,368 payload records and zero drops; private video is
reviewed. Stationary Infernus relative glance height/pitch agree with the reference
within 1 mm and 0.0001 rad. Resources/preferences and exact test state are preserved;
owned services close. Full entry/exit trajectory, shared pitch/history, moving or
tilted vehicles, right-side retail capture and controller/passenger handoffs
remain incomplete. See the [journal](CORE_GAMEPLAY_JOURNAL.md).

## Original car-camera handoffs: scoped 629 acceptance

Stationary original-PC entries establish 750 ms eye and 600 ms target phases.
The native original-world car transition now follows those separate phases;
foot/vehicle handoffs also distinguish physical subject focus from the far
render look point. Focused actual-camera and clearance checks pass, including
a negative witness against the earlier camera. The optimized SDK and physical
iPhone 12 Pro normal touch entry/exit pass on owned open.mp 0.3.7. The complete
45-second camera trace has 3,286 records and zero drops; private video is reviewed.
Resources and preferences survive the update, test state is restored, and the
server/relay close. Full original pitch/history and broader scenarios remain open.
See the [journal](CORE_GAMEPLAY_JOURNAL.md).

## Original car-camera direction: scoped627 acceptance

Original-world car entry now retains the incoming view direction. Physical
same-scenario626/627 tests remove the forced90-degree turn and retain normal
touch entry, exit and server admission. A bounded45-second trace is complete
with zero drops; original-PC and native footage remain private. Exact trajectory,
pitch and entry-transport timing are still incomplete. See the [journal](CORE_GAMEPLAY_JOURNAL.md).

## Actual PC/native crossplay: scoped622–625 acceptance

An actual rendered original PC/SA-MP0.3.7 driver and physical native0.3.DL client
join the same owned open.mp server. Both driver aiming directions and neutral
release render on the phone. Player-initiated passenger boarding,69.707m following
the PC-driven car, stopping and normal passenger-side exit pass with original
installed resources. Exact test state is restored and owned services close.
PC passenger body visibility, continuous transition parity, online native firing
and arbitrary public-server compatibility are not established by this check.
Matched on-foot class spawning also agrees on unarmed selection; the native
class weapon is retained and ordinary cycling equips it. Temporary diagnostics
are removed after this comparison. Original binaries, assets and captures stay local.

## Gunshot audio stalls: scoped iPhone620 acceptance

Allocating multiple AVAudioPlayers for each shot blocked the gameplay thread.
Passive physical measurements isolate about204ms per shot in audio setup, with
hit resolution below1ms. Local gunshot layers now reuse the existing native PCM
graph and finite cached samples. Original layer IDs, rates, gains and stereo
placement are retained; immediate attacks and a bounded24-voice local lifetime
avoid a new fade-in or looping tail. Existing engine/spatial defaults remain
unchanged. Actual PCM attack, overlap, panning, retirement and live-volume gates
pass, as does the optimized device SDK.

With original installed resources and default sound enabled on iPhone12Pro,
audio setup averages0.05ms for69 driver shots, with0.468ms maximum. The same
1.8-second left/right holds spend23/24 rounds, versus9 before the fix. Continued
fire empties the clip, reloads from reserve and resumes. Release spends no extra
rounds. Normal exit, eight on-foot shots through the actual touch Fire button,
GPU rendering and exact prior save/preferences restoration pass. The update
preserves569 recorded resource/save files and four preference domains.

These are synchronous setup costs, not audible/input latency measurements or
matched classic-PC cadence/mix acceptance. Broader gameplay remains incomplete.
An original rendered driver/held SMG is also observed on owned0.3.7 from an actual
native protocol peer, with both directions and release/disconnect ownership.
That sender is programmatic, not a rendered PC client. A fresh physical0.3.DL
session also joins and renders both original driver aiming directions; neutral
keys clear the held SMG while preserving the live driver. Exact phone state and
server configuration are restored. The final DL disconnect capture was premature
and is excluded from removal acceptance. QA relay slot exhaustion and bounded
idle-expiry recovery are both reproduced; its relation to the earlier unlogged
phone timeout remains a hypothesis. Full source CI is required on the next head;
the old head exposed missing timing dependencies in two literal test carriers,
which are corrected with their actual production helper and unchanged assertions.

## Original car-driver shooting: checkpoint618

The existing offline driver path was using passenger DRIVEBYS clips and their
firing loop. Original car drivers instead use the short PED driveby_l/r or
low-car drivebyl_l/r associations. The native rider builder now selects those
from the original chassis low flag without replacing passenger roles or
requiring reconversion of the installed complete PED library.

A separate driver task completes and holds that aiming pose, blends in/out at
the source-guided rates, and owns the70ms elapsed weapon interval. Shot capture
samples the actual completed driver association, rather than a passenger firing
marker. Explicit driver inventory consumption avoids applying the ordinary
on-foot wait a second time. Empty clip, reload, selection and destination
ownership gates remain enforced; normal foot/browser inventory waits retain
their previous behavior.

The actual driver task, rider builder and inventory pass focused authored and
original-PED tests at15–144Hz, including slow frames, suspension, replacement,
release, rejected emissions and last-round/reload boundaries. All four actual
original driver clips are0.2seconds. Passenger clock/presentation regressions
pass. The optimized618r2 SDK and in-place phone update pass, preserving569
recorded resource/save files and four preference domains with the same signing
identity and entitlements. On the iPhone12Pro, the original Infernus now uses
PED drivebyl_l/r on the respective sides, spends no ammo while only aiming and
stops spending after input release. Normal exit and exact prior save/preferences
restoration pass. Actual live firing throughput remains below the isolated
clock prediction, with foreground stalls. This is not accepted cadence parity.
A supported muted-effects control retains playback setup work and cannot isolate
that cost. Passive QA-only stage timing is being built to identify the slow path.
The superseded first SDK and negative cadence evidence remain preserved.

The legacy receiver also retains in-car look/fire keys and a driver lifetime
through the actual client/adapter. The renderer selects original driver poses
from those keys without requiring passenger AimSync, adding a held SMG only
while the eligible driver pose is active. Foot/passenger transitions and reset
retire that owner; pose sampling cannot emit bullets or damage. Actual decoder
lifecycle and literal renderer-helper regressions pass. Hardware remote-driver
rendering remains unverified.

Online local driver/passenger fire, driver hit replay, window interaction,
physical-controller use, matched classic-PC timings and rendered-PC crossplay
remain open. This source checkpoint does not establish full driver combat or
original1:1parity. Source guidance is the reconstructed
[CVehicle driver task](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Entity/Vehicle/Vehicle.cpp#L5723-L5821)
and [documented animation identities](https://open.mp/docs/scripting/resources/animations).

## Server-controlled player gaits: scoped iPhone617 acceptance

The second InitGame bit was discarded, so servers requesting player animations
still received the selected skin’s original pedestrian gait. The decoder now
retains that policy, and the connection publishes it through the existing
ordered, generation-scoped authority before player/class notifications. Reset
removes it. Local and network-player style resolution uses the original player
walk/run/sprint/idle clips when enabled; original ambient NPC styles and turning
statistics remain unchanged. Actual policy changes invalidate derived foot
animation caches, preserving positions, input and seated presentations.

Focused gates pass for both supported legacy profiles and policies, including
unaligned decoding, actual client/adapter callbacks, reentrant disconnects,
stale/reset events and actual style/cache owners. The optimized iPhone617 SDK
and same-signing update preserve569 recorded resource/save files and four
preference domains. No original-resource reconversion is needed.

Normal native joining and ordinary W+Alt HID movement use original skater skin99
at the same installed-world location. With policy off on owned0.3.7, captured
clips are skate_idle/skate_run; with it on on owned0.3.DL they are
idle_stance/walk_player. Actual server callbacks receive only the walk modifier
while held, then neutral input; health stays100 and post-release drift is zero.
Reviewed continuous private phone footage retains the original body/textures
and shows the different locomotion. Exact saved state/preferences/ISO filename
are restored and both owned servers/relays close.

These are two scoped physical sessions, not all four policy/profile pairings.
Remote-player GPU/ambient dual-render comparison, other skins, weapon-holding
implications of UsePlayerPedAnims, physical-controller input, matched classic-PC
timing and a rendered PC peer remain open. No original movement-speed or1:1
parity claim is made. Full CI is still required on the published source head.

Primary references: [UsePlayerPedAnims](https://open.mp/docs/scripting/functions/UsePlayerPedAnims)
and the [open.mp PlayerInit writer](https://github.com/openmultiplayer/open.mp/blob/master/Shared/NetCode/core.hpp).
Original ped-group metadata was checked locally; no original data is published.

## Standalone acceptance and retail comparison

### Durable original source: scoped iPhone610 acceptance

The native Files flow retains one sealed SHA-256-verified original ISO in a
separate persistent profile. Existing worlds can save their source without
rebuilding geometry. New world receipts carry its digest; older worlds use a
verified-header sidecar association. Updates resolve the exact bound image.

Actual iPhone609 copied the original 4.23 GB image through Files but rejected its
later metadata. Build 610 repairs changed sealed metadata only after a complete
digest check and stable descriptor fence. The captured difference is ctime;
bytes match the recorded owner image. Wrong size/mode/payload, symlinks and stale
generations remain rejected. The same saved generation survives the in-place
update, requiring no new ISO copy or selection.

With the selected Documents path unavailable, normal weather update and a
normal Play Offline launch with missing CULL data regenerate the original
103,413-byte/1,180-zone table from the retained image. It exactly matches the
accepted original data. Native original textures/world render with gpu and
playable=true. A cold relaunch returns the same grounded feet and unchanged
source snapshot. The Mac asset server is not used. Prior saves, four preferences,
weather sidecar and ISO filename are restored and rechecked after regular reopen.

Optimized SDK610, preserving update,36 real-file storage checks, actual source
binding/installation transaction checks and real owned-ISO host reuse pass.
Broader conversion/migration coverage, a fresh full-world610 acceptance, complete
core gameplay, direct PC-retail comparison, crossplay and sustained performance
remain open. New full CI must pass on the published repair head before merging.

### Vehicle exit camera: rendered state continuity

Build608 retains the rendered eye, target, up vector and FOV across a completed
vehicle exit. Previously only the view angles survived, so the first pedestrian
frame rebuilt its eye around a different subject. Normal legacy seat release
now seeds the camera after its foot reset; that reset previously discarded the
handoff a second time. Forced world replacement retains immediate reset policy.
Live movement and look remain responsive, and the transported eye is checked
against world collision, near-plane volume and missing streamed coverage.

Two stationary driver exits in the classic PC reference show the eye holding
for the first 337.5 ms of a 1,350 ms transition. The view already turns toward
the pedestrian during that hold. The target finishes its cosine blend at 600 ms.
Replaying the two recorded starting views and frame times through the native
camera produced median eye errors below 0.02 mm and median view-direction errors
below 0.002° across the two runs (59 and 61 frames). At individual recorded
timestamps the differences reached 17.2 cm and 0.65°. The comparison uses a
stationary pedestrian in open space. Moving exits, collision and the 800 ms
bike transition still need direct PC comparisons.

A held look-behind during the exit now advances the ordinary camera in the
background. Releasing it returns to the same point in the transition as an
uninterrupted exit. Aim and scope still take control immediately. On an iPhone
12 Pro, a player entered the parked Infernus from the passenger side, took the
driver seat, exited on the driver side and looked behind. The rendered view
reversed for 312 ms. When the input was released the camera still had 3.89 m
to travel. It settled over 52 distinct positions while the player stood still.

The camera regression passes 5,549 checks at 15–144 Hz, including a former
10.4678m cut witness, first-input responsiveness, elapsed phase and lifecycle
cancellation. Existing entry, input, connection-owner and real Rapier exit gates
pass. Optimized SDK608 and its preserving iPhone12Pro update retain 562 recorded
resource/save entries and four preference domains with the same entitlements.
Normal touch approach, boarding, exit and settled foot gameplay pass with the
original Infernus on owned open.mp0.3.7, using installed resources and no asset
server. Reviewed continuous private footage shows the gradual camera handoff.
Exact saved state and server configuration are restored; owned services close.

This acceptance covers that stationary driver scenario. Moving/emergency exits,
physical passenger/controller cases, the steep helicopter exit pitch and exact
retail response remain open. The legacy world does not expose player-health
telemetry in this capture; no precise health result is inferred. Review movies
use nominal30fps, with RTP timestamps retained separately; they do not measure
engine frame rate or input latency. The owner-local PC reference now runs;
626–627 extends comparison as described above, without full trajectory parity.

### Separate aim and scope sensitivity: scoped iPhone acceptance

Build 606 adds persistent aim and scope multipliers in Options. Both default to
1×, retaining the existing camera response and its FOV-dependent turning factor.
The active camera selects the gain for touch drag, aiming-pad/controller input
and mouse movement. Ordinary look and vehicle controls retain their existing
gain; zoom range, physics and multiplayer authority are unchanged.

Settings, partial-document migration, bounds, live/reset owners and actual camera
input at 15–144 Hz pass 1,415 checks. The extracted mouse owner and iPhone SDK
typecheck pass; the 95 zoom and 21 camera-role checks also pass. The settings
carrier now includes its real boarding-camera dependency, and CI runs this
settings gate explicitly.

Optimized SDK606 and its preserving update pass on iPhone 12 Pro with 562 recorded
resource/save entries and four preference domains retained. Through normal
Options UI, scope gain 0.55× produces 0.55023 of the default horizontal and vertical
turn for matched aiming-pad gestures in the original world on owned open.mp 0.3.7;
player feet remain unchanged. The value survives app closure/reopening and is
shown again in Options. Changing ordinary aim to 0.75× separately preserves scope
0.55× and camera 1×. Exact prior save/preferences/ISO filename are restored, with
four preference files checked again after the regular app reopens; server and
relay close with their prior configuration restored.

This verifies the preference and scoped touch integration. Physical-controller
and mouse hardware, ordinary-gun handset response, sustained performance and
direct retail camera fidelity remain separate acceptance requirements.

### Sniper zoom inputs and HUD: scoped iPhone acceptance

Candidate 604 connects the existing zoomable sight to PC X/Page Up and
Z/Page Down, mouse-wheel input, contextual touch holds and Modern/Classic
controller bindings. Touch zoom replaces the two sprint/jump positions while
the sight is active. Scope face buttons cannot also jump/sprint, and its
shoulders cannot also switch weapons. Simultaneous target-and-zoom input
reserves the sight context before the first scoped render.

Held zoom uses admitted elapsed gameplay time and retains the archived camera
response rate. Opposing directions cancel; invalid deltas and inactive,
scripted, spectator or occupied cameras reject requests. Reset, safe-area
changes, focus loss and controller ownership retire held touch input. Mouse
callbacks retain identity/generation checks and do not replace another owner's
scroll callback.

The actual camera, bindings and literal VC/renderer owners pass 95 authored
checks at 15–144 Hz. Literal controller navigation passes 234 checks including
held zoom cancellation, and the input gate passes 1,034 checks with the actual
vehicle-exit carry dependency. Existing bindings pass 3,880 checks; mouse
ownership/wheel routing and its iPhone SDK typecheck also pass. These are
platform carriers, not physical-controller acceptance. Final guarded SDK604 and
the preserving iPhone update pass. Actual touch and Apple HID keyboard holds
magnify the original world while retaining fixed player feet and camera direction;
the owned open.mp 0.3.7 server receives changing scope camera values. This first
run exposed the vignette covering the HUD and zoom buttons.

Build605 places the scope behind informational HUD elements and the gameplay
control container. The actual insertion calls and existing viewport/dirty-region
geometry pass 363 checks; the former source order fails the new regression.
Optimized SDK605 and its same-identity update preserve 562 recorded resource/save
entries and four preference domains. Normal iPhone touch and keyboard zoom,
pause and resume pass. Settled repeat captures and the independent QuickTime
mirror show radar, weapon/ammo, health, money, clock and both zoom controls at
high magnification. Some earlier device captures omit the radar interior; the
cause is unresolved, so uninterrupted radar presentation is not qualified.
Both runs restore exact prior saves, preferences and the test ISO filename;
the private owned server and relay close with their configuration restored.
No Mac asset server or fresh resource import is used.

Physical-controller zoom, direct retail zoom timing and broader weapon/crossplay
acceptance remain open. The owner cannot pair a controller currently; other work
continues. See the
[control references and assignments](../research/ui/CORE_INPUT_BINDINGS.md).

### Original weather shelter zones: scoped iPhone acceptance

The current native candidate reads configured CULL tables directly from the
owner's original ISO. It preserves quantized horizontal axes, open vertical
boundaries and ordinary attribute flags; mirror records have a separate
namespace. The actual disc resolves 1,180 ordinary attribute zones, including
1,110 no-rain zones. Bounds, signed/unsigned trailing words, camera/pedestrian/
occupied-model coordinates and the literal installed-section handoff have
focused regression coverage.

Fresh installation retains the optional table in its existing manifest. An
atomic weather sidecar extends older installations through **Update Original
Weather**, reusing verified wind data and extracting only small configured
tables. Existing packs and the earlier wind sidecar remain readable. Either
camera or player shelter suppresses rain effects and thunder; rain audio fades
without silencing exterior wind. Global rain strength and wind continue, so
leaving shelter resumes the retained rain strength.

Actual ISO extraction and source/owner tests pass. Optimized SDK603 and the
same-identity iPhone update pass, preserving 561 resource/save entries and four
preference domains. On iPhone 12 Pro, Game → Game Files → Update Original
Weather accepted the existing original ISO through Files and installed a
103,413-byte sidecar with all 1,180 zones / 1,110 no-rain zones. A cold reopen
rendered the original character and world with the test ISO unavailable and no
Mac asset server.

On the owned open.mp 0.3.7 server, 226 actual native samples retained grounded,
rendered, admitted gameplay and constant weather 8. Four reviewed captures show
rain outside an original airport hangar, absent inside, restored outside and
absent again inside. The phase changes used server repositioning. A later
normal touch walk travelled 12.795 m inside the hangar, but the next bounded
waypoint timed out 0.512 m short; player-initiated boundary crossing remains
unqualified and no cause is inferred from that attempt. Acoustic output was not
recorded. Both phone sessions restored the exact prior save, preferences and
test ISO filename; the owned server and relay closed with their configuration
restored. The final particle regression passes 963 archived frames, 40 captures
and 55,684 comparisons with 237,481 matching random calls.

Only no-rain behavior is activated here; other CULL flags, tunnel/mirror effects,
all vehicle/camera shelter cases, complete weather fidelity and direct retail
comparison remain open. Host CI passed on 1fb11fb; complete same-head checks after the fixture
repairs remain pending.

Build602 separately passed its preserving iPhone update, retained-original-world
touch walking, a right-side camera drag and cold reopen with the test ISO
unavailable. Exact save/preferences/ISO filename were restored. This is offline
regression evidence, not proof of the hosted zero-heap-estimate path or full
gameplay parity.

### Burning-vehicle exit closing

Local driver and passenger exits now skip an unstarted outside door close when
the existing vehicle damage owner reports fire. Passenger observations prefer
the physical fire state, including an explicit false for a submerged vehicle;
shared health is only a fallback when that state is unavailable. An unattached
passenger cannot borrow damage from a previously driven car. Extinguished fire
does not latch a skip, and a close already playing continues.

The actual planner/playback and literal renderer owners pass 1,850 combined checks,
including both passenger clock paths. Reinstating the three previous input
bindings reproduces the burning-driver failure. Fixtures are independently
authored; they qualify the decision and ownership, not retail timing. Direct
burning-vehicle handset acceptance, the original raw engine-status exception,
force-shut locks and complete exit parity remain open. No engine-status byte is
inferred from a superficially similar health value.

Local passenger simulation and draw paths also forward their terminal door event
to the existing shared-body release method. Its offline damage-ownership guard
remains intact. Authored entry, normal exit and skipped-close cases verify one
release with the correct passenger door and hinge angle, plus rejection of
network-owned, missing and rigless bodies and invalid parts. The predecessor
reproduces the missing release. Normal offline player passenger entry and the
final appearance of a network-owned passenger door still need qualification;
this handoff does not establish those gameplay flows.

Optimized SDK594 and its same-identity iPhone update pass, preserving 561
resource/save entries and four preference domains. Normal original Infernus
play completes right-side driver entry, then left-side exit. Held touch carries
4.648 m onto foot with zero measured drift after release and settling; health
stays 100 and vehicle health 1000. Cold reopen restores the same sampled position
with the test ISO unavailable and no Mac asset server. Exact prior test state
and the ISO filename are restored, and the regular app is reopened. These are
regressions of normal play, not direct burning-car or offline passenger acceptance.

### Legacy server weather ownership

Live weather RPC152 now reaches the existing environment adapter for both
0.3.7 and 0.3.DL. The renderer gives supported original weather IDs 0–22 their
own immediate session override, independent of local regional/manual preferences
and the offline weather clock. Only an admitted connection reset clears this
owner; a stale reset cannot. The legacy pause menu omits local weather toggling.
The original-site and independent destinations retain their separate paths.

Focused gates pass 197 literal weather/controller-owner checks, 1,378 actual
protocol/authority checks and 328 actual Rapier/renderer reset checks. SDK599 and
the preserving iPhone update pass. Normal 0.3.DL UI joins the owned server,
spawns original skin 7, and enters/exits the original Infernus. Its 126 samples
observe clear → rainy → clear targets, responding original wind and model light,
a fixed visible 12:00 clock, and retained parked contact lighting. Reviewed
handset images show the scene response and absence of the local weather toggle.

All 561 recorded file metadata entries and four preference hashes survive the
update, and exact isolated state is restored. The OS container URL changes during
upgrade, as described in [Apple's update guidance](https://developer.apple.com/library/archive/technotes/tn2285/);
preservation compares contents/metadata through the current container. Owned
endpoints are closed and prior server configuration restored. This single-native
scenario does not establish a second rendered peer, full storm/particle fidelity,
unsupported weather IDs or original retail timing. No reimport or Mac asset
server is used.

### Original COL and timecycle vehicle lighting

Original four-wheel contact bytes now remain attached to the car and bike
suspension snapshots. Installed vehicles combine the original day/night COL
nibbles with the original timecycle world ambient, object ambient RGB and
packed directional multiplier. A bounded read-only projection supplies contacts
for parked and remote cars without acquiring their physics. Short-lived samples
use the exact world, asset and vehicle identity; unknown coverage retains the
previous lighting fallback. Lit lamps and scorched materials remain neutral.

The appended RGB uniform passes 1,243 actual host Metal loader/readback checks;
static and skinned encode paths use the same layout. Focused gates pass 300
metadata/solver checks, 849 timecycle cases (including an owner-local original
file run), 128 scorch dispatch checks and 110 real Rapier projection/ownership
checks. These have distinct scopes and do not establish retail visual parity.

Build 597 actually rendered original contact bytes on the iPhone, but its normal
owned-server test exposed two integration failures: missing live world-time
RPC94 and rejection of installed COL kinematic bodies by the read-only query.
The client now independently decodes the official one-byte
[world-time message](https://github.com/openmultiplayer/open.mp/blob/2b4a69dd606dc2f93e98b0f1ffe8801cc01633f5/Shared/NetCode/core.hpp)
through the existing clock owner. The projection admits a kinematic body only
when the exact installed collision owner certifies it; foreign vehicle bodies
remain excluded. The real original Infernus configuration is supported. Both
protocol profiles pass the affected actual-client regression (1,352 combined
command/authority checks). Optimized SDK598 and its same-identity iPhone update
pass, preserving 561 resource/save entries and four preference domains. Normal
0.3.7 server joining, original skin 7/Infernus entry, 23:00 → 12:00 → 23:00 and
exit produce 136 native samples. Reviewed handset images show the clock/world
and car changing together; all four original contact bytes remain available
and night RGB/scalars agree before entry, while driving and after parking.
The retained ISO installation is used without a Mac asset server or reimport.
Exact isolated save/preferences/ISO filename are restored, the regular app
reopened, owned endpoints closed and prior server configuration restored.

Full material calibration, reflections, point lights, wider vehicle/pedestrian
coverage and direct original PC retail comparison remain open. No 1:1 lighting
or sustained-performance claim is made.

The previous complete Intel CI job exposed a separate stock-character cache
preflight failure. Reservation now uses a supported heap mode on non-Apple Mac
GPUs and preserves a bounded payload floor when a heap estimate is unavailable.
Size caps, conservative block slack and post-upload resident-budget validation
remain intact. Both local AMD and Intel GPUs pass 44 acquisition/cache/budget
checks and six actual stored-mip readbacks. Hosted CI and the subsequent native
SDK remain separate qualification gates; this is not a whole-process RAM limit.

### Original installed vehicle scorch lighting

The installed DFF draw path now receives scorch state from the same immutable
vehicle draw context as the animation rig. It works without a rig frame and
retains local damage ownership versus registered/remote health ownership.
Scorched materials use fixed 0.18 grey ambient, no directional contribution and
no generated headlight additions. Paint, texture selection, material alpha,
visibility, transforms and weather fog retain their existing owners.
This independently follows the PC
[entity lighting branch](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Renderer.cpp)
and [light replacement](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/app/app_light.cpp).

The literal production context, draw binding and ISO material owner pass 116
focused authored checks; the predecessor compiles and fails the first wrecked
material witness. Cases cover day/night, a missing rig, opaque frames, registered
and remote vehicles, traffic, carriages and a healthy draw after a wreck. Existing
vehicle identity/presentation and shot-owner regressions pass. These are host
state-dispatch checks, not Metal pixels, physical gameplay or retail comparison.
That checkpoint retained the earlier healthy-lighting fallback. The separate
original COL/timecycle/RGB milestone above supersedes it only for supported
installed exterior contacts; full retail lighting calibration remains open.

The preceding build 594 also completed a separate actual iPhone/open.mp 0.3.7
fire-exit scenario: normal skin 7/Infernus entry, server health 200, visible fire,
driver exit and 9.729 m of foot escape. Seventy-three samples were recorded,
exact isolated state restored and both owned UDP endpoints closed. The independent
[server fixture](../../tests/network/smoke_samp_vehicle_fire.pwn) is public source
only. This one-client scenario does not establish 0.3.DL, a second rendered client,
complete fire physics or exact retail timing. PR #64 passed both full CI jobs
and is merged. Build596 subsequently passed a scoped actual iPhone/open.mp
0.3.DL fire/exit and 13.612 m foot escape, parked original-car rendering after
health zero, and expanded camera-touch yaw with unchanged feet. Exact state
was restored and owned services closed. This still does not qualify a second
rendered peer, physical controller or retail/GPU pixel parity.

### Grounded knock momentum across frame rates

External knock travel now advances an internal 50 Hz decay/cutoff phase across
variable simulation steps. This preserves the archived browser's observed 50 Hz
sequence while removing its Euler displacement and stopping-time differences at
other rates. Airborne velocity retains its separate owner. Reset and new impulses
clear the phase; invalid or suspended time cannot become movement backlog.

The production locomotion and frame clock pass 1,526 schedule/reference checks
at 15–144 display Hz, including 1,200 exact archived-clause samples. The previous
implementation fails the schedule witness. Existing moving-support queries,
attachment transitions and 50 Hz momentum replay pass 273,528 checks over 3,876
controlled archived ticks. CI uses authored fixtures without original resources.
This is an intentional native consistency correction at non-reference rates,
not a claim of retail knock physics. Direct handset knocks, collision response
and multiplayer interaction still need qualification.

### Movement through a voluntary vehicle exit

Outside door closing now checks admitted movement or targeting when that phase
starts. It leaves the door open and releases the seat when intent skips closing;
earlier released intent is not latched, and a close already playing continues.
This independently implements the movement decision in the PC
[outside-close task](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Tasks/TaskTypes/TaskSimpleCarCloseDoorFromOutside.cpp).
Entry closing and remote/NPC input ownership remain separate.

A voluntary living-player exit retains held movement keys and the same active
touch gesture. An admitted controller's left stick can continue while its other
buttons, triggers and camera stick rearm through the normal neutral gate. Forced
exit, death, blocked input, owner changes and invalid controller values clear
that carry. Vehicle buttons do not synthesize foot jump or fire actions.

The actual phase clock passes 4,912 checks; its predecessor fails the new skip
witness. Production renderer owners pass 1,660, controller owners 233, the literal
touch method/state 55, and real Rapier exit/placement owners 481 checks. SDK590
and its matching-identity iPhone update pass, preserving 561 resource/save entries
and four preference domains. Normal original Infernus play observes 4.806 m of
continued foot movement with a two-contact touchscreen report and 5.458 m with a
held keyboard key. Both stop with zero measured drift after release and settling;
health stays 100 and vehicle health 1000. Exact isolated state is restored and
the regular app reopened. No fresh ISO import or Mac asset service is used.

Build 591 also passes a scoped rendered iPhone/browser check on the independent
LAN server. Both original character models appear, the browser passenger follows
a 6.87 m shared drive, and the native driver exits left and continues 10.92 m on
foot while the browser remains a passenger. No native asset requests occur.
Exact test state is restored and the single owned browser/server are closed.
Complete seated meshes remain partly obscured. An optional final camera capture
failed due to a test-call argument error and does not qualify that extra view.

Physical controller acceptance, matched retail timing, force-shut locks, the raw
engine-status closing exception and stock SA-MP/open.mp/original-service acceptance
remain open. These checks do not establish full exit or gameplay parity.

### Automatic door approach pace

Automatic entry now uses the normal foot motor with a running target-point blend,
easing near the door instead of forcing the entire approach into walking. Held
sprint remains available; intermediate bumper-route corners retain their running
pace to avoid stalling before the corner. Manual movement, input cancellation,
collision queries and server seat consent keep their existing ownership.

The production task, actual locomotion owner and literal controller pace binding
pass 24,756 focused checks across 15–144 Hz. Entry camera, camera roles and SA-MP
input regressions pass. A predecessor-controller substitution fails the far-target
pace check. The PC reference is the independently studied
[entry task](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Tasks/TaskTypes/TaskComplexEnterCar.cpp#L690)
and [point movement blend](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Entity/Ped/PlayerPed.cpp#L830);
the separate user-supplied DE comparison copy also visibly runs to its initial BMX.

SDK587 passes. The preserving iPhone update retains 561 recorded resource/save
entries and four preference domains. Normal touch play in the retained original
world observes run, walk and idle transitions over a sampled 3.805-metre approach,
boards the original Infernus and exits on its left driver side. Player health stays
100 and vehicle health 1000. Manual stick input cancels a subsequent nearest-vehicle
approach and leaves the player on foot for the three-second observation. No Mac
asset service or fresh ISO import is used. Physical PlayStation tests are deferred
at the user's request. Exact retail speed, acceleration and animation timing,
other entry classes and multiplayer acceptance of this pace change remain open.
The first phone attempt selected the nearby BMX and did not qualify as car acceptance.

### Preserve the door state across boarding and exit

Exit playback now begins with the existing opening fraction instead of forcing
the door closed at its first sample. Local driver exits read the physical hinge
angle; shared occupants use the binary opening state available in their protocol.
The initial opening remains separate from the decision to close afterward.
Remote driver/passenger entry also forwards its existing opening state. The door
query follows the actual boarding seat selected by the planner. A driver entering
through the right passenger door reads that door, then uses the occupied driver
door for the subsequent normal exit.

The PC [get-out task](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Tasks/TaskTypes/TaskSimpleCarGetOut.cpp#L141)
uses [door availability](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/CarEnterExit.cpp#L85)
to avoid opening a fully open door again. Preserving a partial local hinge angle
is a native continuity rule; exact retail partial-door response is not qualified.

The actual CLP1 reader/planner/playback passes 4,841 focused checks, including
15–144 Hz schedules and invalid opening values. Omitting the forwarded state
fails the first open-door sample. Extracted production owner commands pass 1,660
checks, including both remote roles, local passenger/driver exits and both hinge
signs at several opening fractions. The 8,096 default archived boarding/exit plans
still match over 165,739 anchor/door/lowering comparisons. Tracks in the authored
clock fixtures are synthetic; original archive resources are used only locally.
Final optimized SDK589 passes. Its matching-identity iPhone update preserves all
561 recorded resource/save entries and four preference domains. The retained
original world passes normal touch Infernus boarding and left driver exit with
player health 100 and vehicle health 1000. The earlier SDK588 keyboard jump shows original
jump-glide and landing clips, airborne height change and unchanged sampled actor
heading. Exact isolated state is restored after that run. Build 589 also passes normal
touch entry through the original Infernus's passenger door, completed driver
seating, and a left driver exit. Recorded actions are 3, 0 and 2, and the landing
is 1.588 m toward the driver's side. The current predecessor fails the new
right-door state witness before the correction. Exact isolated state is restored.
The seated rear view obscures most of the body. These observations do not qualify
all seated mesh details or live pre-opened-door behavior. Hardware
pre-opened-door playback, missing doors, forced legacy door controls and exact
retail timing remain separate acceptance requirements.

### Camera direction at zero and near-zero clearance

A fully compressed camera could silently drop held foot look-behind or make an
exterior vehicle view face a fixed world direction. Aim-release offsets and Float
rounding exposed additional cases. The native camera now retains this call's
intended direction while its eye stays at the bounded collision position. The
ordinary follow state, input yaw/pitch and radar remain separate from temporary
reverse view. Body-mounted and cinematic views keep their existing contracts.

The actual camera and literal renderer view matrix pass 333,373 focused checks
across 15–144 Hz, covering zero/tiny/missing coverage, movement and stance changes,
three exterior zooms, glances, entry and shake. The 22,814 real native physics/query
checks include the actual production binding at a loaded cell whose projected
view reaches an unloaded neighbour. Entry, input ownership and mouse/touch gates
also pass. These are native direction-safety checks; exact retail collision
response and complete gameplay fidelity remain unverified.

Final SDK585 passed the matching-identity iPhone update, preserving 561 recorded
resource/save entries and four preference domains. Normal menus loaded the retained
original world with the test ISO unavailable and no Mac asset service started.
Touch entry into the original Infernus, three exterior view selections, orbit,
a sampled 6.199-metre drive, driver-side exit and fresh foot look passed. Sustained
keyboard reverse view returned on release. Cold reopening restored the saved
horizontal position; floor projection adjusted height by 0.020 m. Both isolated
runs restored exact save/preferences bytes and the ISO filename. Initial short
HID keyboard injections were inconclusive; later sustained inputs were observed.
This does not establish a calibrated hardware zero-travel collision measurement,
a controlled zoom-distance comparison or exact retail response. Physical
PlayStation input and broader gameplay/crossplay qualification remain open.

### Exterior vehicle camera clearance: final-eye ownership

The three exterior vehicle zooms check their final projected eye after entry
interpolation and shake. The sweep retains the centre ray's vehicle policy and
own-chassis exclusions; body-mounted and cinematic views keep their separate
contracts. Entry/glance collision origins no longer depend on whether passive
diagnostics are enabled. A reproduced Float/Double endpoint mismatch no longer
discards a valid sweep hit; nonfinite, negative and out-of-contract results remain
rejected.

Focused gates pass 27,841 projection/coverage/bounds/entry/shake checks, 22,769
actual host Rapier and literal production-query/binding checks, plus 372 entry
checks and camera-role regressions. Off-axis authored obstacles distinguish a
clear centre ray from an obstructed picture. Clear-space camera poses remain
equal across five vehicle classes and six views at 15/30/60/120/144 Hz.

Final SDK583 and the same-signer/entitlements update pass, preserving all 561
recorded resource/save entries and four preference domains. Normal iPhone play
uses the retained original world without a Mac asset server: movement, original
Infernus entry, six camera selections, three glances, touch orbit, a sampled
4.629-metre short drive and driver-side exit pass. A fresh upper-area foot gesture
then rotates 0.59231 radians without moving the feet. Player health stays 100 and
vehicle health 1000. Exact isolated state is restored. The subsequent settled
zoom attempt encountered visible ambient traffic contact and vehicle displacement;
it does not establish a controlled static zoom-distance comparison.

This is a conservative native projection guard. The community reconstruction's
[cone resolver](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Camera.cpp#L1882)
delegates world collision, while the complete reaction routine remains an original
binary call. Exact retail radius/response, body-view clearance, physical
controller behavior and broader hardware/performance acceptance remain open.

### Native driver and browser passenger: rendered LAN acceptance

With retained original resources, the native iPhone driver and a distinct actual
browser passenger shared the original Infernus in the independent LAN world.
Normal G boarding acquired front seat 1. Both clients followed a 4.346-metre trip;
maximum recorded position skew was below 0.001 m. Reviewed native frames show
the right-door passenger exit and return to standing; both clients also rendered
the subsequent driver exit. Player health stayed 100. The phone endpoint received
only authenticated game APIs, with zero original-asset requests. Private continuous
footage remains local. Exact isolated state was restored, the single disposable
browser closed and all test services stopped. Other vehicles, latency/jitter,
retail timing and other server destinations remain separate acceptance work.

### On-foot touch look: scoped iPhone acceptance

Ordinary foot look accepts direct touches in blank right-side world space behind
the existing buttons. The small analog pad retains aiming and vehicle orbit.
Both surfaces share cancellation at pause, controller ownership and rotation
boundaries; a fresh touch takes ownership from the other surface.

SDK581 and its matching-identity iPhone update pass. Actual original-resource
iPhone play gives the same 0.5923-radian rotation for equal upper/lower horizontal
gestures; reversing the lower gesture restores its starting direction. Blank
left-side touches leave the camera unchanged. Pause cancels a held finger, moving
that finger after resume has no effect, and a new touch rearms camera input.
The normal Pause button and movement stick remain usable. After walking to and
boarding the original Infernus, the vehicle analog pad remains visible and
operable. A normal left driver exit restores relative foot look: the next gesture
rotates by 0.59231 radians without moving the feet. Player health stays 100 and
vehicle health 1000. Exact isolated saves and preferences are restored.

An initial rapid Escape open/close trial did not establish modal readiness and
its first gesture was ignored; the settled normal-UI lifecycle passes. Physical
controller hide/rearm, simultaneous multitouch and exact original mobile input
feel remain separate acceptance work. Existing resources were reused; no fresh
ISO import or complete gameplay/1:1 claim follows from this input change.

### Vehicle transitions: scoped original-resource and phone acceptance

Completed player and traffic exits preserve the full visible ROOT and limb pose
at checked feet; the maximum initial exit world-vertex difference is 0.000442 m.
The original-resource gate passes 3,628 checks across four car families, both front
seats and 15/30/60/120 Hz, including original door endpoints and cabin transitions.
Physics/seat-release/original camera-ray checks pass 457 assertions. Camera entry/anchor
checks pass 372 and collision policy 11,680. Exterior entry framing starts at the
accepted door transition; body-mounted views still wait for the cabin. Original
door closing still blocks driving. Initial look input is preserved. Native foot
queries cover both parked/ambient and original owned chassis groups. A retained-
resource iPhone sequence passed entry from both front sides into the driver seat
and two driver-side exits, with full health and the stationary car root unchanged.
Reviewed footage establishes the scoped transition behavior, not retail timing.

Normal installed gameplay walks to the original door point before requesting a
seat. Stable side selection and latest-door revalidation pass 42 actual controller
boundary checks, including a driver taking the intended seat during the walk.
The closer-bumper phone failure exposed an obstructed direct path. Build 570 adds
vehicle-bound routing and separate door staging; 40 authored-bound routes and
18,666 task checks pass. World obstacles still use the real motor and safe
cancellation; complete world route finding is not claimed.

SDK 570 and its matching-identity update passed. Actual retained-resource iPhone
play from the closer bumper now reaches the original Infernus door: 24 on-foot
samples span 3.89 seconds, maximum sampled displacement 0.374 m, parked car root
unchanged. Reviewed continuous footage shows entry, cabin pullback and driver-side
exit. Original BMX boarding/dismount and full health also passed. Exact isolated
save/preferences/ISO filename were restored; no fresh ISO import was required.

The owner's actual iPhone Definitive Edition recording is the visual reference.
The .8-second pullback is capture-guided; exact PC navigation/camera timing,
broader vehicles/terrain/NPC/multiplayer acceptance and entry-pose turning remain
open. Build 571 captures the actual shared on-foot pose before entry clears its
tasks, then rebases that pose into the car for the first original blend. The
original-resource renderer gate passes 96 cases (maximum initial world-vertex
difference 0.000346 m), 12 lifetime rejections and a held-phase suspension case.
SDK and actual iPhone entry/exit pass with reviewed footage; all recorded
resources/preferences and exact isolated state were preserved. Live passenger handoffs
and broader vehicle coverage remain open. No complete gameplay or 1:1 parity
is claimed.

Network ambient driver ejections and fallen-rider arrivals retain their frozen
vehicle model and convert the heading once before normal foot rendering. Their
full visual root is rebased once at adoption, preserving motor movement after
that point. The expanded original-resource gate passes 4,209 checks, including
64 car and 28 actual original astride-fall handoffs at 15/30/60/120 Hz; maximum
initial world-vertex difference is 0.000442 m. Replaced rigs, invalid/expired
clocks and discontinuities reject stale captures. This is a poser/ownership
result; SDK passes, while actual rendered network-NPC acceptance remains separate.

Installed on-foot zoom now uses the PC 1.0 US offsets also present in the owned
browser table: clear-space near/middle/far ranges are 1.45/3.5/5.6 m. The former
middle fallback was 4.5 m. The focused real-motor/camera gate passes 4,277 checks,
including all three installed-versus-browser zooms at 15/30/60/120 Hz; the entry
camera/anchor gate still passes 372. SDK 576 and actual iPhone normal camera
cycling pass with unchanged feet/full health; exact prior isolated state was
restored. This calibrates zoom distances, not the complete retail camera solver.

### Native on-foot camera clearance: scoped original-world acceptance

Native on-foot follow, shoulder aim and temporary look-behind now check a sphere
that encloses the actual projection's near-plane corners after the existing
centre-line solve. The query preserves collision groups and owned-probe/object
exclusions. Grid coverage includes neighbouring cells touched by the volume;
installed circular/footprint coverage and live collision admission are inset
conservatively. Swept-ball travel already includes its radius, so the ray's
clearance is not subtracted again. Clear-space camera calibration is preserved.

Focused gates pass 9,057 projection/camera/coverage checks, 12,793 actual native
physics/query checks, 4,277 real-motor/camera checks, 372 entry-camera checks and
457 original-resource exit checks. Mouse/touch routing and camera-role gates
also pass. Optimized SDK579 and its matching-identity iPhone update pass. Actual
retained original-world play includes touch walking/rotation, original Infernus entry,
a sampled 7.567 m drive, braking, left driver-side exit and Pause/resume; player health100
and vehicle health1000 are retained. The app closes and reopens into the original
world with its source ISO hidden and no Mac game/asset server. Exact prior save,
preferences and test ISO filename are restored afterward.

This fixed-radius projection safety envelope is not the original shrinking-cone
solver. Its exact retail parameters/response, conservative coverage seams,
first-person/vehicle/scripted-camera volume behavior and broader hardware/frame
performance remain open. Standing captures near60 FPS are individual observations,
not performance qualification or1:1 gameplay acceptance. Display-clock resets now
also retire recent remote exit captures; literal hitch/timed lifecycle gates pass.

### Remote human exits: scoped original-resource and rendered LAN acceptance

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

### Controller profiles and touch ownership: partial, host and SDK tested

Checkpoint 562 adds persistent Modern/Classic profiles and Auto/Always Show,
physical-controller identity/capability selection and a single hidden/disabled
gameplay touch hierarchy. Held movement, throttle, fire and aim are cancelled on
handoff; HUD information and native menu interfaces retain their own owners.
The controller Pause menu now selects and activates its real buttons, including
Options and recovery. Preset changes require neutral before gameplay rearms.
Actual-source host regressions and the optimized iPhone SDK passed. A
same-identity update preserved installed resource/save entries and preferences
(despite an iOS container-path change). Normal iPhone touch, persisted settings,
physical PlayStation Auto-hide, BMX movement/dismount and Pause → Options were
checked on build 562. The automated hidden-touch negative is provisional because
its helper omitted the paired media stream required for touch delivery. Positive
touch delivery is now verified on 567; blocking needs the corrected helper and
a physical controller before it can count as hardware acceptance.
The owner confirmed physical-disconnect touch recovery. Broader action/hardware coverage remains open.
The held-aim transition regression is corrected and the 563 optimized SDK passes;
its phone update passed and loaded the retained original world. Complete prompts and customization remain open. See
[bindings and limitations](../research/ui/CORE_INPUT_BINDINGS.md).

### Legacy unoccupied vehicles: scoped native physics acceptance

Build 561 routes actual parked-body `vmove` callbacks through the native legacy
adapter. Exact body rotation and momentum replace rounded Euler snapshots;
the protocol boundary applies the installed model origin once and converts
per-second velocities to legacy units. Successful local sync establishes the
position/role used for outside proximity or matching passenger eligibility.
Authority loss releases the local solver. Attached trailers retain the cab
owner's physics and use packet 210; packet 209 would detach them on open.mp.
Ordinary offline/browser movement messages and rest re-promotion remain intact.

Actual owned stock 0.3.7, 0.3.DL and official open.mp sessions passed outside
motion, nearer-peer handoff, callback rejection, real passenger seat 1, driver
handoff and preserved coupled motion. Independent server snapshots confirmed
850 health, passenger state and the retained cab/trailer link. The focused real
Rapier gate passed 3,847 ownership, momentum, contact and damage checks. The
additional archived-browser pool replay was unavailable because its local
numerical fixture is missing; it is not counted as a pass.

On iPhone 12 Pro, normal menus loaded retained original Infernus 411 and skin 7.
Normal touch with a nearer peer present sent no vehicle motion. After
that peer moved away, the same control drove the real native solver: the passive
observer received 33 poses, up to 0.546 m displacement, 0.573 m/s speed and
0.185 rad/s spin. Normal entry reached seated driver action 0; normal exit
returned on the driver's side. The final optimized SDK and existing-identity
update passed. Exact save/preferences and 559 other recorded entries were
restored, the regular app reopened, and all test services and sockets stopped.

One phone was rendered; the observer was headless and sent no vehicle motion.
Wire observations and inspected captures are separate evidence, without exact
GPU-coordinate readback. A fixture truck obstructed the stationary driver-camera
capture, so this is not camera acceptance. Continuous moving-owner pickup,
latency/jitter, broader vehicle classes, full damage integration, rendered PC
interoperability and retail timing remain open. The system remains partial.
Build 560's receive-only scripted acceptance remains historical evidence.
Protocol reference: [pinned open.mp format](https://github.com/openmultiplayer/open.mp/blob/2b4a69dd606dc2f93e98b0f1ffe8801cc01633f5/Shared/NetCode/vehicle.hpp),
[unoccupied callback](https://open.mp/docs/scripting/callbacks/OnUnoccupiedVehicleUpdate).

### Vehicle camera input: scoped acceptance

Build 559 admits driver/passenger mouse input to the vehicle camera and routes
local Game Files driving drags there too. Vehicle look preserves saved on-foot
orientation. Actual extracted owners test single consumption, axes, sensitivity,
inversion, pointer-lock/right-button policy, stale callbacks, camera cancellation,
scripted/spectator ownership and 30/60/120 FPS. Host, iPhone SDK and optimized
device-build gates passed; existing controller and swimming checks remain intact.

Normal touch on iPhone 12 Pro operated horizontal/up driver look and
horizontal/down rear-passenger look in the original Rumpo. Peer-observed vehicle
and seat transforms stayed unchanged; both normal exits completed. Exact prior
save/preferences and 559 other recorded entries were restored. Three peers were
headless and all services stopped. Physical mouse input, local-viewer hardware
drags and matched retail sensitivity, collision and recenter timing remain open.

### Original rear van seats: resource and scoped phone acceptance

Build 558 supplies animation-group-13 rear seats with the original 0.6 m
left-rear offset and opposite quarter turns. Seated posing and passenger wire
roots share that placement; entry/exit planning retains the original raw dummy.
Actual Pony, Rumpo and Burrito DFFs, PED/VAN clips and a standard Infernus control
passed 179 conversion, skinned-vertex and playback assertions at 30/60/120 FPS.
All 14 seats agreed with the independently archived browser metadata.

On iPhone 12 Pro, original Rumpo 440 and skin 7 rendered through normal menus.
With front seats occupied, normal touch chose rear 2; with that seat occupied
too, it chose rear 3. Both actual peer-observed roots matched the original seat
transforms exactly. Normal exits returned behind the van on their respective
sides. The stock 0.3.7 server recorded two passenger-entry requests and three
exits. Three headless peers supplied the driver/reservations; only the phone was
rendered. SDK 558 passed, the exact save/preferences were restored, 559 other
recorded entries were preserved and all test services stopped.

This does not prove retail timing, approach pathfinding, moving reconciliation,
rear-seat bullet coverage or exact rendered bone orientation through the small
rear windows. Sideways skinned poses are covered by the original-resource gate.

### Legacy occupied-car combat: partial parity

Build 557 keeps seated player claims distinct from chassis claims. Ordinary car
CPed roots use the original DFF seat dummy transformed by the vehicle matrix;
the passenger wire update no longer substitutes projected ground feet plus one.
The original posed occupant and committed car mesh share the nearest-contact
query, so opaque panels, glass and body parts retain their separate behavior.
Only the actual local driver can apply chassis damage.

Both owned stock 0.3.7 and 0.3.DL passed the existing hull/team/foot regressions,
seated-player injury, explicit passenger-root publication and outgoing player
classification. Those host fixtures do not establish original mesh rendering.
The 876 lifecycle checks and optimized iOS SDK 557 also passed.

On iPhone 12 Pro, normal menus rendered original Infernus 411 and skin 7.
For both driver and right-front passenger, a friendly exposed-head shot and an
enemy shot behind the original door left 100 player/1000 vehicle health. An
enemy exposed-head shot produced exactly one 8.25/body-9 taking callback per
role and 91 synchronized player health, without damaging the vehicle or the
separate driver. Passenger position exactly matched the original seat transform.
Normal touch exited driver-left and passenger-right. The exact save/preferences
were restored, 559 other recorded entries were preserved and test services stopped.
The firing and driving peers were headless native clients, not rendered PC clients.

Build 556's original hull acceptance remains preserved: a friendly shot kept
1000 vehicle health, then two enemy shots produced 975/950 while the driver
stayed at 100. Sources 556 and 557 passed both complete CI jobs; 558 CI is separate.

Remaining: rear-van hit/visual coverage, bikes/boats/aircraft and transition
roots, moving-pose reconciliation, unoccupied syncers, shotgun/non-lag replay,
general intervening-entity retargeting, complete critical-hit/stat policies and
retail comparison. One car/skin, stationary front seats and a pistol do not
establish full occupied-vehicle or original-game parity.

### Legacy teams and combat policy: partial parity

Build 555 reads teams from player stream-in and RPC69, preserves initial local
team updates, and clears them with the connection. NO_TEAM is 255; team 0 is an
ordinary team. Friendly shots retain their presentation while ordinary injury,
give-damage reports and melee damage respect team protection. InitGame now
decodes the lag-compensation mode and the UINT32 vehicle-friendly-fire flag.
Disabling lag compensation does not authorize the unfinished bullet replay.

Actual stock 0.3.7 and 0.3.DL tests verified friendly/enemy changes, protected
player damage, and both vehicle-friendly-fire flag values. On iPhone 12 Pro,
normal menus joined the owned LAN server with cached original resources. A
teammate's pistol shot left 100 health with no taking-damage callback. After an
actual enemy-team update, the same shot caused 8.25 damage against original
body 6, reduced the HUD and synchronized 91 health. The attacker was a headless
native protocol witness. Optimized SDK 555 passed; the existing identity,
resources, exact isolated save and preferences were preserved.

This verifies the ordinary single-bullet foot policy, not every combat mode.
The stealth-knife exception, broader occupied-vehicle coverage, non-lag-compensated
replay and direct retail comparisons remain unfinished.
[Original team rules](https://open.mp/docs/scripting/functions/SetPlayerTeam)
[InitGame and player wire definitions](https://github.com/openmultiplayer/open.mp/blob/2b4a69dd606dc2f93e98b0f1ffe8801cc01633f5/Shared/NetCode/core.hpp)

### Incoming legacy gunfire against original foot bodies: partial parity

Build 554 resolves forwarded single-bullet shots against the local original
posed body and native world collision. Entity-relative endpoints use the CPed
root; body pieces come from the original pose, without a capsule fallback.
Unavailable cover cannot grant a hit. The existing fractional armour/health
owner reports taking damage and supplies the actual reaction and fatal cause.
Server health setters remain separate; frozen players can still be injured.

Both owned stock Windows profiles (0.3.7-R2-2-1 and 0.3.DL-R1) confirmed 14
taking-damage callbacks, fractional armour overflow and the correct killer.
All 1,334 existing command/input/generation checks and optimized iOS SDK554 pass.
On iPhone 12 Pro, the normal menus joined the isolated LAN fixture with installed
original resources. Rendered original skin7 took thirteen pistol hits in the
right arm, lost health, fell on death and reported killer0/weapon22. The HUD's
bright health fill decreased and emptied. Its attacker was a headless native
protocol witness; this does not prove a rendered second-client firing path.
Shotguns, seated victims, melee and non-lag-compensated replay, moving-target
pose reconciliation, full critical-hit/stat policies and retail timing remain
open. Physical blocked-cover and other body/skin cases also remain unverified.
[Server shot forwarding and damage callbacks](https://github.com/openmultiplayer/open.mp/blob/2b4a69dd606dc2f93e98b0f1ffe8801cc01633f5/Server/Source/player_pool.hpp)

### Legacy outgoing combat reports: partial parity

Source 553 repairs two distinct outgoing damage failures. Melee reports now
retain the actual attack/aside marker and resolve its intensity from the active
installed fighting-style definition; they no longer ask the firearm catalogue
for missing melee damage. The adapter applies the PC player-victim factor once
to raw intensity. Firearm reports also retain the native pellet count and body
part. Server health updates and incoming/environmental damage keep their owners.

Two native clients exercised the complete network/adapter/transport path on
owned stock SA-MP 0.3.7-R2-2-1 and 0.3.DL-R1 Windows servers. Each server confirmed
four give-damage callbacks, including its actual equipped-weapon state: pistol
8.25/right arm, three shotgun hits 9.9/left leg, and two distinct authored melee
marker intensities. This is host-side protocol acceptance, not retail gameplay.
The focused original-table, marker-delivery, audio and RPC tests also pass.
Full optimized iOS SDK 553 and its existing-identity in-place update passed.
On iPhone 12 Pro, the cached original city and CJ rendered offline, and normal
touch emitted one unarmed animation marker without spending ammunition.
This separate smoke does not verify multiplayer victim damage or retail timing.
The incoming single-bullet foot case is covered above; full critical-hit/stat
policies, multi-target legacy emissions and remaining combat paths are unfinished.
[open.mp damage callback](https://open.mp/docs/scripting/callbacks/OnPlayerGiveDamage)
[Supplementary PC player damage calculator](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/PedDamageResponseCalculator.cpp)

### Police fire against the local occupied vehicle: partial parity

Build 551 removes the on-foot-only eligibility rule from offline police gunfire.
The local driver's committed original seat pose and vehicle draw geometry have
a separate physical-body lifetime, rather than borrowing a remote admission ID.
The pose follows the current rigid body without advancing animation. Resource,
actor, car, skin and body changes invalidate it. Capturing the rider precedes
camera visibility; actual hidden-camera acceptance is still open.

The original shot mesh now distinguishes the local hull from its driver.
Opaque metal protects the seated body; translucent materials can expose it.
Pending geometry remains unresolved cover. World obstructions keep priority.
Chassis health and geometry-eligible tyres use the vehicle damage owner; rider
damage retains the PC player factor and does not inject a standing hit animation
into vehicle playback. Legacy and hosted health authority are unchanged.

Build 552 applies the original non-RC plane/heli bullet-intensity factor of
0.4 at local gunfire owners, using canonical physics classes. RC aircraft and
car-class hovercraft keep full intensity; tyre hits, blasts and authoritative
health remain separate. This follows the pinned supplementary
[vehicle damage reconstruction](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Entity/Vehicle/Vehicle.cpp#L3546-L3557),
not a matched retail execution. Complete parked/damage/Rapier tests pass 177
checks. Full optimized SDK 552 and the same-identity iPhone update passed,
preserving 560 resource/save entries and four preference domains. Normal touch
fired one pistol bullet at the original Dodo: ammunition 17→16 and hull health
1000→990. Touch boarding retained 990 health. The original model and texture
were inspected in offline rendering; RC and NPC-to-occupied aircraft hardware
cases remain open. The updated occurrence-boundary regression passes 183 checks,
including the new shot-staging reset; this repairs the prior CI carrier failure.

The complete shot/BVH/packet regression passes 677 checks, including moving seats
at 15–120 Hz, stale identities, opaque/glass queries and pending geometry. The
archived-command comparison passes 5,238 checks after sharing the existing vehicle
immunity predicate. Full optimized arm64 SDK 551 and its matching in-place iPhone
update passed, preserving 560 recorded original/save entries and four preferences.

On iPhone 12 Pro, normal touch boarded the original Infernus. Bounded paired HID
driving and drive-by input raised a witnessed wanted level. Seventy-one continuous
hardware samples included 57 seated frames: chassis health fell 1000→0 and armour
100→92→84→75, followed by the wreck and player death. Inspected captures show
the original car, firing officer and wreck. The exact isolated save and source
ISO filename were restored and the regular app reopened.

Earlier attempts did not establish occupied-fire acceptance: one ended in
on-foot death, and Apple capture-channel failures interrupted another observation.
Those results are retained. The successful run recovered only the capture channel
and kept sampling the same app. First-person, passenger and other-vehicle NPC
queries, complete original damage/stat policy, and matched retail fire, damage
and destruction timing remain unverified or incomplete. This is not 1:1 combat.

### Original wind and aircraft input: partial parity

Later build599 completed a scoped physical-iPhone/open.mp0.3.7 Dodo run using
normal boarding and one uninterrupted throttle/cut/brake sequence. The original
aircraft rose from Z12.547 to21.482 and touched the original runway at13.23s,
retaining its driver throughout258 observations. The script then held brake
into reverse after missing a zero-speed crossing; controlled stopping is not
qualified. Rendered short flight/touchdown extends the earlier taxi evidence,
but manual pitch/bank/landing control, other aircraft, retail feel and broader
aircraft crossplay remain unverified. Exact phone state and server configuration
were restored and owned endpoints closed.

Build 550 reads the gust and direction tables from the owner's checksum-verified
PC executable during ISO conversion. Existing installations can select
**Game → Game Files → Update Original Weather** and choose the original ISO in
Files. The native installer extracts only the required executable and writes a
bounded, verified derived sidecar; the original world packs remain unchanged.
Missing, partial or mismatched tables cannot become an invented weather profile.

The standalone weather manager now receives installed data. Its clock and wind
continue through calm conditions and below the visual particle update rate;
entering calm weather clears the previous wind. Aircraft use the PC-reference
air-relative wind, axis conversion and explicit mission-ownership policy.
Helicopter recovery uses the wind-tilted up vector independently of that velocity
exemption. Original tables and the executable remain private.

Native aircraft pitch now translates the UI's up-positive axis to the original
pull-back-positive convention. The owner's original flight-school text provides
the direction reference. Car/bike lean, camera input and SA-MP analog values keep
their existing conventions. Planes retain the documented `0.2 × ticks` control
recurrence; helicopters use direct cyclic input. The latter follows a
[supplementary disassembly analysis](https://github.com/sonochiwa/sa-high-fps-fixes/blob/7c3d8652e8275a8dd0782b56a4108d7c40e82b1c/docs/vehicle-control-reverse.md),
with moderate confidence: the protected owner executable does not provide an
independently verified instruction trace. Hydra retains plane-class filtering
while hovering. This does not establish stock input timing or physical feel.

Independent host checks cover 5,589 force contexts using all 23 original aircraft
rows, 364 wind samples, calm/windy transitions, table validation and the literal
touch/controller/keyboard handoff. Full optimized arm64 SDK550 and its
same-identity iPhone 12 Pro update passed. Actual Files selection created the
1,695-byte sidecar; readback matches the original tables. Normal native play
reported the installed wind profile ready both before and after a cold launch
with the test ISO renamed unavailable. The observed weather was calm, so this
does not verify a rendered storm or nonzero aerodynamic wind on hardware.
Normal touch boarded the original Dodo, and paired HID keyboard input moved and
banked it into an airport fence. No successful takeoff or landing is claimed.
The exact isolated save and ISO filename were restored; resource/preference
preservation is checked separately from gameplay acceptance.

### Aircraft aerodynamics: partial PC-reference implementation

Build 549 replaces several archived-browser approximations with the pinned
[PC flying-control reconstruction](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Entity/Vehicle/Vehicle.cpp):
ordinary planes now share a pre-thrust air-velocity sample, use the arcsine
attack angle, airborne/ground thrust falloff, reduced roll recovery and the
original lift ceiling. Tail force application accounts for the mass centre.
Helicopters now use separate vertical hover compensation, doubled upward-speed
falloff and altitude-dependent rotor thrust. RC model identity reaches both
driven and unattended bodies, enabling its lift cap, extra upward force,
resistance exponent and distinct ceiling ranges. Rotor/nozzle animation and
engine authority retain their existing owners.

The independent force oracle passes with all 23 aircraft handling rows from the
owner's original PC files, including23 × 81 bank/speed/throttle/gear/height/timestep
contexts. The CI version uses explicitly authored rows. Constant-force elapsed
time and invalid-tick checks pass, as does the existing engine-off regression.
Historical browser capture payloads were not rewritten: their controller replay
is retained and the intentionally different PC forces are reported separately.
Strict old force equality remains an explicit diagnostic option.

The full optimized arm64 SDK and same-identity iPhone 12 Pro update passed; 559
recorded original/save entries and four preference hashes were preserved.
The final normal-touch Dodo case boarded the original textured parked aircraft
and taxied 90.0 m, reaching 31.18 m/s before the hangar wall stopped it. Actual captures
show the original Dodo, the driving camera and the final wall contact. The scene
used the existing phone installation with transport unready and no Mac asset
server. No fresh ISO import or additional Simulator was needed.

Earlier test attempts are retained separately. The first save was incorrectly
placed 83 cm above the original apron, outside the 34 cm restore tolerance; the app
correctly preserved the unavailable save. The phone's checksum-verified header
confirmed that airport coverage was already present. The corrected-height run
rendered the Dodo, but accessibility-only activation did not board it. Real touch
on the observed vehicle button passed. The exact isolated save was restored;
the other 558 recorded resource/save metadata entries and four preference hashes
remained unchanged. This establishes normal boarding and taxiing, not takeoff,
landing, matched retail timing or full flight feel.

Build550 adds the wind and control changes documented above. Skimmer water/low-power variants, stalls,
engine-off autorotation, original-PC runtime feel and aircraft crossplay remain
incomplete or unverified. These equations do not establish 1:1 aircraft parity.

### Incoming police aim and hit geometry: partial parity

Police firearm queries now sample the local player's committed original animation
frame, including a fallen pose or a body hidden by the scoped camera. Their aim
and visibility ray use the world-space spine bone. Installed civilian bystanders
share the posed target provider used by player-fired bullets. Firing officers
share one snapshot per simulation step, with current health rechecked for each
shot. Vision and gun range use bounded 3D distance; ground pursuit keeps its own
floor checks.

The original-data regression compares two original DFF/TXD rigs and six original
pedestrian clips against the visible skin palettes and original collision-node
parameters. It also executes the actual local target helper and spine-directed
rays while the camera-hidden flag is set. The NPC task regression covers visible
targets six metres above and below an officer, out-of-range rejection and the
existing damage, cover and reload cases at 15–120 Hz. The supplementary
[use-gun](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimpleUseGun.cpp)
and [gun-control](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimpleGunControl.cpp)
references identify the spine target and 3D weapon-range boundary.

Full arm64 SDK build548 and the matching in-place iPhone update passed. A normal
touch-control run selected the original sniper rifle, entered its scope and
spent two rounds. Inspected before/under-fire captures retain the scope with
the local model hidden; recorded health changed 84 → 75 → 67 → 59 under an
original officer's fire. The test save was restored and the regular app reopened.
The initial test used an invalid magazine size and a later accessibility
activation did not verify scope; those attempts are retained separately.
Physical prone/elevated cases remain open.
Shooter IK, original NPC burst/stat policy, police damage to occupied player
vehicles, and direct retail comparisons remain incomplete or unverified.

### Hostile police damage: partial parity

Offline police pistol and nightstick damage now passes through the PC player's
Float 0.33 damage factor before armour. It was previously delivered at full weapon
strength. Ordinary NPC victims retain their own damage path; legacy servers and
the original browser service retain their existing health authority. Fractional
loss continues through the installed health/armour save owner rather than being
rounded up independently for every shot.

The host regression checks 8.25 damage from a 25-damage pistol round, four hits
with and without armour, and the existing police marker/reload/cover behaviour
at 15–120 Hz. The factor follows the supplementary
[PC damage response reconstruction](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/PedDamageResponseCalculator.cpp).
Direct retail comparison remains open. This does not implement the complete
pedestrian-stat, friendship or critical-hit policy.

Full arm64 SDK build 547 and its same-identity phone update passed. A focused
iPhone 12 Pro run used ordinary touch gunfire in the locally installed original
world, then recorded health 67 → 59 → 51 → 42 under police fire. These rounded values
agree with 8.25-point hits; the player remained alive during this capture.
The earlier raw-damage build 546 capture instead recorded death and hospital
recovery. The test restores its isolated save and reopens the regular app.
This verifies the deployed damage path, not matched retail combat timing or
the officer-approach assertion from the older test.

### Animated pedestrian bullet geometry: partial parity

Player-fired bullets now use the standard PC game's twelve bone-local collision
spheres, including their offsets, radii and body-part identities. The earlier
joint-midpoint approximation put some regions in different positions. Standing
installed civilians now use their animation pose, as fallen civilians and vehicle
occupants already did. Drawn network pedestrians retain the completed pose with
its model and admission identity; changing skin, dying, boarding, reconnecting or
replacing a resource invalidates it. Hosted NPC death/revival has a separate body
lifetime so an intervening packet cannot resurrect stale geometry or disrupt the
existing rider owner.

The private original-data test reads the bounded, file-backed node table from the
owner's compatible PC executable and compares original `male01` and `bfori`
DFF/TXD/IFP poses through the actual Metal skeletal buffers. Idle, walking,
running, crouching, sitting and fallen samples agree with those original geometry
parameters. Literal renderer-query and channel regressions cover body lifetimes,
seat changes, resource replacement and scoped standing/fallen resolution. The
public tests contain independent code; original tables, models and animations
remain owner-local.

This verifies sampled geometry and integration boundaries, not complete combat
parity. Network targets without valid completed geometry now wait for their
pose instead of acquiring an approximate replacement capsule. Police foot-target
queries now share the original posed geometry; the full original NPC
damage/critical-hit policy is not implemented.
Direct retail timing/feel and normal physical-device hit-region comparisons
remain open.

The optimized arm64 SDK build 546 passed. Its authorized in-place iPhone 12 Pro
update retained the recorded 559 resource/save entries and four preference
hashes with the same signing identity and entitlements. This is installation
verification; normal on-device combat acceptance is recorded separately.
The normal offline phone run loaded the installed original world, spent two
pistol rounds through touch input and produced a witnessed wanted star. The
isolated save was restored. The officer-approach assertion did not pass; a later
capture shows a different location and an unarmed player, but the test did not
retain the intervening custody/pursuit samples. This is partial firearm/world
acceptance, not a passed pursuit or physical hit-region comparison.

### Tyre contact materials: corrected inputs, partial parity

Wheel queries for the local car/bike and unattended vehicles now retain the
actual COL face material. Collider-wide sound categories no longer feed the
wet-grip calculation. The standard PC material enum supplies the adhesion class
when installed COL geometry has no normalized query class. Unknown IDs retain
the explicitly reported class, with the existing road fallback when neither is
available. The six existing rubber/ground coefficients did not need changing.

The focused host test compares all179 owner-supplied original surface rows,
casts against actual original COL faces with deliberately conflicting coarse
audio metadata, and exercises the production solver's dry-road, dry-grass and
wet-grass lateral response. It passed920 checks. The group/wet lookup boundary
also agrees with the supplementary
[surface reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/SurfaceInfos_c.cpp).
This covers the standard original material identities. Owner-modified surfinfo
overrides and direct retail driving comparison remain unverified; this is not
a claim of complete vehicle handling parity.

The full arm64 SDK build545 passed. Its in-place iPhone 12 Pro update retained559
resource/save files and four preference domains. The normal0.3.7 connection form
joined the owned open.mp room with no asset server; a rendered native driver
used the ordinary accelerator control and moved the original car6.85m. The room
closed and test preferences/stores were restored. This phone case verifies the
deployed driving path; matched grass/wet driving on the phone remains separate.

### Posed-character shadows: partial parity

Build544 adds a bounded shadow mask from the local pedestrian's actual indexed
skin buffer and animation palette. It renders at128 pixels, filters to64 pixels,
and projects the result onto existing world collision surfaces with inverse-color
blending and no depth writes. Pose construction now retains its exact outer
model frame; the shadow does not reconstruct that frame from root quaternions.
The fade uses elapsed time and resets when its owner stops casting.

The owner-local Metal test decoded original `male01` DFF/TXD and pedestrian ANP3
tracks and passed41 checks, including changing walk silhouettes, translated
alignment,15–120Hz fade, alpha preservation and depth occlusion. Existing simple
shadows passed223 checks and the main-frame/draw-plan regressions passed.
On iPhone 12 Pro, the normal0.3.7 form joined the owned open.mp room and touch
locomotion displayed the original running clip with the animated mask enabled.
The update and both successful phone cases preserved existing resources, saves
and preferences. This is not a sustained performance or matched retail test.

Only the local supported foot pose currently uses this mask; other actors keep
their existing simple shadow. DFF morph bounds or fitted composite bounds select
the light volume. Exact PC allocation bounds and receiver UV projection,
additional pose/actor owners, water and direct retail visual comparison remain
open. The community shadow allocator/receiver functions are unreversed; REA
could not identify the allocator at its reference address in the supplied PC
executable. No protection mechanism or original executable was modified.

### Landing at vehicle edges

When a jump ends on the rounded edge of a vehicle, the character controller's
walkable ground contact can identify the chassis even when the narrow tread
rays miss. The native rider now follows that exact tracked chassis. The
character controller keeps querying the collider until the tread rays find a
surface or the rider leaves. Jumping away clears the support sent to peers.

A native Rapier test reproduced the missing attachment after a jump from the
street onto the Banshee. The updated test lands on the Banshee, Infernus and
Bullet, carries the rider through a turn and clears the attachment on takeoff.
The test uses the game's character controller and local vehicle geometry.
An independent run on iPhone 12 Pro build 539 used ordinary inputs to jump
from the street onto the Infernus. The browser driver turned 52° and traveled
18 metres while the native rider stayed attached, then the rider jumped back
to the street. Build 540 repeated normal jumping, riding and release on a
Banshee during a 52° turn over 16 metres. The native regression also walks off
the Banshee and settles on the road at 15, 30, 60 and 120 Hz. The exact rounded
edge contact is verified by the physics test. The phone run covers the broader
Banshee interaction. Direct retail comparison remains open.

### Vehicle alarms

Legacy vehicle alarm updates now reach the native horn and lamps. The horn
waits through the first half of a 750 ms counter interval. Lamp flashing uses
the separate 256 ms timer bit. The sound uses the model's installed horn and
spatial position, including when its engine is off. Alarm-off, stream removal,
wrecking and an active emergency siren release the alarm voice.

The host regression exercises the actual audio consumer with an inert output
and authored sound routes. It covers timing boundaries, frame rates, voice
selection and cleanup. The iPhone SDK build passed and build 541 was installed
in place with its existing app data preserved. Separate password-protected
owned open.mp sessions using 0.3.7 and 0.3.DL both reached the original rendered
world through the normal native connection form. In both sets of phone
captures, the original Infernus front lamps visibly changed between bright
and dark frames. Both test servers closed and the recorded resources, saves
and preferences matched afterwards. Sparse screenshots do not prove exact
flash cadence. Audible output and direct retail timing comparison remain open.
The current source also clears alarm owners and horn timing on a full audio
stop. The actual reload/audio lifecycle regression verifies suspend, stop and
resume with the real alarm controller. This follow-up awaits the next device
hardware batch; its iPhone SDK build passed. It is not part of installed build 541.
[Community PC horn reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Audio/Entities/AEVehicleAudioEntity.cpp),
[community PC vehicle lamp reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Entity/Vehicle/Vehicle.cpp).

### Definitive Edition title reference

The retail mobile title screen and ZGTA:SA were captured on the same iPhone
12 Pro. ZGTA:SA used the owner's locally installed menu textures and font.
The first native button was about 39 pixels too high in the 950 × 439
comparison images. The native layout now positions captions independently of
touch boundaries. VoiceOver, Switch Control and accessibility text sizes use
wider vertical spacing. Layout tests cover six landscape iPhones, an iPad and
the reference canvas. In new captures from the same iPhone, the three row
centres were within two vertical pixels of the retail title at 950 × 439.
The Game and Options caption widths were within two pixels. Multiplayer has
a wider highlight to fit its longer caption. On the phone, Multiplayer opened
the connection screen, Game opened Play Offline, and Options showed the
resolution and frame-rate settings. Back returned to the title.

### Free-roam pickup visibility and rotation

The original PC disc supplies a draw distance for each installed pickup model.
On the owned installation, 8 models specify 30 metres, 24 specify 50 metres,
and 4 specify 100 metres. **Update Original Gameplay Files** adds these values
to an existing installation. Older receipts retain the previous visibility
range until updated. On iPhone 12 Pro, selecting the original disc through Files
updated all 36 ranges. A cold offline launch then rendered 778 resident
models and 1,158 placements with 144 collision bodies and 333 audio samples.

The native renderer uses the installed distance and a 100-metre horizontal
limit. Pickup rotation follows a 2.048-second game-time cycle. Offline pause
holds the rotation. These behaviors use the public PC gameplay references for
[pickup visibility](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Pickup.cpp)
and [pickup effects](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Pickups.cpp).
A Mac Metal test rendered the original pistol, minigun, health and armour models
just inside their respective limits and cleared them just outside. The test
used a magnified view to distinguish small models from the background.
Original collision-based pickup scaling and direct retail camera comparisons
remain open.

### Vehicle names

The original PC vehicle definitions supply a text key separately from each
model's filename. The native installer resolves that key from the English GXT
table and saves the names with the vehicle catalog. The HUD uses the saved name
when the vehicle is loaded. Existing catalogs can add names through **Update
Original Gameplay Files**. The update checks the original IDE against the
installed checksum before accepting the text.

The owned PC files contained display names for 203 of 212 vehicle rows. Model
400 resolves to Landstalker. The other nine retain their existing fallback.

A partial installation on the Mac recovered all 203 names while another optional
resource was unavailable. Repeating the update kept the existing manifest and
world payload. A separate process loaded the Landstalker from that installation
with the disc offline. On an iPhone 12 Pro, updating the same installation
through Files and reopening the app loaded the original world without the
Mac asset server. The HUD displayed “Landstalker” when the phone joined
the owned open.mp server with the 0.3.DL profile and boarded model 400.

### Original simple ground shadows

The native pass reads the original pedestrian, car, bicycle, helicopter and
small-aircraft shadow textures from the existing installed particle resource.
It uses the original timecycle shadow strength, actor root pose and vehicle
bounds. Receivers come from the current poses of original COL triangles and
boxes. Clipping follows slopes, curbs and the projection height range; the
Metal pass tests scene depth and leaves it unchanged. Distance fading uses the
rendered camera rather than the player's streaming position.

Host acceptance uses the owner's original textures and all 184 original
weather/time entries. It exercises actual Rapier receiver poses, index
retirement, slope/height clipping and visible Metal output with depth
occlusion. Existing world-frame, actor-identity and original-particle checks
also pass. iPhone 12 Pro build 543 joined the owned 0.3.7 room through the normal
native form and displayed the shadows using its existing original installation,
with no Mac asset server. Ordinary joystick walking moved 2.86 m and continued
submitting shadows. The test closed its server and restored preferences; the
in-place update preserved all 559 recorded resource/save files and four
preference domains. This is the original simple shadow path; animated
silhouette shadows, shadows on water and broader receiver coverage remain
open. The community simple-pass reference targets world buildings, so a
missing pedestrian shadow on a vehicle is not established as a classic-game
defect. Direct retail comparison and broad performance acceptance remain open.
[Community PC shadow reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Shadows.cpp),
[community PC pedestrian shadow selection](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Entity/Ped/Ped.cpp).

### Night vehicle lighting

Installed vehicles shade their paint and trim with the current time of day
and model normals. Lit lenses keep their own emitted colour. Working front
lamps project onto the installed street from the original lens positions.
The renderer gives nearby vehicles priority. A forward world collision
clips the beam behind the hit plane and leaves the hit surface lit. Installed
vehicles receive light from other vehicles' lamps.

Metal readback verifies the lower ambient light, forward projection, range
cutoff and lights-off behavior. Build 533 repeated the comparison on the
iPhone 12 Pro with the browser driving the same stationary Infernus. At
02:00 the sampled blue paint had 26% of its noon image brightness. Switching
the browser headlights on raised the sampled patch of road by 40%. The
patch returned to its original image brightness when the lights switched
off again.

The Metal regression moves a lit headlight closer to a wall and then points
it away. It verifies that the wall receives the beam while lit, geometry
behind it stays dark, and the original wall darkens when the lamp turns.
Wall occlusion uses one collision plane per lamp. Build 534 repeated the
stationary comparison on the iPhone 12 Pro, then rendered the headlight
footprint through a 36-degree turn at 71 km/h with the browser driving.

On the installed map, the driver's lights default to automatic outdoors
while the engine runs. They turn on in darkness or sufficiently wet weather.
The existing Lights button overrides that choice for the current drive.

Headlights now reflect the original surface texture independently of baked
night shading. Their downward aim and strength on upward-facing surfaces
produce a clearer pool on the road. Metal readback exercises two headlights
at vehicle height on asphalt with two levels of baked shading. It also checks
that turning a beam away, switching it off and obscuring it with a wall leave
the corresponding test surface dark.

### Character lighting

Characters on the installed map use the current time of day and posed
surface normals for ambient and directional light. The Metal character and
world shaders share the same headlight projection, collision mask and fog.
This applies to installed characters and compatible skinned replacements.
The skinned Metal regression covers a headlight on the posed mesh, a wall
blocking the beam, alpha preservation and an isolated preview after a lit
draw. Build 536 on iPhone 12 Pro rendered the same browser player at 02:00
and noon. The sampled shirt patch at 02:00 was about one third as bright
as it was at noon. With the player standing in front of the parked Infernus
at 02:00, the sampled lower-leg patch tripled in brightness with the lamps
on and returned to its prior level when they switched off.

### Getting out of vehicles

An ordinary server-requested dismount now passes the completed rider's foot
position through the vehicle clearance check and keeps the final actor facing
when returning control to the player. A forceful task clear uses the immediate
door placement. Native collision tests exercise drivers and passengers with an
independent camera heading, blocked doors and unloaded geometry. On the
physical iPhone with a second client on the owned open.mp server, a 0.3.7
passenger remained seated for 1.65 seconds after the ordinary removal. The
first on-foot update followed 47 interim passenger updates. The character kept
the clip's outward facing, about 90° from the camera. Under 0.3.DL, the
ordinary exit took 1.65 seconds and the immediate driver removal took 26 ms.
The second client saw the released player on foot. A separate 0.3.DL check
preserved an
authored Z of 26 on its first on-foot update (25.994), then fell to the street.
The ground-finding variant sent the ground-level network position (14.067).

The installed client advances the rider even when Metal skips drawing the
character. A dismount with no exit clip, such as the tested boat, now captures
the preceding seated pose before blending to standing. A Mac comparison replayed
4,447 archived browser updates using the original character rig and clips.
At the browser's first standing frame, all eight cases matched within 0.054 mm
and had the same heading at the precision measured. Cases included both sides
of a taxi, a rear passenger, a truck, a boat, a motorcycle, a bicycle and a jet.

The truck first stood two updates earlier in the native client. Across all
boarding and exit sequences, nine sampled states differed by one or two updates.
Original PC timing and physical iPhone foot placement still need comparison.

## Original swimming audio

Installed offline and stock multiplayer sessions use the local collision-bank
wake loop for breaststroke and crawl. The wake follows its swimmer and fades
after strokes stop. Diving plays a complete swim-bank clip using a separate
sample sequence for each swimmer. A late observation of an ongoing dive stays
quiet. Tests mixed the wake and five splash clips from a compatible original PC
installation. Audible iPhone comparison, crawl limb splashes and an original
retail timing comparison remain open.


The Definitive Edition reference opened on an iPhone 12 Pro, responded to
Game and Start, played the opening cinematic and reached the starting alley
with CJ, the BMX, minimap and touch controls visible. Holding the touch stick
moved CJ along the alley. Releasing it stopped him beside the BMX, where the
bike control seated him and opened the steering tutorial. Matching PC walking
distances and bicycle handling still need a timed comparison.

On the iPhone 12 Pro in native offline play, a horizontal camera orbit turned
the view by 2.295 radians while the pedestrian stayed in place and kept his
heading. Left-stick input then moved the player 6.09 metres. Releasing it
stopped horizontal travel.

A downward drag covering 8.4% of the same phone's screen height took the native
camera from looking up to nearly overhead. In Definitive Edition the camera
settled behind CJ under the same gesture. Ordinary on-foot touch pitch now
uses the distance the finger moves. On build 451, the same iPhone gesture
changed pitch from 45.0° to 14.8°. Pitch, standing position and facing then
held steady through release. ZGTA:SA rendered this test from the installed
ISO resources offline.

A horizontal drag of 6% of the screen width rotated the Definitive Edition
minimap's north marker about 41° on the same phone. The marker stayed in
place while the finger was held. Build 451 kept orbiting during the hold.
Normal on-foot touch now uses displacement on both axes, with horizontal
sensitivity based on that measured turn. The two games used different scenes.
Other sensitivities, aiming modes, camera limits and original PC follow-camera
timing still need direct comparison.

The native installer reads original PC particle definitions and both texture dictionaries
from the selected disc. The saved world includes their checksum. Existing installations
can add them through **Update Original Gameplay Files**. The Metal renderer binds the
installed images and definitions when a local world opens. Jetpack exhaust follows
both animated nozzles of the installed model.

A host test reopened the 1,674,340-byte original effect pack from disk, restored 82
systems and 161 emitters, and drew a textured particle through the game's Metal shader.
All 36 source images retain their dimensions and decoded pixel bytes. The host test
exercised the game shader. Retail visual timing, animated texture
slots, per-curve loops, emitter matrices, culling and play modes still need verification
or implementation. The texture preparer currently accepts a single source mip level.

A separate host integration test updated an isolated copy of an earlier world
from the original ISO. A second process reopened it with the ISO unavailable.
All three stored effects files matched the PC resources byte for byte. All 739
earlier animation clips, 14 aliases, 33 held models and unrelated world data
survived the update. A disc missing the optional effect files can still update
the other gameplay resources. Repeating that selection preserves the saved
receipt. Supplying the complete original ISO restored the same manifest and
resource bytes as the uninterrupted update.

On iPhone 12 Pro build 431, selecting the original ISO in Files updated the
isolated installation. Play opened an offline world with 778 models, 1,158
placements, 144 collision bodies and 333 audio samples. After terminating the
app, Play Offline reopened the same world. The effects pack read back from
the phone matched all 1,674,340 bytes of the PC-derived pack.

On iPhone 12 Pro, a held flamethrower drew black rectangles in both legacy
profiles. The smoke and an opaque boat wake occupy adjacent texture-array
layers. The particle shader now sends the layer and sheet to the fragment
stage as flat integers. A same-phone comparison changed only that shader.
Four captures in the same 0.3.7 street scene showed soft smoke and flame.
A Metal regression uses a green masked sprite alongside an opaque magenta
sprite and checks the boundary at seven camera depths.

Local flame, spray and foam particles now start at the beginning of their
emission curve when the player presses fire. Holding the trigger advances the
curve up to one second. A release resets it. For remote actors, the native client
uses the browser's pending shot counts to refresh a 350 ms window, emits from
the posed muzzle when available and positions the loop sound at the actor.
Archived client replay and focused Swift tests cover the timing, clock resets,
independent sound sources and weapon switches. In-game verification with two
rendered clients and comparison against PC retail gameplay remain open.

Offline and classic multiplayer swimming now spend the last breath before the
first drowning hit. Subsequent hits use the current underwater stroke weight
and speed. The fixed foot simulation quantizes the raw hit before applying the
ordinary player damage scale. Tests cover glide, fading and full strokes,
surfacing and revival. At 15, 30, 50, 60 and 120 display frames per second,
the same number of fixed steps produced the same total injury. The archived
browser profile retained its existing drowning rate. Character-specific lung
capacity and matched retail health measurements remain open.
[PC breath task](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Entity/Ped/PlayerPed.cpp#L720)
and [player damage response](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/PedDamageResponseCalculator.cpp#L40).

Classic swimming now takes surface depth from the current breaststroke and
crawl animation weights. The target depth of the character origin is 0.55 m while treading,
0.40 m at full breaststroke and 0.20 m at full crawl. The upward
and downward target-speed limits scale with the simulation time step. Tests
cover overlapping fades, a swimmer at equilibrium, and both directions at
30, 50, 60 and 120 simulation steps per second. Matching these transitions
to a timed retail swim remains open.
[PC swimming resistance](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimpleSwim.cpp#L442)

In the original-movement profiles, a front-crawl swimmer samples water one metre
ahead and behind. The body pitches with the slope, holds its angle when a probe
leaves the water, and settles as the swimmer slows. Tests cover four headings and
four simulation rates. Treading produces attached rings from the installed PC
effect. Breaststroke and crawl leave a wake at each stroke simulation step.
Both effects rendered with original textures on Mac Metal. A matched iPhone
swim and PC retail recording are still needed.
[PC crawl control](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimpleSwim.cpp#L894)
and [swimmer effects](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimpleSwim.cpp#L585).

On-foot sync carries all seven swim animations and the swimmer's body angle
through both SA-MP profiles. In a live test on an owned open.mp server, a
second native client received every stroke, dive, glide and exit, then saw the
animation clear on land. The receiver also recognizes the PED group's fallback
tread. The remote pose test checks the first frame of each association and the
transition back to land. The two-client test used controlled poses. A matched
retail recording and a second device rendering the swimmer in the world remain
open. [open.mp animation indices](https://open.mp/docs/scripting/resources/animations)

Starting a dive in either original-movement profile now plays the installed
large water splash once. The effect begins at water height, 0.4 m ahead of
the swimmer, within 25 m of the camera. The swim tests cover the transition,
direction and distance boundary. The installed effect lit 54 pixels in an
isolated host Metal draw. A matched on-device dive remains open.
[PC swim effects](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimpleSwim.cpp)
and [PC splash selection](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Fx/Fx.cpp).

The next original-resource compatibility batch admits the actual flamethrower,
spray-can and extinguisher DFF/TXD pairs, original table fire types and animation
associations. The existing on-device update transaction adds these held models
and the spray-can IFP block without rebuilding the world. The native converter
and runtime sampler accept all 49 activity groups: 741 clips, with every prior
739 clip record unchanged. Original-table/animation and legacy inventory host
tests pass for all 17 firearm/stream families. Continuous firing follows the
original weapon flag; flame/foam use their original animation markers, and the
spray-can retains its crouch exception without an invented crouch/reload clip.
This is resource/profile compatibility, not complete retail stream simulation:
native app update/reopen acceptance, moving area-effect contacts, burning,
extinguishing, tagging and rendered-peer stream effects remain to be verified
or implemented. The [original weapon flags and animation task](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimpleUseGun.cpp)
are the source-level reference; no original code or assets are bundled.

A followup reproduces reserve fuel staying unusable after the loaded stream clip
empties. Native offline/legacy inventory now starts the existing deferred refill
at exhaustion and suppresses manual reload for these tools. Its delay comes from
the retained `weapon.dat` percent rows and original flag precedence, independently
of firing-loop or animation duration. The actual original stream rows select
400 ms. Focused gates pass 98 authored and 1,067 original-table inventory checks,
plus 1,020 original-table/animation/audio controls. Browser and independent-server
reload policies retain their existing paths. This change needs no new asset
import; SDK and physical acceptance remain separate from these host results.
The [original reload-state reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/WeaponInfo.cpp)
also distinguishes this timer from animation association timing.

Build 423 on iPhone 12 Pro passes focused heavy-weapon jump, crouch, weapon-change
and secondary-strike controls against both owned protocol profiles. The positive
unarmed jump is confirmed by native airborne frames and the separate headless
peer's observed rise, rather than a brief accessibility sample. Existing files
and preferences survived the same-identity update.

The next source checkpoint retains passenger control flags, axes, weapon and
seated aim across the legacy client/adapter. Original drive-by resources are
converted by the existing on-device activity installer. A shared, elapsed-time
pose controller selects the original seat/direction clips; the remote renderer
uses it without manufacturing server bullets or damage. Focused codec, lifecycle,
actual-original-clip and literal-renderer tests pass. On iPhone 12 Pro, build 424
selected the original ISO through Files and updated 719 clips to 739, preserving
all existing clips, 14 aliases, character models/textures and every other world
resource. Native offline play and a process cold reopen passed without the asset
server or ISO reselection. Both owned protocol profiles pass eight original car-passenger pose/held-weapon
GPU draw states and cuffed/exit reset checks. The peer is headless; reviewed front
views partly occlude the passenger, so unobstructed side inspection remains open.

The followup preserves original handling animation numbers in rider definitions,
applies the original van-seat and restricted-vehicle lean-out rules, and admits
centerline motorcycle/quad seats without weakening car-side validation. Passenger
sync now carries the selected weapon and actual legacy controls; paused input
releases those controls. Focused source regressions pass; hardware acceptance of
these followup changes passed on iPhone 12 Pro against both owned profiles: the
original motorcycle/quad passenger poses, van front/rear and coach restrictions,
selected passenger weapon, held/released analog input and normal exit. Existing
739 clips were reused; 542 resource/save entries and four preference hashes were
preserved during the same-identity update. The separate peer remains headless.
Offline car drivers can aim left or right with the contextual touch buttons,
Q/E, or the controller shoulders. The trigger uses touch, Ctrl/Alt, mouse,
or controller B. The driver needs an equipped supported SMG and control
of an upright car. The seated animation supplies the firing marker and
the hand position for the muzzle. Offline ammunition, reload and damage
use the same inventory and hit resolver as foot combat. The shot query
excludes the firing chassis and still checks walls and other entities.
Host tests cover aim direction, cadence on the installed animation data,
and wall cover. The remote passenger pose and its separate shot authority
passed the existing host regression. On iPhone 12 Pro, build 523 fired
through both side views using touch, fired while accelerating at 4.25 m/s,
reloaded from reserve, and returned to foot through the regular vehicle exit.
Online local firing, local passenger
input, vehicle window interaction and direct retail comparisons remain open.

[Rockstar vehicle control reference](https://media.rockstargames.com/rockstargames-newsite/img/manuals/en_us/GTA_SA_PS3_MANUAL_ENG.pdf#page=5)

Offline firearm hits now update parked cars and live road traffic. A wheel
hit punctures that tyre, and a hull hit reduces vehicle health. Each struck
tyre in a shotgun blast is tracked separately. The shot uses the rendered
vehicle geometry, with nearby static walls and unresolved traffic still
blocking fire. A hit on moving traffic transfers the current road vehicle
to the physics solver with its speed and route. Host tests verified the
damaged state at boarding, the original ignition owner through the fire
timer, and single-body ownership after an accepted road transfer.
On iPhone 12 Pro, build 525 reduced a parked stock Infernus from 1,000 to
875 health with normal touch gunfire. The same vehicle retained 875 health
after boarding. Live server damage continues through the server.

[Vehicle bullet impact reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Weapon.cpp)

Offline gunfire can also hit the seated driver of resident road traffic. The
posed body and vehicle mesh are evaluated together, with opaque metal
shielding the driver. Chassis, tyre and driver damage remain separate for
mixed pellet hits. Incapacitated drivers lose driving control while their
physical cars retain momentum. Wounded civilians can brake, use a clear
seat-side exit and flee with their remaining health. A hit on a seated officer
reports the offence through the offline wanted system. Host checks covered
opaque and transparent surfaces, current actor identity, the Rapier handoff
and health carried into the pedestrian simulation.
On iPhone 12 Pro, a normal scoped shot in build 527 hit a seated civilian
through the windshield after an earlier chassis hit. The same vehicle kept
its 852 chassis health while the driver went from 100 health to zero. This
phone run exercised a stopped road vehicle. The moving handoff and a wounded
driver's retreat have host coverage. Direct retail timing and an on-device
moving-driver hit remain open.

A subsequent physical build-425 control trial reproduced crouching surviving a
Sprint request. The original PlayerControlDucked task clears duck on that input,
even when another restriction prevents sprinting. The fixed foot simulation now
resolves that transition before locomotion and animation. Build 426 passed the
normal iPhone offline crouch/Sprint, held-Sprint re-entry and released-Sprint
controls with the existing original installation and asset server unavailable.
The update preserved 542 resource/save entries and four preference hashes.
Focused original-resource tests cover released, pressed
and held Sprint at 15/30/50/60/120 Hz with ordinary and heavy weapons, while
preserving the browser movement profile. Original run-state entry thresholds remain unverified
because the referenced SetRealMoveAnim implementation still calls the original
PC executable; no guessed threshold is labeled as original behavior.

The next gravity audit reproduced 18 m/s² on an actual native Rapier body after
selecting original offline mode, while the foot and vehicle solvers used the
original 20 m/s² profile. The world now selects the original default with the
installed gameplay mode. Hosted browser mode retains its prior default; explicit
server gravity, including zero and negative values, remains authoritative across
mode changes and resets. Parked impact compensation reads that same world force.
The original [PC gravity reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Entity/Physical.cpp#L823)
uses 0.008 in the original velocity/time units. Focused Rapier mode, override and
momentum-preservation tests pass, along with both SDK builds and both GitHub jobs
for checkpoint 427. On iPhone 12 Pro, normal offline play rendered the original
world and character, reported the selected 20 m/s² profile, and passed the
crouch/Sprint transitions using the existing installation. The same-identity
update preserved 542 resource/save entries and four preference hashes. Actual
body acceleration was measured in the host Rapier gate; a phone body-drop
measurement and matched retail timing remain unverified.

Build 409 on iPhone 12 Pro passes added-siren Infernus, standard police-car
and police-motorcycle signal tests on both owned open.mp protocol profiles.
Normal touch input, repeated server OFF, wail/yelp PCM cursor advancement,
engine-off electrical signals and active-siren exit/re-entry were exercised.
Driver release now republishes its final cached state to the boarding owner.
The observer was a real headless native client. The last DL motorcycle case
was retried alone after Apple's final screenshot request timed out. Siren
coronas, acoustic recording and matched PC gesture timing remain unverified.

The expanded ISO audio converter reads a verified, locally supplied PC
executable's data-only table without executing or modifying it. The actual
disc's four selected files produced 212 metadata records, 146 road profiles
and 265 PCM samples, preserving all 156 earlier samples. The native loader
receives original banks, pitch, volume and horn settings. On iPhone 12 Pro,
build 410 selected the actual ISO through Files and generated the same
9,077,298-byte pack as the verified native reference. Existing scenery was
reused. Normal offline play and a cold reopen rendered the original world
with 265 vehicle/effect and 43 footstep samples, without reselecting the ISO
or using the Mac asset server. On the owned 0.3.7 room, the original Landstalker
rendered with a seated driver; its original engine PCM cursor advanced while
idling, driving 7.745 m, braking and switching off through normal controls.
The separate observer was headless. Fresh imports and the existing sound-update
action use this path; unknown executable layouts retain the earlier limited
sounds with an explanation. Other models' physical playback, acoustic capture,
the complete original mix and matched retail timings remain open. No original
table or audio is published.

The subsequent type audit found that VSFB registration omitted PC motorcycle
type 1, including a previously supported Sanchez. VSFC conversion corrects that
selection and includes 156 car/motorcycle profiles and 284 samples. The older
265-sample pack remains readable; its preserved Sanchez is registered again.
202 original-data checks cover every previous vehicle registration, all new
loader rows and an upgrade preserving every old PCM sample. On iPhone 12 Pro,
build 411 selected the actual on-phone ISO through Files and generated the same
9,944,456-byte VSFC payload as the native reference. Normal offline play and a
real process termination/relaunch loaded all 327 vehicle/effect/footstep samples,
without an asset server or another ISO selection. The in-place update preserved
542 original/save file metadata entries and four preference hashes. In the owned
0.3.7 room, the original Sanchez passed normal touch boarding, driving, braking,
engine-off and exit with advancing original PCM cursors and a running native
audio graph. The interrupted PCJ-600 case was completed on build 414, both as a
direct join and after the original Sanchez-to-PCJ replacement reused the same
server vehicle ID. Both original motorcycles completed normal driving, braking,
engine-off and exit with their correct PCM routes. The separate observer was
headless; no acoustic or matched retail audio acceptance is claimed.

The next local-audio candidate reads the original train type and player/dummy
banks from the same verified data table. VSFD adds six brake, engine and track
samples for the six train models; VSFB and VSFC remain readable. The actual
ISO-derived input test preserves every VSFC sample and produces a 10,117,728-byte
pack with 290 samples. The native installed loader admits only complete train
routes. Moving carriages retain track noise without an independent locomotive
engine or driver brake loop. The literal remote consumer passes locomotive,
carriage and engine-off controls. These are host conversion and consumer checks;
locomotive playback, carriage-consist presentation and matched retail mixing remain
open. Build 412 on iPhone 12 Pro has now selected the original ISO through Files,
generated that exact VSFD pack, loaded all 333 vehicle/effect/footstep samples in
normal offline Metal play, and retained them after an actual process
termination/relaunch without selecting the ISO again. The existing world was
reused. Build 413 exposes the train engine's existing PCM cursor and retains
the actual legacy transport failure through reconnect attempts. On iPhone
12 Pro, the original Freight now passes ordinary touch boarding, original
engine PCM advancement, driving, braking/reverse, engine-off and exit on the
owned 0.3.7 and 0.3.DL rooms. The observer remains headless. The initial pedestrian
fixture was below the original station platform. A separate train-height
workaround made entry available, but did not establish that the server's lower
train spawn was invalid. The subsequent rail-placement audit below addresses
that native discrepancy. Acoustic capture, retail mixing and consist
presentation remain separate gates.

That rendered drive exposed a missing outbound train-speed field: the server
received changing positions but only zero train speeds. The adapter now
converts signed native metres per second to the original normalized train
speed. A focused actual NMP/adapter/UDP test reads forward, reverse, stationary
and higher-speed values back from the owned open.mp server on both 0.3.7 and
0.3.DL. Its 22 checks also preserve the shared Hydra thrust/landing-gear union
and keep that union clear for road vehicles. Build 414 on iPhone 12 Pro also
completed the original Freight touch sequence on 0.3.DL while the actual server
recorded nonzero forward and reverse train speeds. Its in-place update retained
542 original/save file metadata entries and four preference hashes. These tests
do not establish retail train handling or complete consist synchronization.

One physical DL run exposed blocking disk writes in the private packet-capture
relay: five-second keepalives reached it with tens of seconds of additional
delay. A bounded asynchronous trace writer keeps disk I/O off the forwarding
path. The unchanged 413 client then completed the same sequence, with all twelve
observed keepalives acknowledged on their first attempt and no dropped capture
records. The client retry limits were not changed to mask that test delay.
Bank roles and front-carriage policy were checked against the supplementary
[source-level audio reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Audio/Entities/AEVehicleAudioEntity.cpp).

The subsequent aircraft audit found two different rotation clocks in the force
owner. Local propeller audio incorrectly followed the fast auxiliary engine
scalar rather than the physical blade speed. The consumer now uses the blade
clock and its 0.34 normalization for propellers, retains the helicopter/jet
engine clocks, and keeps propeller/RC/hover sound through physical coast-down.
The existing PCM pack is reused. An actual Rapier, snapshot and complete local
consumer test passes 46 checks with the original Dodo handling/geometry plus
authored family controls. Its earlier consumer fails the propeller-gain control.
Build 415 on iPhone 12 Pro has now boarded the original Dodo, observed its
advancing original PCM cursor at idle, switched its engine off, retained and
faded its engine sample through blade coast, reached silence at rest, and
exited through normal touch input. The existing offline world and 333-sample
pack were reused; 542 original/save file metadata entries and four preference
hashes survived the update. The observer remains headless. This does not
verify flight handling, acoustic output or matched retail sound. The same
source-level reference describes the original propeller-speed normalization.

New legacy train streams now use the installed original track and collision
dimensions before becoming parked models and contact bodies. This follows the
ordinary stopped, non-derailed rail-pose reconstruction described by the
[PC train reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Entity/Vehicle/Train.cpp).
Driver observations revoke that initial-placement marker; browser rows retain
their supplied pose. Track and carriage pages can arrive later without
fabricating dimensions. An opaque rail-distance handoff also prevents a
parked train's curved chord from being reprojected when boarding or reboarding.
It is accepted only with the same track object and exact vehicle/consist
geometry. Original train resources pass 407 native placement, contact,
first-tick, moving-handoff and authority checks, including the low Freight
spawn and all six rolling-stock models. Related parked phase, health and
condition gates pass; 10,800 cached browser train frames remain unchanged.
634 client lifecycle checks include truncated remote-driver rejection and
same-ID restreaming; 36 actual owned-server checks cover local driver release,
initial-placement markers and train speeds on 0.3.7 and 0.3.DL. Build 416 on
iPhone 12 Pro has now passed ordinary boarding, drive, braking/reverse, engine
off, exit and re-entry at the original 13.55 low spawn on both profiles. The
actual host received both signed train-speed directions. All 542 original/save
metadata entries and four preference hashes survived the in-place update.
The observer was headless. These results do not
establish retail train creation timing, derailment, unattended coasting, speed
retention on re-entry, schedules or complete consist synchronization.

Server vehicle relocation and heading commands now reach the actual native
body and cached driver pose. Relocation clears old velocity and suspension
contacts without replacing the non-train engine, damage or flight state;
heading rotates around the model root, clears bank and preserves momentum.
Bounds and session-generation checks precede mutation. The original Infernus,
Dodo, PCJ-600 and Sanchez are covered by the focused native physics witness.
Rail-bound train yaw remains constrained by its installed track.

An actual owned-server test exposed a previously hidden quaternion convention
error: a requested 90-degree vehicle angle returned as 270 after driver sync.
GTA's stored quaternion is the inverse physical rotation, as documented by the
[open.mp SDK](https://github.com/openmultiplayer/open.mp-sdk/blob/master/include/gtaquat.hpp).
Player, car and trailer boundaries now follow that convention, including the
rotated DFF offset. Both 0.3.7 and 0.3.DL host readbacks pass vehicle 90/180 and
player 90/270 controls through the actual native client and adapter. The live
renderer getter is checked against real tilted Rapier bodies. Build 417 on
iPhone 12 Pro has now joined both profiles using the installed original world,
boarded the original Infernus, driven under normal touch input, accepted server
relocation and west/east turns, driven west at the server's 90-degree heading,
and exited normally. Both actual hosts retained the corresponding angles through
driver sync. The update preserved 542 original/save metadata entries and four
preference hashes; no asset server or ISO reimport was used. The observer remains
headless; two rendered clients and matched retail acceptance remain pending.
Parked native cars honor yaw commands beyond the documented
legacy unoccupied-car limitation. Exact retail teleport timing, aircraft/boat
side effects and full trailer/consist behavior remain unverified.

Driver-only linear and angular velocity commands now update the live native
body in world axes, converting GTA's 50 Hz units once. Each operation retains
the other velocity, pose, engine and damage owner. Commands received while the
vehicle geometry loads are retained for that occupied identity and cleared on
exit, replacement, teleport or connection reset. Passenger controls do not take
driver motion ownership. Focused native tests include the original Infernus,
Dodo, PCJ-600, Sanchez, Dinghy and Marquis; all use unchanged verified local files.
Both owned server profiles pass strict delivery and linear velocity readback;
angular body application is covered separately by the native physics witness.
The explicit camera track stays intact. Both SDKs pass. Build 418 on iPhone
12 Pro has now passed both protocol profiles with normal touch boarding/exit,
server-directed east/up motion and positive world-yaw rotation, followed by a
stop command. Actual driver sync retained those effects while the engine stayed
off. The unchanged original installation and 333-sample pack were reused;
542 original/save metadata entries and four preference hashes survived the
in-place update. The observer remains headless. Physical delayed-geometry,
boat/aircraft impulses, two rendered clients and matched retail checks remain
open. Rail-constrained velocity and original retail
impulse timing remain unsupported or unverified; this is not complete train or
vehicle parity.

Original fighting-style resources now have separate secondary-attack profiles;
ordinary punches keep the unarmed profile. Same-weapon variant changes rearm the
animation owner, while buffered previews and server style changes cannot replace
an accepted strike's clip, marker or damage definition. Primary edges take
priority over simultaneous secondary input. Touch melee targeting exposes the
existing context button; keyboard/controller secondary bindings use the same
request. Legacy aim/secondary keys and server RPC89 style updates reach the
local owner and streamed remote snapshots, with strict payload validation and
connection resets. Remote key-driven tasks remain visual and do not invent
server damage events. The RPC layout and supported styles follow the
[open.mp implementation](https://github.com/openmultiplayer/open.mp/blob/master/Shared/NetCode/core.hpp).

The original PC association table confirms all six selected groups and aliases.
Four additional original IFP blocks fit the existing animation budget, and the
incremental gameplay-file upgrade retains earlier installations. The secondary
combo joins are guided by original data and reconstructed fighting-task headers;
protected retail task code and direct retail execution remain unavailable.
212 original-resource local/remote task checks cover clip selection, one local
marker, remote marker suppression and same-weapon transitions at 15/30/60/120 Hz.
712 client/adapter lifecycle checks include both legacy profiles. Authored input,
control and remote-clock regressions also pass. Build 419 on iPhone 12 Pro has now selected the existing original ISO through
Files, upgraded the shared gameplay animations, and cold-reopened the original
offline world without another selection or asset server. Readback verifies
181,817,856 other resource bytes plus every original avatar model/texture field
were retained; only the animation payload/revision and previously missing female
activity declarations changed. The actual on-phone CLP passes the same 212 task
checks. Both owned protocol profiles pass normal touch target/secondary/primary
inputs for all six server-selected styles with live own/remote GPU actor counters.
The observer remains headless. Restoring unchanged private browser cache files
also enabled all 5,040 input/R6 replay frames and 31,275 checks. Still captures
show the original actor but do not establish frame-accurate attack presentation.
Exact task dispatch, fighting-style acquisition, root-motion extraction, damage
policy, two rendered clients and matched retail timings remain open. This is
partial fighting compatibility, not verified retail fighting parity.

A subsequent actual browser-profile comparison found the missing ordinary guard
fallback for the seven-slot kick/elbow groups. Native secondary selection now
retains that admitted unarmed idle/block pair and its timing without inventing
new group associations. Original on-phone resources pass 541 local/remote, archived guard-profile and
connection-identity checks. A changed legacy player identity also retires the previous fighting task and buffered hit while repeated identity notifications preserve a current strike. A test-only world diagnostic exposes the accepted
variant and sampled clip, so the next physical gate can distinguish task
acceptance from successful key delivery. Physical verification of this follow-up
is pending; the 419 phone results above do not establish it.
Build 420 confirmed accepted variants 5/6/7 and ordinary-primary resets on the
phone before a guard assertion exposed a stale clip-name report. The displayed
block pose was present; the legacy label could be overwritten between fixed
updates. The follow-up diagnostic reads the same cached pose as Metal. Original
resource checks now cover that cached guard pose and display-only reads. The
remaining physical style/guard acceptance subsequently passed on build 421.
Both owned 0.3.7 and 0.3.DL rooms verified all six accepted secondary profiles,
ordinary-primary restoration, and the actual cached original block pose for
kick/elbow styles through normal iPhone touch input. The world and 333-sample
pack were reused without an asset server or ISO import. The in-place update
preserved 542 original/save metadata entries and four preference hashes. The
other client was headless; exact retail combat timing and two rendered clients
remain unverified.

The next fighter-control correction adds the PC reference's per-axis approach
of .07 per 50 Hz tick to original-resource guarded movement. It has a separate
state owner from whole-body gun aiming and resets when guard ends or foot
placement resets. The archived browser direction path retains its existing
behavior. Analytic 15–240 Hz checks cover acceleration, reversal, partial input,
release and task ownership; original guard-clip root travel is checked separately.
This establishes a source-guided movement correction, not complete retail fighter
targeting, task transitions or root-motion parity. The supplementary fixed
[PC fighter reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimplePlayerOnFoot.cpp)
supplies the axis rate. Build 422 subsequently passed normal touch guarded
movement, direction reversal and release on iPhone 12 Pro against both owned
protocol profiles. The server observed both targeted movement directions and
the native actor stopped after release. Both SDKs passed; the same 542 original/
save metadata entries and four preference hashes were preserved. No ISO import
or asset server was used. Exact movement timing against retail remains open.

The following weapon audit found that original melee weapon flags were being
discarded. They now reach animation/gameplay admission, including the original
chainsaw's heavy flag. Heavy weapons cannot start a classic ground jump; crouch
stand-up and existing climb, swim and flight controls keep their own behavior.
Heavy secondary input retains the ordinary strike, as specified by the
[PC foot-task reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimplePlayerOnFoot.cpp).
The original firearm crouch flag also reaches the runtime. A known unsupported
firearm, including the minigun, cannot enter crouch and retires an existing
crouch after weapon replacement. The
[weapon flag reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/WeaponInfo.h)
and [duck eligibility reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Tasks/TaskTypes/TaskSimpleDuck.cpp)
establish those rules. The player movement-state restriction on entering crouch
and exact retail task transitions remain separate gaps. Original resource and
literal renderer jump/crouch/secondary checks pass; hardware acceptance is pending.



Parked vehicle impact classification now separates free-flight applied forces
from subsequent rigid-body contacts. Previously, an original Dodo definition
lost 129 health at 90 m/s in an empty Rapier world, with zero solver velocity
change. Across 21 original-model cases the revised owner preserves health and
the exact previous final speeds. Authored wall controls retain real collision
damage and prevent a second condition drain from replaying an impact; existing
phase, health, door and tyre ownership checks pass. Suspension and water contacts
retain the previous force-inclusive policy. Their damage calibration, physical
flight acceptance and matched retail comparisons remain open. The [PC physical
reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Entity/Physical.cpp)
keeps applied move forces distinct from recorded contact damage.

Server engine authority now reaches driven car, motorcycle, boat, aircraft,
train and powered working-part controls. Power cuts retain the existing brake,
steering, momentum and gravity owners. Manual engine/lights mode defaults new
streams to off. Motor audio is filtered separately from tyre, track, brake,
horn and siren layers. 769 authored force/audio checks pass at 15–120 Hz; unchanged
cached browser replays pass 8,160 car frames, 8,280 bike frames, 8,040 aircraft
contexts, 6,960 buoyancy contexts and 10,800 train frames. The unpowered train
resolves its signed service brake before suppressing drive, including its slow
stop threshold; its ordinary powered browser profile stays unchanged. On iPhone
12 Pro build 407, both 0.3.7 and 0.3.DL profiles on the owned open.mp server
passed normal touch boarding, stationary engine-off throttle, powered driving,
moving power cut, coasting, braking, restart and exit with the installed original
Infernus. One actual headless native observer received these transitions; its
stopped horizontal position matched the phone within 4 mm. Other vehicle
families on hardware, grounded bicycle policy, helicopter autorotation, a second
rendered power-toggle client and matched retail timings remain open.

That test exposed a transport backlog rather than an engine-force failure:
local physics had applied engine-off while the remote position lagged roughly
37 m. Socket reads now run through a bounded worker independently of sends and
retry timers, with exclusive ownership returned before graceful disconnect.
A quiet loopback burst of 32 sequential frames fell from 758 ms to 0.3 ms.
The bridge/transport race tests, Apple archive links and both full app SDK builds
pass. This host burst is a scheduling regression, not an internet latency claim.

The PC 1.0 US retail release is the behavior reference. Test the standalone
Files import, persistent resources and offline gameplay before major multiplayer
expansion. Essential movement, combat, vehicle behavior and standard character
compatibility take priority over optional CJ activities. Design personal-mod
and server-resource layers alongside the existing pipeline; keep the verified
ISO base immutable. A verified result applies to the named scenario and platform.

| Area | Current status | Remaining acceptance |
| --- | --- | --- |
| Jumping from low obstacles | At the original Las Venturas spawn, 26 of 75 launches stalled against a low collider. All 75 took off after the collision fix. At 30, 60 and 120 Hz the motor cleared the edge, landed, and reproduced the peak and final position within 2 cm. On standalone SA-MP 0.3.7 and 0.3.DL, a second native network client observed touch-initiated jumps of 0.97 m and 0.95 m, the jump and fall animation IDs, and a landing on pavement 4.55 m below the ledge. | Compare the same approaches against the running PC game and inspect both players' rendered poses on separate devices. |
| Files import and offline reopen | On iPhone 12 Pro, build 390 accepted the original PC ISO through Files in a fresh slot, wrote 53 world files and verified 1,672 sectors. PLAY started offline Metal gameplay with 780 models, 1,163 placements and 135 collision bodies. CJ walked 5.96 m. A cold launch restored him within 0.27 m of his saved position, rendered 776 models and allowed a further 6.35 m touch walk. The Mac asset service was offline throughout. | Build 393 completed a fresh import after the earlier source-change alert. In a second isolated install the app was terminated just after sealing its first 32 sectors. Game → Play Offline resumed without reselecting the ISO. The 379,662,850-byte pack retained its full checksum and timestamps. All 53 packs and 1,672 sectors finished, and CJ rendered grounded through two advancing Metal frames. Other failure points and Files providers need separate coverage. |
| World models, surfaces and streaming | Tested with original exterior archives, streamed sectors, marked interior doors and separate local receipts. | Compare missing or approximate materials, fades, shadows, scheduling and room coverage with a working retail runtime. |
| Movement, camera and animation | Offline landings sample sprint at ground contact. In tests with installed animation tracks, a 3 m moving jump, 10 m fall and 15 m hard fall selected distinct landings. The hard fall blended into the skid and requested the collapse sound once. | Holding only a direction underwater used to propel the offline player 4.68–4.73 m in three seconds. The original glide clip has no forward root motion. Offline play now selects glide until the player activates the swim stroke. Host tests exercised glide, stroke and release at 15, 30, 60 and 120 Hz. The offline dive now uses the installed clip duration (1.067 s on PC 1.0 US). Air consumption follows the playing stroke’s weight and speed through its fade. Build 395 showed the original breaststroke after leaving a Dinghy. On iPhone 12 Pro build 396, direction alone produced the original underwater glide and zero horizontal travel in 1.54 s. Direction plus swim sprint played the original stroke and moved CJ 3.85 m in 1.23 s. In the offline surface controller, releasing a touch or gamepad stick now eases from breaststroke to tread. At 50 Hz, tread starts after 0.20 s and the input reaches zero after 0.40 s. Host checks cover 30, 50, 60 and 120 Hz. Matched retail measurements, lung capacity and drowning damage remain open. [PC swimming task](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Tasks/TaskTypes/TaskSimpleSwim.cpp#L175-L186) |
| Gameplay radar and city map | The gameplay radar follows the camera, including actor, vehicle and waypoint bearings. A 90° turn reproduced all 21,036 checked original map pixels in offscreen UIKit. On-foot and vehicle rear glances retain the forward radar reference. The full map stays north-up for panning and waypoint selection. [PC radar behavior](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Radar.cpp) | On iPhone build 392 the radar rotated 140.0° during a 140.3° camera orbit while CJ stood still. For a fresh configuration, vehicle speed now expands the radar width from 360 m at 15 m/s to 700 m at 45 m/s. Custom on-foot widths scale proportionally. Verify the driving and fixed-wing range curves in a matched retail run. |
| Jetpack and parachute | On iPhone 12 Pro, CJ rose 18.16 m and landed at the takeoff point. After touchdown, a 144.36° camera orbit left his heading unchanged in eight samples. The Rapier tests exercised lethal freefall, a late canopy opening and a safe early opening at 30, 60 and 120 Hz. The owned open.mp server received collision reason 54 once for each legacy profile, preserved armour and respawned both players. | Compare retail flight and landing frame by frame. The USB samples spanned 48 simulation steps at ground contact. |
| Vehicle controls and interactions | The original Infernus passed the dual-pedal burnout test at 30, 60 and 120 Hz. A Grove Street random-car generator selected the original Perennial or Greenwood and retained its paint on refresh. With no suitable model loaded, the stream requested an eligible original vehicle page and placed the Bravura once its chassis, textures and seats were ready. On iPhone build 391, CJ boarded the Perennial on one launch and drove a Greenwood 18.25 m on another. A separate cold run started in the Johnson house and ended in the parked Infernus after a 34 m walk. | Compare braking, traction and wheel motion with retail. |
| Boat and aircraft cameras | The installed game previously fell back to a fixed exterior camera in cockpit and bumper views. The native camera now uses the original model’s seat or bounds and follows body pitch and roll. Tests cover 10 original boats, six planes and four helicopters, including the passenger seat and the boat cockpit height correction. [PC camera behavior](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Cam.cpp#L642-L768) | The three exterior views now follow ten original planes and helicopters. Across 13,500 moving frames their tested eye and target positions matched the hosted camera calibration. On iPhone 12 Pro build 392 the Dodo showed its dashboard from the pilot seat and its nose view cleared the dashboard. Near, middle and far now work for ten original boats. With those boats and six original cars and bikes, 21,600 host frames followed PC 1.0 US calibration read from the owner’s executable. Motion was scripted in that host comparison. On iPhone build 395 the original Dinghy showed distinct near, middle and far views at the same dock, plus eye and bumper views. The cinematic view uses multiplayer fly-by placement. Compare on-water motion and cinematic direction with live retail gameplay. |
| Stock vehicle component damage | Streamed vehicles and server damage/repair updates feed the existing native panel, door, lamp and tyre state. The active driver also receives server health and appearance observations. Native component changes are reported through the standard damage RPC with unchanged mask details preserved. Two native clients on the private open.mp server verified server and driver damage/repair on both protocol profiles for trucks and tow trucks. | On iPhone 12 Pro build 402, the original Infernus visibly changed its panels and doors and returned to the repaired appearance on both open.mp protocol profiles. These runs used one rendered phone and two native transport peers. Active-driver damage physics and a matched retail comparison remain open. The legacy protocol combines rear-lamp damage and tyre states, and the native component representation does not distinguish every stock panel state. Preserve those distinctions whenever the corresponding native part is unchanged. |
| Stock server vehicle controls | RPC24 now validates all 16 signed parameter bytes before applying an update. Lights, locks and the six original door/bonnet/boot controls reach the native vehicle owner. Focused decoder and literal-renderer tests cover partial packets, invalid states, stream reuse, all three drawing owners and hinge bounds. Both profiles on the owned open.mp server delivered parameter changes and rejected player entry while locked, then allowed it after unlocking. | Both SDKs passed. On iPhone 12 Pro build403, both protocol profiles displayed the original Infernus door/bonnet changes, rejected a locked touch entry, then admitted normal passenger boarding and exit after unlocking. Server logs independently recorded passenger state and return to foot. Engine, alarm, objective, siren override and window actuation are not complete; retaining their protocol state does not establish those behaviors. Matched stock-client behavior for unspecified states and door dynamics remains open. |
| Stock vehicle roof riders | Both native protocol profiles relayed roof attachment, a translated and tilted vehicle, and release into the jump animation through the private open.mp room. The original pedestrian stayed planted on the original truck roof in the native Simulator captures while the truck moved sideways. A native regression separates the visible car from its predicted collision body and verifies that the remote rider follows the visible car. Independent sessions rotate a vehicle-local offset with the car, while legacy sessions add their world-axis offset to its visible origin. Stationary carried players keep their idle pose. Vehicle removal clears the attachment before an ID can be reused. | Physical iPhone and original PC comparisons remain open. Relative movement direction while walking on a turning vehicle requires further work. |
| Independent vehicle roof animation | Build 537 on iPhone 12 Pro showed a test rider stay on an Infernus as a browser driver turned it 57 degrees. The native animation now uses changes in the rider's vehicle-local position to control strafe and sprint pace. The host test covers a stationary rider, strafing on a turning car, duplicate updates and detaching. | Verify player-initiated rooftop movement and the revised poses on the device. |
| Moving server platforms | On iPhone 12 Pro, an original ramp installed from the PC ISO rendered a remote rider through motion and release on the owned open.mp server with SA-MP 0.3.7 and 0.3.DL. The local iPhone player rode the ramp on 0.3.7 and cleared the attachment when jumping. Native physics regression covers the correct object ID across multi-body collision and removes the old attachment when the server reuses the ID. | Compare the local launch and landing animations with retail gameplay and verify more stock objects in a rendered match. |
| Stock multiplayer driving | Two native peers in the private open.mp room exercised reverse motion, steering and horn release on both 0.3.7 and 0.3.DL, with an articulated truck and a tow truck. Driver sync supplies the steering command. The native renderer estimates the wheel and rider angle from elapsed time and the installed model’s steering lock. A police car on both profiles relayed siren alone, siren with horn, horn alone, and release. Decoder tests also cover signed motion on a slope, sideways sliding, and leaving the driver seat. | Reciprocal in-game wheel and rider appearance on two rendered clients and a matched PC retail comparison remain open. |
| Mixed-version multiplayer seats | On an owned open.mp LAN server, the physical 0.3.7 driver and the 0.3.DL Simulator passenger each rendered the other's original character in the correct seat. A touch accelerator input moved both clients' car 38.415 m to the same final position. Both players exited through the vehicle control. | Repeat for other models, network conditions and server-specific content. |
| Independent multiplayer vehicle exit | On the independent server an iPhone passenger rode 37.14 m with a browser driver and both exited on foot. Both screens showed the original driver and passenger. The host now retains the final parked position, orientation and vehicle condition if the driver disconnects before its first on-foot frame. The seat and vehicle-presence suites passed 197 checks. | In the reverse trip the iPhone driver travelled 30.75 m with the browser guest in the front passenger seat. Both screens showed the distinct occupants and normal exits. The Infernus remained parked. Delayed ground placement and disconnect between exit and the first on-foot update still need a two-screen run. |
| Original browser world on iPhone | Build 387 joined play.samp.directory through its official Guest flow using installed original resources. A touch-stick gesture displaced the grounded player 4.529 m while the native client remained admitted. | Verify the same movement from a browser peer and exercise live vehicle, combat and mission transitions. |
| Ambient population, police and wanted levels | Offline traffic uses the installed vehicle collision shapes. In a physics test, an original Infernus traveling at 17 m/s pushed a stationary pedestrian clear at 15, 30, 60 and 120 Hz. Original Infernus hull tests at 15, 60 and 120 Hz found that an airborne jetpack user continued moving into the vehicle after contact. Forwarding the moving contact to the flight controller reduced the residual closing speed to 0.06–0.11 m/s. | Visible, living offline walkers have Rapier contact bodies near the player while on foot. Native tests confirm that movement stops at the body and resumes when the body is removed. The offline player vehicle checks its installed hull against pedestrian capsules at the fixed physics step. A contact uses the measured closing speed and selects the original front or back knockdown and matching recovery pose. Local tests cover separation, damage, death and recovery. Retail impact speeds, physical displacement and on-device driving still require comparison. Offline pedestrians who witness a nearby melee strike flee after the hit. Regression cases cover missed strikes, distance and intervening cover. Accepted melee in the independent multiplayer server uses the same witness conditions. Two loopback WebSocket clients received the resulting panic flag. Nearby offline pedestrians respond to a fired gun, turn onto installed routes away from the shot, and use their installed running clips. Parked and moving vehicle bodies can block the foot route. Native population tests cover hearing range, turning, blocked paths, expiry and recovery at 15, 30, 60 and 120 Hz. Injury reactions, pursuits and arrests still need retail comparison. |
| Legacy multiplayer inventory and skills | Each Simulator profile passed the nine-stage sequence on owned open.mp with a separate network peer. Eleven touch-fired pistol shots reduced the HUD and server totals from 51 to 40. Independent local and peer skill changes selected one or two pistols per character while preserving the six loaded and 34 reserve rounds. Both runs also equipped the knife. | Verify the same skill sequence on iPhone and compare retail weapon behavior. |
| Combat and damage | Partial. Installed original firearm and discrete melee resources, local marker delivery and saved inventory have scoped tests. Explicit offline swaps preserve carried shotgun, SMG and rifle ammunition within the same slot. The native inventory regression checks the new clip, reserve and save reload. [PC weapon-slot reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Entity/Ped/Ped.cpp#L2376-L2413) Driving collisions, fall damage and recovery also have individual checks. | Verify retail weapon behavior, targeting, reactions, injury and death using matched situations; expand natural pickup coverage, chainsaw contact and special attacks. |
| World pickups and vitals | Original weapon pickups and one original exterior armour pickup have normal Simulator acquisition/pause/cold tests; ordinary airborne armour collection also passes. Original health/armour models and bounded symbolic declarations are installed locally. | Finish original health placement sources, interior ownership, type-specific vehicle/swim rules, broader native pickup-audio acceptance and variable vitals maxima; compare retail behavior. |
| Interiors and interactions | On iPhone 12 Pro, builds 387 and 388 restored CJ inside his house. Using the door returned him to the exterior. Original collision rejected a starter car at the porch and admitted it on nearby pavement in the host test. | The build 391 house-to-Infernus route is covered above. Shared interior interactions and progression remain open. |
| Optional single-player: CJ activities | Purchases, exercise activities, body transformations and other optional services remain partial or missing. Existing resources are retained. | These are not blockers for essential gameplay or crossplay. |
| Essential: standard multiplayer characters | The installed multiplayer NPC controller reads crossing and waiting variants from original model and voice metadata. With the original animation clips, the jogger and roller skater selected the 4-second crossing and separate waiting pose. Existing installations can refresh this metadata from the matching ISO without converting the models again. | The Game Files upgrade added six original sitting clips to an older world. The native NPC controller played entry, loop and exit for two skins. Verify those blends on a rendered client and extend coverage to other activities, proportions, combat, seats and collision. |
| Native modifications and server resources | The native ZIP Mod Library applies static scenery models, compatible vehicle DFFs, scenery and vehicle textures, and named COL replacements in offline play. Selected server downloads use their own verified resource stores. | Extend replacement formats and implement per-server profiles. See the [mod compatibility matrix](MOD_COMPATIBILITY.md). |
| Clothing-store resources | Six original layouts and 17 paired exterior doors passed native conversion and cold-load checks. Complete Zip coverage includes 225 streamed placements. | Compare essential interior presentation; retain purchases and CJ outfit systems as optional work. |
| Audio, environment and presentation | Installed radio, HUD, original loading media, weather tables and native sound effects have individual checks. | Verify availability during a fresh offline run and compare source timing, mixes and day/night transitions against retail. |


Installed offline and classic SA-MP players sample run and sprint animation
weights at takeoff, retain fast horizontal momentum on static ground, and add
a moving support’s horizontal speed once. Both sample held sprint at landing
contact and glide underwater until swim sprint starts a stroke. Browser and
independent hosted destinations use their existing local controls. SA-MP
continues to supply position, gravity, spectator and control commands.

Host tests with locally installed animation tracks and Rapier covered 24
takeoffs, six landing contacts, 140 obstacle cases and 20 swim-wall cases.
In a one-second underwater test, direction alone moved the classic SA-MP
player 0 m and the hosted player 0.74 m. Activating swim sprint then moved
the classic player 2.15 m. These measurements cover the native host fixture.
The player body-stat multiplier and matched retail timings remain open.
[PC jump task](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Tasks/TaskTypes/TaskSimpleJump.cpp#L117-L154)

Original armour declarations use negative SCM model operands. The initializer
reader now resolves supported names through the bounded 24-byte used-object
table, preserving literal identities and excluding conditional declarations.
The source disc yielded 46 unconditional armour pickups alongside the retained
244 weapon records. Malformed table extents, names and indices have authored
rejections. Old pickup revision 1 remains readable; a matching-disc update adds
the new metadata and two original model/texture pairs while retaining all earlier
payload bytes. An unchanged repeat update keeps its receipt identity.

The normal Simulator Game Files update converted these original resources
inside the app with a private source-URL hook. Subsequent normal touch controls
collected a submitted original armour model, changed armour from 0 to 100, kept
health at 65, paused its countdown for 45 seconds and cold-reopened the vitals
and positive countdown without an ISO argument or Mac asset server. Position
and initial injury were assisted; armour ownership was not seeded. The native
receipt matched the host result. Both SDK products pass, with the regular app,
source resources and isolated prior save preserved.

Goodie collection and drawing are restricted to the exterior until original
interior pickup-area ownership is established. Current eligibility requires an
on-foot, living actor and a missing vital; full/dead controls, fractional injury,
pause/cold clocks and live-server separation have focused actual-owner tests.
Health uses the existing 100-point capacity and clears fractional injury;
armour preserves it. The original health/armour plans have resolved textures and
zero decoder diagnostics. INITIAL has no health declarations, so no health
positions are invented. Health world coverage, rendered swimming collection,
broader audio acceptance, stat-based maxima, current hardware and matched PC behavior
remain unverified or missing. The supplementary
[script object-name reference](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Scripts/TheScripts.cpp)
and [pickup effect reference](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Pickups.cpp)
help explain the source formats and refill behavior; they are not retail runtime
acceptance.

Offline pickup proximity uses the pedestrian origin, one unit above the native
feet. A living player can collect exterior pickups while jumping, swimming,
climbing or parachuting. Wearing a jetpack allows new weapons that support
one-arm aim and refills for weapons the player already carries. Ordinary
weapons and armour require the player to leave their vehicle. Pickup revival
uses the occupied vehicle's position while driving and requires both an
elapsed cooldown and more than ten units of separation. The retained PC weapon
table and literal pistol and shotgun pickups were tested at 15–120 Hz.
[Original pickup behavior reference](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Pickup.cpp)

In installed offline gameplay, open **Options → World & Accessibility → Enter
Cheat Code** and enter `ROCKETMAN` to equip the original jetpack. Hold **Rise**
to climb, **Descend** to lose height, or **Brake** to slow down. Releasing a
button ends its input. Stand still on the ground and use **Remove jetpack**
to drop it. Walking back to it within 120 active seconds equips it again.
Build 389 on iPhone 12 Pro equipped the installed original model, rose 14.87 m
with touch input, landed, dropped the pack and collected it again. The run
began with the camera facing about 90° away from CJ. His total turn across the
flight does not measure his turn on the touchdown frame. The subsequent
steering regression measures that frame separately. At 30, 60 and 120 Hz,
moving the camera at contact previously turned a stationary pilot by 8.59°.
The corrected frame preserved his heading at all three rates. Matching the
retail camera, targeting and shoulder controls remains open.
[Mobile menu demonstration](https://www.youtube.com/watch?v=29dSU_OHWu4) ·
[PC jetpack task](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Tasks/TaskTypes/TaskSimpleJetPack.cpp) ·
[Pickup timer reference](https://gtaundergroundmod.com/pages/ug-mp/documentation/pickup-types)

An original ISO provided eight hospital locations and headings. Offline
free roam opens every city. Recovery ranks eligible hospitals using
three-dimensional distance and the original map zones. For interior deaths,
it translates the player's position through the exterior door they used.
Older neighborhood installations can recover at their verified starting
location. Automatic recovery holds the death scene for three seconds, fades
to black over two seconds, then reveals the hospital over three seconds of
gameplay. The ordinary loading screen handles missing scenery. A matched
hardware trial is still needed for the animation, rendered fade and audio.
[Hospital selection](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Restart.cpp) ·
[Original death sequence](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/GameLogic.cpp#L635-L695) ·
[Camera fade](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Camera.cpp#L1463-L1510)

An idle gamepad leaves touch steering, pitch and nozzle controls available.
Keyboard throttle stays active when the player steers with a gamepad. A host
test reproduced eight input conflicts before the fix. Physical mixed-input
testing is still open. In offline free roam a worn jetpack also prevents fall
injury when the regular foot motor handles landing. Tests exercised 3, 10 and
30 metre drops at 15–120 Hz. The damage curve for an unequipped player still
needs matched retail measurements.
[Original fall eligibility](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Events/EventDamage.cpp#L151-L159)

Actual previous-owner probes fail the coordinate/jump and exact-expiry cases;
the correction passes at 15/30/60/120 Hz with the existing pause, cold-state,
vitals and other task controls. Normal Simulator jump and joystick input then
collected an original armour pickup while airborne, with a private observation
recorded at actual acceptance and an origin inside its volume. Armour was not
seeded; position, empty inventory and starting vitals were assisted. Original
world resources, the regular app and prior save were preserved, with no ISO,
Mac server, conversion or import. Both SDKs pass. Native weapon-jump coverage,
other movement modes, original line-of-sight/interior policy, hardware and retail
timing remain open. Ordinary weapon/health/armour vehicle exclusion must be
distinguished from other pickup types' vehicle rules.

The original held-resource family now includes the fifteen melee models and
textures. The owned-ISO update reopened the saved world and uploaded each model
to Metal. PC `weapon.dat` and `melee.dat` select combo markers, flags, fallback
attacks and matching original IFP clips. All fifteen held weapons plus fists
admit their original combo profiles. The chainsaw uses its original idle/walk/run
clips and repeats while held. Task cancellation requires a release or fresh press
before held attacks resume; the previous owner incorrectly restarted chainsaw
attacks after cancellation at 15/30/60/120 Hz. Authored controls and an actual
installed-animation replay cover that correction. Original continuous cutting
and contact behavior remain partial.

Normal Simulator HIT hold/release, walking, camera input, menu pause and cold
reopen passed with the installed original chainsaw and animation library, no
ISO argument and no Mac asset server. Ownership and starting position were
seeded; this is not natural pickup acceptance. The reviewed recording shows the
held model during attacks, with much of the blade obscured. Exact attachment,
grip, victim reactions, chainsaw audio, hardware and matched retail behavior
remain unverified. Both SDK products pass. The owned-data check now expects all
16 profiles; unchanged resources were reused rather than importing the ISO again.

Installed melee sound routing now retains weapon identity through the actual
controller's swing and accepted-hit callbacks. The sound-bank update adds the
25 missing swing/impact samples to the existing 121, preserving older receipt
decoding, same-disc upgrade checks and all previous PCM. Installed replacement
clears stale routes; missing samples remain silent and live routes stay separate.
Chainsaw motor/cutting audio is not substituted with a generic melee whoosh.

Authored conversion/upgrade and actual dispatch tests cover every melee ID,
misses, inactive tasks and resource replacement. The original 146-sample pack
matches authenticated reference WAV format/PCM and loop metadata; ancillary
C2PA metadata is authenticated separately from audio chunks. Native Game Files
converted the original ISO sound entries into an isolated supplement using a
private source-URL hook. Normal knife/brass switching selected distinct original
samples, and the bank and knife playback survived cold reopen without an ISO
argument or Mac server. The native payload matches the PC-source conversion;
the original world files, regular app and prior save were preserved. Inventory
and position were seeded. Both SDK products pass. These are playback-start and
resource checks, not retail listening, full surface-specific impact policy,
continuous chainsaw audio, normal Files selection or hardware acceptance.

The focused Game Files upgrade replaces the shared animation and held-resource
ranges while retaining world sectors and unrelated payload bytes. Existing
encoded held pairs remain unchanged. Older receipts without weapon metadata
remain readable and can recover matching original configuration from the owned
disc. Cancellation and malformed saved offsets have separate preservation tests.
Ammunition-free inventory now survives cold restoration, including slot zero.

Normal Simulator controls rendered the bat, delivered its HIT marker, selected
flowers, delivered their marker, restored the bat and retained it after closing
and reopening. This test used seeded inventory and no ISO URL or Mac asset
server. It does not establish natural pickup acquisition, every weapon's pose,
full attachment orientation, victim reactions, weapon-specific audio, physical
iPhone acceptance or matched retail combat. The initial observer used an
outdated chooser label; the corrected observer passed with the same app and
resources. The original ammo-free pickup form is integrated into installation metadata; the later knife trial below verifies one natural acquisition.

The original pickup initializer now admits unconditional, bounded ammo-free
melee declarations alongside the existing ammo-bearing form. The owner-supplied
disc yielded 244 records, including 108 melee records. Native Game Files updating
with a private source-URL hook reproduced the host receipt and retained the whole
188,958,557-byte body; the model/archive conversion was skipped. A repeated
update retained the current file identity. Authored control-flow, truncation,
count, coordinate and old-receipt checks passed.

The first ordinary-input acquisition trial used an invalid approximate start
under original building geometry and correctly fell back with saving paused.
Original collision probing located a clear north approach; saved-position bounds
were retained. The next normal touch trial acquired the original knife without
seeded knife ownership, rendered it and delivered its HIT marker. A follow-up
also switched the occupied slot-zero brass knuckles and knife through the normal
chooser, hid unavailable fists, and cold-reopened both saved melee items.
Brass ownership and the starting location were assisted. The Mac asset server
and ISO were unavailable to the app; original resources and the prior save were
preserved.

Offline pickup expiry and spin now share the admitted population clock. A
45-second menu hold retained the exact remaining countdown; cold reopen restored
positive time. Subsequent admitted play legitimately expired that final short
countdown. The original post-test harness incorrectly required positive time
again after expiry; the retained native frames and saved-clock delta verify the
expected zero. No second import or gameplay rerun was used for that accounting
correction. Authored actual-owner clock tests cover 15/30/60/120 Hz, loading,
pauses, active expiry/re-entry and live-world timing. Slot-zero tests cover the
chooser, cycling restrictions, pickup selection and cold inventory restoration.
Both SDK builds pass. These results do not verify complete attachment/grip,
attack pose, victim response, every pickup, original area semantics, retail
collection behavior or physical-device gameplay. The slow Simulator cold load
also needs investigation. Creation operands follow the
[Sanny Builder opcode reference](https://github.com/sannybuilder/library/blob/master/sa/sa.json);
no area IDs were guessed from height or nearby object commands.

Installed firearm receipts now restore embedded flash geometry and its original
textures alongside the unchanged weapon body. All 13 original firearm flash
models loaded from retained resources in Simulator; a normal offline M4 shot
rendered a visible original flash in the reviewed recording. No new ISO import,
Mac asset server, forced visibility or artificial lifetime was used. Authored
Metal checks discriminate additive blending from the old alpha path, and actual
readiness/clock statements preserve online timing while offline effects pause
with gameplay. The first UI attempt used the wrong button-label case; the
observer-only retry passed. Exact PC flash timing, every weapon's firing
presentation and physical-device verification remain open.

Original Zip exposed an occlusion defect: one material contains opaque walls
and translucent light cones, so classifying the whole part as blended removed
the walls' depth writes. Installed static scenery now writes fully opaque
coverage separately from fractional transparency. The preceding renderer fails
an authored near-wall/far-wall Metal test; the correction passes while retaining
translucency and cutouts. Original Zip and Binco host frames and a normal-menu
Simulator cold launch passed. The reviewed Zip capture retains 225 placements,
32 models and 185 bodies, with no Mac asset server. This verifies the specific
rendering correction, not complete retail material or gameplay parity.

Installed scenery also receives the active native weather's fog interval,
sky/flash colour and outdoor mask. The previous static shader omitted that
environment. Metal checks cover distance boundaries, partial strength, material
alpha and a disabled scene after an enabled one. Normal-menu cold launches
verified the original outdoor scene with active weather and Zip with indoor fog
disabled, preserving existing packs and the isolated save. The reviewed frames
and material regressions cover this integration; retail weather presentation
still needs a matched runtime comparison.

The original-ISO importer retains pedestrian population types alongside the
existing character catalogue. Game Files can add this metadata to an existing
current-format installation without converting its models again. An original-disc update
added 265 classifications to the 298-model catalogue while preserving the
entire body, turning rates, rooms and 53 world packs; cancellation and a retry
without the disc passed. Script-filled aliases remain unclassified rather than
inheriting a NULL slot's type. Random indoor admission requires a known type;
script aliases remain unclassified. Outdoor admission and separately owned actors are unchanged.

Random indoor eligibility follows the selected [community population reference](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Population.cpp).
Area activation immediately retires the prior area's random actors, including
when simulation is paused, and keeps actor IDs distinct. Authored context tests
cover 15/30/60/120 Hz. The normal Game Files update and cold native Zip launch
rendered permitted civilian types. The update launch used one assisted PLAY
click after the helper omitted its confirmation; the cold launch was automated.
Original staff, attractors, population density and complete NPC behavior remain
partial and need retail comparison.

Offline player physics and the renderer's water/effect clock now wait for PLAY
and hold behind modal menus. Authored controller/render timing checks cover
15/30/60/120 Hz, focus changes, bounded resume and multiplayer timing cases.
The normal original-character update, five-second confirmation and pause holds,
resume and cold offline Zip launch passed in Simulator, preserving existing
resources and save data. A test-only zero-clock-origin assumption was corrected;
the observed clock stayed unchanged during both holds.

Offline civilian idle sampling now shares the population gameplay clock; online
presentation keeps its monotonic clock. The preceding renderer fails the PLAY
hold regression. The corrected controller/renderer statements pass at
15/30/60/120 Hz. A normal-menu Simulator trial with retained original Zip
resources held the sampled original civilian bone palette unchanged through
a five-second pause, then resumed it. Input was automated without assistance,
and installed resources and save data were preserved. This checks pause
ownership, not complete pedestrian animation or retail behavioral parity.

Installed controllers also suspend automatic Metal drawing while resources load.
The existing gameplay bind resumes it. The combined original-Zip Simulator
trial recorded zero draws before binding, rendered the original scene, and
passed the same civilian pause/resume check. Existing browser/legacy startup
and installed multiplayer admission have focused statement tests; this is
not a measured startup-time or physical-device performance result.

Offline inventory deadlines now consume admitted gameplay time. The original
M4 animation and inventory both held mid-reload through a five-second native
pause, then completed and cold-reopened the resulting inventory offline.
Rapid normal-button activation was agent-assisted because sequential XCTest
taps missed the original 1.4-second reload window. Authored inventory/controller
tests cover wall-time pauses, modal/focus/PLAY gates and 15/30/60/120 Hz resume.
Offline ammunition now transfers at the reload deadline rather than immediately,
following the selected [community weapon reference](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Weapon.cpp).
The normal original-M4 Simulator trial retained 1 loaded and 60 reserve rounds
through a five-second mid-reload pause, then completed to 50 loaded and 11
reserve and cold-reopened those counts. Quick normal-button activation was
agent-assisted. Focused actual-owner regressions cover deferred completion,
conservation, partial reserves, pickups, replacement, removal and restore;
the archived browser inventory keeps its immediate-transfer path. Both native
SDK builds pass. Exact retail reload timing, skill/crouch variants and weapon
switch/cancellation behavior remain unverified; complete firearm parity is
not established.

Game Files can resume publication after the original world has finished
converting. The Simulator recovered 53 already verified original packs and
rendered the native world after a cold reopen. The ISO and Mac asset server
were unavailable to the app in both runs. The first run published the files
and exceeded the frame test's deadline. The cold reopen confirmed the resulting
receipt, character and world in the ordinary offline game. A fresh import,
an interruption before the conversion finishes, and this recovery on the
physical iPhone require separate verification.

Startup now reports scenery preparation after verification and checks
cancellation while preparing models for Metal. A focused test with the saved
original packs refused to admit a scene after cancellation.

Commit `47bb069` cold-opened 53 retained world packs through Game Files and
Play Offline with the Mac asset server off. It rendered a grounded original
character and nearby scenery in Metal while preserving an unreachable save
byte for byte. A separate fresh-save touch test walked 9.62 m, observed four
airborne samples and a landing, then cold-opened at the recorded landing
position after the app entered the background. Both tests restored the prior
Simulator app and isolated save. Retail comparisons and current physical
iPhone verification are still pending.

Offline games wait for a rendered world and character before writing the
first checkpoint. A damaged or unreadable existing save is preserved while
the world opens at a safe spawn with saving paused.

An isolated Simulator reopened at the saved position with 63 health and
24 armour using 53 installed original world packs. A test-triggered fatal
damage callback persisted the death. Tapping Respawn moved the player to the
world spawn and saved full health and zero armour. The ISO and Mac asset
server were unavailable to the app.

The Simulator also reopened a dead save inside the installed Los Santos
police station. Respawn rendered the player back on verified exterior ground
and cleared the room from the save after placement succeeded.

The offline day/night clock advances with active gameplay and saves alongside
the player's position. Focused checks passed at 20, 30, 60 and 120 FPS. The
Simulator exercised the pause menu and Home suspension, then reopened the
persisted clock and displayed the corresponding hour in the installed world.
An eight-second offline pause suspended the frame-driven world simulation.
Traffic, pedestrians and signal lamps use the same active simulation time.

The importer supports the original shared barbershop layout used by five
street entrances. A focused original-ISO conversion installed 28 placements.
A separate host process verified all five returns, ten collision bodies,
and matching paged and eager textured Metal frames. The normal Simulator
app loaded this receipt alongside the retained world and accepted touch
movement. Fresh installation of this room through Files still needs testing.

That trial exposed a saved grounded point obstructed by low furniture during
spawn clearance. Local restoration now tries the existing bounded nearby
placement search after exact placement fails. The Simulator reopened the
failed save in the same room, moved 1.25 metres onto verified clear ground,
and retained the selected exterior door. The exact blocked save is preserved.

Resuming an older conversion can add missing supported rooms while keeping its
existing world sectors. An original-resource host test canceled during the
additional room conversion and preserved the earlier checkpoint byte for byte.
Retry added the room, preserved all prior metadata and character data, and
skipped conversion on the next resume. The iOS Simulator SDK build passed.
The normal Files-triggered upgrade still needs in-app verification.

An interrupted conversion keeps complete sector batches preceding a damaged
record or a missing staged model. If a near sector has to be rebuilt, its
dependent distant geometry checkpoints are discarded before conversion
continues. With 33 sectors reconstructed from retained original world
receipts, each fault preserved the first 32 sectors and their staged files.
The production installer also read the actual original ISO on the host,
accepted those 32 sectors, and canceled before collision indexing or
interior extraction. A full in-app Files resume still needs verification.

New sector checkpoints record the identity of each staged file. An overwrite
in the last batch with the same size and restored modification time was
detected through the file's change time. The first 32 sectors remained
reusable, including those saved in the earlier checkpoint format. The
source ISO is identified by the regular file the extractor opens, so
retargeting an alias invalidates its previous source stamp.

Complete-world conversions record a SHA-256 fingerprint after validating the
extracted exterior archive. An older checkpoint can still be reopened with
its original file identity, then upgraded with a fingerprint. The installer
read the actual original ISO on the host, matched a checkpoint that recorded
a different file identity, and recovered 32 original sectors with one full
fingerprint scan. An equal-size file with different bytes was rejected in a
focused test. A separate regression rejected an equal-size in-place overwrite
after the original modification date was restored. Selecting a newly
materialized copy through iOS Files still needs an in-app test.

The complete exterior archive can be retained in the installer’s staging
directory before the first conversion batch. On retry, its saved file
identity is checked before opening it. An unchanged archive can be reused,
and assembly releases the staging archive when conversion is complete.
If the first fingerprint scan is interrupted, the archive can still be
reused with the same ISO file identity.

When an active offline world and a completed update are both present, Game
Files offers **Finish Offline Update** alongside **Play Offline**. The update
verifies its world, sector and interior data locally. It activates the new
receipt only if the installed receipt is still the one present when the
player started the update. Ordinary offline play keeps opening the active
world until the player chooses to finish the update.

Assembly can rebuild a damaged pack from its retained converted files.
A fault test used 33 original sectors in two packs. An invalid marker and a
same-size overwrite each rebuilt the last pack without rewriting the
first 32 sectors. The repair left an unrebuildable pack intact when its
converted inputs had already been reclaimed.

Game Files also started from an interrupted assembly plan with 53 retained
original packs and no published primary receipt. It assembled and published
the world, reached playable offline gameplay, and reopened it from a cold
launch in Simulator. The original ISO and Mac asset server were unavailable
to the app during that test.


Game Files can finish completed room additions against an installed world
without reconverting its existing sectors. The normal Simulator menu published
the missing original shared barbershop, rendered its 19 models and ten collision
bodies, then cold-reopened the room without an ISO URL or Mac asset server.
All 53 installed pack identities, the retained conversion checkpoint and its
32-sector batch were unchanged. Host checks also verified cancellation and
rejected a concurrent replacement of the active installation. The new source
build and 161 actual controller dispatch checks passed. System Files selection
and current physical iPhone acceptance remain separate requirements.


The owner-supplied ISO now provides Sub Urban, Prolaps, Binco, Zip, Didier Sachs
and Victim interiors through the native converter. The Simulator resumed their
conversion, finished publication through Game Files and cold-opened all six
layouts with no ISO URL or Mac asset server. A separate source-ownership audit
found 32 Zip props beyond the initial selection radius; the final recipe retains
all 225 original occurrences. The focused native update preserved the other
five stores and the existing world packs. Native Metal checks also verified
Binco’s original 06:00–21:00 shadow window while retaining its solid floor.
System Files selection and current physical iPhone acceptance remain open.
Purchases, outfit changes and complete retail shop behavior remain unfinished.

## Original-disc installation and walkable world coverage

| Check | Verified result |
| --- | --- |
| Files → native Metal | A fresh iPhone 12 Pro Simulator selected the compatible PC disc and rendered the original plant with its matching material texture. Both installed source hashes matched the disc. |
| Original placements | The native reader resolved all 303 East Los Santos text instances against the active IDE files. It also decoded 36,569 instances across 164 streamed IPLs in the original world archive. |
| World rendering and storage | The normal world renderer displayed the authored East Los Santos road and bridge. Both this section and the plant reopened after process termination with the selected ISO removed, the Mac asset listener unavailable and the installed receipt hashes unchanged. |
| Character support | The production physics bridge grounded the player capsule on both original collision models. The host motor moved 1.40 m over 60 fixed ticks on verified support. Empty-space and teardown controls passed. |
| Physical iPhone | On build 222 the iPhone 12 Pro selected the original disc, drew the textured road and character, responded to touch movement, and reopened with the test ISO unavailable. Updating to 223 preserved all seven checked resource paths and the previous receipt. |
| Original street coverage | The four-cell host installation contains 502 original placements, 129 models with source-matched COL records, and five road vehicles. Three floor probes agreed with original COL within 1 cm. The hospital light follows its original 20:00–06:00 window across all 1,440 minutes. A return trip retired 98 distant collision bodies and retained 37 shared bodies at the southern transition. The two-cell build 223 cold-reopened 295 placements from the isolated Simulator installation. |
| Independent multiplayer | In separate two-client runs the archived browser drove an Infernus and observed native movement. It also observed the native player drive 86.23 m, park and return to walking. Both road-end heights agree with the original road collision. |

Build 225 completed a fresh original-disc installation through the normal
Game → Explore screen on an iPhone 12 Pro Simulator in 418 seconds. It drew the
original civilian, Infernus, HUD and radar. At the initial road position the
Metal scene had 81 resident models and 317 placements, with 135 active physics
bodies. The test then detached the disc and restarted the app with the Mac asset
server offline. Normal touch controls walked, ran, jumped, entered the car,
accelerated 4.90 m, braked, applied the handbrake and exited onto the original
road at foot height 12.403. The context button disappears when the player walks
outside entry range. The grounded cold-reopen test on build 224 also reproduced
the saved position to the displayed millimetre. Build 225 repeated the cold
reopen with zero measured drift from its saved exit position.

The physical iPhone accepted the in-place 225 update. Its prior resources and
preferences survived. The earlier physical movement and 86.23 m multiplayer
tests in the table used the map diagnostic controller. Through the normal
controller, the native client joined the owned open.mp server on 0.3.7 and
0.3.DL, drew source skins 105 and 287 and an Infernus, walked and used chat.
The initial independent browser run admitted the native driver and recorded
zero travel. Build 230 advanced local boarding on gameplay steps and repeated
the normal app test. The native app drew the seated driver and both clients
recorded 12.13 m of travel. The browser observed the exit and parked car. The
native app used zero asset requests. Both 0.3.7 and 0.3.DL also passed ordinary
spawn, walk, chat and main-menu return on the owned open.mp server.
Build 231 tested the reverse roles on the independent server. The browser
drove 47.43 m while the native view drew the player in passenger seat 1. The
browser received the same movement and the driver's ownership survived the
native passenger exit. The original browser service admitted the native app
through Guest sign-in. Build 233 reached the Commerce arrival and displayed
live presence. The rendered character remained airborne, so the walking
test is still open. In build 233 on the independent server, the same elevated
arrival landed on the original surface and touch walking moved 3.22 m. The
server recorded the same move.

Actual ISO host tests rendered skin 0 (composed CJ) and the four installed
pedestrian peers. Separate Metal tests verified near/far submission changes
at 170 and 185 game units and preserved the original scene on return. In
the offline starter-car test the street axis came from original navigation
area 14. The production parking query placed the car with clear original
collision under all four wheels at 3, 6, 9 and 12 m along that axis.
Build 229 then installed all five areas through Files in the normal Simulator
app. Its installed receipt contains 527 unique placements and 96 near/far links.
The four navigation attachment byte sequences match independent reads from the
disc. After detaching the ISO, the test walked, ran, jumped, drove 4.86 m on the
revised parking path and returned to foot controls. A new process reopened
the same receipt and recovered the saved position to the displayed millimetre. Build
231 then drove 51.17 m along the eastbound street with the disc detached.
As it moved, the renderer admitted 33 additional placements and the active
physics scene reached 178 bodies. The player exited onto original ground.

On the physical iPhone 12 Pro, build 225 installed through Files, rendered the
original street and moved 4.50 m with the normal touch controls. The cold reopen
requires Apple USB file access while the phone is unlocked.

The expanded source catalog passed a fresh ISO import and local reopen on the
host. It verifies nine original road cars, including the Admiral, Oceanic,
Sultan and Los Santos police cruiser. All four new cars also passed source
handling, four-seat, wheel and door rig, and Metal upload checks. The normal
build 234 app selected the ISO in Files, installed all nine cars and entered
free-roam. With the disc detached and the Mac asset server unavailable, it
walked, ran, jumped, drove and exited. Cold reopen restored the same receipt
and saved position with zero measured drift. The prior test installation and
regular resource directory were preserved.

The native app skipped a nearer unsupported car and boarded the Sultan. It
rendered the seated player and returned to walking after the independent
server recorded 17.80 m of travel. The app made zero asset requests.
The next ISO import also retains both original near-detail project buildings
that share one distant model. The Metal test verified the switch to one
textured proxy and preserved collision on the two near placements.
Two additional distant models now recover their exact missing textures from
the original dictionaries of their linked near models. The fresh host
installation reopened 527 near placements and 99 distinct distant placements.
One distant model still has unresolved material names.

The disc installer stores 13 original held weapon models in the same verified
receipt as the world. The host test reopened each model, matched its textures
and sampler against the archive, and uploaded it to Metal. Idle held geometry
excludes the separate muzzle-flash frames. The normal game uses the character
hand transform for these locally installed models.
Build 237 showed the equipped Colt in the normal native game on a disposable
independent server. The player walked 3.52 m while holding it, and the server
recorded 14 armed poses with zero native asset requests. The same build passed
the Files install and a detached offline cold reopen at its saved position.
Build 239 installed through Files and passed native Colt aiming, firing, and
reloading. The independent server recorded the magazine falling from 17 to
15, then reloading to 17 with 32 reserve, with zero native asset requests.
The host verified 510 exact source clips, 36 source firearm profiles, and the
13 original weapon icons from their verified texture dictionaries. The
independent server owns ammunition and reload completion.

Build 242 verified the aiming camera against the installed map's collision
coverage. The player stayed visible in the shoulder view, the original Colt
icon rendered, and the independent server confirmed firing and reloading.
The original pack, nozzle bindings and skinned parachute were installed from
the same disc. In the normal Simulator game the jetpack lifted 34 m and
returned to the ground with no heading jump in the recorded landing samples.
The parachute changed from dive to opening and then to controlled descent.
Both sessions ran with the ISO detached and made zero asset requests.

Build 243 installed 43 additional sound effects from the original PC disc.
All 67 installed sound samples matched the local audio reference, including
loop points. After a fresh Files install and source detachment, normal Colt
aim, fire and reload started the original shot and reload samples in the
native app. The independent server confirmed ammunition and the app made
zero asset requests.

Build 244 reopened the same detached installation and rendered the follow
and cockpit views of the original Infernus in the normal offline game.
Leaving the car restored the walking camera. The installed camera tests
also covered six views, manual look, collisions, and deployment framing.
The Simulator captured the full original parachute during a normal descent.
The browser camera comparison passed 8,334 checks.

Build 245 added a sixth original cell on the eastern road, with 656 total
placements. The host verified its textures, collision, and interrupted-import
recovery, and retained the established four-cell prefix. The normal iOS app
installed the disc selected from its Files folder and reopened offline after
the source was detached. The independent server then recorded 3.06 m of
grounded movement on the new road with zero native asset requests.
The same build passed browser-to-native passenger play on the independent
server. The native player boarded from the street, rode 33.43 m in the
passenger seat, and exited while the browser driver kept control of the
Infernus. Both clients observed the same trip and subsequent foot state.

Build 246 extended installed sound to all nine available original road cars.
The host matched 84 WAVs and exercised the engine transitions, horns, and
both police siren loops. The normal native app loaded the installed bank,
entered the original Police car, and sent wail, yelp, and off to the
independent server with the ISO detached and zero native asset requests.

Build 247 added the BMX to the original-disc install. The host verified the
authored textures, wheels, 13 collision spheres, and animated fork, crank
and pedals. The Simulator reopened the installation offline with the source
disc detached and rendered the parked BMX beside the existing car. A normal
touch session on the independent server then mounted it, pedalled 3.20 m,
hopped 0.94 m, landed and dismounted. The native app made zero asset requests.
Original retail timing, physical-device controls and a rendered second-client
BMX ride remain unverified.

Build 248 added the original Bike and Mountain Bike, each with its own
geometry, handling and rider clips. Both passed touch-controlled mounting,
pedalling, hopping, landing and dismounting on the independent server.
The original-disc installation reopened offline after detaching the ISO.

Build 249 added the Sanchez with its original collision, two rider seats and
front and rear suspension pivots. The detached install reopened normally.
A touch-controlled independent-server ride covered 40.71 m and restored
the foot state after braking and dismounting. The server received the ride
while the native app made zero asset requests. A rendered passenger trip
on the Sanchez remains unverified.

Build 250 installed six original Sanchez engine and horn samples with the
existing sound library. All six matched the independently decoded WAVs.
After another detached cold reopen, the native audio engine started the
original horn in a normal touch ride and the independent server received
the horn input. The app made zero asset requests.
A separate admitted browser guest rendered the Sanchez, tracked 29.79 m
of travel, and received the parked location and dismounted player.
Close-up alignment of the browser's seated rider remains unverified.

The same build passed the owned open.mp server tests with both SA-MP 0.3.7
and 0.3.DL. The installed client selected the original skin, walked, sent
chat, drove the original Infernus, braked and exited. The server and a
second protocol client independently observed the drive and exit.

Build 251 expanded the original-disc installation to ten cells with 962
authored placements and 255 exact collision records. It preserved the
previous six-cell installation and reopened from its own files with the ISO
detached. A normal touch test walked 6.83 m across the former eastern boundary
on the local server. The player stayed grounded and the app made zero asset
requests. A follow-up collision probe checked the original navigation graph
against all 255 COL records in that exact installation. The probe found a
555 m route reaching within 2.35 m of the farthest eastern cell anchor, with
walkable floor samples at intervals of at most 2 m. Driving the whole route
in the app and coverage beyond the installed cells remain unverified.

Build 252 passed two ordinary native clients on the owned open.mp server
with each of the 0.3.7 and 0.3.DL profiles. Both clients used locally
installed disc resources and rendered the driver and passenger in the same
Infernus. Their final vehicle positions matched across each ride, with
12.73 m of travel on 0.3.7 and 6.88 m on 0.3.DL. The passenger exited
while the driver retained control, and the driver then exited too. These
runs used stock models on a private server. Public servers and downloadable
custom artwork need separate verification.

Build 253 added the original PCJ-600, Faggio and HPV1000, raising the
disc-installed road vehicle roster to 16. The Faggio binds to the authored
front fork steering frame. The HPV1000 uses its fixed original livery.
The complete ISO regression passed with the three models' own handling,
collision and seated animations. The normal Simulator app installed from
Files, reopened with the ISO detached and retained its saved position.
On the independent server, each motorcycle passed touch mounting, riding,
braking and dismounting with zero requests to the asset server. The new
models' individual sound banks and rear passenger play need separate checks.

Build 254 derives the cross-district cells from the original road graph
and reads the Los Santos IPL groups declared on the disc. The normal
Files installation and offline reopen verified 19 cells, 1,492 placements
and 386 original models. The host checked 727 road-floor samples along the
1,215 m Commerce-to-Idlewood route, including the west lane beside the
original Expo wall. The native touch test drove the Infernus 70.32 m past
the former Commerce boundary, braked and exited with zero asset requests.
The original downtown planar collision box retains its exact dimensions,
material and source ordinal. The full route still needs a continuous
drive in the app.

Build 255 keeps verified street meshes in the installed receipts and reads them
when the Metal renderer admits a sector. The normal Simulator app installed
the same 19-cell receipt through Files and reopened it with the ISO detached
and the Mac asset server unavailable. It resumed within 2 cm of the saved
position. The Mac Metal regression drew identical frames at three test
positions and reduced peak memory by 28 MB. Peak memory on iPhone remains
unmeasured. Build 256 also reads shared, converted texture dictionaries from
their staged files during import. The original-disc regression and another
normal Files install produced the same receipt and passed cold offline reopen.

Build 257 installed 32 original cells, 2,004 placements and 480 models in the
normal Simulator app. It opened the previous 19-cell receipt offline and
reopened the new installation at the same saved position. The original
1,536 m airport road passed 895 floor probes in Rapier. The terminal touch
test boarded an Infernus, moved 12.69 m and returned to foot controls with
zero native asset requests. In a separate crossplay run, a browser guest
rendered the same 13.30 m native drive, parked car and player back on foot.
A continuous end-to-end airport drive and
physical iPhone verification remain open.

Build 258 restored both original timed night-window models using the matching
source texture in an independently verified companion dictionary. The normal
Simulator app installed 32 cells, 2,006 placements and 482 models from Files.
With the ISO detached and the asset server unavailable, it reopened the same
receipt within 2 cm of the saved position. Its temporary ISO clone was checked
against the HDD original and removed.

Build 260 reaches Santa Maria Pier from the original road network and installs
35 cells, 2,260 placements and 497 models from the supplied ISO. The normal
Simulator reopened the same receipt offline within 2 cm of the saved position.
The original water texture rendered next to the pier. Touch controls swam
4.46 m and returned to sand, and the local server received 17 swim updates with
zero native asset requests. The installed sea uses its source elevation.
Offline wave behavior and physical iPhone acceptance remain open.

Build 261 derives the 18 formerly skipped western distance models from
their original DFF and TXD files. The renderer loads verified model ranges
during sector admission. An actual Metal test switched restored model 6082
at its authored 200-unit distance after the test detached both receipt files.
The installer now records 29 omissions, including unresolved materials and
one timed solid placement.

Build 262 installs the original Dinghy with its hull, seat and handling data.
After a Files install and offline cold reopen, a local multiplayer touch test
boarded it, travelled 41.93 m and exited into a swim with zero asset requests.
A browser guest on the same local server rendered the moving Dinghy and driver,
then received the parked position and swim state. Build 263 restores a separate
southern road model using the matching texture record in two original archive
dictionaries. The verified original-disc regression records 28 remaining
omissions in the installed area.

Build 264 installs the original west runway. The isolated normal app restored
the same terrain and saved position after the ISO was detached. A local guest
drove the original Infernus 128.34 m south across airport pavement and grass,
exited on the original surface and made zero asset requests. The source mesh
confirmed the marked runways run east-west. The installed collision survey traced
two blocked approaches from the terminal to their original wall placements.
The direct terminal-to-runway connection remains open work.

Build 265 installs the original Dodo model, propeller, landing gear, seats and
flight handling from the ISO. The standard Files install and cold reopen
restored the saved position within 0.02 m with the ISO detached. The normal
app boarded the aircraft, taxied 75.07 m across the airfield and exited on foot
over a local guest session with zero native asset requests.

Build 266 added the original marked runways and verified a takeoff and landing
in the normal native app. The Dodo climbed about 7.7 m above the runway and
returned to the same strip in a private local session. Build 267 verified
offline boarding and departure from the original airport parking position.
The original disc audio regression matched 97 WAVs, including the Dinghy and
Dodo. Physical iPhone and side-by-side retail flight verification remain open.

The PC 1.0 US exterior import committed and reopened 1,672 planned sectors on macOS,
38,551 original placements, 6,901 model records and 5,939 distant-detail links.
Six road surfaces and three terrain points matched the original collision.
Metal drew Los Santos, San Fierro, Las Venturas and Mount Chiliad from the
saved files and reproduced the returning Los Santos frame.
Recovery reused a finished pack from 33 original sectors. A separate retry with
the original disc reused 73 converted model records and removed interrupted
output. On-demand loading reproduced the verified bounds of 26 original models
and rejected changed geometry, collision and texture bytes. An original color-only
bridge model reopened and rendered in Metal. Build 278 completed the full Files
install in the iPhone Simulator and reopened with the test ISO detached and the
Mac asset server off. On iPhone 12 Pro, build 284 resumed a physical Files import
after iOS stopped build 282 during world-pack assembly. It published 53 world
packs, installed 11 original radio streams and two configuration files, and
opened offline after a cold launch with the source ISO unavailable. The cold
launch exposed a 4.3-metre character position shift near a parked car.
Build 286 classifies the imported terrain as static so the walker cannot attach
to it as a moving platform. The Simulator started at the saved position, drove
48 metres through streamed terrain and left the player 1.7 metres from the car.
The iPhone 12 Pro reopened within 2 cm of the saved position and its touch
controls moved the player 10.5 metres through the installed streets. It also
drove the Infernus 76 metres into streamed scenery and returned the player
to the ground 1.7 metres from the stopped car.
Build 288 completed a fresh original ISO import through Files in Simulator.
It rendered Play Offline with 53 installed world packs, 144 original radar
tiles and a catalogue of 212 original vehicle models. A cold launch reopened
the same position with the ISO detached and the Mac asset server off.
The matching in-place iPhone update kept the existing world, radio and save.
It reopened the installed world within 2 cm of the saved position.
The Simulator boarded a Tampa at its original parking position, drove it
17 metres and exited 1.7 metres from the stopped car. The Maverick at its
original parking position climbed 34 metres, landed, and returned the player
to the ground. Both tests used the installed world offline.
Continuous travel between the sampled districts still needs verification.

Build 297 selected the original PC 1.0 US image through Game Files in the
normal iOS app, verified all 53 world packs and entered native free-roam.
It reopened the same receipt at the saved position after closing the app
and detaching the image. The Mac asset server was unavailable throughout.
The iPhone 12 Pro accepted the in-place update, retained its earlier
resource installation and opened the isolated offline save within 2 cm.

Build 298 rendered a stock traffic car moving over three metres on its
original road path in the offline game. A separate touch test collected,
aimed, fired and reloaded an original pistol. That test used original pickup
records in a disposable copy of the verified installed world.

Build 299 selected the original PC image through Files, stopped during distant
scenery conversion and reselected the same image after relaunch. It resumed at
map group 6 of 26, verified all installed exterior sectors and entered native free-roam.
The newly installed data includes 53 world packs, 212 original vehicle models,
144 radar tiles, 136 source weapon pickups and 13 original radio files. The
app cold-reopened the same receipt at the same measured position with the ISO
detached and the Mac asset server unavailable. A separate touch test equipped
the original pistol, fired and reloaded it and reopened with 17 rounds loaded
and 16 in reserve without granting a second pickup.

The native host importer resolved 5,098 placements across 26 streamed original
interior files. It installed the Johnson house from the interior and world
archives and reopened the committed room receipt without the ISO. The
production Metal renderer drew its original materials and the physics engine
registered 17 collision placements. The authored arrival sits within 8 mm of
the verified floor. Build 301 entered through the original street door in the
normal iOS Simulator app, walked 3.95 metres inside, cold-reopened at the same
measured position and walked back outside. The ISO was detached and the Mac
asset server was unavailable. Server-driven interior changes remain open.

Build 300 displayed the original signal model changing from red to green and
back in a normal offline intersection. The original road data tests also
covered amber and the shared signal clock used by traffic.

Build 302 resumed a Files-selected original disc installation after an
interruption and published all 53 world packs. The same manifest binds
the original Johnson house by checksum. A cold launch with the ISO
detached and the Mac asset server unavailable restored the same measured
street position, with CJ rendered and grounded.

Focused gameplay tests reuse the original world packs from a verified
full Files import. They open an isolated save and stage only the changed
room receipts, with the source ISO detached. A fresh import is reserved
for installer or publication milestones and final acceptance.

The original Reece's barbershop receipt reopened with all 11 placements, nine
textured models and six original collision bodies. A host Metal test drew the
installed room and measured the arrival floor within 5 mm of the authored
point. The parser verified the nonempty unnamed country trigger and the source
survey found 74 named indoor declarations with matching exterior entries.
The native environment verified all 16 original indoor colour selectors.
Build 305 entered the barbershop from its original street door, walked
4.02 metres inside, and cold-reopened with zero measured position drift.
On exit it returned to the authored street position. The native room
retained the radar ring and marker without drawing outdoor radar tiles.
The multiplayer interior test remains open.

Ganton gym installed from the original disc and reopened from its local
receipt. The host Metal test rendered 13 original textured models, and
Rapier loaded 14 authored collision bodies. The doorway tests in the gym
and barbershop used the authored arrival when clear and found nearby
walkable ground when blocked. An obstructed multiplayer spawn still
rejected the requested position. Build 305 walked 4.07 metres after
entering the gym through the original street door. It cold-reopened with
zero measured position drift and returned to the authored street exit.

The original police station opens from a local receipt with 45
placements across two IPL members, 14 textured models and 37 collision
bodies. The original floor supports the arrival within 1 mm. Build 310
walked 4.09 metres after entering from Los Santos, cold-reopened at the
same position and returned to the authored street. The first Dillimore
test reached its authored return point after the frame deadline. Build
312 prepares the return street while inside. It walked 4.23 metres,
cold-reopened at the saved position and returned to Dillimore within
the test deadline.

Repeated interior decorations now share a single verified model payload.
The police-station receipt shrank from 79.6 MB to 20.0 MB. All 45
placements keep their original source coordinates and payload hashes.
The same reader cold-rendered the previous receipt and rejected a
self-referencing payload index.

The original large 24/7 store uses text IPL placements. The host importer
converted all 15 placements and cold-rendered eight original textured
models with six collision bodies. Its receipt retains four authored
street exits, including the two declared in the same exterior IPL.
Build 310 walked 4.04 metres inside the store, reopened at the saved
position and returned to the exact Los Santos exit offline. The small
24/7 store also cold-rendered from its original disc receipt with nine
textured models, seven collision bodies and eight street exits. Build
312 loaded both rooms that share numeric area 6. It walked 4.19 metres
in the small store, restored the same position and returned to the
correct street. The older area-only save format remains readable.

The inactive installed rooms now keep verified file windows for their
model and texture data. Entering a room loads the data for its Metal
scene and leaving releases it. Using the existing Las Venturas gym
receipt, the paged and eager readers rendered identical offscreen Metal
frames, including the original ceiling light. Both used the same 14
authored collision bodies. Device memory measurements remain open.

The San Fierro and Las Venturas tattoo shops and the shared Ammu-Nation
with range passed focused conversion from the original archives. Their
receipts retain 9, 9 and 38 placements respectively, their original floors
and all four street returns. The same authored floors and paged Metal
frames passed offline readback using those receipts. The normal native
game entered both gyms, all three tattoo shops and both entrances to the
shared Ammu-Nation range. Each case restored CJ's saved indoor position
and returned to its own street. The tests reused the verified outdoor
installation. Shop purchases, tattoos and range activities remain open.

Five omitted shared props passed the native DFF, TXD and COL readers
against their original entries in the interior archive. The exterior
installer resolved all five in the staged on-device conversion.
Build 306 published all five in its fresh Files install. The world,
Johnson house, barbershop, gym, and original doorway asset reopened from
the same installed receipts with the ISO and Mac asset server unavailable.

The original doorway diamond and matching TXD passed native receipt
readback and Metal upload. The native game showed the installed yellow
diamond over the original Los Santos police entrance.

The disc's `peds.col` fails its first legacy box count at byte 404.
The record declares 3,724 box bytes with 336 available. Collision
validation still rejects it. The PC executable reference builds
pedestrian hit volumes from the animated skeleton. The native game's
bone-driven hit volumes still need a retail accuracy comparison.

The original Las Venturas waterfall produced different Metal frames during
its 21-frame texture animation and repeated the first frame at the authored
loop boundary. The two previous sign animations retained their authored
steps. The original harbour crane reopened with its shared steel texture.
The native receipt reader reopened the genuine empty terrain dictionary and
four clumps with their authored untextured material slots. Those clumps
accounted for 214 placements in the verified exterior omission report.

Eleven more original exterior models reopened with their verified source
geometry and collision. Each keeps its present textures and draws the
unavailable raster slot using the authored material colour. This follows
the PC texture lookup returning no raster and the open RenderWare reader
retaining the material. Build 313 published all 64 formerly omitted
placements from a fresh Files import and reached normal native gameplay.
With the source ISO detached and the Mac asset server unavailable, the
same installation cold-reopened at the exact saved exterior position.
Build 317 reused that installed exterior for normal walking, sprinting,
jumping, boarding, driving, braking and exiting.
[PC texture lookup](https://raw.githubusercontent.com/gta-reversed/gta-reversed/master/source/game_sa/TxdStore.cpp),
[RenderWare material reader](https://raw.githubusercontent.com/aap/librw/master/src/geometry.cpp).

The next host run verified all 15 original models behind the 95 missing
material placements in the Build 306 detail survey. Four more authored
exterior entries have no linked child or collision record. Their source
uses 400, 600 or 800 GTA-unit draw distances. The native far-scene receipt
keeps each original transform and clips each model at its authored
distance. The actual Metal test drew all four inside their thresholds and
culled them outside. Older distant receipt indexes remain readable. The
additional placements still need the full Files installation and game
verification. [PC background-building setup](https://raw.githubusercontent.com/gta-reversed/gta-reversed/master/source/game_sa/FileLoader.cpp),
[PC collision policy](https://raw.githubusercontent.com/gta-reversed/gta-reversed/master/source/game_sa/Entity/Entity.cpp).

The distant model reader and Metal upload passed focused tests for 32
verified original clump and dictionary pairs covering 61 authored
placements. The loader leaves their 35 unavailable raster names unbound
and keeps the available textures. The same test rejected substitute
dictionary identities. The production writer also packed and reopened
20 Las Venturas house placements with their 20 original near links.
Publication of all restored distant geometry through Files and a retail
visual comparison remain open.

Focused original-resource tests recovered 29 more distant placements
from the installed world audit. Nineteen preserve animation on the near
model and switch to an authored static distant model. Ten preserve the
matching near and distant time windows. Metal samples confirmed the
original derrick motion and the documented time boundaries on four
Las Venturas placements.

The native writer and reader also verified all ten animated distant oil
pumps, four independently timed near and distant pairs, the driving school
with equal draw distances, and one equivalent outer scenery link. Metal
samples showed the original pump pose changing on both sides of its
near-to-far transition and the Luxor models following their separate clocks.
The equivalent outer placement has the same distance, clock and transform
as its sole inner proxy. These tests used the verified archive and installed
world without repeating the Files import. Retail fades and fresh publication
of the new distant receipts remain open.

Offline civilians now follow the original pedestrian links across streets.
They play the original look animation before an unmarked crossing and wait
for the shared pedestrian phase at a signal. A civilian already crossing can
finish during the next phase. Tests on five original crossings used verified
collision and source animation at 30, 60 and 120 FPS. The full exterior also
accepts the disc's outdoor water polygons beyond land coverage. All 304 visible
original polygon centers passed the terrain-free query. The independent host
check verified the authored wave amplitudes at those same centers. Calm
offline water uses uniform spatial factors until the retail wind and local
multipliers are verified. [PC pedestrian wandering](https://raw.githubusercontent.com/gta-reversed/gta-reversed/master/source/game_sa/Tasks/TaskTypes/TaskComplexWander.cpp),
[PC signal schedule](https://raw.githubusercontent.com/gta-reversed/gta-reversed/master/source/game_sa/TrafficLights.cpp).

Complete exterior installs now use authored boat generators at their original
positions. Build 323 repeated the offline pier route with the verified existing
installation. Touch input entered the water, moved while swimming and returned
to the sand with no test boat in the route. The original loading artwork retained
its proportions and the progress bar advanced with the verified sector count.
The 64 retained boat generators all found valid original water. The importer now
also retains the nine source generators outside the terrain grid. That change
passed the native target type check. A rendered dock test, the in-motion swim
pose and direct retail comparison remain open.

The world renderer now reads the original secondary vertex colours from the
installed DFF geometry. It blends them against the day colours over the
original dawn and dusk windows. An offscreen Metal test read back the day,
dusk and night frames for three original Los Santos roads. The midpoint
matched interpolation between the two source layers on 7,049 changing
pixels. The standard app build and rendered world checks remain open.
[PC building colour pipeline](https://raw.githubusercontent.com/gta-reversed/gta-reversed/master/source/game_sa/Pipelines/CustomBuilding/CustomBuildingDNPipeline.cpp).

The incremental reader reopened the existing 1,672 sectors and reproduced all
five reference Metal frames. Named original animations now pass pose checks
for 28 object models. The original windmill also produced distinct Metal frames
at two times. Six timed models and two scrolling signs convert from their
original sources. Retail behavior and remaining source materials remain open.

In a separate full-world test on the independent server, the native driver
moved the shared Infernus 50 metres and the browser received its parked pose.
The browser driver also carried the native player 61 metres. Both clients
rendered the shared car and the browser saw the passenger return on foot.
The same browser-to-native case passed on build 286 over 38 metres and made
zero native asset requests.

The versioned vehicle catalogue retained all 212 source models from the actual
PC disc. The host check prepared original geometry and textures for all 194 new
entries, validated 131 additional physics configurations and rejected changed
bytes before converting a requested page. The native renderer keeps the
initial 18 vehicles ready and loads additional nearby models within a separate
memory budget. Fresh Files installation and streamed vehicle gameplay must
pass the normal-app test before this expanded coverage is counted on iOS.

The boarding regression advances the same queue at 30, 60 and 120 Hz while
Metal skips presentation. The local session test verifies that the same
temporary guest reaches the gameplay API without replacing the saved account.
The five-cell host run checked the Commerce arrival floor and two adjoining
surfaces against their original collision records within one centimetre.
Four linked East Los Santos cells and the separate Commerce arrival are
verified on the host. Complete citywide free-roam, coverage across server spawns
and classic gameplay parity
remain open. Original game files and visual captures stay in local storage.

## Current follow-up 222 — rotating handholds and roof support

The roof-support and climb adapters used mass-centre linear velocity as though
it were measured at the body origin. With rotation and an offset mass centre,
the focused native witness reproduces eight 0.35 m/s errors. Both paths now
capture velocity at the body origin before calculating velocity at a foot or
handhold. Jump inheritance keeps its separate linear-speed rule.

The 24 actual Rapier contexts pass, including offset and zero-centre controls,
rotated bodies, support release and unchanged jump momentum. The existing
40-case moving-handhold integration regression also passes, covering phase
completion, body replacement, removal and release. Natural departure from the actual support mesh is verified. Both combined
builds pass with inputs held: Simulator Debug (184 s) and unsigned iPhone Release
(404 s). The normal BMX session below belongs to build 221; no 222 rendered,
physical-device or retail acceptance is claimed. Original resources and measurements remain local.

## Previous follow-up 221 — motorcycle contacts and BMX hops

Motorcycle and bicycle tire contacts and initial spring damping now use the
contacted body's point velocity. Wheel visuals and the current-speed damping
clamp keep their separate world-speed behavior. The focused 72 driven and
unattended contact/removal cases pass; 8,280 cached browser bike frames retain
their existing unconfigured force contract.

The native bicycle now shares its loaded original bunny-hop clip clock with the
rider pose. Release plays the remaining preparation animation before launching,
checks support at completion, and cancels pending launches on task retirement.
All 37 timing, contact, cancellation and rearm cases pass. The original local
BMX, mountain-bike and Chopper clip durations are verified; the native runtime
uses the selected family rather than a fixed assumed duration.

The combined Simulator build passes. One normal touch session verifies entry,
pedaling, braking, full and partial hops, foot exit and a following foot jump.
The server observes hop height ranges of 0.965 m and 0.469 m. All 12 saved images
are reviewed after the app, Simulator and owned services close; settings and
installed resources are retained. These are integration measurements, not retail
hop-height or animation-accuracy claims. Unsigned device build 220 remains the
latest device build until the next combined batch.

Remote hop posing, exact association fade flags, character-stat modifiers,
retail runtime comparison and complete 1:1 parity remain open. Original assets,
reference extracts and raw measurements stay local.

## Previous follow-up220 — vehicle contact and tow ownership

Driven and unattended cars now use the contacted body's world-point velocity
for tire contact and the initial spring-damping speed. Rotation uses the actual
mass centre through the physics API. Lost contacts and water support clear that
velocity. The classic transmission and current-speed damping clamp keep their
world-speed behavior. Original low-speed stopping remains intact, with its
missing exception restored when a confirmed physical tow parent is translating.
Stopping, unhooking, replacing and removing that parent update the actual pooled
force owner rather than leaving a cached movement flag.

The prior owners ignored15moving/rotating deck cases. Final36driven/unattended
contact/removal and18confirmed-tow transition cases pass. Cached static replay
still matches8160car and8280bike frames (maximum error2.85e-14). Both SDK builds
pass with inputs held (Simulator320s, unsigneddevice518s).

Normal touch entry, reverse/park, foot exit and reentry are verified in the same
220SDK, including22.6m of horizontal publication and restored preferences/data.
The initial observer remains failed: it required a dedicated exit packet instead
of the valid walking update with parked-car data. Independent closed-trace checks
verify release and reentry from that actual carrier; all14saved frames are
reviewed in4contacts after every owned runtime closes. No new App run or SDK
rebuild is used to correct that observer. Moving-deck/tow normal scenes, moving
bike/bicycle response, retail force/mass/handling and1:1parity remain open.

## Previous follow-up219 — moving-body contact response

Flight, swimming and ordinary airborne movement now constrain stored velocity
relative to the contacted body's velocity at the actual world-space contact,
including rotation about its mass centre. KCC hits and registered-body pressure
share this response. The resolved contact is captured before callbacks or the
next world step can remove the body; reset/root transitions clear it and
streaming pauses retain it. An average partial-tick actor velocity is no longer
used as the removed surface's velocity.

Actual native checks pass:26point-query cases,39flight/swim registered-contact
cases and30static/moving airborne walking/sliding cases at 15–144 Hz. The prior
registered path reproduced10stored-impulse differences; an expanded removal
probe exposed two additional snapshot errors, now corrected. Static flight28,
static swim20, water retirement, task handoffs and95support/gravity/fall contexts
also pass. Matching iOS libraries and both SDK builds pass with inputs held
(Simulator234s, unsigneddevice422s). Another ordinary-App replay is deferred
to the next combined vehicle batch;218remains the latest reviewed normal case.
Original retail feel and complete1:1parity remain unverified. No public release
was created for this individual change.

## Previous follow-up218 — swim contact and combined movement batch verified

Surface and underwater swimming now resolves inward speed against the motor's
static contact normals before applying strokes and buoyancy. Held haul roots
keep their separate ownership. Ten prior cases reproduced about2.3m/s of stored
wall speed; all20current surface/underwater/sliding cases pass, with fresh release
speed at most0.195m/s. Swimming/oxygen/sprint replay, water retirement and actual
task handoffs pass. A stale replay-module path is repaired; retirement explicitly
rejects collision queries after its early exit.

Both218SDKs pass with inputs held (Simulator172s, unsigneddevice377s), including
the217ordinary-airborne correction. The normal touch shoreline case passes and
all13saved captures are reviewed in four contacts after all owned runtime closes.
All seven swim actions reach a protocol observer, oxygen spends and recovers,
and shore exit restores an ordinary foot jump with0.935m recorded rise.
The initial readiness failure and older sequence's missing underwater stroke
remain failed records. The successful UI sequence deliberately strokes underwater
before looking up; it reuses the exact218game, with only its small UI runner rebuilt.
Resources and preferences remain intact. Registered vehicle-body pressure uses a
separate contact path and remains an identified next gap. No original-PC,
physical-device, rendered-browser, full-current-chain or1:1claim.

## Previous follow-up217 — ordinary airborne contact checks passed

Ordinary airborne horizontal momentum now consumes the motor's collision normals
instead of retaining blocked speed behind a wall. Normal vertical motion stays
with the collision motor. Five natural no-jump walking departures reproduced
about5.6m/s of hidden release speed; current release speed is zero. Ten current
straight/sliding cases pass at 15–144 Hz, preserving movement along the wall.
The95support/gravity/fall contexts and140obstacle-jump cases also pass.

The diagonal fixture initially missed an intermediate contact when observing
only display frames. Its preserved failure led to a passive fixed-tick observer
which retains the existing harness checks. Pre-removal heights in the original
five-case comparison differ by at most0.71mm; they are not identical trajectories.
SDK/App217acceptance is pending a combined movement batch. Both216SDKs and the
reviewed normal215App case remain scoped to their producing source. No retail
or1:1claim.

## Previous follow-up216 — flight collision response verified

Airborne flight now consumes the collision motor's resolved normals, removing
speed into a wall or ceiling while preserving movement along the surface.
Grounded landing keeps its existing impact-speed owner. Contact survives a
resource-streaming pause until the next physical tick.

The prior owners reproduce15latent-momentum cases at 15–144 Hz. All28current
collision, sliding and pause cases pass: wall release speed is zero, ceiling
release starts with0.133m/s fresh thrust rather than the reproduced10m/s buildup,
and wall-sliding travel is retained. The65force/momentum contexts, default
archived-flight replay and actual task handoffs also pass. Both216SDK builds
pass with inputs held (Simulator183s, unsigneddevice384s). The reviewed normal
215three-cycle touch case remains historical; no new216normal-App, full-chain,
physical-device, retail or1:1acceptance is claimed.

## Previous follow-up215 — flight force and activation checks passed

Closed parachute freefall and jetpack ambient force now use active world gravity.
Jetpack thrust keeps its independent tuning, and canopy sink targets retain their
existing ownership. Jetpack activation also inherits committed horizontal motion
and current vertical speed. The prior owners reproduce45differences across65
actual native contexts; all65current cases pass at 15–144 Hz. Default browser-flight
replay and actual native task-handoff regressions pass.

The incremental215Simulator build and normal three-cycle touch-flight case pass.
All20saved captures are reviewed in five contacts after all owned runtime closes.
Standing/crouch, takeoff, landing, pack removal and a following foot jump/walk are
visible. Sampled landing packets contain no half-turn jumps. Changed gravity and
airborne momentum are separate CPU evidence. Device215build is deliberately
batched with the next coherent release; device214remains historical evidence.
No full current regression, physical-device, retail or1:1claim.

## Previous follow-up214 — focused checks and normal Simulator case passed

Walking off a moving support now transfers its resolved momentum once into
the ordinary airborne owner. Separate carry no longer bypasses air drag.
Fifteen reproduced differences are corrected in twenty natural-departure
cases; the combined support/gravity/fall suite passes all95contexts at 15–144 Hz.

Actual falling now uses the existing multiplayer animation field. Five actual
local/remote cases and35controls pass, including landing retirement and retained
generic-script behavior. The normal Simulator case records native fall rows,
actual server relay, an ordinary joystick walk off an original moving vehicle,
settled ground and a following touch jump. All11saved captures are represented
in three reviewed contacts after the App, Simulator and services close. The
entry capture is still loading and does not visually establish a falling pose.
Actual archived browser animation playback of that relayed marker holds for
six seconds with matching bone positions/quaternions and retires correctly.
This is animation-code execution, not a rendered second browser session.

Both214SDK builds and four affected regression gates pass. The first UI attempt
stopped before game launch because runner replacement compared only its launcher;
checking the test bundle too fixes the runner, and the separate retry passes.
Resources and preferences remain intact. Retail/device fidelity, wider systems
and full-current-core-chain acceptance remain open; no1:1claim.

## Previous follow-up213 — focused checks passed

The fall selector now queries four units below the classic character root,
one unit above our feet anchor. Ten reproduced classification differences are
corrected; all25measured pre/post first-fall positions and velocities stay equal.
Platform takeoff now publishes velocity from the motor's synchronized launch
contact, avoiding a demonstrated6–12m/s extra first-update velocity. Seventy-five
actual support/gravity/fall contexts pass; maximum first-publication error is
below0.0002m/s, with the existing position and presentation assertions retained.

Moving jump landings now emit their task-owned contact sound once when the
landing pose actually starts. Stationary/collapse animation events keep their
existing ownership. The actual audio dispatcher uses its landing recipe for
both dry and water contacts. Ten physical landing cases plus two dispatch cases
pass; preceding owners reproduce seven missing/wrong sound cases. The speaker
boundary is recorded, so this is not audible-output verification.

Both213SDK builds and seven affected regressions pass. The normal Simulator
case passes and its saved captures are reviewed: attachment to an original
vehicle roof, touch takeoff, ground return and a following ordinary jump.
Actual rising/falling packets and relayed support rows are recorded. The car
path is authored and the protocol observer is not a rendered browser client.
Resources and preferences are restored, and all owned runtime is closed. Exact
retail behavior, physical-device acceptance and remaining checklist gaps stay
open; no full-current-core-chain or1:1claim is made.

## Previous gameplay batches211–212

Admitted platform jumps now transfer the support's linear horizontal momentum
once into the ordinary airborne owner. Separate carry no longer bypasses drag;
the contact position remains continuous, and obstacle jumps still clear their
horizontal push. Obstacle-jump assistance now scales with active world gravity,
including zero and reversed values. Fifty focused actual native contexts pass
across15–144Hz, using original local clips and real support/physics owners with
authored platform motion and gravity delivery.

A pending jump also retires when death, knockdown or a roll replaces its task.
Twenty-five actual transition cases pass, including unchanged/partial-flinch
controls and genuine jumps after recovery; the preceding code reproduces fifteen
stale-launch differences. These CPU checks do not establish normal-app moving
vehicle, physical-device or original retail timing acceptance.

Both212SDK builds pass. A separate ordinary Simulator run visibly attaches to
an original vehicle roof, jumps from the moving support and returns to the
original floor, then makes a normal ground jump. Its final UI assertion fails:
it required three airborne network samples for that short second jump, while
the actual publisher recorded two, rising and falling, followed by rest.
The failed UI result remains failed; reviewed captures and scoped component
observations are retained separately. This is an authored remote-car path,
not driving-physics, exact contact or full normal-app acceptance.

Obstacle jumps now publish their animation through the existing multiplayer
field. The native receiver uses its airborne animation lane and clears it on
landing or task changes. Five actual local/remote cases pass at 15–144 Hz;
ordinary jump, script and timing controls also pass.

Far world meshes now honor the original cell groups, so ready detailed buildings
replace their distant counterparts. This fixes a reproduced wall that hid the
character. A normal Simulator run verified the visible character, two touch
jumps and ground returns; actual server rows carried the animation, and separate
archived-browser playback accepted it. This is scoped evidence, not a rendered
second browser client or retail timing comparison.

World-only shaders now respect encoded day/night model flags. Actual Metal
checks cover base/HD materials, indexed ranges and retained transparency:
207checks across84small renders. Fragment gating assumes consistent per-model
flags; it does not reproduce original vertex-stage work avoidance or malformed
mixed-flag triangles. Original assets and raw evidence stay local.
Exact retail behavior, physical-device acceptance, full sole/shadow/material
fidelity and the remaining gameplay checklist are still open.

## Core210 forward obstacle jumps — focused validation passed

A separate forward head probe now selects the upward obstacle-jump variant
when raised body clearance is free and no climb was admitted. It excludes
pedestrian collision material and the local motor colliders. Launch preserves
the normal vertical impulse, clears its initial horizontal push and uses the
original local climb-jump clip. While that actual air association is active,
a fixed-step upward force offsets part of normal gravity. Normal jump steering
resumes afterward. Death and ordinary landing/relaunch do not retain the assist.

The actual unchanged preceding owners reproduce forty differences across
140 cases at five display rates and four headings. All140current cases pass,
including original CLP selection, first launch motion, isolated physical force,
death retirement and actual landing followed by a normal second jump. Authored
beam removal after launch admission isolates force from later collision; it is
an explicit test boundary. A first extended oracle omitted existing motor drag;
its actual failure remains recorded. The corrected oracle retains that tested
motor policy and all owner assertions, with tighter numerical tolerance.

The initial sixty-case unchanged-source witness separately reproduced twenty
forward-launch differences. Pinned community classic-source task reconstruction
supports the separate probe, clip and in-air force contracts; it is not an
executed original-PC comparison. No force, mass/stat, exact blend or collision
exception parity is inferred beyond the measured scope.

Six affected collision/climb/fixed-step/handoff/fall/original-launch gates pass. A separate
actual native comparison produces identical motion, blends, states and sampled
rig positions across12080frames in accepted209and current210. The old browser
animation replay fails with the same launch-frame root-motion mismatch in both
versions; those actual failures are preserved and are not counted as passes.
The first private native-trace export also failed on a Set serialized directly
to JSON; converting only that observer field to a sorted array allowed the
actual comparison. Production animation and comparison assertions were retained.

The first full210source run stopped at an older display-timing test whose
collision-record boundary lacked material metadata. Both actual SDK builds
already passed with the real collision type. Only the missing test field is
supplied; collision queries remain deliberately fatal in that presentation
fixture, and all physical/display boundary assertions remain active. The
actual failed run is preserved. Native inputs and SDK payloads must remain
exact through this test-only follow-up, and a new uninterrupted source run
remains required.

Animation-free fallback and special original collision/stat exceptions remain
outside this gate. Both210SDKbuilds passed at the producing native checkpoint.
The uninterrupted current full regression and normal210Appacceptance remain
required; exact native/product checks bind reuse through this test-only follow-up. The preceding209fresh SDKs/full source and reviewed
normal equipment interruption/removal/reclimb case pass; source-onlyPR47 is
under CI. Grounded gear grip, sole planting, materials/shadows, remaining world
resources, NPC/traffic/police systems, external-server coverage and retail/device
fidelity remain open. No campaign or1:1claim. Original data and private evidence
stay local.

## Core209 abort versus successful climb poses — focused checks passed

Climb exit presentation now reads the actual completion cause. Only successful
top and vault exits select their corresponding finish clips. An abort during
those phases retires the existing action instead of briefly selecting a
successful finish. Held roots, release velocities and phase timing are retained.

An actual first-completion-tick gate reproduces twenty differences in unchanged
208owners across thirty cases. All thirty current cases pass, including ten
successful controls at five display rates. The shared harness captures the actual
completion clip list; its old phase-only finish assumption is moved into explicit
successful-case assertions and separate success/abort controls. Physical assertions
remain in the shared frame path. All six retained equipment, release, climb, carrier,
fall and handoff gates pass. Twelve uninterrupted static phase/root rows exactly
match accepted208. New209SDKs, full current regression and normal209App checks
remain pending.

The preceding208fresh SDKs, full1593-input chain and reviewed normal equipment/
climb case pass. All thirteen raw captures are represented in four reviewed
contacts, with five relevant full-resolution frames reviewed only after cleanup.
Self gear acknowledgements are distinct from the second peer's position/action
rows. The final foot-input image is falling off the roof, not a safe-landing
acceptance. Source-only208publication is under PR46CI at this checkpoint.

The pinned community classic-source reference separates abort association removal
from successful finish selection. It is not an original-PC runtime observation.
Exact blend/fade rates, every intermediate GPU frame, hand/sole contact, materials,
shadows, remaining resources and sandbox systems remain open. No campaign,
physical-device or1:1 claim. Original data, raw captures, reference source and
private Git ancestry remain local.

## Core208 equipment ownership — focused implementation, SDK validation pending

A jetpack grant is persistent physical state. Climbing now retires when that
state is present, even if focus/input cancellation cleared the queued drop.
Ordinary cancelled Let go input still leaves a hang intact; granting and
revoking the gear before the physical tick does not invent a permanent drop.

The initial actual preceding-source witness reproduces five differences at
five display rates. The extended first-receiving-fixed-tick gate reproduces
thirty differences across seventy cases and six actually reached animation
phases. All seventy current cases pass. The first extended test sampled after
one second and saw twenty differences because some tasks finished naturally;
that actual failed expectation and its source remain preserved. An independent
test-carrier observer now samples the receiving tick without changing selected
production method bodies or relaxing the ownership assertion.

The retained personal-flight replay first failed on a moved JavaScript helper;
only its require path was corrected. All five retained actual climb/release/
task-handoff and archived-flight checks pass, with all269native inputs held.
New208SDKs, the full current chain and normal208App acceptance remain pending. The preceding
207SDKs, full1590-input chain and scoped normal original-world climb case passed.
All13saved captures were represented in four reviewed contacts; four relevant
frames also received full-resolution review after every owned service closed.

This does not establish actual flight dispatch in the new equipment fixture,
retail caller timing, moving-handhold rendering, foot planting, complete resource
or sandbox parity. No campaign, hardware or1:1 claim. Original resources, raw
captures, reference source and private Git history remain local.

## Core207 test follow-up — current full validation pending

Both fresh SDK products passed; native gameplay inputs remain identical to
the producing207SDK checkpoint. The first source run was intentionally
stopped after a focused compile confirmed missing shared harness storage.
The next run found the same missing state in the separate swim-retirement
fixture. Actual interrupted/failed records remain preserved. All affected
literal Renderer-method consumers and four concrete harness definitions have
now been reviewed; only missing test storage was supplied.

Fixed motor, handoff, swim/audio, swim-retirement and aim checks pass. The
previous effort replay assigned recovery to an outgoing swim owner after
certain no-water completion. Its expectation now asks the actual reference
controller to prove completion first. Numerical assertions and tolerances
remain. The current replay passes and a controlled omission is rejected;
that variant is neither a historical build nor retail evidence. The existing
swim-retirement assertions independently retain the no-outgoing-recovery
contract. The receiving foot budget is outside those isolated swim rows.

Exact native/build/dependency/menu/payload checks are required to retain the
fresh SDK products through test-only corrections. A new uninterrupted current
source chain and normal original-world climbing touch/capture acceptance
remain required. No full parity claim.

## Core207 — climb release handoff (focused validation only)

The native task now supplies a cause-specific exit velocity: ordinary aborts
clear horizontal carrier momentum, successful stand/vault finishes retain
separate speeds, and an unsettled timeout alone pushes backward. The final
held root remains published on the completion tick; the normal foot owner
consumes its queued velocity on the first free fixed physics tick. Later
physics ticks resume gravity. New climb tasks, vehicle/teleport resets,
swimming and personal flight discard an inapplicable queued release.

The unchanged previous owners reproduce nine release differences. Current
actual Renderer/CLP/task/motor/Rapier checks pass 85 cases at five display
rates and rotated ledges, including owner removal, death, stand/vault finish
and timeout versus requested abort. Authored floor/finished-surface removal
isolates velocity; it is not retail or drawn-world evidence. Existing actual
climb/carrier/jump gates pass. The fall reference first failed before native
compilation on an old helper location; that failure is preserved, and the
helper path was corrected with gameplay assertions retained.

Fresh SDKs, the complete current regression chain and normal Simulator
acceptance are still required for 207. The classic source-level velocity
contract is not an executed original-PC caller/timing comparison. Original
eligibility, rendered moving-climb/foot contact, equipment presentation,
hardware fidelity and remaining sandbox systems are incomplete. No 1:1 or
campaign claim. Original data and raw/private evidence remain local.

## Core206 carrier handholds — focused checks passed; app validation pending

Climbs bind a physical handhold in entity-local coordinates, follow its current
pose and point velocity, and release a missing owner. Known vehicle solver
replacement retains the exact live entity; a reused vehicle ID or imported
object generation cannot inherit its task. Heading remains continuous across
the angle wrap. Static phase timing and initial query policy are retained.

The actual preceding owner reproduces nine moving/removal differences. Current
physics checks pass forty scenarios, with twelve static phase traces exactly
matching that owner, plus the real scene-lifetime and retained jump regressions.
Two initial test-oracle failures are retained: completion compared a different
query/tick, and a high-refresh display frame could contain no physical step.
Their observations were corrected without weakening the native assertions.
Fresh206SDKs, the complete current chain and normal206App checks remain pending.
The preceding205SDKs, full chain and reviewed normal combat case pass.

This does not complete original climb admission, inherited drop momentum,
rendered moving-handhold presentation or cross-client acceptance. Foot planting,
world materials, remaining resources and sandbox systems remain open. No campaign,
physical-device or original-PC runtime parity claim. Original data stays local.

## Core205 candidate: launch clearance and reload progress ownership

The native launch path now checks overhead clearance after trying an accepted
climb. The query uses the raised normal pedestrian body spheres and excludes
the character's own colliders. It runs at the animation launch boundary; the
existing launch speed, clip timing and motor response remain in use. The
no-animation input branch uses the same clearance query.

An actual normal-SDK combat test also found a completed shotgun reload still
showing its earlier progress notice. The independent server now keeps reload
progress in the inventory state and HTTP action reply instead of broadcasting
a timeless duplicate socket note. Errors and ordinary action notices remain.

The actual old/current server gate passes, and the native actual-owner matrix
passes 39 current cases with 12 differences reproduced in unchanged old owners.
These are focused source/physics results. New build 205 SDK builds, the full current
regression chain and repeat normal app acceptance are pending. The failed build 204
combat case is retained and has not been promoted to acceptance or published.

Special original pedestrian collision exceptions, the forward climb-jump
variant, complete floor/sole contact, remaining physics/AI/resources and
original-PC runtime parity remain open. No 1:1 or complete-game claim.

## Core204 living-target and fallen-body admission — focused checks passed

Current living-target queries require positive current and displayed life,
cleared passive state and an on-foot role. Ordinary targeting, instant/stream
fallbacks and weapon effects use this query. Melee preserves fallen bodies
for ground strikes and excludes them from normal strikes. Rendering and radar
retain their full roster; vehicle body and seat queries retain their owners.

The unchanged preceding owner reproduces127 differences across423 authored
frames and a normal corpse strike. Its life identity already resets motion on
death/revival. The first new harness incorrectly requires delayed health
windows; that failure is preserved and the reset is unchanged. The corrected
witness and all five current focused gates pass:3,325 packet/scene/query checks,
ordinary resolution,253 shot checks,28 actual melee dispatch checks and156
controller dispatch checks. Source-bound adapter analysis and16 controlled
cases establish the separate living-target/fallen-body pools within that
adapter; they do not establish retail execution.

Fresh204SDK builds, the full current chain and normal204App checks remain
pending. The preceding203fresh SDKs, full1,577-input physics/audio/transport
chain and four normal Simulator cases pass. All30saved captures are reviewed
after cleanup. Standing/crouched CPU minima are+0.0429821/-0.0293808m relative
to sampled static floor. A real male01 raw/prepared rig pair and captured-blend
replay reproduce both minima exactly and match all1,166 geometry points per
pose using the same native pose code. Sole contact, independent original
pose behavior, other models and retail/hardware fidelity remain unverified;
no global height correction or1:1 claim follows from these measurements.

## Core203 passive-player interaction admission — validation in progress

Remote player rows now retain the protocol's strict numeric passive flag.
The renderer reads protection from the latest row while preserving buffered
movement and visible actor state, including duplicate motion timestamps.
Ordinary shot resolution, instant/stream targeting and weapon-effect queries
exclude protected living targets. Melee separately preserves fallen bodies
for ground strikes. Rendering, radar and actor fire keep the full visible roster. The independent server publishes its authoritative flag.

Actual preceding-source packet/resolver and isolated server-row witnesses
reproduce the missing protection. Current focused server, motion, ordinary
resolver, shot emission, melee, armour and occurrence checks pass. A real
native HTTP/WebSocket client and browser-style second protocol peer observe
normal server passive actions off/on/off with position and vitals preserved.
Initial test-carrier compile and missing-placement-owner failures are retained;
the corrected carrier supplies an explicit headless placement owner without
weakening production admission. Native SDKs, the complete current chain and
rendered application checks for this batch remain pending. A later review
found that the initial shared filter also excluded protected corpses. The
actual packet/scene/melee witness reproduces that regression, and the corrected
query passes both rendered-state and no-renderer fallback regressions. The
in-progress source run was intentionally stopped for this correction; new
SDK builds and a complete current source run are required.

This is passive-metadata and interaction admission, not complete protection.
Spawn shields, timed ghost lists, race exclusions, vehicle collider/occupant
protection and actor fire contagion remain open. The preceding build's three
jetpack cycles return to foot jump/walk without observed published half-turns;
stills cannot establish every rendered transition. Jetpack grip posture and
crouched foot contact need stronger original/rig comparison before adjustment.
No original-PC, external-server or 1:1 accuracy claim. No story campaign.

# Core GTA San Andreas gameplay parity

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

## Core192–193 HUD resource and shared traffic clocks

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

## Core189–191 NPC transition and event clocks

Native application build189 and independent server changes throughCore191 form
an earlier verified source batch.

Native pedestrian pose time now follows observation boundaries. New hit/down
states begin at receipt rather than inheriting the preceding display interval;
fractional intervals retain their ownership without advancing twice. Rider
handoffs reset that clock. Persistent head visibility also applies at stream-in,
and a late first death cause can correct the existing clip without resetting its
phase or the later get-up orientation. Authored backend-packet/native-controller
checks cover fixed and irregular display schedules, late and split observations,
repeated metadata, invalid clocks and lying rider handoffs. These are independent
contracts, not original executable timings.

Both native SDK builds and the complete selected regression chain pass. The
verified native bundle completes a normal Simulator join, scoped NPC lifecycle
observation and menu/resource restoration; saved captures were reviewed. The
private scene uses owner-supplied original model/world resources with explicit
scripted idle/streaming and an owned acknowledged shooter. It does not establish
native aiming, full ambient AI, physical-device behavior, audible output,
continuous animation fidelity or retail parity. Existing installed resources and
meaningful settings survive the update and normal test flow.

The optional archived-policy test carrier now supports the current controller
interface and persistent visibility. An independent authored contract exercises
that optional path in the default regression chain, including delayed death
correction and recovery. The old carrier fails compilation as expected. Authored
rows are identified separately from real archived observations; compilation of
this path does not turn those authored rows into an original-game comparison.

Authoritative NPC movement also settles before flee, gunshot, injury and death
events. Panic expiry splits the running/walking interval at its deadline;
repeated or backward clock samples cannot replay motion. Hit clearance and range
checks observe the settled target. The old source reproduces event, deadline,
shared-actor, clock and stale melee-range failures. Analytical task/producer and
actual backend handler checks pass with authored pavement/geometry boundaries,
alongside retained lifetime, body-part, protocol and complete selected checks.
The existing catch-up cap and independent movement parameters remain explicit.

These changes improve independently implemented core correctness. Complete
original NPC/traffic/police AI, density/model-group policy, cumulative vehicle
damage authority, external-server coverage, full original resource/runtime
support and comprehensive original-game comparisons remain open. Only independent
source and qualified notes are public; original resources, derived data,
measurements, captures and private ancestry remain local.

## Core186–188 population configuration, lifetimes and hit metadata

Population preparation can optionally derive zone settings from an owner-supplied
classic main.scm. A bounded typed parser admits only a statically verified literal
configuration block, without running or reconstructing campaign missions. Zone
keys, shared settings, short bounds and lookup follow the primary source-level
references; original executable behavior is not established by those references.
Original-derived tables stay local and the original v1 output remains unchanged.
Authored miniature-script/lookup/CLI tests and independent local static comparison
pass. Original density and model-group activation remain separate requirements.

Pedestrian retention now uses the same distance as publication and local spawn
counts. An invisible outer ring can no longer occupy shared capacity indefinitely;
another nearby observer still preserves the exact actor. The previous source
reproduces the stall. Authored boundary/lifetime tests and two real loopback
WebSocket scenarios pass, including streamout, replacement and disconnect.
Their pavement and geometry are authored boundaries, not a rendered world test.

Accepted ordinary shot body parts now reach the pedestrian reaction state and
supplemental packet. Later claims cannot replace the accepted ticket metadata.
Unrepresentable legacy/absent pieces retain the old torso fallback. Damage,
ammunition and range/visibility authority remain unchanged. The previous source
loses admitted head metadata; current actual handler/task/packet checks pass.
Actual backend-produced bytes also pass through the complete native decoder and
common animation owner at several display rates, including its existing terminal
head visibility result. This uses authored clips, catalog, graph and transport/
geometry boundaries; it does not establish rendered rig or retail accuracy.

The full Core187 selected physics/audio/transport regression chain passes. The
Core188 metadata change passes its affected handler and native pipeline checks.
All native product inputs retain the accepted Core182 SDK/App sources. No new
App/SDK, rendered-world, physical-device or retail acceptance is inferred. Full vehicle damage
authority, original population density/groups, complete NPC/traffic/police AI,
external-server coverage and exhaustive core gameplay parity remain incomplete.
Only independently authored source and qualified implementation notes are public;
original resources, derived data, measurements, captures and private ancestry stay
local.

## Core184–185 condition ownership and NPC resource admission

Registered vehicle rows now publish their authoritative condition consistently.
Normal, pending and terminal parked reports follow the current registered hull
only within the same vehicle and driver-claim lifetime. Later collisions cannot
be reversed by a retained exit snapshot, and a replacement cannot borrow that
old stand-in. Empty unattended predictions cannot clear accepted damage; actual
paid repairs still create their correct fresh condition.

Three retained previous-source witnesses fail. Focused handler, real loopback
HTTP/WebSocket and complete native URLSession receiving cases pass, including
baseline, queued driving, parking, later motion and replacement. Native product
inputs remain identical to the accepted Core182 SDK/App. The complete Core184 selected physics/audio/transport source chain passes.
Core185 resource-specific checks pass separately. No new rendered App, browser,
hardware or original-retail accuracy is inferred from these transport cases.

NPC population preparation and server admission now require structurally matching
prepared mesh/atlas-header/skeleton families. Newly generated profiles bind the
index, navigation and selected family files to source hashes. Explicit model
selection requires every requested civilian family. Existing owner-local aliases
remain supported. Authored malformed-family, CLI and actual loader tests pass;
retained original-resource admission also passes without altering the sources. A separate offline original-world task probe
also runs the existing independent NPC tasks over original navigation and
collision; its packets are in memory, without a rendered client.
These checks do not decode pixels, reconstruct bind poses, sample animations or
establish a GPU draw. Legacy profiles validate current families without a
historical source-hash guarantee.

The cumulative local/server vehicle-damage ledger, full vehicle weapon damage,
original population groups/zone/time density, client-wide model availability,
complete NPC/traffic/police AI and retail gameplay accuracy remain incomplete.
Original assets, derived tables, measurements, recordings and private Git
ancestry remain local. Only independently authored source and these qualified
implementation records are published.

## Core180–183 — shared road traffic and lifetime admission

An opt-in independent-server road population now uses verified prepared road
and vehicle identities. One fixed simulation clock owns shared traffic, bounded
route following, braking for nearby obstacles, oriented body footprints,
publication interest and stopped-car transfer into the normal registered vehicle
permission system. The native client negotiates traffic separately from
pedestrian capability and revokes pending callbacks when its session changes.

Spawn admission checks body-length static rays, model-origin offsets and
endpoint support on slopes before a lifetime appears. Unobserved stopped cars
release the population budget after the existing timeout. Previous-source
witnesses and focused source/transport regressions are retained locally.

Both unsigned native SDK products and the full selected physics/audio/transport
source chain pass. Earlier dedicated Simulator cases cover retained resources,
normal joins, grouped firing, scope rendering and original-model traffic draws.
The current touch HUD includes a negotiated traffic-only entry target and shares
its range/capability predicate with the actual action. Previous source fails the
traffic-only visibility witness; the current branch passes 20 authored checks.

A dedicated normal-touch Simulator case verifies traffic-only entry after real
AI braking for an ordinary registered roadblock, server driver permission,
shared compact/registered identity, normal reverse/park/exit/reentry and claim
release on disconnect. Both
protocol observers receive the handoff. This is not a rendered browser case.
Current shoreline test results and remaining limitations are maintained in the
parity checklist; they do not establish every water state or original timings.

This remains an independent traffic foundation. Original zone/time/model
distribution, signals, intersections, complete avoidance and crash physics,
moving-car jacking, NPC driver egress, vehicle damage and police remain open.
A protocol observer is not a rendered browser test. No complete traffic AI,
hardware performance or original-PC retail parity is claimed. Original resources,
measurements, captures and private Git ancestry remain outside this repository.

A separate normal-touch Simulator shoreline case observes all seven supported swim actions, oxygen consumption and recovery, return to dry ground and a subsequent foot jump. Saved captures and received movement samples are reviewed separately. It uses one controlled initial shoreline spawn and actual subsequent input; it does not establish original-PC swim timings, underwater animation fidelity, exact camera behavior or hardware performance. The first short-return scenario remains a recorded failure; a longer return gesture completes the actual shore transition.

Original population group, cycle and zone resources now have an independent local decoder and preparation command. Fifteen authored tests and retained original-data decoding/addressing pass. These tables are not yet activated in native or server population policy; full original density, zone assignments, model admission and NPC AI remain open. Generated original-derived data stays local.

## Core178–179 — scoped native display, scope and contact acceptance

Local foot rendering and camera follow now interpolate fixed-step display
history and vertical easing. Physics state, velocity, network positions and
shot-marker feet retain their committed boundaries. Focused source regressions
cover 30/60/75/120/144 Hz and reproduce the previous high-refresh defect.

The scope mask covers the full game window, including partial redraws. Bounded,
checksummed diagnostics retain complete submitted-pose records, including the
maximum slash-heavy payload case. No generic gravity or character-height offset
was changed to compensate for incomplete contact evidence.

Both unsigned SDK products and the full selected physics/audio/transport
regression chain pass. Dedicated Simulator cases pass normal development and
installed-resource joins, grouped pistol/shotgun firing, reload and far-target
scoped shooting. Original characters, HUD resources, real server settlement,
settings and installed metadata are retained. All 26 selected saved stills are
reviewed, and 16 complete contact records are decoded. Earlier failed attempts
remain preserved locally; later passing cases do not relabel them.

These cases establish limited integration scopes. Stable CPU contact records
are not visible-sole measurements. Continuous animation and display behavior,
complete vehicle/world interactions, ambient AI, physical-iPhone performance and
original-PC retail equivalence remain open. Original resources, captures and
private history remain outside this repository. No complete-game or 1:1 claim
is made.

## Core176–177 — scoped input, resource and flight acceptance

Positive foreground render hitches retain held input and touch aim while
skipping excess simulation time. Clock reversal and existing focus/modal
ownership loss still clear controls. Successful reloads use their owned HUD and
animation feedback without leaving a generic progress message after completion.

Core176 passes both SDK products, the full physics/audio/transport source chain,
four normal resource-preserving joins, six grouped ordinary-shot markers and a
separate scoped far-target case. The latter confirms the original distant actor,
source delivery, ammunition, damage and retained touch aim. All 26 selected
captures are reviewed. The older Core173 far-target failure remains recorded;
it is not relabeled by this newer case. Scope captures also demonstrate exposed
world strips outside the shortened HUD mask; that presentation gap remains open
in this verified build.

Native setup prepares source-resolution weapon icons before indexing. Repeated
preparation verifies current definition/TXD and output identities before reuse;
changed or corrupt output fails without replacing the retained generation. Ten
authored tests pass. Persistent installed icon-package updates remain unverified.

An isolated, explicitly supplemental pedestrian identity admits the user's
original Maccer model without mislabeling it as a retail IDE entry. Genuine
collision inventory regeneration, complete native rig admission, original
material/GPU checks and normal original-model drawing pass in the unchanged
Core176 app. The normal four-join case retains resources and settings. Selected
captures confirm original artwork; resources and supplemental local configuration
are not distributed in this source repository.

Separate normal-input jetpack cases cover short forward takeoffs and a stronger
vertical-thrust, held-brake, descent and landing sequence. The stronger case has
airborne packets during braking/descent and sampled landing headings without a
half-turn. Post-case samples also show a steady
airborne interval during each held brake. All 32 selected flight stills across
the two cases are reviewed. These samples do not rule out subframe animation
faults or establish original-PC flight timing. The first case's nominal hover
and descent phases were grounded, so that case alone does not verify them.

Standing/crouched feet remain visually questionable. Old contact log records
were truncated; a separate read-only debugger attempt failed to decode its array
and detached cleanly. No incomplete measurement supplies a guessed height fix.
Vehicle hierarchy timing, full vehicle-health authority, browser/native combat
accounting, continuous animation, device performance and original-PC fidelity
remain open. No complete-game or 1:1 claim is made.

## Core173–175 — combat ownership and original HUD resource support

The independent server negotiates grouped ordinary shots with compatible
native clients. One firing marker spends one cartridge and sequence; each
admitted target group settles once. Player damage uses the server's catalog,
world/life/coverage checks and accepted strike metadata. Vehicle hit reports
still do not supply complete vehicle-health authority. Older browser and
legacy adapters retain their own accounting and protocol limits.

Vehicle queries refresh admitted bodies and nominal tyres through the shared
read-only transform producers. Actor/registry lifetimes, resource identity and
compact-vehicle promotion fence completed geometry. A shot query never advances
physics or animation. Model-local hierarchy/visibility and human manually
followed poses remain tied to their last completed presentation phase.

The HUD clears superseded weapon images, rejects stale source completions and
reuses loaded requests. An optional local converter prepares original HUD
sprites at their source resolution and adds them to the prepared resource
index. It requires the user's original files; those files are excluded from
this repository. Preparing a resource is separate from verifying its use in
the running app and after a persistent resource update.

Both Core175 SDK products and the complete current physics, audio and
transport regression chain pass. Normal Simulator acceptance covers four
retained-resource joins, walking, Taxi driving and entry/exit. A separate
normal-input firing case accepts six pistol/shotgun emissions, server-owned
ammunition, an authored target hit and an original vehicle-hull report. The 21
selected passing-case captures are reviewed; checked resources and preferences
are preserved and owned test processes stop. The earlier firing fixture failure
remains recorded separately from the unchanged-app passing retry.

Original pistol and shotgun HUD artwork is visible through the controlled
resource HTTP route. Persistent icon-package update acceptance is still open.
The earlier scoped far-target case also remains failed: no final distant hit
or stock-model draw was accepted. Source-only range tests do not establish
that App behavior. Crouch contact, complete vehicle authority, browser/native
accounting, physical-device performance and original-PC fidelity remain open.
No complete-game or 1:1 claim is made.

## Core170–172 — ordinary combat and retained-world integration

Human shots reuse bounded native bullet presentation with distinct source
ownership and original effect resources. Remote struck metadata feeds the
existing original-animation controller. Local ordinary fire selects typed
live foot targets, current vehicle/occupant bounds and loaded collision, with
source/session cleanup and explicit unknown-world blocking. Presentation
remains separate from authoritative damage.

The full current physics/audio/transport source chain and both native SDK
products pass. Controlled Simulator cases cover four normal joins with
retained resources, compact traffic/bike/NPC lifetimes, and normal-input pistol
and shotgun fire. Own-fire acceptance includes an authored head report,
crouched vehicle report, real reload inventory changes and subsequent fire.
All 62 captures are reviewed; resources/preferences hold and owned processes
stop. Historical selector, fixture and Apple-runner failures remain recorded
separately from the passing retry.

This is scoped acceptance, not original-PC or complete-game parity. The NPC
handoff is partly obscured. Weapon-icon coverage, reload text, crouch contact,
vehicle health authority, browser/native shot accounting, audible effects and
physical-device performance remain open. New development must preserve these
limits rather than treating a passing source gate as retail verification.


## Traffic rider falls and NPC continuity

Compact motorcycle riders now retain original fall phases, completed down
poses and compatible-model animation ownership. Detached drivers and retained
passengers have separate lifetimes. Completed drivers can hand their pose to
an existing server NPC while preserving authoritative state and actor identity.

Both SDK builds, the current uninterrupted source regression chain and normal
four-join plus controlled bike/NPC Simulator cases pass. All 41 captures are
reviewed; visible fall/retention/expiry/removal has scoped acceptance. The NPC
handoff has an actual draw receipt but is partly obscured in its capture.
Selected archived-policy and original-resource endpoint comparisons do not
establish retail gameplay fidelity. Registered passenger transfer, broader
traffic AI/physics, quality-dependent budgets, gun/look/voice behavior and
unobstructed handoff visuals remain open.

## Core156/157 — current metadata and coherent remote feet

Core156 admits scene metadata only for the current resource source and latest
request, including independent child-load ownership. Full selected source,
both SDK products and retained-data four-join Simulator acceptance pass. It
does not establish a normal-UI overlapping-reload trigger or atomic multi-table
resource replacement.

Core157 replaces packet-stepped pedestrian roots with bounded receipt-clock
presentation shared by drawing, poses, targeting and radar.1454 portable checks
and24 actual archived interpolation-kernel cases pass. Full selected source and
both SDK products pass with232 app/build inputs held. Normal retained-data
four-join gameplay passes, followed by a separate real open.mp session with one
rendered native app and an authored headless peer. Remote walk, pause/resume,
local input and disconnect are verified; all18 selected captures are reviewed.
Resources/preferences remain held and owned test services stop.

The retained carrier compile failure and rejected initial peer installation ID
remain explicit. This does not establish two rendered clients, browser/native
vehicle/combat parity, hardware performance or original retail1:1 accuracy.
See the [remote motion record](../research/gameplay/CORE_REMOTE_MOTION_157.md).

## Core155 — bounded visual world streaming

Visual WRL2 decode, base PNG decode, Metal allocation and bounds preparation now
run on one bounded utility worker. The current detailed cell takes priority;
obsolete visual and collision intents retire before new acquisition. Mesh
admission stays with the scene owner and retains source/request fences.

The focused visual/Metal and collision gates pass 74 and 50 checks. Unchanged154
fails the new queued-intent oracle. Three owner-local cells preserve complete
GPU geometry bytes, decoded base pixels and metadata; all 327 available base
cells fit declared bounds without downscaling. The complete selected source
chain, both SDKs and payload checks pass with 231 App/build inputs, 20 captured
test inputs and 39 dependency files held. A normal retained-data Simulator case
passes (495.511s, one executed case, zero failures): streamed skins7/2/0,
Taxi/camera/exit/jump, then installed CJ0 movement/camera/jump/menu restoration.
Twelve full captures are reviewed. Actual owned-server logs confirm movement on
all four joins and driver entry/exit. Installed world/collision/CJ require no
HTTP fallback; resources/settings hold and owned services stop afterward.

The initial fixture compiler rejection remains retained. Host preparation and
static captures do not establish rendered frame times, retail camera/animation
accuracy or hardware behavior. Parser scratch/input bytes are additional to the
prepared-resource budget. Original assets, full captures, raw measurements and
private history stay local; complete game and ambient-simulation parity remain
open. See [streaming scope](../research/resources/CORE_SCENE_RESOURCE_LIFETIMES_153.md#bounded-visual-world-preparation-155).


## Core154 bounded city collision preparation — scoped source and app acceptance

City-cell transfers and CPU preparation now have one active serial owner and
up to32 queued descriptors. The shared bounded transport limits each response
to16MiB. Spatial lookup construction, SCL2 decoding and physical mesh grouping
run on a utility worker from immutable material/fallback snapshots. Only the
existing main-thread owner registers native colliders. Source/request fences
remain in force; a changed material snapshot must be prepared again.

The actual worker passes49 authored scheduling/physical checks, the composed
renderer passes41 floor/source checks, and the source-owner carrier retains
all32 checks. The historical source still fails its intended obsolete-loading
oracle. A matched host Debug comparison preserves225 CPU/Rapier height,
surface and material samples across three unchanged owner-local cells. Main
work measures235–404ms before and26–55ms after, while CPU preparation moves
to the worker. This is not a rendered or physical-iPhone frame-time result.

Initial fixture momentum and diagnostic compile failures remain retained.
The complete selected Metal/physics/audio/transport chain passes (1015.34s),
with all230 App/build inputs and17 captured test inputs held. Four original
rigs, stock HTTP/Metal/Rapier, project, host and layout gates also pass. Both
SDK products subsequently pass (universal Simulator490.6s; arm64 iPhone
Release510.3s), with230 product inputs,39 dependency files and14 private menu
files held. A normal retained-data Simulator case then passes (512.35s, one
executed test, zero failures): development skins7/2/0, Taxi/camera/exit/jump,
followed by installed CJ0 walking/camera/jump without CJ or collision HTTP
fallback. Twelve reviewed captures retain original character textures and show
a rear-to-front camera response. Actual owned-server logs confirm movement on
all four joins and driver entry/exit. Resources/settings hold and owned test
services are stopped. Original camera curves and full seated-pose quality
remain unverified. Native
collider registration and explicit deferred-metadata rebuilds still have
synchronous cost. Original-PC parity, hardware behavior, full ambient
simulation and every other unmeasured checklist row remain open. See the
[streaming record](../research/resources/CORE_SCENE_RESOURCE_LIFETIMES_153.md#bounded-city-collision-preparation-154).


## Core153 camera and physical cell lifetimes — scoped source and app acceptance

Per-invocation camera tokens reject queued obsolete publications and preserve
reentrant request ownership. Source- and request-bound city collision loads
reject old geometry/retry/loading side effects and retire only their own CPU
and physical cells. The old sources fail their intended request-ownership
oracles; current camera and actual SCL2/ground/Rapier gates pass 26 and 37
authored checks. The initial fixture naming compile rejection remains retained.
The corrected combined Metal/physics/audio/transport follow-up passes
(976.53s), with all 229 App/build inputs and 14 test inputs held; project,
hosting and layout gates also pass. The initial combined carrier compile
failure remains retained. Both SDK products subsequently pass (Simulator
502.1s; arm64 iPhone539.7s), with the source/dependencies/owner menu held.
A normal retained-data Simulator case subsequently passes (433.56s, one
executed test, zero failures), covering three skins, Taxi entry, camera input,
exit, jump/landing/walk and menu restoration. Nine reviewed captures retain
original textures; the front car view shows the driver head/upper torso, with
lower limbs obscured. Actual owned-server logs confirm all three skins move
and on-foot/Taxi-driver/on-foot transitions. Settings/resources remain held and
owned processes are stopped. Camera trajectory, physical-device and retail
accuracy remain unverified. See [scene source ownership](../research/resources/CORE_SCENE_RESOURCE_LIFETIMES_153.md).


## Core152 original pedestrian admission — scoped source and app acceptance

Original stock families now enter the native resource owner by exact identity,
with source/request fences, conservative standalone GPU reservation and actual
resident charge. Full rig/skin equivalence gates preserve existing pose and hand
relationships; compatible same-source arrival preserves animation captures.
Focused resource, original-pair and stock HTTP/Metal/Rapier checks pass in their
stated scopes. The full selected Metal/physics/audio/transport chain passes
(945.95s), with229 App/build inputs and nine changed test inputs held;
project/hosting/layout gates also pass. Both SDK products pass (Simulator
508.6s; iPhone511.1s), followed by one normal retained-data three-skin
join/walk/camera/Taxi/exit/jump/menu case (423.37s; a separate zero-test Apple
runner rejection remains retained). An actual original male01 encode and six
reviewed captures establish the scoped original/fallback/CJ integration; the
rear car view does not establish unobscured seating pose quality. All metadata,
original files and native preferences hold; owned QA processes are stopped. Maccer retains the existing converted fallback because this stock
catalogue lacks its original IDE row;45 unresolved native skins remain open.
The raw material path preserves original inputs and differs from the older
converted prelight approximation; retail/timecycle parity is not claimed. See
[resource admission and limits](../research/resources/CORE_STOCK_PEDESTRIAN_RUNTIME_152.md).



## Core151 imported-character scene fog — scoped source and app acceptance

The native CJ/custom-pedestrian path now receives the environment already
configured for the actor. A separate skinned fragment applies clip-W distance
fog after the shared material operation and before blending. Every draw binds
its own environment; the disabled preview/interior path is explicit. Static
object uniforms and movement/network ownership are unchanged. Actual150 fails the intended half-fog pixel assertion;151 passes5424 scene/pixel
checks over32 skinned draws/14 Metal passes. The full selected Metal/physics/
audio/transport chain passes (854.5s), with227 App/build inputs and three
test inputs held. Both SDK products subsequently pass (Simulator470.7s; iPhone492.7s), as does
the normal retained-data151 case (one executed test, zero failures; the separate
zero-test runner rejection remains retained). Reviewed near-character captures
retain original CJ textures, objects/HUD/controls and the installed main menu;
distant fog values remain the GPU oracle's scope. Owned QA processes are stopped. This is not a verified retail or timecycle-lighting
claim. See the [scene record](../research/rendering/CORE_IMPORTED_CHARACTER_SCENE_151.md).



## Core150 native character material binding and stock rig preparation

The existing native imported-CJ/custom-skin draw now admits its bound original
textures and honors material, sampler, prelight, alpha and blending controls.
An actual old-encoder GPU negative and 70 current checks over 28 static/skinned
Metal renders distinguish the defect and repair. A bounded stock-rig CPU loader
passes authored and three owner-local original-family resource/GPU-byte gates;
it does not yet register ordinary raw pedestrians in gameplay.

The full selected Metal/physics/audio/transport regression passes (851.1
seconds), with all 227 app/build inputs and six captured test inputs held.
Host, project and layout gates pass. The normal149 baseline confirms a white
CJ silhouette despite all13 original files being requested. Both SDK products
subsequently pass (universal Simulator501.3s; arm64 iPhone501.2s), as does the
identical normal150 case (one executed test, zero failures; a separate zero-test
Apple runner rejection is retained). Reviewed captures show original CJ skin,
vest, jeans and shoes instead of the baseline white silhouette. Prepared/raw
metadata and native preferences are retained; owned processes are stopped.
Physical-device and matched original-retail results remain separate. Original assets and captures stay
local. See the [character resource record](../research/resources/CORE_STOCK_PEDESTRIANS_150.md).


## Core149 stock resource lifetimes

Asset-source changes and same-content installation repairs now retire obsolete
stock metadata, loaders, meshes, collision bodies and pending dictionary work.
Server object state and independently downloaded artwork retain their own
ownership. Delayed/reentrant callbacks cannot publish old resources or retire a
replacement request. Shared custom-artwork texture bindings survive retirement.
Authored owner and actual HTTP/RW/Metal/Rapier gates pass, as does the full
selected Metal/physics/audio/transport chain with all 226 app/build inputs held.
SDK, installed-app, physical-device and original-PC acceptance are separate.
See [source lifetime evidence](../research/resources/CORE_STOCK_SOURCE_149.md).


## 2026-11-20 — Rider presentation time and admission (148)

Five seated fallback paths and the remote-bike presentation owner now consume
valid active presentation time without the old shared 100 ms truncation.
Per-instance timestamps prevent precreation credit, repeated-draw credit and
offscreen catch-up debt. Rejected intervals hold time; nonfinite bike clocks
hold the last valid pose. The existing direct-delta algorithm bodies remain
unchanged, and physics/input/wire ownership stays separate.

Focused authored gates pass 3,081 checks, with actual old renderer/dispatch
failures at the intended elapsed-time and fresh-bike assertions. Current and
frozen-historical boarding gates pass 1,420/1,435 checks. The earlier full run
fails at its explicit old-cap requirement; its result is retained, the current
assertion now checks exact admitted time, and the historical capped witness
remains. The full selected Metal/physics/audio/transport chain subsequently
passes (745.7 seconds), with 226 app/build inputs held. Both SDK products,
archived direct-delta replays and normal installed Taxi/BMX scene checks remain
separate gates; completed results are recorded in the release PR.

Thirteen original-reference replay imports now resolve the relocated offline
helper. No original script bytes, fixtures or resources are published. Original
retail easing curves, physical-device hitch behavior, ambient simulation and
full gameplay parity remain open. See the
[rider presentation record](../research/vehicles/CORE_VEHICLE_PRESENTATION_122.md#rider-presentation-intervals-148).


## 2026-11-19 — World surface ownership and mixed transparency (147)

Detailed world cells now validate and use their solid/clear index split, with
opaque cutout depth writes and separately deferred clear surfaces. World clear
cells and vehicle parts share a stable back-to-front phase. Each native vehicle
packet binds its complete paint ABI after a world phase changes fragment slot 3.
Focused authored Metal/owner gates and all 311 owner-local cell partitions pass;
the old vehicle encoder fails the new binding regression. The full selected
Core147 Metal/physics/audio/transport chain and host/project/layout gates pass
with all 226 app/build inputs held. SDK and normal installed-scene acceptance
remain distinct; completed results are recorded in the release PR.

The actual archived material factory confirms double-sided single-pass clear
surfaces. This closes a demonstrated browser/native difference, not retail 1:1.
Water/particle/legacy-object ordering, intersecting surfaces, purple materials,
ambient pedestrians, traffic and police remain open. See the
[implementation and evidence scope](../research/rendering/CORE_PED_RENDERING_119.md#world-surface-phases-and-mixed-vehicle-transparency-147).


## 2026-11-19 — Detailed-world high-resolution resources (146)

The native parser and renderer now consume the archived world's plus-one HD
image table. Available 256px images retain their pixels in bounded Metal array
slices, with hardware repeat/minification and per-layer base fallback. The
producer prepares optional HD PNGs; existing installed base resources remain
usable. One central cell is admitted at a time, with bounded transfers, a serial
latest-intent worker and source-fenced publication.

The full selected Core146 physics/audio/transport/Metal chain and a separate
311-cell native resource/186-image GPU readback audit pass. The owner
archive still lacks 52 declared interior HD source files. Full-chain, SDK and
normal installed-scene acceptance remain separate; original PC stored mips,
full world materials, ambient simulation and retail parity remain open. See the
[resource and memory scope](../research/rendering/CORE_PED_RENDERING_119.md#detailed-world-high-resolution-images-146).


## 2026-11-19 — Native-size vehicle image families (145)

An explicit VPC3 path preserves archived vehicle base-image dimensions and exact RGBA pixels, replaces fixed-square atlas sampling with bounded native-size Metal images, and connects hardware wrapping/filtering and explicit generated mip chains. Per-part image/lamp selection, paint, damage, node transforms and deferred transparency remain independent; legacy VPC2/WRL2 behavior is preserved. The prepared installer validates the new format through the same native geometry/image contract. Host setup selects both ordinary and working native families.

Focused authored checks pass 2,132 native/GPU assertions over 1,296 renders plus thirteen converter checks. All 212 owner-local families pass source pixel and native GPU readback checks, with unchanged geometry after the format marker. No served owner files were replaced. The full selected Core145 chain passes with physics, audio, transport and required Metal gates; SDK and normal installed-game acceptance remain separate; original stored mips, retail fidelity, known world/material gaps and ambient simulation remain open. See [vehicle texture scope](../research/vehicles/CORE_VEHICLE_PAINT_105.md#native-size-vehicle-images-and-hardware-sampling-145).


## 2026-11-19 — Legacy gravity and airborne force ownership (144)

Initial and updated legacy server gravity now reach the native force owners through typed, generation-fenced events. Context changes preserve pose, momentum, camera/input ownership and fixed clocks. Foot, driven and promoted vehicle forces use the normalized scalar once; remote poses remain authoritative. Spawn/spectator lifetimes retain the value and disconnects retire it. A demonstrated low-gravity airborne-bike rest clamp is corrected for this profile, preserving the nil browser baseline.

Focused checks pass for actual native wire/lifetimes, real C/Rapier force owners and display rates from 15 to 144 FPS. The full selected Core144 chain passes with physics, audio, transport and required GPU gates. Two native profiles also pass owned-server gravity phases and physical sync; SDK and installed-game acceptance remain separate; special-task tuning, inverted contacts and retail fidelity remain open. See [gravity scope](../research/movement/CORE_PHYSICS_AUDIT.md#legacy-server-gravity-144).


## 2026-11-19 — World materials and native texture sampling (143)

World tiles now have a dedicated additive-prelight material, preserving existing model shading. A pre-existing v2 atlas repeat-edge discrepancy is repaired with bounded original-size Metal texture arrays. Ordered material runs, body-part ranges, static/baked/skeletal bindings, source fences and failure recovery remain explicit. Focused actual-GPU evidence passes 6,157 checks over 7,155 authored renders, with separate pure-plan and literal owner tests. The original hardware-sampler comparison still uses its original edge inputs and tolerance.

This establishes the scoped renderer/resource behavior, not 1:1 retail visual or gameplay fidelity. Full regression, SDK and normal installed-game results are tracked separately. Native mip chains, sharp-map/glass coverage, ambient AI and other checklist gaps remain open. See [material and sampler scope](../research/rendering/CORE_PED_RENDERING_119.md#material-ownership-and-native-pedestrian-samplers-143).


## 2026-11-19 — Original navigation foundation (142)

An explicit Game Files action now decodes verified original pedestrian and vehicle navigation data and performs nearest-node and route queries. The native loader checks copied bytes and source/content/selection/generation identity, closes leases after each bounded read, supports cancellation and survives screen dismissal. The new source gate runs authored DAT fixtures through actual raw-store, lease and coordinator implementations; its lifecycle fixture passes 252 checks. Existing file-management and bounded ISO tests pass 67 and 23 checks.

This establishes a resource/query foundation. It does not implement ambient pedestrians, traffic, original CPathFind route policy, dynamic road changes, lane following, signals, population ownership or police. No local actors are inserted into external multiplayer worlds. SDK and normal installed-menu acceptance are recorded separately in the navigation release PR; original-game behavior and retail parity remain unverified.

## 2026-11-19 — Self-host breathing lifetimes (140)

Fresh independent-server connections now reinitialize the native oxygen pool once per accepted connection namespace. Disconnects and duplicate notifications do not grant air, and the operation preserves movement, facing, stamina, health and animation state. Legacy SA-MP/open.mp and the original browser-world adapter retain their own lifecycle semantics.

The native local swim forecast owns the breath display during gameplay. Older HTTP world snapshots still update the radar but no longer overwrite current breath or surfaced recovery. Accepted acknowledged respawns now start a new server oxygen clock, preventing time spent dead from consuming the new life's pool.

Focused authored evidence passes 88 literal native-method checks and 175 actual-backend/Peer checks. Actual emitted server health ACKs traverse the native consumer with pending fall and impact predictions; drowning preserves armour and does not consume their sequences. Executed historical callback/HUD variants fail at the intended assertions, and the old server reproduces the dead-time charge. Early harness errors remain retained locally.

These results establish the stated source/virtual-transport behavior. Full current regression and SDK results are tracked separately. Real-time network loss, rendered breath/drowning acceptance, physical iPhone behavior, classic retail lung/stat curves and matched original-game timing remain unverified. The server's existing 0.5-second catch-up cap and arrival-state sampling policy remain explicit limitations.

Priority override, 2026-11-15: complete and validate the core game before
advanced roleplay, character creation, voice, ZPhone, gangs or territory work.
The roleplay foundation remains on its separate worktree. This checklist is a
verification ledger, not a claim that an independent engine is already 1:1.

## Evidence rules

1. Original GTA San Andreas is the gameplay target. A versioned, legitimate
   retail runtime recording/test is the strongest evidence of feel and timing.
2. Rockstar's published controls/update notes establish documented behavior;
   they do not establish every numerical physics or animation constant.
3. Public reverse engineering is supporting evidence and must be labeled as a
   community reconstruction. It is neither official Rockstar source nor a
   substitute for testing the original executable. No unlicensed implementation
   is imported from gta-reversed.
4. Archived browser JavaScript/WASM fixtures establish compatibility with that
   browser client only. Existing golden tests remain regressions, not proof of
   retail San Andreas accuracy.
5. Native unit tests, integrated simulator observations, physical device tests,
   and browser/native multiplayer tests are recorded separately. Passing one
   does not imply the others passed. Physical DE reference captures and native
   iPhone movement/static-peer observations now exist; their limited scope is
   recorded in `docs/development/CORE_RETAIL_REFERENCE.md`. Physical controller acceptance and a
   matched retail/native replay remain open.

Reference sources checked on 2026-11-15:

- [Rockstar mobile update notes](https://support.rockstargames.com/articles/KlYrReNNBKJIkCUhUb0bR/grand-theft-auto-san-andreas-mobile-title-update-notes-android-and-ios): documented ramp/high-speed and frame limiter fixes demonstrate why FPS and transition tests matter; no physics constants inferred.
- [Rockstar mobile control positioning](https://support.rockstargames.com/articles/7oydRj1ymx0wPSC4eGG8S7/how-to-reposition-on-screen-button-controls-for-gta-san-andreas-mobile): reference for customizable touch layout.
- [gta-reversed jetpack task](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Tasks/TaskTypes/TaskSimpleJetPack.cpp): community reconstruction, behavior investigation only; not copied.
- [Plugin-SDK](https://github.com/DK22Pac/plugin-sdk) and its [zlib license](https://github.com/DK22Pac/plugin-sdk/blob/master/LICENSE): public interface/coordinate research. No retail executable bundled.

## Mechanic checklist

Latest bounded checkpoint: [Core111 acceptance and regression disposition](../research/validation/CORE_NATIVE_ACCEPTANCE_111.md).
Per-occurrence vehicle/cache ownership and local-foot fallback now have authored
reproductions, complete SDK builds, and separate normal passenger/own-Taxi
Simulator/browser acceptance. The initial broad regression remains149/166 PASS;
qualified followups and an invalidated historical false positive are recorded
separately. No checklist area becomes original-game verified by inference.

Current input audit: [Core112 touch/controller/camera ownership](../research/ui/CORE_INPUT_OWNERSHIP_112.md).
Actual source regressions correct blocked touch actions, controller rearming
and radial camera input delivery. Final SDK/runtime acceptance is recorded
separately from the initial build and the physical111 scene. Original controller
response curves and matched classic-retail gameplay still require verification.

Status: **audit** = implemented but original-game verification still required;
**gap** = known missing/approximate behavior; **fixing** = a reproduced defect is
being corrected. A row is only **verified** for a specifically named test and
platform, never for the entire original mechanic by inference.

| Area | Required cases and transitions | Current evidence / remaining work | Status |
| --- | --- | --- | --- |
| Coordinates | GTA Z-up ↔ physics Y-up; handedness; heading sign; model root versus actor heading; wrapped angles | Core102 proves the legacy1m CPed root/feet distinction. Core103 calibrates all212 vehicle origins/full rotations and verifies actual037/DL driver, observer, final park and respawn conversion. Full retail coordinate/movement comparison remains open | audit |
| Skin identity | Same network ID resolves to the intended character locally and remotely, independently of animation-list order | Core104 corrects the exporter, preserves265 model families and imports Maccer2. Actual lookup/network, desktop Metal and reciprocal physical iPhone/browser appearance plus short walk/release pass for wire7 and2. Browser/retail aliases,45 missing canonical IDs and128px atlas resampling remain explicit limits | audit |
| Walk/run | Analog magnitude, walk/run thresholds, acceleration/deceleration, start/stop, side/back direction, root distance against actual collision travel | Actual walk-modifier, acceleration/turning/strafe replay passes5,600 frames; retail timing and blocked-foot sliding need comparison | audit |
| Sprint | Held/tapped sprint, stamina, heavy weapons, crouch/aim restrictions, fatigue recovery | Core88 corrects underwater preparation, airborne/parachute recovery, dead-task guards and swimming control ordering against actual archived expressions; original stat curves and physical touch/controller timings remain unverified | audit |
| Crouch | Stand/crouch transitions, strafe, roll, restricted clearance, aim/fire | Archived motor/native movement use fixed walker/probe shapes. Retail stance clearance and transition feel remain unmeasured; no shorter capsule is assumed | audit |
| Turning | Idle turn, moving turn, shortest arc across ±π, camera-independent facing, idle after special modes | Final flight/swim facing is handed to foot once; rotated landing wire trace has0° heading jump; retail turning feel unverified | audit |
| Jump | Launch animation marker, speed carry, short/long jump, ceiling hit, air control, double-request prevention | Browser/motor fixtures; original-game jump height/timing not measured | audit |
| Fall/land | Ledge fall, hard/soft landing, slope contact, repeated tiny ground contacts, damage, death | Held-root release resets obsolete fall/contact history; native frame schedules15–144Hz agree. Regular native landing now applies the checked browser damage/death policy once; original hard/soft landing thresholds and damage remain unmeasured | audit |
| Climb/vault | Height bands, clearance, hanging, pull-up, cancel/drop, obstacle traversal | Core91 admits eligible slow vehicle ledges through the real animation/motor path;21,269 checks cover entry and complete low/high tasks. [Evidence/limits](../research/resources/CORE_CLIMB_ADMISSION_91.md). Entity-relative handholds follow carrier replacement/removal; rotating offset-mass-centre point velocity is corrected in 222. Retail hand alignment and original timing remain unverified | audit |
| Swimming | Entry from walking/falling/flight, breast/crawl/dive, underwater pitch/turn, breath/drown, shore/ledge exit | Swim steering/heading handoff, water-exit animation ownership and Core88 effort ordering are corrected; recovering breath remains visible after surfacing/shore exit. Original shore, lung-capacity curves and underwater feel remain unverified | audit |
| Animation | Correct IFP clips, root motion, timing, blending, reverse/strafe, arm/spine aim, hit/death, motion-mode priority | Real assets and browser fixtures; full retail blend/edge coverage outstanding | audit |
| Camera foot | Follow distance, orbit sensitivity, pitch limits, collision, recenter, scoped aiming | Fixed-step motion now owns crouch-camera stance across15–144Hz; normal camera golden remains unchanged; temporary reverse view preserves follow/aim history across2,016 reference frames. Close-camera/unknown-geometry policies are explicit; original feel unverified | audit |
| Camera vehicle | Enter/exit, reverse/look-back, roof/wall collision, bike/boat/aircraft, first-person | Browser camera fixtures pass; vehicle/foot/teleport histories reset together. Core109 isolates the driven dynamic-other query policy with8334 archived comparisons and11677 native checks; full rendered/retail behavior and physical-controller validation remain open | audit |
| Collision | Terrain, walls/corners, slopes, stairs, floor seams, dynamic bodies, ceilings, unloaded cells | Core90 corrects terrain/fork/trailer-support friction combination and five trailer supports. Held feet/capsule, sphere queries and whole-world camera/weapon rays retain existing coverage; original contact comparison remains outstanding | audit |
| Gravity/momentum | Original unit scaling, fixed-step integration, damping, jump/flight/swim handoffs | Avoid replacing original per-tick units with unrelated SI defaults; test accumulated time | audit |
| Reposition/reset | Teleport, respawn, interior transfer, vehicle reset, death/revival | Hard reset clears transient tasks, collision/solver and camera history; state transition regressions pass, full original edge coverage remains | audit |
| Jetpack takeoff | Ground request, equipped state, thrust, initial facing, collision | Test same heading and rotated takeoff at multiple rates | audit |
| Jetpack flight | Hover, lateral thrust, speed damping, pitch/bank, thrust up/down, stop, death/water | Browser dynamics fixtures; stale landed-canopy phase is cleared on jetpack takeover; retail force/feel still unmeasured | audit |
| Jetpack landing | Ground detection, preserve final heading, one landing event, foot animation continuity | Stale-cache overwrite and touchdown early return fixed. Simulator wire trace:195.569° flight turn followed by0° touchdown heading jump. Grounded removal is server-validated | audit |
| Parachute | Freefall, deploy, glide, turn, landing, collapse/death, water, consume once | Browser flight fixture; original timing/attachment coverage incomplete | audit |
| Car dynamics | Engine gears, torque, braking/reverse, steering, grip/slip, suspension, drag, collision impulse |212 model configs and browser fixtures; full original handling validation outstanding | audit |
| Vehicle appearance | Per-instance model/paint identity, parked/driven handoff, trim/glass preservation and working-part continuity | Core105 corrects generic material-slot/appearance loss for212 models with versioned VPC2 families; actual desktop Metal and fresh-host preparation pass. [Paint evidence/limits](../research/vehicles/CORE_VEHICLE_PAINT_105.md). Core110 corrects transparent vehicle ordering and ID-less driver appearance, with80 actual Metal,27 Rig/encoder and17 packet/cache/role checks. [Rendering evidence](../research/vehicles/CORE_VEHICLE_ALPHA_110.md). A normal110 Simulator passenger/camera/Exit/Jump case now shows both distinct occupants and near-side wheels in the stationary shared Taxi; [bounded acceptance](../research/validation/CORE_NATIVE_ACCEPTANCE_110.md). Other models, lighting, reflections, patterns and physical iPhone acceptance remain open | audit |
| Vehicle presence | One logical vehicle through pending entry, confirmed driver, exit, death, disconnect, persistence and late join | Core105 publishes the original row11 driver marker without deleting registry identity or creating a browser tombstone; actual archived manager, real HTTP/WS and native client tests pass. [Authority evidence/limits](../research/vehicles/CORE_VEHICLE_PRESENCE_105.md). Actual same-ID guest/taxi/drive/exit browser/Simulator acceptance passes within its recorded setup. Core107 adds native passengers and shared rider transforms. Core108 corrects pending browser driver cancellation; the actual native-passenger/browser-driver subflow follows the same ID for6.920m and exits normally. Its overall visual review times out; a separate recorded probe shows wheels and one cabin rider, without conclusively distinguishing both occupants. Core110 separately preserves the final fatal parked hull after immediate authority release, with303 actual HTTP/WS checks and accepted-entry native wreck/water replays. [Terminal completion bounds](../research/vehicles/CORE_TERMINAL_VEHICLE_110.md). Occupied carjacking and physical/retail acceptance remain open | audit |
| Car reset | Relocation/lift, wheel contact history, damage retention, drivetrain reset policy | Vehicle relocation rebuilds obsolete solver history while retaining damage; original drivetrain reset policy still unverified | audit |
| Vehicle boarding | Door/seat selection, moving targets, timed entry/exit, blocked door, cancel, death | Boarding cancellation releases door holds; promoted parked bodies are removed on ownership transfer. Invalid entry preserves the current chassis; Core99 adds the imported-hull/ground/door clearance search, missing-metadata placement and deferred collision-cell ownership. [Evidence/limits](../research/vehicles/CORE_VEHICLE_EXIT_99.md). Passenger exits, jacking and rollover crawl remain incomplete. Core95/96/97 add completed-wreck and lost-water release plus shared health ownership; see [combined evidence](../research/validation/CORE_GAMEPLAY_FOUNDATION_97.md) | gap |
| Bikes/bicycles | Lean, steering, wheel contacts, pedaling, reverse limits, fall-off, rider root synchronization | Core94 adds original weighted chassis-crash and contact-gated rollover ejection, directional native foot handoff and parked momentum. [Evidence/limits](../research/vehicles/CORE_BIKE_EJECTION_94.md). Core99 adds shared native exit clearance and deferred cell/ownership handling; passenger fall-off, retail and physical controller comparisons remain missing | audit |
| Boats | Water plane, buoyancy, wave pitch/roll, thrust/drag, shore collision, exit to swim | 17,339 water-surface reference queries match exactly; buoyancy/boat browser fixtures exist. Original runtime comparison remains outstanding | audit |
| Aircraft | Fixed-wing and helicopter lift/drag, surfaces/rotors, landing gear, ground contacts, stall, cameras | Native specialized solvers exist; fallback assists are approximations, not original parity | gap |
| Trains | Track constraints, forward/reverse, braking, locomotives and carriage transforms | Build 295 verified offline Streak boarding, 37 m of rail travel, braking and exit at Cranberry Station. The ISO supplied all four routes and six rolling-stock models. Train schedules, switches, derailment and retail handling comparison remain open. | audit |
| Trailers/towing | Compatible anchors, acquisition, two links, tow hook, release/break, ownership, contact suppression, momentum | Core88 adds confirmed two-link/truck towing, moving native joint anchors, source release conditions, hauled force selection and contextual controls. Native/server/legacy wire tests pass within their documented synthetic geometry boundary; original handling and live scene acceptance remain open | audit |
| Working vehicles | Hydraulics, forklift plates, dumper/dozer parts, tow hook, collision/query geometry and tool-state persistence | Core90 adds201 separate support meshes, source Float32 working poses and pedestrian carry queries to the existing six configured rigs/plates/spheres. Controlled golden, native physical and protocol tests are separate; live load carrying and retail behavior remain unverified | audit |
| Moving vehicle support | Body-local feet, platform yaw, slip, jump, momentum, boat decks, body replacement, remote attachment | Core90 implements separate support/carry ownership and integrates actual native queries, post-step presentation and browser-shaped attachment/detach. See [bounded evidence and limitations](../research/gameplay/CORE_MOVING_SUPPORT_90.md); rendered/device/retail acceptance remains open | audit |
| Combat aim | Hip/arm/whole-body aim, camera-relative yaw/pitch, moving aim, crouch, target line/occlusion | Shortest-arc gun yaw fixed; coherent event-time muzzle/target/LOS repair passes245 checks; actual per-hand muzzle replay adds600 frames/5,415 checks. Original aim feel and skeletal victim hitboxes remain unverified | audit |
| Combat fire/reload | Weapon cadence, reload cancel, empty clip, held trigger, weapon switch, recoil, projectile and hit events | Animation-owned emission and atomic ACK prediction integrated;3200 delayed frames and actual Swift HTTP/WS tests pass. Reload ACK duplicates no longer restart the same countdown; released pre-muzzle input is cancelled at native reload boundaries. Bounded receive-time credit now accepts 69,060 actual native animation events under the stated 15–144 Hz/20 ms jitter envelope; server reload/damage policies and precise recoil still differ/unverified | audit |
| Melee/damage | Combo timing, hit range/line, block, knockdown, hit reaction, death/revive | Core92 connects accepted local hits to real directional flinch/stun/death responses and publishes knock/get-up tags. [Evidence/limits](../research/combat/CORE_LOCAL_HIT_92.md). Core93 makes front blocks prevent authoritative damage and delivers each unchanged-health parry through a separate hit sequence. [Evidence/limits](../research/combat/CORE_MELEE_PARRY_93.md). Animation-marker melee and source-based reach remain integrated. Six original-data secondary style profiles and server style delivery are integrated with qualified host/device evidence above; exact special-task dispatch, fighting-style acquisition, weapons1–15 acquisition, damage policy for10–15 and full original victim/AI behavior remain gaps | gap |
| Weapon attachment | Hands/spine, dual wield, parachute/jetpack, vehicle drive-by | Event-time hand24/34 muzzle transforms match600 archived rig frames;53 original weapon/skill offset rows match; weapon46 spine placement and consistent carried/wire selection are covered by real-rig tests. Core88 removes fake utility-slot attacks and retains actual detonator/deploy actions. Camera/binocular functionality and drive-by remain incomplete | gap |
| Touch | Safe-area geometry, multitouch, release/cancel, context buttons, overlays, keyboard | Core106 separates the covered handbrake from brake/reverse. Real UIKit passes20574 checks across144 synthetic layout contexts and reproduces270 old overlap failures; actual full-game Simulator guest/taxi/touch/exit passes with distinct hittable targets and Jump restoration. [Evidence/limits](../research/ui/CORE_TOUCH_OWNERSHIP_106.md). Physical exclusive-input, simultaneous multitouch and retail response/deceleration remain open | audit |
| Device lifecycle | Gameplay keeps the display awake; background, replacement and final exit restore the prior policy | Core104 adds a token-owned idle policy,886 pure checks and61 extracted owner/lifecycle checks. Actual warning disappearance is captured. The318.782s harness-command-free interval and later resume/state changes lacked confirmed human isolation; controlled idle/continuity acceptance remains open and input/teleport suspicions are withdrawn | audit |
| Controller | Dead zones, press edges, disconnect, release-to-rearm, camera sensitivity | Core88 context bindings/dispatch pass3,833 checks, preserving work tools, towing release, radio, nozzle and normal controls. Disconnect/menu gates require neutral before rearming. Modern triggers and some contextual actions are explicit adaptations; physical controller tests remain required | audit |
| Keyboard/mouse | Held-key focus loss, mouse look, bindings, modifier and device-switch edges | Original PC defaults and context dispatch are audited; slot-ordered cycling and Alt walk are covered. Original-PC bicycle hop and pause key handoff are covered. Full original targeting and hardware acceptance remain gaps | audit |
| Timing |15/30/60/120Hz plus jitter, slow frame, foreground resume, fixed-step catchup | Slow frames retain elapsed time with bounded updates; suspension uses a separate policy; frame-schedule regressions pass, device performance unmeasured | audit |
| Multiplayer | Local input immediate, remote angle shortest arc, foot/flight/vehicle packet state, enter/exit authority | Core100 separates final actor facing from parked-body/camera yaw in the first exit packet, with real native/server/legacy-observer checks. [Evidence](../research/gameplay/CORE_EXIT_FACING_100.md). Wire/independent-server tests cover despawn, fresh-world cleanup and acknowledged environmental damage/respawn. Core88 real native HTTP/WS→real backend plus legacy-protocol observer passes160 attachment checks, including lost ACK/reconnect. Rendered browser/native scene transition replay, physical inputs and original-game parity remain separate requirements | audit |
| Existing server destinations | Join SA-MP 0.3.7, 0.3.DL, open.mp and the original browser world from native iOS | On owned open.mp, the native profiles support tested joins, spawn, chat, movement, streamed resources and damage/respawn messages. An iPhone driver and Simulator passenger shared one moving car and exited through normal controls. On play.samp.directory, the iPhone joined as a guest and walked 4.529 m. Standalone legacy server binaries, broader pickup/checkpoint coverage and original-service combat and missions remain open. [Compatibility evidence](SERVER_COMPATIBILITY.md) | gap |
| Player attributes and damage | Stamina, breath, health/armour, fall/fire/drown response, weapon skill, body/stat modifiers | Core97 orders armour-absorbing crash impacts with armour-bypassing falls in the shared acknowledged health owner. [Evidence/limits](../research/validation/CORE_GAMEPLAY_FOUNDATION_97.md). Complete stat effects, fractional damage, body-part damage and original damage policies remain unverified | gap |
| World context | Ground materials, streaming seams, interiors, doors, pickups, NPC/traffic interactions and activity interruption | Audit each interaction against the original; missing geometry must not be treated as a clear shot | audit |
| Other fundamentals | HUD/radar/map, interactions/interiors, collision materials, radio and effects, objects/NPCs/mission context | Existing modules remain partial. Core109 adds bounded native compressed radio from verified raw leases; authored host/SDK tests and35 sampled owner windows pass. Audible runtime/hardware and complete resource coverage remain open. Ambient NPC/world systems remain incomplete; campaign missions are outside the active roadmap | gap |

## Regression acceptance scenarios

- Flight: face A, take off, rotate close to180°, hover, descend to ground,
  release all input, then walk. Repeat at cardinal headings and across ±π;
  repeat at15/30/60/120Hz and jitter. Compare last flying heading, touchdown
  heading, first idle/foot heading, camera and transmitted actor heading.
- Handoffs: foot ↔ swim, fall → parachute → foot, flight → water, vehicle ↔
  foot, teleport while jumping/swimming/flying/driving, death/revival in each
  mode. No stale velocity, root offset, collider, held action or heading.
- Aim: cross ±π with stationary and moving aim, crouched and standing;
  switching weapons/reloading cannot generate extra shot or reversed arm aim.
- Input: open/close map, pause, text entry; background/foreground; controller
  disconnect/reconnect while holding each control. No stuck movement, unwanted
  jump/shot, or siren toggle from synthesized release.
- Physics: same total elapsed time under fixed and jittered frame schedules;
  collision contacts, teleport and landing events remain bounded and singular.
- Multiplayer follows local correctness: two independent clients observe the
  same mode/facing/weapon/vehicle transition without delaying local control.
- Attachment confirmation: move a trailer/tow pair beyond the existing break
  distance while its acknowledgement is delayed. Loaded incompatible geometry
  must release the authoritative link without creating a joint. Missing
  streamed entities, bodies, definitions or anchors must wait until evidence
  arrives; a bad second link must preserve a valid first link. Declined cleanup
  retries, while accepted pending cleanup remains deduplicated.

## Prepared-resource installation boundary

The prepared-pack importer now hashes each new local file while copying it in
bounded chunks. It verifies downloaded files directly in staging and replaces
blobs atomically. Verification cancellation preserves a working installation
and its receipt. Synthetic package tests cover import, repair, cancellation and
relaunch. This work concerns the existing prepared-pack path.

The current6760-file prepared profile does not include the lazy native-radio index or decoded radio tracks. Installed-mode requests fail closed for resources absent from that catalogue, so this package alone does not establish radio playback without the Mac resource service. The existing development-streamed radio path and sample-clock scheduler remain separate. Full offline audio packaging/native decoding and real installed-scene/audio acceptance are still required; a verified prepared receipt is not a claim that every original resource or game mechanic is present.

## Results and limitations

Audit in progress. Per-change test results and simulator observations are
recorded in `docs/development/CORE_GAMEPLAY_JOURNAL.md`. Do not mark this checklist complete or
describe the port as1:1 until original runtime evidence covers each mechanic.

The owner supplied a local PC disc image described as1.0US. Its installer
readme saysV1.00. The included modified executable is kept distinct from the
original SecuROM-wrapped installer executable; neither was run. The original
installer's pedestrian animation archive is byte-identical to the browser's.
All550 checked fields across30 selected weapon profiles match the installer
data. Of5,724 checked handling fields across212 mapped models, one boat's
turn-mass value differs only in decimal rounding. These are data comparisons,
not evidence that the independent simulation reproduces the original engine.
All reference images, binaries, extracted data and disassembly stay local.
The supplied iOS Definitive Edition package establishes static menu resources.
The owner's separately installed physical DE reference now provides menu,
walk/release, turning, camera and bicycle entry/exit footage. A matched native
replay and quantitative timing comparisons remain open; see
[the reference ledger](CORE_RETAIL_REFERENCE.md).

Core84 adds fixed-step-owned foot velocity and explicit queued-intent cancellation
(see CORE_FIXED_STEP_VELOCITY_AUDIT.md), plus fresh-baseline connection recovery
(see CORE_CONNECTION_RECOVERY.md). These fix specific demonstrated transition
failures. Passing regression counts do not upgrade the remaining retail-runtime
rows to verified1:1 parity.

Core86 adds water/flight/fall task corrections, stable camera stance over fixed
poses, versioned environmental-health synchronization, reload ownership fixes,
explicit vehicle despawn/session cleanup, parked aircraft equipment retention
and remote/parked train consists. See CORE_TASK_HANDOFF_AUDIT.md,
CORE_FALL_DAMAGE.md, CORE_CAMERA_MOTION_AUDIT.md,
CORE_HEALTH_SYNCHRONIZATION.md, CORE_COMBAT_TRANSITIONS_86.md,
CORE_VEHICLE_DEPARTURE.md and CORE_TRAIN_LAYOUT.md. These are bounded native
correctness/browser-compatibility results; unmeasured retail rows stay open.

Core88 broadens the audit to shared movement effort, combat task ownership,
weapon utility roles, confirmed trailer/tow constraints and working-vehicle
meshes, colliders and controls. See CORE_EFFORT_RECOVERY_88.md,
CORE_COMBAT_TASK_OWNERSHIP_88.md, CORE_VEHICLE_COUPLING.md,
CORE_VEHICLE_CONTROLS_88.md, CORE_COUPLING_TRANSPORT_88.md and
CORE_COUPLING_SERVER_REVIEW_88.md. Browser reference goldens and CPU/transport
tests remain distinct from original-game, GPU, physical input and live
multiplayer acceptance. The owner's iPhone 12 Pro is now detected running iOS27.2 with Definitive
Edition1.86.44544238. Screen/automation access awaits OS settings while the
owner is away. Later physical reference capture is recorded separately above;
it does not retroactively validate these earlier controlled fixtures.

Core99 adds the source-matched driver exit placement and native collision/
retry ownership in [CORE_VEHICLE_EXIT_99.md](../research/vehicles/CORE_VEHICLE_EXIT_99.md). Existing
SA-MP/open.mp server interoperability is assessed separately in
[SERVER_COMPATIBILITY.md](SERVER_COMPATIBILITY.md); it is not implemented.

Core100 corrects the first exit packet's actor/body/camera heading ownership in
[CORE_EXIT_FACING_100.md](../research/gameplay/CORE_EXIT_FACING_100.md). Existing external server
destinations remained explicit unimplemented targets at that checkpoint. The
later bounded0.3.7/DL and original-world observations are recorded in
`docs/development/SERVER_COMPATIBILITY.md`; universal server compatibility is still incomplete.


Compact traffic bullet presentation now consumes typed shot records immediately,
uses a shared bounded Metal tracer/impact path, and positions shot/pass-by audio.
Current complete source and both native SDK gates pass, followed by the normal
four-join and controlled traffic/bike/shot Simulator cases. All 46 captures were
reviewed; an actual tracer draw receipt is distinct from transient-effect pixel
or audible-output proof. Local gun hit resolution, human shot/struck integration,
seated holders, procedural fallback effects and retail comparisons remain open.
No checklist category is promoted to 1:1.

### Original pickup audio acceptance

Accepted offline weapon pickups use original frontend bank 59 samples 27/28;
accepted vital pickups use 16/17. Failed swaps and full vitals do not trigger
audio. The shared nominal five-frame cadence uses admitted gameplay time and
passes authored 15/30/60/120 Hz checks. All 150 original installed samples match
authenticated PCM/format/loop references; older packs remain readable.

The normal Simulator sound update converted the owned ISO supplement, preserved
all 146 earlier records and matched the separate PC-source conversion. Normal
touch acquisition of original armour started both actual playback voices. Cold
reopen retained the bank and vitals without an ISO argument, Mac server or old
sound replay. Initial injury, position and empty inventory were seeded; armour
was not. Both SDKs pass, with source/world files, regular app and prior save
preserved. Current system Files, native weapon-pair playback, listening/mixing,
retail timing and hardware remain unverified. The supplementary
[frontend audio reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Audio/Entities/AEFrontendAudioEntity.cpp)
and [nominal frame-limit reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/app/app.h)
explain the selected pairs and nominal cadence; they are not retail execution.

### Installed firearm data and minigun acceptance

Original installed profiles retain arm/heavy and move-aim/move-fire flags, which
feed the existing attachment and locomotion gates. The source minigun model,
texture, icon and single-clip association extend combat updates without a fresh
world import. Poor/pro/cop association mappings resolve the retained IFP clips;
selection remains standard-skill at runtime. Authored mobility gates pass at
15/30/60/120 Hz, and all 37 original skill rows across 14 firearms have compatible
retained clips. No generic pistol fallback is admitted for missing associations.

The actual owned ISO update retains all earlier held pairs, their tail, avatar
and unrelated payloads. Both SDKs and normal Simulator conversion/render/FIRE,
release, walk, pause and cold-inventory tests pass. Native and host receipts match.
Position, initial vitals and minigun inventory were assisted. The native capture
shows the original textured model and icon; the flash counter records actual
draw submissions. This is not natural pickup, barrel-spin, precise grip/firing
pose, victim/vehicle damage, physical-device or matched retail acceptance.
Runtime weapon-skill selection and the broader special-weapon families remain
open. Association identities use the supplementary
[animation association reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Animation/AnimAssocAnimations.h);
original tuning comes from the owner's local PC table.

### Original minigun barrel and natural acquisition

A fixed gameplay clock advances the actual association's spin-up/coast state.
Metal applies rotation only to the original `minigun2` instance, preserving its
local pivot; render calls do not advance time. Authored tests cover four display
rates, source association removal, invalid time and repeated draw sampling.
Both SDKs pass. In the normal Simulator, an original rendered pickup naturally
granted 200 rounds and triggered both original stereo pickup voices. Normal FIRE
consumed 57 rounds and actual barrel draws reached the speed cap; release/coast
returned speed to zero while further draws retained phase/ammo. Only position
and vitals were assisted. No ISO argument, Mac server, conversion or import was
used, and resources/regular app/prior save were preserved.

This verifies the named local case, not remote barrel motion, exact visual
smoothness, retail phase/grip, full minigun audio or current hardware. The
supplementary [pedestrian presentation reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Entity/Ped/Ped.cpp)
and [player control reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Entity/Ped/PlayerPed.cpp)
establish the named frame and spin behavior; matched retail acceptance remains
open. The native implementation uses admitted fixed ticks for display-rate
consistency.

### Original minigun audio event ownership

An accepted local minigun shot now retains its audio owner across atomic
last-round selection changes. The task supplies original dry/sub/main/stereo-tail
sample roles, the non-firing motor, strict inactivity and stop; suspension and
resource replacement clear it. The revised supplement retains all 150 old records
and authenticates six additional original samples. Older selectors are frozen.
Focused decoder, actual controller dispatch, eligibility and four-rate lifetime
checks pass, as do both SDK builds. Native final-round acceptance started all six
firing voices and the stop after selection became unarmed. Cold reopen retained the new bank without an ISO argument or replayed sounds.
Normal movement collected the original 200 rounds, and aim/release started the
original motor/stop without ammo consumption. The native supplement exactly
matched the PC-source result; all earlier samples, world resources, regular app
and prior save were preserved. Starting position/vitals/one round were assisted.
No Mac asset server was used.

Existing local mixer levels are retained. Exact retail mix/fade timing, listening,
physical-device and remote minigun audio remain unverified. The supplementary
[audio reference](https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Audio/Entities/AEWeaponAudioEntity.cpp)
supplies sample roles and inactivity behavior; this is not matched retail runtime
acceptance.

### Remote minigun barrel and control-reset audio

Each remote foot-animation owner advances its own existing fixed barrel state;
the actual Metal call selects by identity. The focused clock/dispatch suite passes
2,716 checks, and multiplayer packet/armour/reaction checks pass. Normal native
Multiplayer connected to an isolated independent backend with a real second
WebSocket peer. Original remote character and minigun draws were submitted;
barrel speed reached the cap, coasted to zero after peer aim release, and retained
phase while further actual draws continued. The local player remained unarmed.
No asset requests, ISO access argument, conversion or import were used. Resources,
source installation, regular app and save were preserved. Server spawn/peer aim
were assisted; this is one rendered app and a second socket peer. Both SDKs pass.

The actual control-reset/menu owner now cancels independent minigun voices;
its negative control fails before the fix and 99 navigation checks pass after it.
The controller audio spy is updated, with 185 dispatch checks including final
minigun rounds across all three connection policies. SA-MP/open.mp rendering was
not repeated because Docker returned HTTP 500 and a bounded supported-API query
timed out. Remote minigun audio, physical-device, retail phase/mix and two-rendered-
client acceptance remain separate.

## Offline pedestrian contact and recovery

The offline native player car measures approach speed and strike direction on
its Rapier chassis. An injured pedestrian slides along supported geometry and
holds the end of the installed knockdown animation while standing space is
blocked. Recovery blends from that pose, then the pedestrian returns to the
path at the current gait speed. Shots against a downed actor use
the same animated bone transforms as rendering.

New offline pedestrians require standing clearance on an authored path.
Walking and fleeing sweep that standing capsule against resident collision.
The pedestrian's accepted displacement drives route progress, gait phase
and closing speed. A blocked pedestrian stops and can resume when the space
clears. Tests cover a partly accepted step and a blocked spawn, plus standing
and downed sweeps against a Rapier wall with valid floor beyond it.

Host tests cover swept wall and chassis clearance, missing floor, follow-up
shots and recovery at 15, 30, 60 and 120 Hz. Installed ambient traffic uses
the same physics clock during offline walking and ground-vehicle driving. If
multiple chassis reach a pedestrian in one step, the strongest new impact
chooses the response. Hosted traffic stays under server ownership.
When the fixed samples miss a fast crossing, the probe sweeps the relative
motion against the existing chassis shapes. Closing speed and knockdown
direction use the measured contact normal, including after the vehicle's
centre has passed the pedestrian. The host regression crosses a narrow box
at 48 m/s with clear samples on both sides, then checks a near miss, a
repositioned body and a continued separation. The sweep is bounded and
approximates the motion between two poses, including when a chassis rotates.

Closing speed includes pedestrian motion. A downed actor can fall from
resident geometry to a verified lower floor, take landing damage, and find a
path at the landing level. Recovery rechecks standing clearance while the
actor gets up. Matched original PC motion and damage measurements, water
landings, and multiplayer impact authority remain open.

The installed classic player chooses the get-up clip whose opening root
orientation is closest to the finished knockdown. In the owned installation,
the previous front and rear selections differed by almost 180° at the clip
boundary. The measured matches are within 2.5° for front, rear and both spin
knockdowns. The production animation controller selects these clips in the
owned-track regression at 30, 60 and 120 Hz. This check covers the transition
in the animation controller. It does not measure rendered retail timing.

The classic player waits for ground contact and standing clearance before
starting the get-up clip. Its terminal knockdown pose continues while the
space is blocked. Once it clears, the finished wait is carried forward.
The [community get-up task reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Tasks/TaskTypes/TaskSimpleGetUp.cpp)
describes the car-clearance check. The native implementation queries its own
standing capsule against solid geometry and vehicles.

Offline exterior traffic checks the local player through the same chassis
contact path as civilians. A confirmed hit applies local health damage,
selects the knockdown by contact direction, and transfers horizontal
momentum to the foot motor. The host regression uses a real 6 m/s kinematic
chassis and verifies the surviving and fatal cases, including recovery
ownership and exclusion of hosted players and seated drivers. The damage
curve is shared with this project's existing civilian response. Matched
retail damage values and rendered hardware acceptance remain open. The
damage cause uses the [documented vehicle identifier](https://open.mp/docs/scripting/resources/weaponids#vehicle).

Offline drivers use pedestrian positions to set a braking target. A pedestrian
who enters the lane inside the stopping distance can still meet the moving
chassis. Stop lines, lane ends and queued vehicles retain their travel limits.
The host regression checks an early stop, brake release and a late crossing
at 15, 30, 60 and 120 Hz. The exact retail braking distance and rendered
contact remain open. The [community traffic controller reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/CarCtrl.cpp#L3668-L3699)
documents speed changes over time.

## Offline projectiles

The original resource update can add the held throwable and rocket models,
their textures and their grenade and rocket animation groups. The installed
weapon table selects the release marker and supplies ammunition capacity.
Offline accepted shots launch into the native projectile simulation, render
using the local models and play local blast sounds. A satchel pickup supplies
the detonator, which triggers charges belonging to that player. World cover
blocks radial player and pedestrian damage, and a nearby blast can affect the
occupied vehicle through its existing damage and impulse controller.

The supplied PC data contains six handheld projectile weapon definitions,
the detonator, and both animation groups. Build 477 restored the missing clips
through Files, reopened offline on an iPhone 12 Pro, and used normal touch
controls to pick up and throw a grenade. The original throw clip played and
20 rounds became 19. Host tests cover ammunition, solid cover, projectile
fuses, and charge ownership. Blast falloff follows the existing
browser-compatible values. [Community weapon reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Weapon.cpp)

With the original wind-up clip installed, each new offline throw starts the
0.20-second wind-up and releases a single projectile at the weapon table's
normal release marker. Releasing the control stops the charge timer, which
also stops at the release marker or the original 533 ms cap. The installed-clip
regression covers four update rates and interruptions before release. Launch
speed scales with held time using native tuning. Exact PC trajectories still
require a retail comparison. [Community projectile throw task](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Tasks/TaskTypes/TaskSimpleThrowProjectile.cpp)

Build 479 used the normal Fire control after picking up a grenade on an iPhone
12 Pro. An 80 ms tap launched at 11.1 m/s and a 750 ms hold launched at 20.0 m/s.
Each throw played the original release clip and consumed one grenade. Both runs
used the previously installed original resources in an isolated offline save.

Offline tear gas now causes coughing and exposure damage while a settled
canister has a clear path to the player. A nearby flame can ignite a player
on foot. The burn continues for five seconds after ignition and ends early
when swimming. Local armour absorbs combat damage before health. Falling and
drowning bypass it. Fractional armour survives saving and reopening, and
older saves start with their stored whole-number armour. Exposure regressions
cover 15, 30, 60 and 120 Hz, and a save round-trip verifies fractional armour.
The gas volume follows existing tuning. [Community player fire task](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Tasks/TaskTypes/TaskSimplePlayerOnFire.cpp#L24-L37) [Community damage calculator](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/PedDamageResponseCalculator.cpp#L68-L148)

Build 478 reopened offline on an iPhone 12 Pro. A normally collected grenade
registered 64 points of blast damage, spending 10 armour before leaving the
player at 46 health. In an isolated save with test inventory, the original
tear gas played the coughing animation and consumed armour. The original
Molotov produced a visible fire and registered its initial blast. Sustained
burn damage is verified in the renderer regression. Physical sustained burn,
vehicle fire behavior, and measured retail timings remain open.

Offline ambient pedestrians now cough in tear gas and flee when nearby flame
ignites them. Occluding geometry screens both effects. Fire travels with the
pedestrian, causes ongoing damage and extinguishes on submersion. Death ends
the active reaction and plays the installed collapse clip where available.
The host regression covers the movement, damage and extinguishing transitions
at 15, 30, 60 and 120 Hz. Physical rendering and retail timings still require
comparison. [Community civilian fire task](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Tasks/TaskTypes/TaskComplexOnFire.cpp) [Community choking task](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Tasks/TaskTypes/TaskSimpleChoking.cpp)

In offline play, an accepted flamethrower stream can ignite a civilian. An
extinguisher puts out an actor's fire after enough direct exposure. Both use
the active weapon's range and check intervening geometry. Host tests cover a
miss, blocked and unavailable geometry, ignition, and sustained extinguishing
at four update rates. Retail stream timing still requires comparison.

Offline grenade, satchel and rocket blasts can now reach parked cars through the
native blast solver. The parked body checks world cover, takes damage and can
continue burning after the player moves away. Its final fire event produces one
wreck and updates the car's condition in the offline session. The Rapier fixture
checks chassis promotion, angular impulse, shielding, terminal damage and
preservation of server-owned replicas. Offline pedestrian blast damage now
uses the wanted ledger when the blast belongs to the player. A parked wreck
keeps the initial ignition's owner through the secondary explosion. A witness
must see both the player and impact before police record the player's position.
Host tests cover unrelated blasts, cover, delayed civilian incidents, and
separate officer injuries. An iPhone 12 Pro run confirmed build 517 installed
and equipped a grenade. Build 518 verified an officer hit from an ordinary
throw on the iPhone. The blast moved the offline wanted score from 0 to 180
and raised wanted from zero to two stars. A player-owned Molotov flame or
flamethrower stream now retains its source after the affected pedestrian
moves away. An injury from the initial impact and the ensuing fire counts
once for the same actor. Host tests verified fatal burn attribution and
preserved unrelated fire ownership at four update rates. Build 520 reproduced
an officer taking sustained damage from the Fire button and wanted rising
from zero to two stars without any explosion. The regular save was restored.

Wanted decay counts nearby living officers even while they are injured or
burning. A nearby occupied police vehicle also pauses decay when visibility
is blocked. Pursuit tracking still needs a sighting. The behavior reference
checks police presence separately from sight. Host tests verified both cases.
On iPhone 12 Pro, build 521 retained two stars for over 1.2 seconds with the
same living, burning officer still within 18 metres. [Community wanted system research](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Wanted.cpp)

Live higher wanted levels, direct retail comparison and moving traffic blast
damage remain open.

Offline grenades, tear gas, Molotovs and satchel charges draw the next item
from reserve when the existing recovery timer finishes. Older saves with an
empty hand and reserve ammunition restore a usable stack. Host checks verify
one round per accepted throw, the delay between throws, finite reserves and
preservation of rocket launcher reload behavior. Using only the Fire control
on iPhone 12 Pro, build 519 threw two grenades in succession and moved reserve
from two to one to zero, with the next grenade ready in hand each time.

On an iPhone 12 Pro, a normal throw from isolated inventory turned the same
original parked car from an undamaged kinematic body into a burning dynamic
car and then a stationary wreck. A flamethrower run rendered an original
civilian `woman_run` clip during ignition and sustained damage. In a separate
run, two civilians rendered their coughing clips and lost health beside a
settled canister. Each test reused the local ISO installation in offline play.

An exposed offline traffic car can now leave its route and enter the same
unattended physics solver at its traffic pose, linear velocity, yaw rate, and
wheel phase. The transfer checks loaded chassis, cover, and the traffic
identity and generation. An unsuccessful handoff discards the staged chassis
and the traffic owner continues its route. Server replicas keep their previous
ownership. Rapier tests cover successful and rejected handoffs, the retained
motion, blast torque, and the first vehicle registry refresh. Matched retail
explosion timing and driver reactions still require verification.

Offline traffic now chooses a stable driver from the installed area and time
population tables. The existing original pedestrian and seat rigs present the
same driver when the car transfers to local physics. A damaged driver checks
for a grounded, clear exit as the car slows. The original vehicle exit clips
and door release play before the civilian population takes over that driver at
the checked door position. A blocked or unloaded exit leaves the driver with
the vehicle. The host fixtures verify weighted asset selection, floor and area
constraints, retention of the skin and landing, and movement away in the
civilian simulation. Vehicle-specific retail occupation choices and reaction
timing remain open. [Community vehicle-on-fire event](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Events/EventVehicleOnFire.cpp)

Build 484 rendered the same driver in the moving car, through a rocket-induced
physics transfer, during the exit animation, and on foot on an iPhone 12 Pro.
The driver then stayed at the exit position and stopped drawing in the crowded
scene. The pedestrian page queue now gives escaping drivers priority during
their threat response, and remaining civilians are requested by distance.
Host tests verify the priority survives the ownership transfer and expires
with the threat. On an iPhone 12 Pro, build 485 drew the escaped driver in
41 on-foot samples. The driver moved 0.33 metres from the checked exit point
before stalling.

An escaping driver now checks alternate original pedestrian links when the
standing capsule cannot reach the first pavement. Candidates require same-floor
support and a clear initial sweep. The driver moves through the regular
collision and animation update. A host regression covers a blocked first path
and a reachable alternative at 15, 30, 60 and 120 Hz.

On the iPhone 12 Pro, build 486 rendered the same driver through seating,
exit and 14.4 metres of on-foot travel. The car retained its measured speed
at the handoff and became a wreck. The native app restored its regular session
after the isolated test. Retail path choices and hazard timing remain open.

A separate Rapier regression identified a standing capsule that stopped on a
15-centimetre curb. The standing sweep now checks support within the foot
radius and verifies headroom before taking the existing stride at the raised
height. Actual Rapier contacts verify the curb at 15, 30, 60 and 120 Hz, and
block the step when an overhead obstruction takes up the available room.
Build 487 rendered a driver crossing a 17.6-centimetre curb on an iPhone 12
Pro. The same driver continued along the installed sidewalk after the climb.

An approaching local chassis can now hand an offline traffic car to the
unattended physics solver before the contact step. The new body starts at the
last physical pose with the staged linear and angular velocities. This lets
Rapier solve the contact with both vehicle masses. The driver and its seated
animation remain attached to the same car. Fire can trigger the grounded exit.
Actual Rapier tests measure momentum exchange and cover a separating pair and
the hosted traffic gate. Retail response timing and resumption of AI driving
after a minor collision were outside that host check. Build 488 verified the
vehicle collision using normal controls on an iPhone 12 Pro. The struck car
kept its original driver and received damage. A separate blast still let its
driver leave and run 23.9 metres. [Community simple-car collision reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Entity/Physical.cpp#L230-L250)

The collision handoff now retains the local driver's directed road link. Once
the grounded chassis settles, the driver uses the vehicle's normal steering,
accelerator and brake to recover the lane. The route applies the existing
traffic phases and brakes for blocked or unavailable road. The native
regressions verify controls across 15–120 Hz and drive the same damaged
Rapier body with the original health still in place. The seat release stops
the driver's input. The retail steering routine is still an original-binary
call in the community reference, so matching retail decisions and timing
remain open. [Community physical path-following entry point](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/CarCtrl.cpp#L894-L897)

Build 489 verified two native driving recoveries on an iPhone 12 Pro. The
same seated drivers returned to the installed lane and drove 41.0 and
46.4 metres after contacts that left vehicle health intact. A stronger
collision damaged a car and left it stopped.
The native driver now checks nearby directed road links when it cannot
approach the retained lane. Host cases cover blocked approaches, an upper
road, opposite-direction lanes and missing collision support. A driver
relinquishes the pedals when the door-exit animation starts.

Build 490 preserved the original car and driver through a collision on the
iPhone 12 Pro. The truck resumed applying road controls briefly and then
stopped. Its diagnostic changed from a dynamic body with four grounded wheels
to a parked representation with the driver still seated. Its health stayed
at 1000. Recovery after a damaging collision still needs a physical acceptance
run.

The parked-body update now keeps the physical chassis while its seated driver
waits in the loaded area. The Rapier smoke test lets the car wait for four
seconds with the player outside the ordinary promotion radius, then opens the
lane. The driver accelerates the same chassis with its 875 HP intact. The
usual distance limit and control release still allow the body to retire.

On the iPhone, build 492 drew the driver through another collision and recorded
damage to 991 HP. The nearby car still became parked. In addition to the idle
timeout, the center floor probe could park a car whenever the ray found no
ground. Both automatic retirement paths now respect the nearby driver. The
wheel and hull solver can continue while collision geometry is unavailable.

Offline play now admits street officers using the installed population table,
the current region, and its original pedestrian models. A confirmed hit on an
officer or an offence a nearby officer can see queues the first wanted star. The officer runs
toward the last observed position through the normal standing collision
solver. Losing sight eventually clears wanted. Native regressions cover
regional models, obstructed and unloaded witnesses, the report delay, collision
and losing the officer at 15, 30, 60 and 120 Hz. This first response supports
one star and foot pursuit. Arrests, escalation, police vehicles, measured
retail timing and physical acceptance remain open.
[Community police occupation reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Population.cpp)
[Community crime-queue reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Wanted.cpp#L207-L221)

When a wall or vehicle blocks the direct approach, the offline officer can
detour using the installed pedestrian graph. The route checks standing
clearance and floor support, rejects blocked links, and remains tied to the
last witnessed position until the officer sees the player again. A native
regression with a blocked shortcut verifies continuous movement around the
wall and arrival at the last witnessed location at 15, 30, 60 and 120 Hz.
On iPhone 12 Pro, a touch shot raised one star and an original LAPD officer
started running before getting stuck. The original street graph had a
connected path from the third nearby endpoint, beyond the two endpoint
limit. The search now considers a second pair. A regression with two closer
disconnected endpoints reproduces the stall under the previous limit and
passes at all four rates after the change. The connected route still has to
pass clearance in the live street scene. Retail route selection remains open.
[Community pursuit obstacle reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Events/EventHandler.cpp)

On the next iPhone run, the same officer still stopped on the original
roadside curb. A standing pedestrian could stop indefinitely while stepping
down because the ground probe reached the lower surface before the capsule
cleared the curb edge. The physics step now lets the trailing footprint
support the pedestrian for that part of the horizontal stride. The actor
can descend once the capsule fits on the lower surface. The Rapier test
checks curb ascent, straight and diagonal descent, step length, and overhead
blocking at 15, 30, 60 and 120 Hz. The diagonal case checks support under the
side of the capsule as it clears the curb. In the iPhone rerun with the
first descent fix, the same officer crossed the road and climbed the
opposite sidewalk, closing from 23.6 metres to the 1.4 metre stopping distance.

The installed population receipt now carries the seven police-station
restart points from the owned PC disc. The native reader validates and
selects them separately from the eight hospital points. The existing
resource refresh can add them to older receipts. A nearby officer with
a clear view can now arrest a grounded wanted player during a knockdown.
The installed arrest animation plays while the player stays down. A
successful station placement clears wanted and confiscates carried weapons.
An interrupted arrest or failed placement releases custody and preserves
inventory. Host tests exercise officer availability, the timed transition
and success and failure handling. One-star foot patrols use the installed
nightstick combo when the wanted player has no firearm or projectile weapon
equipped. Each strike checks reach and cover at its animation marker.
The last strike can knock down the player and lead into custody. Host
regressions cover misses, one hit per marker and the handoff to arrest.

Armed foot patrols use the installed police pistol data and firing animation
when the player has a firearm equipped. An iPhone 12 Pro run confirmed a
pistol hit, a switch to nightstick pursuit after the player holstered, and
recovery at a police station. A separate iPhone run confirmed one witnessed
shot raised the first star, a subsequent knife hit on an officer raised the
second, and a second officer joined the armed response. Pursuit and decay
tests run at 15, 30, 60 and 120 Hz.

Stopped-car arrests use the occupied driver's seat to choose the approach,
door animation, pullout and collision-checked landing. Host tests cover entry
through the passenger door followed by a driver-side pullout, safe
cancellation and station dispatch. The iPhone 12 Pro reached the driver door
of a stopped Infernus and declined the pullout while the exit route was
blocked. The player drove 15 metres and stopped. The officer opened the
driver's door, pulled the player out, and arrested them after the grounded
knockdown. The station restart cleared the wanted star and confiscated the
carried pistol.

The offline traffic simulation now dispatches a regional patrol car at two
wanted stars. A unit follows connected road lanes toward the last sighting
and checks traffic signals, resident road surfaces and nearby pedestrians.
The host regression covers regional vehicle and driver pairing, an occupied
spawn lane, a connected turn and preservation of the pursuit role when a
collision hands the vehicle to physics. On iPhone 12 Pro, a rendered Los Santos
police cruiser with a seated officer closed from 43.7 to 39.8 metres after
the player drove away in an Infernus. A second iPhone run verified advancing
playback of the installed patrol siren while the cruiser approached. The
audio regression covers voice continuity after collision and release when
the pursuit ends.

A nearby patrol can stop in an adjacent lane, hand the stopped vehicle to
physics and use the resident driver exit animation. Collision and ground
checks run before the same officer joins the foot pursuit. The iPhone 12 Pro
trace verified the seated Los Santos officer, the completed transfer to a
single rendered officer on foot and a closing distance from 9.84 to 2.46
metres while the player's car was stopped. The trace missed the intermediate
exit frames. An arrest attributed to the transferred officer and direct
retail timing comparisons remain open.

The offline response adds a second regional cruiser at three stars and
dispatches an Enforcer, an FBI Rancher and a Barracks transport as the wanted
level reaches four, five and six. Each specialist has one dispatch slot
across road traffic, physical chassis and dismounted officers. Falling below
its tier releases the pursuit while keeping the vehicle and its occupant in
the world. Regional dispatch still works in older installs with fewer
resource pages.

Host checks exercised all dispatch tiers on the original PC road graph.
Each specialist covered over 18 metres before its dispatch signal cleared
at a lower wanted level. Build 515 on iPhone 12 Pro verified the installed
vehicle and crew catalogue and the ordinary two-star pursuit under touch
controls. Live four-to-six-star play on the phone and retail escalation
timings remain open. Specialist crews currently use the existing foot pursuit
and sidearm behaviour.

At three stars and above, a confirmed moving car sighting can dispatch one
offline cruiser to block a connected lane ahead. The planner checks road
support, existing traffic, pedestrians and collision clearance. The cruiser
drives into position and uses the existing traffic chassis owner. The crew
releases the lane when its assignment expires or the wanted level drops.
A collision can transfer the cruiser to the existing rigid-body owner. A
released cruiser can continue down the road while a new one stages farther
ahead after the cooldown. The regression keeps both vehicles in view and
verifies that only the replacement blocks a lane.

The host replay staged and released the cruiser on 11 compatible approaches
sampled from the original PC road graph. A separate Rapier check verified the
renderer clearance probes against side and centre obstructions and missing
collision coverage. On iPhone 12 Pro, build 516 kept a moving two-star
pursuit active without placing a roadblock. The ordinary controls reached
two stars again in builds 519 through 521. The latest run registered one
owned burn and a subsequent grenade blast that missed its targets. A live
three-star roadblock on the phone, multi-vehicle formations and direct
retail comparisons remain open.

[Community police restart reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Restart.cpp)
[Community foot pursuit reference](https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Tasks/TaskTypes/TaskComplexPolicePursuit.cpp)

Upright vehicle exits now use the occupied seat for the exit action and
collision placement after a cross-seat entry. On iPhone 12 Pro, the player
entered a stopped Infernus through the right front passenger door, moved into
the driver's seat, and used the left door to exit. Rendered frames and the
gameplay trace showed an approach 1.39 metres right of the car and a grounded
landing 1.58 metres left of it. Host checks covered the driver and passenger
seat targets, exit action timing, and collision placement. When an animated
exit finishes beside a tight gap, the placement checks the standard character
capsule at that door before using the opposite side. Both sides passed the
narrow-gap test. A fully obstructed door still uses the collision-checked
fallback and can move the player away from the animation endpoint. Build 518
repeated the stationary Infernus test on iPhone 12 Pro with normal touch.
QuickTime captured the left door and the trace placed the final grounded
player 1.58 metres left of the car.

For an upright, nearly stopped car in offline play, build 522 checks that
the occupied door has a reachable landing before beginning a normal exit.
It checks again at the end of the animation. When the door is blocked, the
driver keeps the seat and can reposition the car. Host regression tests
cover a blocked door with the passenger side open, a blockage that appears
during playback, and a successful retry after the obstruction clears.
The iPhone 12 Pro verified the clear-door route on build 522. With normal
touch controls in offline play, the player boarded the Infernus on the
right and landed 1.58 metres left of the car after exiting. QuickTime
captured the driver-side animation.

Upright offline cars still on their suspension now use that same door check
while rolling. At release, the collision query uses the current chassis
frame and passes its checked landing directly to the player. The regression
moves the chassis during playback and verifies that a new obstruction keeps
the driver in the car. Forced exits retain their recovery placement.
On iPhone 12 Pro, build 526 used the right entry door and landed 1.58 metres
left of the stopped Infernus. A second exit in the same car moved nearly ten
metres after the button press and landed 1.59 metres left of the car.
QuickTime captured both exit animations with normal touch controls.

### Jumping out of a moving Infernus

On the airport runway, the stock PC 0.3.7-R5 driver accelerated for 2.3 s
and pressed exit for 140 ms. The server measured about 26 m/s at the exit
request. The driver left the car in motion, rolled along the runway and got
up from a prone position. The car continued ahead with the driver door open.
With the same inputs and vehicle on iPhone build 783, the normal door
animation kept the player attached for 1.77 s and nearly 29 m.

Original-resource mode now chooses the installed driver-side rollout within
the upright automobile's original horizontal speed window. It checks room
at the occupied door, releases the seat, carries the player's momentum into
on-foot collision, and hands the car to unattended vehicle physics. The loaded
rollout and prone get-up tracks passed at 30, 60 and 120 simulated updates
per second. The speed window comes from the
[community vehicle reconstruction](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Entity/Vehicle/Vehicle.cpp#L1043).

On the iPhone 12 Pro, build 788 reached 26.2 m/s before exit. The first
on-foot sample came 74 ms after input. The player travelled another
16.56 m and played the left rollout and prone get-up before standing.
An open.mp trace then found that build 788 sent a single stationary update
for the newly empty car. In build 791 the same runway test produced 75
empty-car updates. The car travelled 86.95 m and the server retained the
open driver-door state. The original PC car slowed sooner. The stopping
distance and the door's visual appearance still needed separate checks.

Build 793 used the original wheel-friction coefficient in the installed
car's fixed-step simulation. On the same runway it coasted 54.05 m.
Across six half-second samples through three seconds, mean absolute error
in speed lost against the stock PC trace fell from 3.88 to 0.56 m/s. The
first vehicle samples were 25.72 m/s on PC and 27.10 m/s on iPhone.
This comparison covers one car, surface and initial speed range. The
server also observed the prone get-up (1156, flags 33000) on both clients.
Remote animation tests at 30, 60 and 120 updates per second checked that
repeated packets let the clip advance. The friction reference is the
[original-game vehicle reconstruction](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Entity/Vehicle/Vehicle.cpp#L3283).

Installed multiplayer now uses the occupied-door check for upright car
exits. It probes from the end of the get-out animation, checks the current
vehicle pose again before releasing the seat, and keeps the occupant seated
if the door is blocked. The legacy exit notification waits for successful
placement on this path. Server-directed release can still use a safe
alternate landing. The rider and Rapier regressions exercised a blockage
before and during the clip, a moving chassis, and all four doors of an
imported SUV. Build 528 repeated the right-door entry and left-door exit on
the iPhone 12 Pro, with QuickTime captures for both the stopped and rolling
Infernus.

On the independent LAN server, build 530 rode 21.84 metres as the front
passenger while the browser drove. The iPhone landed 1.58 metres to the right
of the same Infernus, and the browser kept driving authority and received the
on-foot update. After the browser parked, the iPhone approached the same car
from the right, moved into the driver's seat, and exited 1.74 metres to the
left. The browser received the entry, seated, exit and on-foot states and
observed the same parked car at 1,000 hull health. Touch input, both rendered
clients, and the host's seat history were checked.

Installed gameplay now projects the final standing pose when the queued seat
release runs. A newer chassis position is reflected in the landing point and
its clearance check. The rider regression reproduced stale placement before
the change and now exercises the simulation and render paths at four frame
rates. Build 531 repeated the passenger exit while the browser drove. From
the first exit action to the on-foot update, the same car moved 4.06 metres
and was travelling 2.10 m/s at release. The iPhone landed 1.58 metres to the
right, and the browser kept driving authority and saw the passenger on foot.
In a second live build 531 run, an East Los Santos fence blocked the right
door. The iPhone showed the refusal and the host kept the original passenger
seat. The browser moved the same car 5.95 metres clear. The next touch exited
through the right door, and the browser saw the player return to foot.

An upright car whose installed animation set omits the exit clip still checks
clearance at the occupied door. The fallback uses the installed seat and hull
geometry. The focused rider regression covers refused and resumed driver and
passenger exits, including an obstruction arriving before the queued release.

A stopped, upright offline traffic car with an existing physics body now
allows entry at the driver's door. The player pulls the occupant out before
taking the seat. The original registered vehicle keeps its condition, and
the pedestrian simulation keeps the removed driver's health. Build 529
verified this on iPhone with a stopped Perennial. The incapacitated driver
landed on the pavement beside the open driver door and the player took the
same car with its hull still at 1,000 health. The host checks also covered a
blocked door, a living driver recovering and fleeing, and a dead driver
remaining at the landing.

Build 530 extends ordinary offline entry to nearby stopped traffic with one
driver, without prior contact or gunfire. The compact traffic generation
transfers to the existing vehicle physics and boarding systems. The iPhone
test used normal touch controls to pull a living driver out of a stopped
Perennial. The same vehicle kept 1,000 hull health, and the driver got up
with 100 health and moved 5.97 metres from the landing. The control and
Rapier checks cover offline entry availability, a blocked door, and
one physics owner after transfer. Moving vehicles, extra occupants, and
multiplayer carjacking remain to be verified.

Offline occupants now use the installed `ped/car_crawloutrhs` clip when the
selected car exit requires a crawl. The player can request the exit, and a
local traffic driver starts it when the existing vehicle fire logic calls for
escape. The default door animation still applies to upright cars and to
installed animation packs without the crawl. The crawl keeps its horizontal
root motion in a ground-level frame and checks the landing again before
releasing the seat. The native converter read the 2.17-second clip from the
original PC animation bank and played its 1.27 metres of lateral root travel.

On the host, a damaged original vehicle stayed on its roof until the fire
delay expired and then found nearby pavement through the actual Rapier exit
queries. The playback regression checks a blocked crawl, the transformed root,
continuous timing, and completion at the selected ground. The crawl path
ignores the occupant’s own hull but checks other vehicles and world geometry.
A Rapier regression checks this with an original Bravura hull, a second
vehicle collision shape, and unavailable geometry. The landing still needs
standing clearance from all vehicles. Two isolated iPhone drives did not
produce a rollover, so the complete on-device exit and retail comparison
remain open.


### Aircraft touch controls and helicopter input flags: partial parity

Aircraft drivers now have separate left/right rudder holds, independent of
pitch and bank. The buttons share the gameplay touch layer and cancel tracked
input on pause, safe-area changes, server freezing, death, controller hiding
and vehicle/context changes. Keyboard and active controller yaw retain their
existing priority; passengers and road vehicles cannot use these rudders.

The original textured Maverick was boarded through the normal native menus
and touch controls on iPhone 12 Pro build 611, connected to an owned open.mp
0.3.7 destination using installed local resources. Touch thrust produced
flight; each rudder changed the aircraft's yaw in the opposite direction.
The server received its rotation, health remained 1000, and a normal landing
and on-foot exit completed. Exact prior test save/preferences were restored
and the owned relay/server stopped.

That test also exposed an outgoing input discrepancy: helicopter rudder
changed physical rotation while the transmitted control flags stayed neutral.
The encoder now maps driver helicopter yaw to original left/right shoulder
flags, keeping roll/pitch axes separate. Other vehicle mappings are unchanged.
The reference is the reconstructed original flying-control input contract and
[open.mp's documented key flags](https://open.mp/docs/scripting/resources/keys),
not an executed retail comparison. Focused wire and actual polling regressions
cover release, disabled input, touchscreen, keyboard and both controller
presets. Final build 612 passed both owned 0.3.7 and 0.3.DL server checks: both touch holds
produce flags 256/64, opposite yaw and neutral flags after release, with roll
and pitch wire axes unchanged and vehicle health 1000. Physical angular
momentum remains after release; the input check does not force the aircraft
to stop rotating instantly.

Remaining: verify plane-specific network controls, passenger and wider aircraft
crossplay, controlled circuits and landings, and physical-controller flight.
The helicopter exit still reproduces an excessive foot camera pitch of about
-1.22170 radians after the descent; that issue is recorded, not fixed here.
Complete original aircraft or camera parity is not established.


### Helicopter exit pitch: scoped iPhone614 acceptance

A complete authored ascent/descent through the actual native camera reproduces
an automatic follow angle near -1.2217 radians at 15–144 Hz. That angle was
subsequently copied into the permanent on-foot look preference. Original-world
helicopter chase frames now retain the preceding foot preference, updating it
only for explicit vertical look. A normal completed exit transports that value
with the last rendered frame, preserving it through legacy seat/teleport resets.
The existing visible transition still starts at the accepted rendered view.
Emergency/script releases, other vehicles, cockpit views and archived profiles
retain their existing behavior. Focused exit, entry and clearance checks pass
(3,943/372/333,373 checks); the optimized iPhone SDK and preserving update pass.
The recorded 569 resource/save entries and four preference domains survive.

On iPhone12 Pro with installed original resources, normal touch controls join
owned open.mp0.3.7, board the original Maverick, ascend over25m, release thrust,
land and exit. Before and after foot pitch is -0.15 radians. Reviewed continuous
private footage shows the existing rendered handoff progressively return from
the overhead aircraft view to the ordinary foot view. No Mac asset server or ISO
reimport is used. Exact test save/preferences/ISO filename are restored and read
back; the regular app reopens and owned server/relay close with prior config.
The first undecodable clip is excluded; the corrected capture retains its codec
headers/keyframe and original RTP timestamps. Nominal playback is not engineFPS
or input-latency evidence. Complete same-head CI is required before merge.

The owner-supplied DE comparison copy completed actual Hunter flight and later
returned to a near-horizontal on-foot view. This is supplementary observation,
not a matched classic-PC calibration. An arrested attempt and a ground cycle
which selected a nearby Blista Compact are explicitly excluded from Hunter
acceptance. The original-game comparison still needs equivalent model/location,
input conditions and continuous qualified exit footage. Active flight-camera
tracking and full original camera parity remain open.


### Dodo takeoff, touchdown and stop: scoped iPhone615 acceptance

The existing native build614 and original model593 complete a short straight
runway takeoff and landing on owned open.mp0.3.DL. Normal touch menus select the
protocol, spawn and board; ordinary keyboard throttle for8 seconds followed by
braking produces an8.1m rise and351m travel. Releasing at the first low-speed
ground return avoids the earlier test's prolonged reverse input. After neutral
settling the native speed is0 and the server receives zero velocity and released
keys, with health1000 throughout. Normal touch exit returns to a grounded player.
Reviewed continuous private footage includes takeoff, touchdown, stopping and
exit. Installed local resources are reused with no asset server or ISO reimport.
Exact prior phone state is restored, the ordinary app reopens and owned services
close with prior configuration. This is a short-hop/stop acceptance, not a full
flight circuit, physical-controller test, matched retail comparison or second
rendered PC-client result. Plane rudder input is a separate subsequent change.


### Plane rudder input: native wire correction

The actual input poll reproduced a plane-only gap: touch, keyboard and both
controller presets passed rudder to local physics while the outgoing key flags
stayed neutral. The driver-plane context now joins the helicopter shoulder
mapping. Roll/pitch analog channels, input cancellation and road/foot behavior
retain their existing ownership. This changes encoded intent, not flight forces.

The reference is the [pinned author’s plane input analysis](https://github.com/sonochiwa/sa-high-fps-fixes/blob/7c3d8652e8275a8dd0782b56a4108d7c40e82b1c/tests/aircraft_scenarios.cpp#L10-L29)
and [open.mp’s key contract](https://open.mp/docs/scripting/resources/keys).
The owner’s protected file-backed plane routine did not supply an independently
decoded caller. No game executable is modified or decrypted. This source-level
mapping does not establish exact retail flight or controller behavior.

The unchanged former input path fails the new literal-poll check. The correction
passes1,004 actual wire checks and311 actual poll/navigation checks, including
touch, keyboard, Modern/Classic, both directions, release, invalid input and
server freezing. The optimized iPhone SDK and preserving build616 update pass,
retaining569 recorded resource/save files and four preference domains.
Normal native menus and touch controls board the original Dodo and exercise
left/right rudder while stationary in separate owned open.mp0.3.7 and0.3.DL
sessions on iPhone12 Pro. Actual server callbacks receive256/64, neutral release,
zero bank/pitch axes and health1000. Both normal exits return to the original
rendered world; exact prior save/preferences/ISO filename are restored and read
back, and the ordinary app reopens. Owned server/relay close with prior config.
This hardware check isolates input mapping; it does not establish airborne yaw
or handling. The earlier Dodo hop uses the previous614 runtime and remains a
separate scoped result. Full same-head CI is required before integration.
Plane airborne yaw, full circuits, physical-pad flight, special-model caller
behavior and a second rendered PC peer remain open.
