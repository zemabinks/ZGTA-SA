# Native mods and server resources

The target is compatible PC 1.0 US resource modifications through a native ZIP
Mod Manager. This interface and general personal-mod profiles are not yet
implemented. Prepared resource folders and ISO import are separate workflows.

| Area | Current boundary | Remaining |
| --- | --- | --- |
| DFF/TXD | Native decoding, bounded Metal import and selected original/custom-model tests exist. Embedded original firearm flashes reuse retained source data. | Native ZIP recognition, dependency resolution and general personal replacements/additions. |
| COL, IDE/IPL, IMG and IFP | Existing native readers support selected original world, collision and animation paths. | Connect compatible mod resources to the corresponding runtime systems and verify actual modified gameplay. |
| Audio and configuration | Original installation has selected audio, handling and environment readers. | Validated per-profile overrides and compatible mod-pack layouts. |
| Standard server downloads | Selected owned open.mp/DL catalogue, checksum, size, native import and rendering trials are recorded in [server compatibility](SERVER_COMPATIBILITY.md). | Physical/large-server coverage, broader supported custom resources and complete profile switching. |
| Native Mod Manager | Missing. | Files-selected ZIP import, automatic layout recognition, progress, enable/disable, ordering, conflicts, updates, removal and safe mode. |
| Windows plugins and scripts | No general ASI/DLL/CLEO execution support. | Investigate safe, useful native equivalents or restricted interfaces; do not execute incompatible Windows payloads on iOS. |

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

Bound archive paths, file counts, expansion sizes and resource budgets; reject
unsafe extraction and executable payloads. A supported subset of a mixed pack
may be offered only when its dependencies remain valid. Shared physics,
collision, damage, movement and visibility changes must follow server rules.
Personal visual overrides must not silently replace server-required resources.

Use authored or authorized test packs. Verify import, native rendering,
animations/collision where applicable, cold persistence, removal/restoration
and actual server switching separately. Decoder success alone does not verify
a mod pack or universal PC mod compatibility.
