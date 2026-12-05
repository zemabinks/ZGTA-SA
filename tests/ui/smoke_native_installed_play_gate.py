#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Execute the actual controller admission/timing and movement dispatch.

UIKit/network/render boundaries are explicit spies. Native owner-resource
acceptance is separate; these authored clocks do not establish retail parity.
"""
from pathlib import Path
import hashlib
import json
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def block(source, signature):
    start = source.index(signature)
    opening = source.index('{', start)
    depth = 1
    end = opening + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end]


def main():
    output = ROOT / 'local-only/research/installed-play-gate'
    output.mkdir(parents=True, exist_ok=True)
    controller = ROOT / 'ios/App/NativeGameViewController.swift'
    renderer = ROOT / 'ios/App/NativeWorldRenderer.swift'
    inputs = ROOT / 'ios/App/NativeGameInput.swift'
    fixture = Path(__file__).with_suffix('.swift')
    sources = [controller, renderer, inputs, fixture, Path(__file__)]
    held = {str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest() for path in sources}
    source = controller.read_text()
    start = source.index('        guard installedWorld == nil || installedWorldReady else { return }', source.index('@objc private func tick('))
    end = source.index('        renderer?.advanceRemoteFootPresentation', start)
    move = block(source, '        for step in timing.steps {\n            renderer?.move(')
    carrier = fixture.read_text().replace('// ACTUAL_SESSION', block(source, '    private var sessionPlayable: Bool'))
    carrier = carrier.replace('// ACTUAL_TIMING', source[start:end]).replace('// ACTUAL_MOVEMENT', move)
    draw = renderer.read_text()
    timing = next(line.strip() for line in draw.splitlines() if 'let timing=renderClock.advance(' in line)
    carrier = carrier.replace('// ACTUAL_RENDER_TIMING', timing)
    carrier = carrier.replace('// ACTUAL_OFFLINE_CLOCK', block(draw, '    func advanceOfflineClock(by seconds: Double)'))
    civilian_pose = block(draw, '    private func installedCivilianPose(')
    idle = next(line.strip().removesuffix(',') for line in civilian_pose.splitlines() if '.init(clip: idle, time:' in line)
    draw_call = re.search(r'installedCivilianPose\(for: walker, avatar: actor,\s*time: (.+)\) else \{ continue \}', draw)
    assert draw_call, 'Missing the rendered civilian pose clock'
    carrier = carrier.replace('// ACTUAL_IDLE_BLEND', 'let time = ' + draw_call[1] + '\n        return ' + idle)
    view_gate = next(line.strip() for line in source.splitlines() if 'renderer.view.isPaused = installedWorld != nil' in line)
    carrier = carrier.replace('// ACTUAL_VIEW_GATE', view_gate + '\n' + block(source[source.index(view_gate):], '            if installedWorld == .multiplayer {'))
    carrier = carrier.replace('// ACTUAL_SCENERY_FOCUS', block(draw, '    private var installedSceneryFocus:'))
    world_loader = block(source, '    private func loadInstalledWorld(')
    world_initializer = world_loader.split('let section = try NativeInstalledWorldSection(', 1)[1].split('try operation.check()', 1)[0]
    assert 'deferExteriorUpload: true' in world_initializer
    assert 'cancellation: operation' in world_initializer
    assert 'personalResources: personalResources' in world_initializer
    assert 'let usePersonalResources = installedWorld == .offline' in world_loader
    assert 'NativePersonalModLibrary.OfflineResources.empty' in world_loader
    assert 'library.offlineResources()' in block(world_loader, 'if usePersonalResources {')
    assert world_loader.count('library.offlineResources()') == 1
    assert 'if let scenery = installedSceneryFocus { installedSection?.stream(near: scenery) }' in block(draw, '    func move(forward:')
    assert 'let focus = installedSceneryFocus {' in block(draw, '    func draw(in view: MTKView)')
    assert 'try collision.stream(near: focus)' in block(draw, '    func move(forward:')
    begin_walk = block(draw, '    func beginInstalledWalk(')
    begin_draw = '\n'.join(line.strip() for line in begin_walk.splitlines() if 'view.enableSetNeedsDisplay =' in line or 'view.isPaused =' in line)
    assert begin_draw, 'Missing installed gameplay render admission'
    carrier = carrier.replace('// ACTUAL_BEGIN_DRAW', begin_draw)
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        work = Path(temporary)
        (work / 'main.swift').write_text(carrier)
        subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-j', '1', '-num-threads', '1',
                        '-module-cache-path', str(output / 'modules'), str(inputs), str(work / 'main.swift'),
                        '-o', str(work / 'check')], check=True, cwd=ROOT)
        result = subprocess.run([str(work / 'check')], capture_output=True, text=True, timeout=30)
        print(result.stdout + result.stderr, end='')
        report = dict(exitCode=result.returncode, output=result.stdout + result.stderr, sourceSHA256=held,
                      sourcesHeld=all(hashlib.sha256((ROOT / path).read_bytes()).hexdigest() == digest
                                      for path, digest in held.items()), originalFilesUsed=False)
        (output / 'latest.json').write_text(json.dumps(report, indent=2) + '\n')
        result.check_returncode()
        assert report['sourcesHeld']


if __name__ == '__main__':
    main()
