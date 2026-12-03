// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

let cfg = CommandLine.arguments
guard cfg.count == 3, ["037", "dl"].contains(cfg[1]), let port = UInt16(cfg[2]), port > 0 else {
  exit(64)
}
let password = readLine() ?? ""
let profile = cfg[1]
let address = "127.0.0.1:" + String(port)
let names = ["QAWalker", "QAObserver"]
var clients = [NativeSAMPClient]()
var spawn = [Int: NativeSAMPProtocol.Spawn]()
var selected = Set<Int>()
var started = [0.0, 0.0]
var chats = Set<Int>()
var sent = Set<Int>()
var snap = [Float]()
var sentRows = 0
var didWalk = false
// The package’s bare gamemode has one class and spawns both clients as skin 265.
func log(_ s: String) {
  print(s)
  fflush(stdout)
}
var passwordControl = "unprotected"
if !password.isEmpty {
  // A single known-invalid control in this owner-run loopback room.
  let rejected = NativeSAMPClient(address: address, nickname: "QAControl",
    version: profile == "037" ? .v037 : .dl,
    installationID: try NativeSAMPProtocol.installationID(source: Data("ABCDEFGHIJ0123456789".utf8)),
    password: password == "QA-invalid" ? "QA-other" : "QA-invalid")
  var admitted = false
  rejected.onState = { if $0 == .accepted { admitted = true } }
  rejected.onStatus = { log("Control: " + $0) }
  rejected.connect(automaticPolling: false)
  let deadline = ProcessInfo.processInfo.systemUptime + 17
  while rejected.state == .connecting && ProcessInfo.processInfo.systemUptime < deadline {
    rejected.poll()
    Thread.sleep(forTimeInterval: 0.01)
  }
  if !admitted, rejected.state == .failed,
    rejected.terminalJoinFailure == "The server declined this password. Check it and join again." {
    passwordControl = "declined"
  } else if profile == "037", !admitted, rejected.state == .failed,
    rejected.terminalJoinFailure == "The server did not confirm the join request. Check the connection and room password, then try again." {
    // The stock 0.3.7 server can leave the connection request unacknowledged.
    passwordControl = "unacknowledged"
  } else {
    passwordControl = "unconfirmed"
    log("No explicit password refusal, control state " + rejected.state.rawValue)
  }
  rejected.disconnect()
}
for i in 0..<2 {
  let client = NativeSAMPClient(
    address: address, nickname: names[i], version: profile == "037" ? .v037 : .dl,
    installationID: try NativeSAMPProtocol.installationID(
      source: Data((i == 0 ? "123456789ABCDEFGHIJK" : "0123456789ABCDEFGHIJ").utf8)), password: password)
  clients.append(client)
  client.onStatus = { s in log("status \(i) \(s)") }
  client.onClass = { info in
    guard info.skin == 265 else { exit(5) }
    selected.insert(i)
    log("class \(i) \(info.skin)")
    client.requestSpawn()
  }
  client.onSpawn = { info in
    guard info.skin == 265 else { exit(6) }
    spawn[i] = info
    started[i] = ProcessInfo.processInfo.systemUptime
    log("spawn \(i) \(info.skin) \(info.position)")
  }
  client.onChat = { line in
    if line.contains(i == 0 ? "observer confirms" : "normal walking test") {
      chats.insert(i)
      log("remoteChat \(i) \(line)")
    }
  }
  client.onPlayers = { players in
    if i == 1,
      let actor = players.first(where: {
        $0.name == names[0] && $0.receivedAt > 0 && $0.skin == 265
      }), let start = spawn[0]?.position,
      abs(actor.position.x - start.x) < 1, abs(actor.position.z - start.z) < 1
    {
      let y = actor.position.y - start.y
      if snap.isEmpty || abs(y - snap.last!) > 0.15 {
        snap.append(y)
        log("remoteDelta \(y)")
      }
    }
  }
}
let start = ProcessInfo.processInfo.systemUptime
clients[0].connect(automaticPolling: false)
var openedSecond = false
var from = Double.infinity
var next = 0.0
let expire = start + 28
while ProcessInfo.processInfo.systemUptime < expire {
  let now = ProcessInfo.processInfo.systemUptime
  clients[0].poll()
  if openedSecond {
    clients[1].poll()
  } else if spawn[0] != nil, now - started[0] > 1.25 {
    clients[1].connect(automaticPolling: false)
    openedSecond = true
  }
  if clients.contains(where: { $0.state == .failed }) { break }
  if spawn.count == 2, from.isInfinite { from = now }
  if now >= next {
    next = now + 0.065
    let age = now - from
    for (i, peer) in clients.enumerated() {
      guard let base = spawn[i], peer.state == .spawned else { continue }
      var pos = base.position
      if i == 1 { pos.x += 1.4 }
      if i == 0, age > 1.7 {
        pos.y += Float(min(3.0, age - 1.7)) * 1.5
        didWalk = true
      }
      var foot = NativeSAMPProtocol.Foot(position: pos, heading: 0)
      if i == 0, (1.7..<4.7).contains(age) {
        foot.velocity = SIMD3(0, 1.5, 0)
        foot.ud = -128
      }
      if peer.sendFoot(foot) { sentRows += 1 }
      if age > (i == 0 ? 2.25 : 4.15), !sent.contains(i) {
        peer.sendChat(i == 0 ? "normal walking test" : "observer confirms")
        sent.insert(i)
      }
    }
    if age > 6.0 { break }
  }
  Thread.sleep(forTimeInterval: 0.009)
}
let distance = (snap.max() ?? 0) - (snap.min() ?? 0)
let ok =
  passwordControl != "unconfirmed" && selected.count == 2 && spawn.count == 2 && chats.count == 2 && didWalk && sentRows > 30
  && distance > 3.5
log(
  "summary profile=\(profile) passwordControl=\(passwordControl) classes=\(selected.count) spawned=\(spawn.count) remoteChats=\(chats.count) footSent=\(sentRows) observerMetres=\(distance) passed=\(ok)"
)
clients.forEach { $0.disconnect() }
exit(ok ? 0 : 1)
