# Game files, ISO and local installation

ZGTA:SA needs game resources to display San Andreas. **Those copyrighted game files are not in this GitHub repository.** Development builds can convert a compatible original PC ISO on-device and reopen retained resources for offline native gameplay. This remains experimental; current full system Files-picker and physical-device acceptance are not complete.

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

Offline play reads the retained installation without a Mac resource server.
Multiplayer still requires its selected gameplay server. The original ISO is
kept unchanged; normal app updates can retain installed resources and saves.

Original-disc conversion, interrupted publication/recovery and offline native
reopening have individual development tests, including an earlier iPhone world
reopen. A current full import through the system Files picker and physical
hardware remains acceptance work. See the [gameplay matrix](development/CORE_GAMEPLAY_PARITY.md)
for what is implemented, tested and still unverified. Complete retail gameplay
and campaign reproduction are not implied.

### Diagnostic raw extraction is separate

**INSPECT ORIGINAL ISO**, **EXTRACT RAW RESOURCES FROM ISO** and **VERIFY SAVED
RAW RESOURCES** expose the source/diagnostic workflow. Raw extraction alone does
not activate a playable installation; use the dedicated installer above.
The [older raw-extraction report](research/resources/CORE_NATIVE_RAW_ISO_108.md)
records that earlier boundary.

A native ZIP Mod Manager is separate planned functionality. Prepared folders
and raw extraction do not currently provide general PC mod installation; see
[mod compatibility](development/MOD_COMPATIBILITY.md).

## Keep your data safe

- Keep a backup of your original legally obtained game files and your prepared assets.
- Normal app updates can retain the installed/cached resources; deleting the app or resetting the Simulator can remove its local data.
- Do **not** publish the original ISO, derived proprietary assets, usernames, passwords or saved profiles to GitHub.
- When changing installations, verify the new package before removing a working one.

**Detailed technical notes:** [Native resource storage](research/resources/CORE_NATIVE_RESOURCES_107.md) · [ISO bridge](research/resources/CORE_NATIVE_INSTALLER_107.md) · [Runtime validation](research/resources/CORE_RESOURCE_TRANSPORT_109.md).

[← All guides](README.md)
