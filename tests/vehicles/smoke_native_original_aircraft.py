#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Independent PC force oracle; optionally read the owner's handling/IDE files.

No retail files are embedded. This checks equations, not retail flight feel.
The reference pin and remaining wind/control limits are recorded in the report.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
NAMES = ['NativeVehicleDynamics', 'NativeVehicleForces', 'NativeFlightDynamics', 'NativeVehicleBuoyancy']
PIN = '7beed6d04dc4a113dcce06e096c1d432882896de'
FIELDS = ['thrust', 'thrustFallOff', 'yaw', 'yawStab', 'sideSlip', 'roll', 'rollStab',
          'pitch', 'pitchStab', 'formLift', 'attackLift', 'gearUpR', 'gearDownL', 'windMult', 'moveRes']


def add(a, b): return [x+y for x, y in zip(a, b)]
def mul(a, b): return [x*b for x in a]
def dot(a, b): return sum(x*y for x, y in zip(a, b))
def length(a): return math.sqrt(dot(a, a))
def cross(a, b): return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]


def ceiling(height, rc):
    if rc:
        return height-500 if 500 <= height < 950 or height >= 1500 else -1
    return height-800 if height >= 800 else -1


def oracle(case):
    p = case['parameters']
    move, turn = case['move'][:], case['turn'][:]
    right, forward, up = case['right'], case['forward'], case['up']
    wind = [case['windGTA'][0], case['windGTA'][2], -case['windGTA'][1]]
    air = move[:] if case['missionVehicle'] else add(move, mul(wind, -p['windMult']))
    step, gas = case['step'], case['throttle']
    rc = case['model'] in (464, 465, 501)
    above = ceiling(case['altitude'], rc)

    def torque(axis, value, arm):
        nonlocal turn
        turn = add(turn, cross(arm, mul(axis, value)))

    if case['kind'] == 'heli':
        move = mul(move, p['moveRes']**step)
        move[1] += (.5-move[1])*.008*step
        axial = dot(air, up)
        power = gas*p['thrust']+.45-(axial*2 if axial > 0 else axial)*p['thrustFallOff']
        move = add(move, mul(up, power*.008*step*(10/(above+10) if above > 0 else 1)))
        recovery = add([0, 1, 0], mul(wind, p['windMult']))
        recovery = mul(recovery, 1/length(recovery))
        for axis in (right, forward):
            tilt = dot(axis, recovery)
            correction = max(-p['formLift'], min(p['formLift'], tilt)) if up[1] > 0 else (-p['formLift'] if axis[1] < 0 else p['formLift'])
            torque(up, -correction*p['attackLift']*step, axis)
        side = -dot(air, right)
        move = add(move, mul(right, p['sideSlip']*side*abs(side)*step))
        torque(right, p['yawStab']*side*abs(side)*step, mul(forward, -1))
        exponent = 1 if rc else length(move)+1
    else:
        speed = dot(air, forward)
        if rc: move[1] += .004*step
        hover = case['model'] == 539
        ground = gas <= 0 and (hover or case['wheels'] > 0)
        if ground:
            power = min(gas-7.76*speed, 0)*p['thrust'] if gas != 0 and dot(move, forward) < .02 else 0
        else:
            power = (gas if hover else (1+gas)/2)*p['thrust']
            fall = p['thrustFallOff']
            if speed > 0 and fall < 1:
                power *= max(0, 1-(3*(speed+fall)**2 if fall < 0 else .65*(speed-fall)**2))
        move = add(move, mul(forward, power*.008*step))
        side = -dot(air, right)
        move = add(move, mul(right, p['sideSlip']*side*abs(side)*step))
        rear = mul(forward, -3)
        tail = add(move, cross(turn, add(rear, mul(case['middle'], -1))))
        sideways, vertical = -dot(tail, right), -dot(tail, up)
        torque(right, p['yawStab']*sideways*abs(sideways)*step, rear)
        horizon = [-forward[2], 0, forward[0]]
        if up[1] <= 0: horizon = mul(horizon, -1)
        recovery = p['rollStab']*(-1 if right[1] > 0 else 1)*(1-dot(right, horizon))*(1-abs(forward[1]))*.5
        torque(right, recovery*step, up)
        torque(up, p['pitchStab']*vertical*abs(vertical)*step, rear)
        form = p['formLift']
        if rc:
            if speed*speed*form > .004: form = .004/(speed*speed)
        elif case['kind'] == 'plane' and not case['gearUp']:
            form *= p['gearDownL']
        angle = -math.asin(max(-1, min(1, dot(air, up)/max(.01, length(air)))))
        lift = (form+angle*p['attackLift'])*speed*speed*step
        if lift > .008*step and above > 0: lift = max(0, 1-above*.02)*.008*step
        move = add(move, mul(up, lift))
        exponent = length(move)*(6 if rc else 2)
    components = [dot(turn, axis) for axis in (right, forward, up)]
    turn = [0, 0, 0]
    for i, axis in enumerate((right, forward, up)):
        v, resistance = components[i], p['speedRes'][i]
        decay = p['turnRes'][i]**step
        updated = v*decay**exponent if resistance <= 0 else v+((decay/(1+v*v*resistance))**step*v-v)*exponent
        turn = add(turn, mul(axis, updated))
    if length(move) > 1.5: move = mul(move, 1.5/length(move))
    if length(turn) > .2: turn = mul(turn, .2/length(turn))
    return dict(move=move, turn=turn)


def rows_from_owner(handling, ide):
    models = {}
    for line in ide.read_text(encoding='latin-1').splitlines():
        fields = [v.strip() for v in line.split(',')]
        if len(fields) >= 5 and fields[0].isdigit() and fields[3] in ('plane', 'heli', 'car'):
            models.setdefault(fields[4].upper(), (int(fields[0]), fields[3]))
    rows = []
    for line in handling.read_text(encoding='latin-1').splitlines():
        fields = line.split()
        if not fields or fields[0] != '$' or fields[1] not in models: continue
        # Match the PC text loader's numeric prefix (the stock RCRAIDER row has 0.1s).
        values = [float(re.match(r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[Ee][+-]?\d+)?', v).group()) for v in fields[2:]]
        assert len(values) == 21 and all(map(math.isfinite, values)), fields[1]
        model, kind = models[fields[1]]
        rows.append((fields[1], model, kind, dict(zip(FIELDS, values[:15]), turnRes=values[15:18], speedRes=values[18:21])))
    assert len(rows) >= 20, 'The supplied files do not contain the expected original aircraft rows.'
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--handling', type=Path)
    parser.add_argument('--ide', type=Path)
    args = parser.parse_args()
    assert bool(args.handling) == bool(args.ide), 'Supply both owner-local files.'
    if args.handling:
        rows = rows_from_owner(args.handling, args.ide)
    else:
        # Independently authored handling: CI boundary coverage, never original-data acceptance.
        p = dict(zip(FIELDS, [.7, .3, -.0003, .003, .1, .003, -.003, .001, .002, .025, .16, .3, 1.2, .2, .998]),
                 turnRes=[.997, .996, .994], speedRes=[.5, 0, 8])
        rows = [(str(model), model, kind, p) for model, kind in [(593, 'plane'), (487, 'heli'), (464, 'plane'), (465, 'heli'), (501, 'heli'), (539, 'car')]]
    cases = []
    for name, model, kind, parameters in rows:
        for height in [50., 500., 800., 825., 850., 949., 950., 1499., 1500.]:
            for step in [.5, 1., 5/3]:
                for sample in range(3):
                    bank = [0, .4, 2.2][sample]
                    case = dict(name=f'{name}/{height}/{step}/{sample}', parameters=parameters, model=model, kind=kind,
                        step=step, throttle=[-1., 0., 1.][sample], wheels=4 if sample == 0 else 0,
                        altitude=height, gearUp=sample == 2, middle=[.15, -.2, .1],
                        right=[math.cos(bank), math.sin(bank), 0], up=[-math.sin(bank), math.cos(bank), 0],
                        forward=[0, 0, -1], move=[[.03, -.3, -.5], [-.1, .4, -.5], [.1, -.4, -.8]][sample], turn=[.01, -.02, .015])
                    cases.append(case)
    base_cases=cases
    cases=[]
    for base in base_cases:
        for wind, mission in [([0.,0.,0.],False),([.4,-.3,.1],False),([.4,-.3,.1],True)]:
            case=dict(base,windGTA=wind,missionVehicle=mission,name=base['name']+f'/wind{wind}/mission{mission}')
            case['expected']=oracle(case)
            cases.append(case)
    output = ROOT/'local-only/research/original-aircraft'
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output, prefix='checks-') as name:
        work = Path(name)
        data = work/'cases.json'; data.write_text(json.dumps(cases))
        renderer=ROOT/'ios/App/NativeWorldRenderer.swift'
        sources = [ROOT/'ios/App'/f'{n}.swift' for n in NAMES]+[Path(__file__).with_suffix('.swift'),renderer]
        before = {p: p.read_bytes() for p in sources}
        frozen = []
        for p, contents in before.items():
            if p==renderer:continue
            copy = work/p.name; copy.write_bytes(contents); frozen.append(str(copy))
        assignments=[line.strip() for line in before[renderer].decode().splitlines() if line.strip().startswith('input.pitch = ')]
        assert len(assignments)==1, 'Expected exactly one native vehicle pitch assignment.'
        carrier=work/'RendererAircraftInput.swift'
        carrier.write_text('import Foundation\nenum RendererAircraftInput {static func value(vehicleKind:String,lookVertical:Float)->NativeVehicleDynamics.Input {var input=NativeVehicleDynamics.Input();let turn:Float=0\n'+assignments[0]+'\nreturn input}}\n')
        frozen.append(str(carrier))
        compiled = subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-j', '1', '-num-threads', '1',
            '-module-cache-path', str(output/'modules'), *frozen, '-o', str(work/'check')], capture_output=True, text=True)
        (output/'compile.log').write_text(compiled.stdout+compiled.stderr)
        if compiled.returncode: print(compiled.stderr); compiled.check_returncode()
        checked = subprocess.run([str(work/'check'), str(data)], capture_output=True, text=True)
        held = all(p.read_bytes() == contents for p, contents in before.items())
        report = dict(status='PASS' if checked.returncode == 0 and held else 'FAIL',
            reference=f'https://github.com/gta-reversed/gta-reversed/blob/{PIN}/source/game_sa/Entity/Vehicle/Vehicle.cpp',
            originalHandlingRows=len(rows) if args.handling else 0, forceContexts=len(cases), sourceUnchanged=held,
            sources={str(p.relative_to(ROOT)): hashlib.sha256(v).hexdigest() for p, v in before.items()},
            ownerFiles={str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in [args.handling, args.ide]} if args.handling else {},
            output=checked.stdout+checked.stderr,
            limitations=['Independent equation oracle using a pinned supplementary reconstruction; not retail runtime acceptance.',
                        'Wind-force contexts use zero steering; separate direction/subtype filter cases do not establish matched stock caller timing. Skimmer water/low-power variants and retail flight comparison remain separate.',
                        'Wind vectors are authored boundary cases; original gust/weather sampling has a separate owner-data gate.',
                        'Direction cases compile the literal renderer pitch assignment with real flight forces; they do not establish physical input feel or retail caller timing.'])
        target = output/('owner-report.json' if args.handling else 'authored-report.json')
        target.write_text(json.dumps(report, indent=2)+'\n')
        print(checked.stdout+checked.stderr, end=''); checked.check_returncode(); assert held
        print('Owner handling rows:', report['originalHandlingRows'])


if __name__ == '__main__': main()
