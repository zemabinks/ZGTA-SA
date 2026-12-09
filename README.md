# ZGTA:SA

**San Andreas, rebuilt for native iOS. Play offline. Play together. Make it your own.**

ZGTA:SA is an independent, open-source project bringing the classic Grand Theft Auto: San Andreas free-roam and multiplayer experience to iPhone and iPad.

Built with Swift and Metal, ZGTA:SA runs natively on your device. It is not a Windows emulator, cloud gaming service or remote desktop app. The goal is to preserve the original PC game's feel while making it comfortable to play with modern touch controls, controllers and multiplayer features.

> **Development status:** ZGTA:SA is still in active development. Source code is available, but there is currently no public ready-to-install IPA. Essential gameplay fidelity, server compatibility and performance are still being improved. You must provide your own compatible, legally obtained GTA San Andreas 1.0 US PC ISO.

**[Getting started](docs/START-HERE.md)** · **[Install game files](docs/GAME-FILES.md)** · **[Join multiplayer](docs/MULTIPLAYER.md)** · **[Build the iOS app](docs/development/BUILD-IOS.md)**

## What can I do with ZGTA:SA?

| Feature | Current status |
| --- | --- |
| Native iPhone/iPad gameplay | Working development implementation |
| Import original PC ISO through Files | On-device installation tested on iPhone; a fresh complete import on every newer build is not implied |
| Offline free-roam with installed resources | Tested without a Mac asset server |
| Local game files and normal app updates | Resource retention and selected local upgrades tested |
| Modern and Classic controller presets | Implemented; physical PlayStation testing is scoped and broader controller coverage remains open |
| Automatic touchscreen hiding with a controller | Implemented and tested for selected scenarios |
| Play with PC players on SA-MP/open.mp | Actual PC/iPhone driving, passenger and combat scenarios tested on private servers |
| Play with browser users | Selected independent-server crossplay scenarios tested |
| Native ZIP Mod Library | Selected offline PC resource replacements supported |
| Automatic server artwork downloads | Selected compatible server resources tested |
| Complete original gameplay fidelity | In progress; **1:1 accuracy has not been established** |
| Custom controller remapping and per-server personal mods | Planned / in progress |
| Expanded roleplay, character creation, proximity voice and ZPhone | Planned / in progress; some independent-server foundations exist, not a complete native roleplay experience |

See the [gameplay parity checklist](docs/development/CORE_GAMEPLAY_PARITY.md), [server compatibility report](docs/development/SERVER_COMPATIBILITY.md) and [mod guide](docs/development/MOD_COMPATIBILITY.md) for precise limitations. Tested scenarios do not guarantee every device, server or mod will work.

## Getting started

### Download the app

There is no public packaged iOS release yet. Check [GitHub Releases](https://github.com/zemabinks/ZGTA-SA/releases) for future release information.

If you want to test the development version today, follow the [iPhone build guide](docs/development/BUILD-IOS.md). Building from source currently requires a Mac, Xcode, the project's build tools and appropriate signing. Downloading the repository as a ZIP does not install an iPhone app.

### What you need to play

- An iPhone or iPad. The current deployment target is iOS/iPadOS 16 or later; compatibility and performance vary by device. Most physical gameplay testing has been on iPhone 12 Pro.
- Your own compatible **original GTA San Andreas 1.0 US PC ISO**. Mobile IPAs, console discs and Definitive Edition resources are different formats. Original game files are not included.
- Enough free storage for the retained source ISO, installed game resources and temporary conversion files. The tested ISO alone is approximately 4.23 GB; this is not the total storage requirement.
- An internet connection for online multiplayer. Installed offline gameplay does not require continuous internet access.

A Mac is needed for the current source-build workflow, not for normal gameplay using an installed original-resource world.

### Install once, play anytime

After installing a compatible build of ZGTA:SA:

1. Open Game → Game Files → Import Original ISO.
2. Select your own PC ISO through the iOS Files picker.
3. Keep the source available while the app verifies and prepares its local game resources.
4. Choose **Play** when conversion finishes. Later use **Game → Play Offline** or **Game Files → Play Offline**; multiplayer has its own join screen.

Once the game files are installed, you can close the app and reopen it without importing the ISO again. The native installer also retains a verified copy of the original source for future local resource updates. Older installations may offer Save Original Source to complete this one-time step.

Normal in-place app updates are designed to retain your original game files, saves and settings. Selected automatic resource upgrades have already been tested without access to the original Files location. Full update compatibility remains a development objective; missing or damaged source data may require repair. Diagnostic raw extraction is separate from the playable ISO installer. Deleting the app can remove its local installation, so keep a separate backup of your ISO.

**[Full installation and update guide](docs/GAME-FILES.md)**

## Play multiplayer

ZGTA:SA is being developed to let native mobile players play alongside compatible PC and browser players. There are three separate ways to play online:

| Multiplayer destination | Who you can play with |
| --- | --- |
| SA-MP / open.mp | Players connected to the same compatible SA-MP 0.3.7, 0.3.DL or open.mp server |
| Independent ZGTA:SA server | Friends using compatible native or browser clients on your own hosted world |
| Original browser service | Players on the permitted `play.samp.directory` service, subject to its availability and supported login/gameplay features |

### Join a SA-MP or open.mp server

1. Install your original game files first.
2. Open Multiplayer → Join SA-MP / open.mp. Choose the installed ISO route if the app offers a resource choice.
3. Enter the server address and port (for example, `server.example:7777`).
4. Enter your player name and server password, if required.
5. Choose the server's supported protocol: 0.3.7 / open.mp or 0.3.DL.
6. Join and follow the server's login, character selection or gameplay instructions where supported.

You and your PC friends must be connected to the same server. A separate ZGTA:SA lobby does not automatically connect to an unrelated SA-MP server.

Compatible downloadable artwork can be fetched and cached automatically in supported server configurations. Custom launchers, voice plugins, anti-cheat requirements and other server-specific extensions may not be supported. Not every public server will work, and server rules must be respected. Offline play and the independent server do not require Discord; external services can set their own account rules.

**[Multiplayer guide](docs/MULTIPLAYER.md)** · **[Tested configurations](docs/development/SERVER_COMPATIBILITY.md)** · **[Host your own world](HOSTING.md)**

## Play your way

Use touchscreen controls, compatible physical controllers or keyboard and mouse where supported.

In Options → Camera & Controls, choose Modern or Classic controller controls. With touchscreen controls set to Auto, connecting a supported physical gamepad hides the virtual gameplay buttons while keeping the game HUD visible. Disconnecting restores touch controls. Always Show is available for mixed input. Broader controller compatibility, individual action remapping and complete controller-only navigation are still being developed.

### Personal mods

Open Game → Mod Library → Import ZIP to import compatible PC resource mods. Selected vehicle, character, weapon and scenery models, textures, collision resources, animation replacements and handling changes are supported for offline use.

Packages begin disabled. Enable compatible packages, change their priority, replace or remove them, or use Safe Mode to return to the original resources for the next offline session. The original installation remains separate. Broader resource formats and personal per-server profiles are still being developed. Windows ASI/DLL plugins and arbitrary CLEO/Lua scripts are not automatically compatible with native iOS.

**[Mod compatibility and instructions](docs/development/MOD_COMPATIBILITY.md)**

## Where we're going

The long-term goal is a faithful native San Andreas sandbox with reliable PC crossplay and a modern roleplay experience:

- Original movement, combat, vehicles, animations, physics, world behaviour, audio and camera mechanics, refined against the classic PC game.
- Seamless one-time game installation, local resource upgrades, customizable controls and native mod management.
- Persistent characters, appearance selection, inventories, money, possessions, skills and progression.
- Jobs, shops, police and criminal roleplay, vehicle/property ownership, gangs, factions and territories.
- Proximity voice chat and ZPhone, an in-game phone for communication and multiplayer services.
- Independent, configurable multiplayer worlds with support for compatible custom content.

These are development goals, not a list of completed features. **Core gameplay fidelity comes first.** Full original story campaign recreation is outside the primary objective.

## Help, development and credits

**[Troubleshooting](docs/TROUBLESHOOTING.md)** · **[Report a bug](https://github.com/zemabinks/ZGTA-SA/issues)**

**[Development status](docs/PROJECT-STATUS.md)** · **[Detailed feature matrix](docs/development/FEATURE_MATRIX.md)**

**[Developer documentation](docs/DEVELOPMENT.md)** · **[Native build details](NATIVE_BUILD.md)**

When reporting a problem, include your device, OS, app/source version, server profile and steps to reproduce it. Never attach original game files, private save data, credentials or signing material.

ZGTA:SA project source is licensed under AGPL-3.0-only; third-party components retain their own licenses. See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md).

ZGTA:SA is an independent fan development project, not affiliated with or endorsed by Rockstar Games or Take-Two Interactive. Grand Theft Auto and San Andreas belong to their respective owners. This repository does not distribute original game assets, music, executables or ISO images. Players must provide content they are entitled to use.
