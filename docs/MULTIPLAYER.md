# Playing together in ZGTA:SA

ZGTA:SA has **three different multiplayer destinations**. They are **not one global lobby** and players on unrelated servers cannot automatically see each other.

| Destination | What it means | Current state |
| --- | --- | --- |
| **Your own ZGTA:SA server** | Compatible native iOS and browser clients join your independent self-hosted world | Selected crossplay and downloaded-scenery scenarios tested; broader synchronization and gameplay remain in development. |
| **SA-MP / open.mp server** | Native iOS and compatible PC clients join the same server | Actual rendered PC/iPhone driving, passenger and combat scenarios tested on owned servers. Arbitrary public servers and extensions are not guaranteed. |
| **Original browser service** | Native iOS joins the world hosted at `play.samp.directory` | An iPhone 12 Pro joined as a guest, rendered nearby players and vehicles, and moved using touch. Live vehicle, combat and mission coverage remains open. |

## Option 1 — Host your own development lobby

### Step 1: Prepare the host

On a Mac/Linux computer, follow [Start here](START-HERE.md) to get the repository and run setup.

### Step 2: Start a LAN server

Find your Mac's **local Wi-Fi/LAN IP address**. Replace `192.168.1.20` below with **your actual computer address**:

```sh
python3 host.py serve --bind 0.0.0.0 --host 192.168.1.20:8766
```

Keep that Terminal window open. `--bind 0.0.0.0` lets other devices on your local network connect; it is **not** a public internet hosting setup.

### Step 3: Join from a Mac browser

On the host computer, open `http://127.0.0.1:8766/`. On another computer on the same LAN, open `http://192.168.1.20:8766/` using your actual address.

If a join code is required, find the server's `local-only/selfhost/join-code.txt` and give the code privately to your friend. Do not post it in a public screenshot or issue.

### Step 4: Join from the native iOS app

1. Connect the iPhone/iPad to the same network.
2. Open **ZGTA:SA → MULTIPLAYER**.
3. Enter your Mac's **LAN address**, such as `192.168.1.20:8766` (not `127.0.0.1`).
4. Enter the join code if required.
5. Choose **PLAY ON THIS SERVER**.

The native app needs compatible game resources: a locally installed original
ISO world, or the optional prepared development-resource route. Installed ISO
resources do not require a separate Mac asset server; see [Game files](GAME-FILES.md).
Both clients must join **the same independent gameplay server**. If that server
runs on your Mac, the Mac must remain available as the gameplay host.

**Important:** connecting successfully does not guarantee every animation, passenger seat, vehicle appearance or customization is correct yet. These are ongoing compatibility and real-device test targets.

## Option 2 — Try SA-MP / open.mp

1. [Install your original resources](GAME-FILES.md) on the iPhone first.
2. Open **MULTIPLAYER → JOIN SA-MP / OPEN.MP** and choose the installed ISO resources when offered.
3. Enter the game server's address and port, player name and optional server password.
4. Choose the matching **0.3.7 / open.mp** or **0.3.DL** profile, then join.
5. Follow the server's supported login, character-selection and spawn instructions.

Installed original resources supply the world locally. A Mac asset origin is needed only for the optional development-resource route. An asset origin and a gameplay server are different connections.

Compatible server artwork can download and cache automatically for supported configurations. This does not imply support for every custom model, launcher, voice/CEF plugin, anti-cheat system or server script. See the [technical compatibility report](development/SERVER_COMPATIBILITY.md). The client cannot bypass a server's requirements.

## Option 3 — Try the original browser world

Open **MULTIPLAYER → JOIN ORIGINAL BROWSER WORLD**. Choose **Installed original map** to use the San Andreas files already installed on your iPhone. When the service offers **Play as Guest**, enter an available name. If the name is taken, edit it and submit again. You can also choose **Sign in with Discord**.

Offline play and the independent server do not require Discord. External services control their own account rules and availability. A failed login or HTTP 403 needs supported authentication or a service-side resolution; a prior guest-entry test does not guarantee current access or complete vehicle, combat and mission support.

## What “crossplay” means here

**The goal:** when two supported clients join the **same** multiplayer server, they should show the same server-defined players, cars, seats, modifications and objects, subject to protocol capabilities and network delay. **Current limitation:** the project's real cross-platform behavior is not fully verified.

For progress and known boundaries, read [Project status](PROJECT-STATUS.md). If cars duplicate, drivers disappear or passengers get left behind, use the [bug reporting advice](TROUBLESHOOTING.md#report-a-problem).

[← All guides](README.md)
