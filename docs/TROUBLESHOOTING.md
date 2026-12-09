# Troubleshooting ZGTA:SA

Use this page when setup or gameplay doesn't behave as expected. ZGTA:SA is an **experimental development project**, so an error can also mean that a feature has not been implemented yet.

## Common problems

| Problem | First thing to check |
| --- | --- |
| **Where is the iPhone IPA?** | There is **no published public IPA** yet. The repository contains source code. See [Start here](START-HERE.md). |
| **I selected my ISO but the game won't start** | Use **Game → Game Files → Import Original ISO** with a compatible classic PC 1.0 US installer image and let conversion finish. Diagnostic raw extraction is separate. Check the actual installation error and available storage; see [Game files](GAME-FILES.md). |
| **The iPhone can't connect to my Mac** | This applies when the Mac hosts your gameplay server or optional development resources. Use its **LAN IP**, not `127.0.0.1`; keep that server running and check the network/firewall. Installed ISO resources themselves do not require a Mac asset server. |
| **The browser page doesn't load** | Keep `python3 host.py serve` running and visit `http://127.0.0.1:8766/` on the host computer. |
| **Setup reports missing files** | Run `python3 host.py doctor`; upstream public archive files might be unavailable. Source checkout alone has no game assets. |
| **Installed mode says resources are missing** | Return to **Game → Game Files**, use **Verify Installed Files**, and follow the relevant local ISO upgrade/repair or compatible package-import action. See [Game files](GAME-FILES.md). It won't quietly load missing resources from a Mac server. |
| **I rebuilt in Xcode and can't find resources** | Check that you updated the same app identity and selected the intended installed-resource world in **Game → Game Files**. Only use **Use Development Resources** for the Mac-resource route. Deleting the app or resetting Simulator can remove its local data. |
| **I can join open.mp but some models/menus are wrong** | External-server compatibility is partial; a custom server may require unsupported extensions. See [Multiplayer](MULTIPLAYER.md). |
| **A ghost car appears, or the passenger doesn't follow** | This is a known class of multiplayer synchronization problem. Record which client drove, who entered which seat, the server version and what each screen showed. |
| **I updated and lost a local profile** | Check whether the same server, app installation and account identity are in use. Do not delete the old installation before backing up important app/server data. |

## Check the Mac development server

These commands apply to browser hosting and the optional development-resource
workflow. A native player using an installed original ISO world does not need
to run a Mac asset server. Online play still requires the selected gameplay
server to be reachable.

From the ZGTA-SA project folder in Terminal, run:

```sh
python3 host.py doctor
```

For a basic server start:

```sh
python3 host.py serve
```

If a command fails, copy the **actual final error message**. Do not guess at a fix, delete your game files or change project storage paths just to silence it.

## Check native game files

Open **ZGTA:SA → GAME → GAME FILES**. Read **RESOURCE STATUS**. If you are using installed resources, choose **VERIFY INSTALLED FILES**. If you're developing against your Mac, confirm the Mac address and cache status. ISO raw-resource verification is **not** proof the native game can play from that ISO.

An earlier ISO installation may offer **Save Original Source** for future local upgrades. Keep its working resources; use the relevant resume or repair action rather than deleting the app. A successful current-build test with retained files does not establish a fresh import on every build.

## Controls and mods

If touch buttons disappear with a controller, **Options → Camera & Controls → Touchscreen Controls → Auto** is working as intended; the HUD remains visible. Disconnecting should restore touch. Choose **Always Show** for mixed input. Include the controller model when reporting a failure.

If an offline mod causes a problem, enable **Safe Mode** in the Mod Library and start a new offline session. Packages begin disabled and need a compatible installed model/resource to replace. [The mod guide](development/MOD_COMPATIBILITY.md) lists the supported formats; Windows plugins and scripts do not run just because their ZIP imports.

For external login errors, keep the exact message and selected destination. A service's HTTP 403 or account requirement needs supported authentication or a service-side resolution. Do not post passwords or cookies.

## Report a problem

Create a GitHub issue in [ZGTA-SA Issues](https://github.com/zemabinks/ZGTA-SA/issues) and include:

1. **What you tried** in plain language, step by step.
2. **What you expected** and **what actually happened**.
3. Your platform (Mac/browser or iPhone/iPad), OS, and app/source revision if known.
4. For multiplayer: which server type, which device was driving, what each device displayed, and whether a reconnect changed the outcome.
5. A screenshot or short recording **only if it doesn't expose private information**.

Remove join codes, passwords, tokens, Apple IDs, personal paths, account cookies, private save data and copyrighted original game files before posting. Do **not** upload your GTA SA ISO or a private local archive.

[← All guides](README.md)
