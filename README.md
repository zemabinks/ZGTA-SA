# ZGTA:SA

> **Development checkpoint — 6 December 2026:** Native iPhone build 552 corrects original aircraft bullet damage: a normal touch test fired one pistol shot at the original Dodo, reducing hull health 1000→990, then boarded with that damage preserved. Build 551 verified offline police fire against the occupied original Infernus and its driver. Build 550 verified an incremental original-ISO weather update through Files and a cached cold reopen. Focused owner regressions and full optimized iOS builds passed; full retail timing, passenger/hidden-camera hit cases and aircraft flight remain open. See the [gameplay parity matrix](docs/development/CORE_GAMEPLAY_PARITY.md) and [ongoing development branch](https://github.com/zemabinks/ZGTA-SA/tree/codex/native-iso-world-crossplay-385) for evidence and remaining differences. This is an experimental source release, with no claim of complete 1:1 gameplay parity.

The current development source also repairs outgoing SA-MP melee and firearm damage reports, verified against both stock server profiles. Incoming native combat damage and rendered crossplay acceptance remain unfinished.

**An experimental GTA: San Andreas free-roam and multiplayer project for iPhone and iPad, built with Swift and Apple's Metal graphics API.**

ZGTA:SA is a work-in-progress, independently developed native iOS client, with an optional self-hosted browser world and experimental connections to other multiplayer services. The goal is a faithful San Andreas sandbox where players can see the same characters, vehicles, customizations and interactions, whichever supported client they use.

> **ZGTA:SA is available as source code.** Build the iOS development app and supply your own compatible original GTA: San Andreas PC ISO. On an iPhone 12 Pro, the app loaded an existing ISO installation, played offline with the Mac asset server stopped, and restored the player’s saved position after a cold launch. A fresh Files import on the current build remains to be verified. [Gameplay parity matrix](docs/development/CORE_GAMEPLAY_PARITY.md)

**[Start here](docs/START-HERE.md)** · **[Game files & ISO](docs/GAME-FILES.md)** · **[Play with friends](docs/MULTIPLAYER.md)** · **[Build for iPhone](docs/development/BUILD-IOS.md)** · **[Get help](docs/TROUBLESHOOTING.md)**

## What is ZGTA:SA?

- **Native iOS game client:** Swift, UIKit, Metal, and native physics, animation, vehicle, combat and world systems. This is a reconstruction, not the original Windows executable running on iPhone.
- **Your own multiplayer world:** a local server and browser client that can share a session with the native iOS client. Gameplay synchronization is still being improved.
- **Other server options:** development-stage SA-MP/open.mp and original-browser-world adapters, each with different limitations.
- **Original game resources:** tools for preparing owned San Andreas assets, verified local iOS resources and Mac-assisted development.

**Focus:** essential PC 1.0 US gameplay fidelity, standard multiplayer characters, crossplay and roleplay. Native ZIP mod management and automatic server resources are development objectives; [current mod support is partial](docs/development/MOD_COMPATIBILITY.md). Story missions and optional CJ-specific activities are not multiplayer requirements.

## What can I use today?

| Option | Current availability |
| --- | --- |
| **Mac/browser: self-hosted development world** | Source setup is available. Requires Python, Node.js, a compatible browser and the prepared game archive. |
| **iPhone/iPad: native Metal client** | Build from source with Xcode. Target is **iOS/iPadOS 16+**; functionality varies by device and build. |
| **Original GTA SA 1.0 US ISO import** | On-device conversion, retained world resources and offline native gameplay have scoped original-disc tests. Fresh full Files-picker/device acceptance remains open. |
| **Verified prepared game files on iOS** | Development caching and an installed-resource mode exist; see the actual requirements and restrictions in the [game files guide](docs/GAME-FILES.md). |
| **SA-MP/open.mp and original browser service** | Partial, experimental compatibility. **Not guaranteed on arbitrary servers.** |

See the [dated project status](docs/PROJECT-STATUS.md) for what has actually been tested and what is still missing.

## Quick start: try the Mac/browser development world

First install **Python 3.9+** and **Node.js 22+**. On your Mac, open Terminal and enter:

```sh
git clone https://github.com/zemabinks/ZGTA-SA.git
cd ZGTA-SA
python3 host.py setup --download
python3 host.py doctor
python3 host.py serve
```

Keep Terminal open and open **http://127.0.0.1:8766/** in a compatible browser. The initial archive/setup needs the relevant source files to be accessible; this is not a substitute for owning the original PC game. For first-time users, the [step-by-step guide](docs/START-HERE.md) explains what each command does.

**Want the iPhone app instead?** There is no public IPA to download yet. Follow the [native build guide](docs/development/BUILD-IOS.md) and [game-file instructions](docs/GAME-FILES.md). Downloading this repository as a ZIP does **not** install an iPhone app.

## Playing together

ZGTA:SA's own server, external SA-MP/open.mp servers, and the original **play.samp.directory** service are **different multiplayer worlds**. They do not automatically share players. The aim is accurate cross-platform representation **when players are actually connected to the same supported server**.

On our open.mp test server, an iPhone using 0.3.7 drove an Infernus with a 0.3.DL Simulator passenger. Both clients rendered the other player in the correct seat and agreed on the car’s final position. The iPhone also joined play.samp.directory as a guest using its installed original map. [Hosting and joining guide](docs/MULTIPLAYER.md) · [Tested configurations and remaining limits](docs/development/SERVER_COMPATIBILITY.md)

## Source, safety and credits

This repository contains **project source code and tools**, not Rockstar's game files, copyrighted archives, private website bundles, account data or compiled releases. Users must supply game content they are entitled to use. Do not upload original game files or credentials in issues.

Source is **AGPL-3.0-only**; third-party components have their own notices. See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md). This is an independent fan development effort, **not affiliated with or endorsed by Rockstar Games**.

**For developers:** [Project map](docs/development/PROJECT-MAP.md) · [Technical documentation](docs/DEVELOPMENT.md) · [Detailed feature matrix](docs/development/FEATURE_MATRIX.md) · [Proposed safe repository cleanup](docs/development/REPOSITORY-CLEANUP.md).
