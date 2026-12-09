# Game files, ISO and local installation

ZGTA:SA needs game resources to display San Andreas. Supply your own compatible original PC ISO through Files. An iPhone 12 Pro has completed installation, entered the original world and reopened it for offline play with the Mac asset server unavailable. The [gameplay matrix](development/CORE_GAMEPLAY_PARITY.md) tracks which mechanics have been verified.

## Understand the three file types

| File/source | What it is | Can the native game play using it today? |
| --- | --- | --- |
| **Original GTA SA 1.0 US ISO** | Original PC installation media you supply | The dedicated ISO installer converts supported resources for native offline gameplay. See the scoped verification limits below. |
| **Prepared ZGTA:SA package** | Converted resource files with `zgta-resources.json` and `blobs/<sha256>` | **Yes, if fully verified** by the native resource store; it provides local static resources, not a multiplayer server. |
| **Prepared resources served by your Mac** | The existing development asset server, optionally with an iPhone cache | **Yes for development**, subject to server and asset availability. |

**The app does not include GTA SA, a playable ISO, or a prepared commercial game download.**

## Find the file screen in the iOS app

1. Open ZGTA:SA.
2. Choose **GAME** on the main menu.
3. Choose **GAME FILES**.
4. Use the section that matches your resources below.

**For a new native installation, start with [Install from your original PC ISO](#option-c--install-from-your-original-pc-iso).** The Mac-resource and prepared-folder options are alternative development workflows. Mobile IPAs, console discs and Definitive Edition packages are not interchangeable with the supported classic PC installer ISO.

### Option A — Reuse Mac resources for development

Choose **USE DEVELOPMENT RESOURCES**. If you have already prepared a resource package on your Mac, enter that Mac's address in the development-resource field (for example `http://192.168.1.10:8766`) and choose **CACHE / REPAIR FROM MAC**.

The cache reuses verified unchanged files. A normal app rebuild or update should not require copying the entire game again. Deleting the app or resetting the Simulator can remove its app-owned cache.

The Mac must be accessible when resources not yet cached are requested. A resource server is **not necessarily the same** as the gameplay server you join.

For preparing the Mac's native resources, start with [Host a development server](../HOSTING.md) and [Build the app](development/BUILD-IOS.md).

### Option B — Use an already prepared installation

1. Choose **IMPORT / REPAIR PREPARED FOLDER**.
2. In Files, select a valid prepared ZGTA:SA folder containing `zgta-resources.json` and `blobs/<sha256>`.
3. Let the resource verifier finish.
4. Choose **VERIFY INSTALLED FILES** if you need to recheck it.
5. Select **USE INSTALLED RESOURCES** only after the app reports a verified playable resource installation.

Installed mode reads static assets locally and **does not silently fall back to Mac streaming** if a required file is missing. It still needs a reachable **gameplay server** for online multiplayer. A prepared package is not automatically the full original game; only declared and supported resources are verified.

### Option C — Install from your original PC ISO

1. In **GAME FILES**, use **IMPORT ORIGINAL ISO**, or **RESUME WITH ORIGINAL ISO** when resuming a retained conversion.
2. Select your compatible original PC disc image in the iOS Files picker.
3. Keep the source available while conversion runs. The installer extracts and prepares native models, textures, collision, animations and supported world/audio resources into app-owned storage.
4. Choose **PLAY** when offered, then use **PLAY OFFLINE** in the original-disc section on later launches.

The installer also keeps one complete verified source image locally for future
resource updates. This needs approximately the ISO's size in additional device
storage. If you already have an earlier installation, use **SAVE ORIGINAL SOURCE**
once in Game Files. A saved-source status appears when its world association and
file checks pass. Compatible targeted updates reuse it without reopening Files
or reconverting the world; missing original wind/CULL weather data can update
automatically during normal offline loading. Keep a separate backup of your ISO.

Saved-source recovery across an iPhone update, original weather conversion and
cold offline reopening have been tested with the selected Files URL unavailable.
Subsequent matching updates have preserved the recorded installed resources,
saves and preferences. A fresh complete import is not rerun on every build;
broader installation and upgrade compatibility still needs verification.
Changed source metadata requires content verification; it is not silently trusted.

Offline play reads the retained installation without a Mac resource server.
Multiplayer still requires its selected gameplay server. The original ISO is
kept unchanged; normal app updates can retain installed resources and saves.

Build 390 imported a 4.23 GB PC disc image through Files on an iPhone 12 Pro.
The player walked in the original world before and after a cold launch. A
separate interrupted installation on build 393 reused its first verified pack
and recovered all 1,672 sectors across 53 packs.

When an installed world needs only a character animation update, the installer
checks the complete source archive while retaining the selected animation data.
With the tested PC disc this avoided a 940 MB temporary file and produced the
same installed world as full extraction. A fresh world or an update that also
requires combat models still uses full archive staging.

### Diagnostic raw extraction is separate

**INSPECT ORIGINAL ISO**, **EXTRACT RAW RESOURCES FROM ISO** and **VERIFY SAVED
RAW RESOURCES** expose the source/diagnostic workflow. Raw extraction alone does
not activate a playable installation; use the dedicated installer above.
The [older raw-extraction report](research/resources/CORE_NATIVE_RAW_ISO_108.md)
records that earlier boundary.

The separate native ZIP Mod Library supports selected compatible resource
replacements; it does not run arbitrary Windows plugins. Prepared folders and
raw extraction are separate workflows; see
[mod compatibility](development/MOD_COMPATIBILITY.md).

## Keep your data safe

- Keep a backup of your original legally obtained game files and your prepared assets.
- Update the same app in place with a compatible bundle identity and signing. A different app identity can create a separate installation; it does not automatically inherit existing resources.
- Normal app updates can retain the installed/cached resources; deleting the app or resetting the Simulator can remove its local data.
- Do **not** publish the original ISO, derived proprietary assets, usernames, passwords or saved profiles to GitHub.
- When changing installations, verify the new package before removing a working one.

**Detailed technical notes:** [Native resource storage](research/resources/CORE_NATIVE_RESOURCES_107.md) · [ISO bridge](research/resources/CORE_NATIVE_INSTALLER_107.md) · [Runtime validation](research/resources/CORE_RESOURCE_TRANSPORT_109.md).

[← All guides](README.md)
