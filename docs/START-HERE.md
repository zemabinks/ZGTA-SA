# Start here — ZGTA:SA

ZGTA:SA is in active development. **There is no public ready-to-install IPA yet.** GitHub's **Code → Download ZIP** gives you source code, not an installed iPhone game. Original San Andreas files are not included.

## Start with the native iPhone/iPad app

1. **Get a development build.** Today this requires a Mac, Xcode, the project's tools and suitable signing. Follow [Build for iPhone](development/BUILD-IOS.md), or check [Releases](https://github.com/zemabinks/ZGTA-SA/releases) for future packaged releases.
2. **Prepare your original ISO.** Use a compatible original **GTA San Andreas 1.0 US PC installer ISO**, not a mobile IPA, console disc or Definitive Edition package. Keep a backup.
3. **Install on the device.** Open **Game → Game Files → Import Original ISO**, select it in Files and let conversion finish. The supported resources convert on the iPhone; Mac asset preparation is optional development tooling.
4. **Play offline.** Choose **Play** after installation or **Game → Play Offline** on later launches. The app reuses its local installation.
5. **Or join multiplayer.** Open **Multiplayer** and choose the intended destination. Read [Multiplayer](MULTIPLAYER.md): the three destinations are separate worlds.

The project targets **iOS/iPadOS 16+**, with most physical testing on iPhone 12 Pro. This does not guarantee every device or feature works. Leave storage for the retained ISO, converted world and temporary files; the tested ISO's roughly 4.23 GB is only part of the requirement.

Installed original-resource gameplay can work without a Mac asset server. Matching app updates and selected local upgrades have been tested with existing files. A fresh complete import is not rerun on every build, and full gameplay/update compatibility remains in development. See [Game files, updates and repair](GAME-FILES.md).

## Optional Mac/browser development world

### 1. Install the free prerequisites

You need a Mac (or a compatible Linux host), **Python 3.9 or newer**, **Node.js 22 or newer**, and a browser such as Chrome with working WebGL. You also need the required authorized browser archive; source downloads may be incomplete if upstream resources are unavailable. The native ISO installer does not automatically prepare this browser archive.

Terminal is the Mac app where you type commands. Open **Applications → Utilities → Terminal**.

### 2. Get the project

If Git is installed, copy and paste these commands **one line at a time**:

```sh
git clone https://github.com/zemabinks/ZGTA-SA.git
cd ZGTA-SA
```

The first command downloads the project code. The second enters its folder.

If you used **Code → Download ZIP** instead, unzip it, open Terminal in the extracted `ZGTA-SA` folder and continue below.

### 3. Prepare and check the files

```sh
python3 host.py setup --download
python3 host.py doctor
```

**Setup** prepares the local browser archive when its publicly discoverable source files are available. **Doctor** checks the setup and reports anything missing. If it reports a problem, see [Troubleshooting](TROUBLESHOOTING.md).

These commands do not create a native iPhone installation and do not run Rockstar's original Windows game.

### 4. Start the server

```sh
python3 host.py serve
```

Keep this Terminal window running. Open **http://127.0.0.1:8766/** in your browser.

The address `127.0.0.1` means **this computer**. It only works while the local server is running. To stop it, return to Terminal and press **Control + C**.

### 5. Let another device join

You and your friend must connect to the **same ZGTA:SA independent server**. To share it on your home Wi-Fi/LAN, see [Host or join a lobby](MULTIPLAYER.md) for the exact command and join-code explanation.

## Help and current availability

[Project status](PROJECT-STATUS.md) distinguishes working development features from planned functionality. Start with [Troubleshooting](TROUBLESHOOTING.md) if setup fails.

[← All guides](README.md)
