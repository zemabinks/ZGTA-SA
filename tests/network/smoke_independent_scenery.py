#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Use the real independent host and an authenticated native client with authored resources."""
import hashlib
import http.client
from contextlib import closing
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root))
from tests.artwork_session.fixtures import assets

out = root / "local-only/independent-scenery-qa"
out.mkdir(parents=True, exist_ok=True)


def request(port, route, method="GET", cookie=None, body=None):
    headers = {"X-Forwarded-For": "127.0.0.1"}
    if cookie:
        headers["Cookie"] = cookie
    if body is not None:
        headers["Content-Type"] = "application/json"
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    with closing(conn):
        conn.request(method, route, body, headers)
        reply = conn.getresponse()
        return reply.status, dict(reply.getheaders()), reply.read()


def main():
    with tempfile.TemporaryDirectory(prefix="host-", dir=out) as folder:
        temp = Path(folder)
        for file in root.glob("*.js"):
            shutil.copyfile(file, temp / file.name)
        shutil.copytree(root / "server", temp / "server")
        scene = temp / "local-only/server-scenery"
        scene.mkdir(parents=True)
        first, texture = assets()
        second, _ = assets(width=1.5)
        (scene / "marker.dff").write_bytes(first)
        (scene / "gate.dff").write_bytes(second)
        (scene / "shared.txd").write_bytes(texture)
        config = {
            "schema": 1,
            "models": [{"id": name, "dff": name + ".dff", "txd": "shared.txd"} for name in ("marker", "gate")],
            "placements": [{"model": "marker", "position": [1482, -1738, 13], "heading": 0},
                           {"model": "gate", "position": [1486, -1738, 13], "heading": 90}],
        }
        (scene / "manifest.json").write_text(json.dumps(config))
        # A local executable fixture uses the same bounded Swift parser, loader,
        # and CPU + Metal resource owners as the iOS app.
        names = ["ServerAddress", "NativeRenderWareDFF", "NativeRenderWareTXD", "NativeRenderWareModel", "NativeServerScenery"]
        main_source = temp / "main.swift"
        main_source.write_bytes((root / "tests/network/smoke_independent_scenery.swift").read_bytes())
        binary = temp / "verify"
        subprocess.run(["xcrun", "swiftc", "-Onone", "-whole-module-optimization", "-j", "1",
                        "-module-cache-path", str(out / "swift-modules"),
                        *[str(root / "ios/App" / (name + ".swift")) for name in names],
                        str(main_source), "-o", str(binary)], check=True)
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        code = "qa-authored-scene-room"
        env = dict(os.environ, ZGTA_SELFHOST="1", ZGTA_CONNECTED="0", ZGTA_SERVER_SCENERY="1",
                   PORT=str(port), BIND_HOST="127.0.0.1", ZGTA_JOIN_CODE=code)
        with (out / "host.log").open("w") as log:
            server = subprocess.Popen(["node", "serve_local.js"], cwd=temp, env=env, stdout=log, stderr=subprocess.STDOUT)
            try:
                timeout = time.monotonic() + 10
                while True:
                    try:
                        unauthenticated = request(port, "/api/local/scenery")[0]
                        break
                    except OSError:
                        if server.poll() is not None or time.monotonic() > timeout:
                            raise RuntimeError("Independent host did not start")
                        time.sleep(.15)
                assert unauthenticated == 401
                status, headers, _ = request(port, "/api/local/join", "POST", body=json.dumps({"code": code}))
                assert status == 200
                cookie = headers["Set-Cookie"].split(";", 1)[0]
                route = "/api/local/scenery"
                status, _, first_manifest = request(port, route, cookie=cookie)
                assert status == 200
                revision = hashlib.sha256(first_manifest).hexdigest()
                manifest = json.loads(first_manifest)
                assert manifest["placements"] == config["placements"]
                assert manifest["models"][0]["txd"] == manifest["models"][1]["txd"]
                pinned = route + "/" + revision
                assert request(port, pinned, cookie=cookie)[2] == first_manifest
                assert request(port, pinned, "POST", cookie=cookie)[0] == 405
                assert request(port, route + "/" + "0" * 64, cookie=cookie)[0] == 404
                dictionary = manifest["models"][0]["txd"]
                blob = pinned + "/" + dictionary["sha256"]
                assert request(port, blob)[0] == 401
                status, headers, data = request(port, blob, "HEAD", cookie=cookie)
                assert status == 200 and not data and int(headers["Content-Length"]) == len(texture)
                assert request(port, blob, cookie=cookie)[2] == texture
                (scene / "shared.txd").write_bytes(b"edited on the host")
                assert request(port, blob, cookie=cookie)[2] == texture
                result = subprocess.run([str(binary), f"http://127.0.0.1:{port}", revision],
                                        env=dict(os.environ, ZGTA_QA_SCENERY_COOKIE=cookie),
                                        capture_output=True, text=True, timeout=40)
                print(result.stdout + result.stderr, end="")
                result.check_returncode()
            finally:
                server.terminate()
                try:
                    server.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait(timeout=5)
        print("PASS join-code protected HTTP, content-pinned catalogue, shared TXD and immutable live pack.")


if __name__ == "__main__":
    main()
