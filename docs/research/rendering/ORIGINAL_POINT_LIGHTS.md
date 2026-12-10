# Original model lights

This is a development compatibility record, not a claim of complete lighting
parity or a packaged release. Original game files and comparison captures remain
private. The test data published with the source is independently authored.

## Current implementation

The original DFF reader retains the light records' range, colours, day/night
flags, flash mode, texture names and optional direction, for both supported
76-byte and 80-byte records. The record's original ordinal is preserved even
when other effect types precede it. A bounded record reader prevents a short or
unfamiliar record from consuming the following effect. Invalid optional light
settings do not discard otherwise valid model geometry or legacy lamp colours.

Resident original-world models supply the lights. The renderer does not reopen
an IMG archive or texture dictionary for each frame. Timed model visibility,
near/distant placement transitions, original rigid animation and scene eviction
also affect the light registry. Registration retains the original 32-source
limit and camera-distance fade.

Characters and original vehicles sample nearby lights at their entity origin.
Anti-lights reduce the base ambient and sun contribution. Generated coloured
directions have a four-light exterior or six-light interior budget. The Metal
material contract carries those directions independently for each draw, shared
by static vehicle geometry and skinned characters. Scorched vehicle surfaces
and self-lit lamp materials keep their existing material policies.

The original timecycle table's sprite-brightness field scales these lights,
including hour, weather, interior and underwater interpolation. Older prepared
browser tables do not acquire invented original light settings.

Held weapons inherit the same character lighting on both hands, following the
original weapon render pass. This includes nearby light directions and the
active fog/headlight environment. Weapon placement, opacity, minigun rotation
and the separate luminous flash retain their existing handling. The focused
encoder/call checks and preserving SDK759 iPhone update pass. A short physical
night check shows the original dual pistols following the dark character,
with eleven selected frames from 847 decoded and no RTP gaps. This later check
does not repair or qualify the earlier damaged recording, nor establish matched
original-PC photometry.

The worn original jetpack also inherits the character's lighting and active
environment, preserving its animated nozzle transforms and separate exhaust.
Original held-weapon draws use alpha reference20 without changing the default
pickup/preview threshold. Actual encoder/call regressions, SDK762 and its
preserving iPhone update pass. An original-resource midnight lift, descent and
landing run has twelve reviewed frames from 983 decoded with no packet gaps;
health, released input and exact isolated-state restoration pass. This is scoped
rendering integration, not matched original-PC photometry or flight timing.
Canopy and pickup lighting remain separate work.

## Verification and limits

Ten owner-local original generic lamp models, containing thirteen light records,
pass the decoder comparison, extending the initial four-model sample. Existing
DFF validation retains 1,146 passing cases.
The CPU and literal world-registry checks cover activation, signed coordinate
flash timing, camera/range boundaries, anti-lights, directional budgets, timed
visibility, animation, LOD handoff and eviction. Actual Metal readback covers
coloured light contributions, all six slots, surface direction, alpha and
clearing lights between draws; skinned and static material output agrees.

SDK756 and the same-identity iPhone update pass, preserving 569 resource/save
entries and four preference domains. The phone renders the retained original
street scene and character without a Mac asset server. Three directly captured
screenshots and actual light-state observations verify night/day/night changes
from one source/direction to none and back to one. Normal walking telemetry,
released input, health and exact isolated-state restoration also pass.

Continuous video acceptance remains open: one RTP packet gap produces gray and
corrupted periods in the offline HEVC decode. The clear direct screenshots are
separate evidence; that movie does not qualify continuous rendered motion or
transition timing. Full CI on the final source head is still required before
main integration. No new two-client or matched original-PC comparison is claimed.

Remaining work includes coronas and their original textures, fog/reflection and
ground-shadow effects, train/bridge controller integration, damaged/dynamic
scenery, broader server-created light sources and matched original-world visual
comparison. Native entity seeds and random/frame phases are not asserted to
match the original loader's process-wide random sequence. Original draw-order,
vertex-light interpolation, seated-character sampling and full photometric
accuracy also require further qualification.

## References

The independent implementation uses format and behavioural references pinned
to the following reconstruction revision. Where reconstruction arithmetic was
ambiguous, bounded read-only examination of the owner's qualified comparison
executable was used; that executable is not certified pristine retail.

- [2DFX stream layout](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Plugins/TwoDEffectPlugin/2dEffectStream.h)
- [Entity light activation](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Entity/Entity.cpp)
- [Point-light admission and object sampling](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/PointLights.cpp)
- [Physical entity lighting setup](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Renderer.cpp)
- [Original timecycle parsing](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/TimeCycle.cpp)
- [Original weapon render pass](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/VisibilityPlugins.cpp)
- [Original pedestrian attachment render order](https://github.com/gta-reversed/gta-reversed/blob/353a8eee5defb5fb1cc71d75e0ed9fe6dab59c13/source/game_sa/Entity/Ped/Ped.cpp)
