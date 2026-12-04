#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Use the real independent host and an authenticated native client with authored resources."""
import hashlib
import http.client
from contextlib import closing
import json
import os
from pathlib import Path
import plistlib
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
        request_log = temp / "requests.jsonl"
        boot = temp / "qa-host.js"
        boot.write_text("""'use strict';
const fs = require('node:fs');
const http = require('node:http');
const createServer = http.createServer;
http.createServer = (...args) => {
  const server = createServer(...args);
  server.prependListener('request', (req) => {
    if (req.url.startsWith('/api/local/scenery'))
      fs.appendFileSync(process.env.QA_SCENERY_REQUEST_LOG, JSON.stringify([req.method, req.url]) + '\\n');
  });
  return server;
};
require('./serve_local');
""")
        env = dict(os.environ, ZGTA_SELFHOST="1", ZGTA_CONNECTED="0", ZGTA_SERVER_SCENERY="1",
                   PORT=str(port), BIND_HOST="127.0.0.1", ZGTA_JOIN_CODE=code,
                   QA_SCENERY_REQUEST_LOG=str(request_log))
        origin = f"http://127.0.0.1:{port}"
        cache = temp / "client-cache"

        def scenery_gets():
            return [route for method, route in map(json.loads, request_log.read_text().splitlines()) if method == "GET"]

        def native_join(cookie, revision):
            before = len(scenery_gets())
            result = subprocess.run([str(binary), origin, revision, str(cache)],
                                    env=dict(os.environ, ZGTA_QA_SCENERY_COOKIE=cookie),
                                    capture_output=True, text=True, timeout=40)
            print(result.stdout + result.stderr, end="")
            result.check_returncode()
            return scenery_gets()[before:]

        def stop(child):
            if child.poll() is not None:
                return
            child.terminate()
            try: child.wait(timeout=8)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait(timeout=5)

        def start(log):
            child = subprocess.Popen(["node", str(boot)], cwd=temp, env=env, stdout=log, stderr=subprocess.STDOUT)
            timeout = time.monotonic() + 10
            while True:
                try:
                    assert request(port, "/api/local/scenery")[0] == 401
                    return child
                except OSError:
                    if child.poll() is not None or time.monotonic() > timeout:
                        stop(child)
                        raise RuntimeError("Independent host did not start")
                    time.sleep(.15)
                except AssertionError:
                    stop(child)
                    raise

        with (out / "host.log").open("w") as log:
            server = start(log)
            try:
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

                fresh = native_join(cookie, revision)
                assert fresh[0] == pinned and len(set(fresh)) == 4, fresh
                assert native_join(cookie, revision) == [pinned]
                cache_file = cache / "ServerScenery-v1" / (hashlib.sha256(origin.encode()).hexdigest() + ".plist")
                stored = plistlib.loads(cache_file.read_bytes())
                corrupt = bytearray(stored[dictionary["sha256"]])
                corrupt[-1] ^= 1
                stored[dictionary["sha256"]] = bytes(corrupt)
                cache_file.write_bytes(plistlib.dumps(stored, fmt=plistlib.FMT_BINARY))
                assert native_join(cookie, revision) == [pinned, blob]

                stop(server)
                replacement, _ = assets(width=1.8)
                (scene / "marker.dff").write_bytes(replacement)
                (scene / "shared.txd").write_bytes(texture)
                server = start(log)
                updated_manifest = request(port, route, cookie=cookie)[2]
                updated_revision = hashlib.sha256(updated_manifest).hexdigest()
                assert updated_revision != revision
                updated = route + "/" + updated_revision
                assert native_join(cookie, updated_revision) == [updated, updated + "/" + hashlib.sha256(replacement).hexdigest()]
            finally:
                stop(server)
        print("PASS join-code protected HTTP, content-pinned catalogue, shared TXD and immutable live pack.")
        print("PASS warm relaunch, single-file corruption recovery and one changed model fetched across revisions.")


if __name__ == "__main__":
    main()
