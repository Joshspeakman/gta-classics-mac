#!/usr/bin/env python3
"""gta_qa.py <gta3|vc|sa> <plan> [--out DIR] [--mode WxH] [--msaa N] [--light ps2|pc] [--keep]

Effects QA: runs a game in test mode (DS_TEST, background window, sound muted) into its first gameplay scene, then
goes through a plan of scenes, each set up with the game's own cheats (typed), game memory held at a value (effect
flags, the clock) and pad input, and takes a screenshot of each (DS_SHOT_FINAL: as shown). Writes DIR/NN_name.png,
DIR/index.txt (the scenes, the frame rate around each, crashes) and DIR/game.log. Plans are below (PLANS); the
addresses are this project's builds' (Steam executables: GTA III 1.1 Mac, Vice City Windows 1.1, San Andreas 3.0).

--installed <app> runs a downloaded app's own program on the game it set up instead of the last build in work/ (the
setup's folder under --home's Games; the game's files are read, the run's saves go to DIR).

The games go by their own clocks, so the timings are generous; a scene's 'wait' is how long it settles before its shot.
"""
import os, sys, time, subprocess, shutil, argparse, re, resource, json

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WORK = os.path.join(ROOT, 'work')
GAMES = {
    'gta3': dict(bin='gta3/app/GTA3', exe='gta3/gta3.exe', game='~/Games/GTA3Native/game-files/GTAIII'),
    'vc': dict(bin='gtavc/app/GTAVC', exe='gtavc/gta-vc.exe', game='~/Games/GTAVCNative/game-files/Grand Theft Auto Vice City'),
    'sa': dict(bin='gtasa/app/GTASA', exe='gtasa/gta_sa.exe', game='~/Games/GTASANative/game-files/GTA San Andreas'),
}

# Getting into play from a fresh start (no save): Return through the menus (Start Game, New Game), the opening
# cutscene, then the first scene. (seconds from launch, command)
INTRO = {
    'sa': [(30 + 6 * i, 'key:13') for i in range(6)] + [(92, None)],                    # CJ in the Grove Street alley by the BMX
    'vc': [(25 + 5 * i, 'key:13') for i in range(5)] + [(62, 'key:70'), (72, None)],   # Tommy in the Admiral
    'gta3': [(25 + 5 * i, 'key:13') for i in range(5)] + [(70, None)],                  # after the bridge cutscene, in the car
}

def save_plan(flag, yes):
    """slot 1, "are you sure", Yes (the keys to it), and out"""
    return [('before', [], 2, []), ('save menu', ['poke:%x=1' % flag], 4, []), ('slot 1', ['key:40'], 2, []), ('sure', ['key:13'], 3, []),
            ('yes', yes, 2, []), ('saved', ['key:13'], 5, []), ('back in play', ['key:13'], 4, [])]

def road_points(game, n=16):
    """n street-level places spread over the map: road pieces from the game's own placement lists (data/maps/*.ipl, inst:
    id, model, [VC: interior,] x, y, z, ...), the farthest from those picked so far each time (a soak's tour)."""
    import glob
    root = os.path.join(os.path.expanduser(GAMES[game]['game']), 'data', 'maps'); pts = []
    for path in sorted(glob.glob(os.path.join(root, '**', '*.ipl'), recursive=True)):
        sec = None
        for line in open(path, errors='replace'):
            l = line.strip()
            if l in ('inst', 'cull', 'zone', 'pick', 'path', 'occl', 'enex', 'grge', 'jump', 'tcyc', 'auzo', 'mult', 'cars'): sec = l; continue
            if l == 'end': sec = None; continue
            f = [x.strip() for x in l.split(',')]
            if sec != 'inst' or len(f) < 6 or 'road' not in f[1].lower() or 'lod' in f[1].lower(): continue
            try: x, y, z = (float(v) for v in (f[3:6] if game == 'vc' else f[2:5]))
            except ValueError: continue
            if -3000 < x < 3000 and -3000 < y < 3000 and -20 < z < 200: pts.append((x, y, z))
    if not pts: return []
    pts.sort(); tour = [pts[len(pts) // 2]]
    while len(tour) < n:
        tour.append(max(pts, key=lambda p: min((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 for q in tour)))
    return tour

def soak(game, hour_addr, weathers, first=(), laps=1):
    """the soak: each place in turn (in a car: it takes the drop better) with the weather and the hour changing, the
    player and the car kept whole"""
    return list(first) + [('place %d (%.0f, %.0f)' % (k, x, y), ['gta:phealth,100', 'gta:vhealth,1000', 'gta:weather,%d' % weathers[k % len(weathers)],
             hold((hour_addr, (3 * k + 6) % 24)), 'tp:%.1f,%.1f,%.1f' % (x, y, z + 1.5)], 12, [])
            for k, (x, y, z) in enumerate(road_points(game) * laps)]

def modern_plan(game):
    """each step: its input held for a time with the player and camera traced (gta:state,<step>,<frames>), then let go"""
    guns = {'gta3': 'GUNSGUNSGUNS', 'vc': 'THUGSTOOLS', 'sa': 'LXGIWYL'}[game]
    steps = [('out of the car', ['key:70'], 4, [])] if game == 'vc' else [('Grove Street', ['leave', 'tp:2495,-1670,13.4'], 6, [])] if game == 'sa' else []
    def step(k, name, inputs, secs, release=('pad:0,0,0,0,0',)):
        return ('%d %s' % (k, name), list(inputs) + ['gta:state,%d,%d' % (k, int(secs * 60) + 30)], secs, list(release))
    steps += [step(1, 'idle', [], 1, ()),
        step(2, 'left stick left', ['pad:0,-1,0,0,0'], 1.5), step(3, 'left stick right', ['pad:0,1,0,0,0'], 1.5),
        step(4, 'left stick back', ['pad:0,0,1,0,0'], 1.5), step(5, 'right stick right, idle', ['pad:0,0,0,1,0'], 0.6),
        step(6, 'forward + right stick right', ['pad:0,0,-1,1,0'], 1.0), step(7, 'forward 3 s', ['pad:0,0,-1,0,0'], 3.0),
        step(16, 'camera turned (right stick 0.4 s)', ['pad:0,0,0,1,0'], 0.4), step(17, 'left stick left 6 s (camera eases behind)', ['pad:0,-1,0,0,0'], 6.0),
        ('guns', ['gta:guns' if game == 'sa' else 'cheat:' + guns], 3, [])] + [('next weapon %d' % n, ['pad:40,0,0,0,0', 'sleep:0.6', 'pad:0,0,0,0,0'], 0.6, []) for n in range(1, 3)] + [
        step(18, 'gun: camera turned 90 (right stick)', ['pad:0,0,0,1,0'], 0.25), step(19, 'gun: fire (RT) standing, camera off to the side', ['pad:20,0,0,0,0'], 1.0),
        step(8, 'gun: left stick left', ['pad:0,-1,0,0,0'], 1.5), step(9, 'gun: aim (LT) + left stick right', ['pad:10,1,0,0,0'], 1.5),
        step(10, 'gun: fire (RT) + left stick left', ['pad:20,-1,0,0,0'], 1.0),
        step(11, 'keyboard A (left)', ['hold:65,90'], 1.6, ()), step(12, 'keyboard S (back)', ['hold:83,90'], 1.6, ()),
        step(13, 'mouse right, idle', ['rel:300,0'], 1.2, ()), step(14, 'keyboard W + mouse left', ['hold:87,90', 'rel:-300,0'], 1.6, ()),
        step(15, 'settled', [], 1, ())]
    return steps

def pedal_plan(game):
    """Modern's analog pedals: RT and LT held at part travel in a car; the car's memory dumped at each (the gas and brake
    pedal floats found by comparing them) and its speed traced"""
    veh = {'gta3': 'peek:952628,310', 'vc': 'peek:949d30,3a8', 'sa': 'peek:b64788,58c'}[game]
    path = veh[5:]
    steps = {'gta3': [('in the car', ['enter:' + path], 1, [])], 'vc': [('in the car', ['enter:' + path], 1, [])],
             'sa': [('Grove Street', ['leave', 'gta:weather,0', 'tp:' + os.environ.get('QA_TP', '2495,-1670,13.4')], 8, []), ('a vehicle', ['gta:spawncar,' + os.environ.get('QA_SPAWN_MODEL', '0')], 3, []), ('in the car', ['enter:' + path], 1, [])]}[game]
    steps += [('vehicle', [veh, 'gta:state,19,1'], 1.5, [])]
    for k, v in ((20, 0.25), (21, 0.5), (22, 0.75), (23, 1.0)):   # from a stop, at the same place: the pedal and the speed
        steps += [('RT %.2f' % v, ['tp:{pos}', 'sleep:0.4', 'gta:vspeed,0,40', 'sleep:1.6', 'pad:20,0,0,0,0,0,%.2f' % v, 'gta:state,%d,75' % k,
                                   'sleep:0.8', 'dump:{veh},800,{out}/gas_%03d.bin' % int(v * 100), 'sleep:0.6', 'pad:0,0,0,0,0'], 0.2, [])]
    for k, v in ((24, 0.5), (25, 1.0)):                             # moving, then braking
        steps += [('LT %.2f' % v, ['tp:{pos}', 'sleep:0.4', 'gta:vspeed,0,40', 'sleep:1.2', 'gta:vspeed,0.35,15', 'sleep:0.3',
                                   'pad:10,0,0,0,0,%.2f,0' % v, 'gta:state,%d,60' % k, 'sleep:0.3', 'dump:{veh},800,{out}/brake_%03d.bin' % int(v * 100),
                                   'sleep:0.8', 'pad:0,0,0,0,0'], 0.2, [])]
    steps += [('keyboard W + RT 0.25', ['tp:{pos}', 'sleep:0.4', 'gta:vspeed,0,40', 'sleep:1.6', 'pad:20,0,0,0,0,0,0.25', 'hold:87,70', 'gta:state,26,60',
                                        'sleep:0.8', 'dump:{veh},800,{out}/gas_kbd.bin', 'sleep:0.4', 'pad:0,0,0,0,0'], 0.2, []),
              ('A (nitrous) + RT 0.25', ['tp:{pos}', 'sleep:0.4', 'gta:vspeed,0,40', 'sleep:1.6', 'pad:22,0,0,0,0,0,0.25', 'gta:state,27,60',
                                         'sleep:0.8', 'dump:{veh},800,{out}/gas_a.bin', 'sleep:0.4', 'pad:0,0,0,0,0'], 0.2, [])]
    return steps

def sa_aim_plan(game):
    """San Andreas: aiming a pistol (LT = the right mouse button) standing, with the keyboard, with the stick"""
    def step(k, name, inputs, secs, release=('pad:0,0,0,0,0',)):
        return ('%d %s' % (k, name), list(inputs) + ['gta:state,%d,%d' % (k, int(secs * 60) + 30)], secs, list(release))
    return [('Grove Street', ['leave', 'tp:2495,-1670,13.4'], 6, []), ('guns', ['gta:guns'], 3, []), ('a two-handed gun', ['weapon:' + os.environ.get('QA_WEAPON', '30')], 1, [])] + [
        step(30, 'camera turned', ['pad:0,0,0,1,0'], 0.3), step(31, 'LT standing', ['pad:10,0,0,0,0'], 1.5),
        step(32, 'LT + keyboard D', ['pad:10,0,0,0,0', 'hold:68,90'], 1.5), step(33, 'LT + stick right', ['pad:10,1,0,0,0'], 1.5),
        step(34, 'LT + stick up', ['pad:10,0,-1,0,0'], 1.5), step(35, 'released', [], 1)]

def hold(*pairs): return 'pin:' + ','.join('%x=%x' % p for p in pairs)
def unhold(*addrs): return 'unpin:' + ','.join('%x' % a for a in addrs) + '\npoke:' + ','.join('%x=0' % a for a in addrs)   # and back to 0

# San Andreas: CClock hours 0xb51c7b; CPostEffects flags 0xc30310 night vision, 0xc30311 infrared vision
SA_HOUR, SA_NV, SA_IR = 0xb51c7b, 0xc30310, 0xc30311
PLANS = {
    'sa-effects': [
        # (name, commands, seconds to settle, commands after the shot)
        ('morning', [], 3, []),
        ('noon very sunny (heat haze)', ['cheat:ICIKPYH', hold((SA_HOUR, 13))], 10, []),
        ('noon overcast', ['cheat:ALNSFMZO'], 8, []),
        ('rain', ['cheat:AUIFRVQS'], 10, []),
        ('fog', ['cheat:CFVFGMJ'], 10, []),
        ('sandstorm', ['cheat:CWJXUOC'], 10, []),
        ('sunny again', ['cheat:AFZLLQLL'], 8, []),
        ('dusk', [hold((SA_HOUR, 20))], 8, []),
        ('night', [hold((SA_HOUR, 23))], 8, []),
        ('night vision (night)', [hold((SA_NV, 1))], 4, [unhold(SA_NV)]),
        ('infrared (night)', [hold((SA_IR, 1))], 4, [unhold(SA_IR)]),
        ('night vision (day)', [hold((SA_HOUR, 13), (SA_NV, 1))], 6, [unhold(SA_NV)]),
        ('infrared (day)', [hold((SA_IR, 1))], 4, [unhold(SA_IR)]),
        ('day again', [], 3, []),
    ],
    'sa-places': [   # teleports (tp:, the game's own CEntity::Teleport); 8 s for the area to stream in
        ('desert noon (heat haze)', ['cheat:ICIKPYH', hold((SA_HOUR, 13)), 'tp:-750,1980,60'], 10, []),
        ('Mount Chiliad view (distance haze)', ['tp:-2330,-1630,484'], 10, []),
        ('Santa Maria beach (water)', ['tp:370,-1900,8'], 10, []),
        ('downtown Los Santos', ['tp:1480,-1730,14'], 10, []),
        ('San Fierro', ['tp:-2000,150,28'], 10, []),
        ('Las Venturas strip at night', [hold((SA_HOUR, 22)), 'tp:2040,1340,11'], 10, []),
        ('Los Santos at night', ['tp:1480,-1730,14'], 10, []),
        ('Grove Street rain at night', ['cheat:AUIFRVQS', 'tp:2495,-1670,14'], 12, []),
    ],
    'sa-tp': [('before', [], 2, []), ('downtown Los Santos', ['tp:1480,-1730,14'], 10, []), ('Santa Maria beach', ['tp:370,-1900,8'], 10, [])],
    # round 2: weather set directly (gta:weather), the player's vehicle driven fast (gta:vspeed), set on fire and blown up
    # (gta:vhealth); peek checks the vehicle's health offset (1000.0 = 0x447a0000)
    'vc-round2': [
        ('start (in the Admiral)', ['peek:949d30,3a8,204'], 3, []),
        ('hurricane', ['gta:weather,5'], 8, []),
        ('rain', ['gta:weather,2'], 6, []),
        ('fog', ['gta:weather,3'], 6, []),
        ('extra sunny noon', ['gta:weather,4', hold((0xa0fb75, 12))], 6, []),
        ('driving fast (trails)', ['gta:vspeed,0.7,240'], 2, []),
        ('engine on fire', ['gta:vhealth,200'], 4, []),
        ('explosion', ['gta:vhealth,0'], 3, []),
        ('after the explosion', [], 4, []),
        ('night', [hold((0xa0fb75, 23))], 6, []),
    ],
    'gta3-round2': [
        ('start', [], 2, []),
        ('in the car', ['key:70'], 4, ['peek:952628,310,200']),
        ('rain', ['gta:weather,2'], 6, []),
        ('fog', ['gta:weather,3'], 6, []),
        ('sunny noon', ['gta:weather,0', hold((0x96e0df, 12))], 6, []),
        ('driving fast', ['gta:vspeed,0.7,240'], 2, []),
        ('engine on fire', ['gta:vhealth,200'], 4, []),
        ('explosion', ['gta:vhealth,0'], 3, []),
        ('after the explosion', [], 4, []),
        ('night', [hold((0x96e0df, 23))], 6, []),
    ],
    'sa-round2': [
        ('start', [], 2, []),
        ('a car (cheat)', ['cheat:CQZIJMB'], 3, []),
        ('in the car', ['key:70'], 4, ['peek:b64788,58c,4c0']),
        ('rain', ['gta:weather,8'], 8, []),
        ('fog', ['gta:weather,9'], 8, []),
        ('sandstorm', ['gta:weather,19'], 8, []),
        ('extra sunny noon', ['gta:weather,0', hold((SA_HOUR, 13))], 8, []),
        ('driving fast (speed blur)', ['gta:vspeed,0.8,300'], 2, []),
        ('engine on fire', ['gta:vhealth,200'], 4, []),
        ('explosion', ['gta:vhealth,0'], 3, []),
        ('after the explosion', [], 4, []),
        ('beach and sea', ['tp:330,-1960,4'], 10, []),
        ('night by the sea', [hold((SA_HOUR, 23))], 6, []),
    ],
    'gta3-veh-find': [('in the car', ['key:70'], 5, ['peek:952628,310', 'dump:3b0b0e0,400,{out}/veh.bin'])],
    'gta3-fire': [('in the car', ['key:70'], 5, []), ('sunny noon', ['gta:weather,0', hold((0x96e0df, 12))], 4, []),
                  ('engine fire (parked)', ['gta:vhealth,200'], 3, []), ('engine fire later', [], 3, []), ('explosion', ['gta:vhealth,0'], 2, [])],
    # texture filtering (DSR_ANISO): the alley's far road at noon, its frame's draws logged (D3D9_PROBE=x,y: one pixel's)
    'vc-road': [('start', [], 2, []), ('sunny noon', ['gta:weather,0', hold((0xa0fb75, 12))], 4, ['framelog'])],
    'vc-fire': [('start', [], 2, []), ('sunny noon', ['gta:weather,0', hold((0xa0fb75, 12))], 4, []),
                ('engine fire (parked)', ['gta:vhealth,200'], 3, []), ('engine fire later', [], 3, []), ('explosion', ['gta:vhealth,0'], 2, [])],
    'sa-speed': [('Las Venturas airport', ['gta:weather,0', hold((SA_HOUR, 13)), 'tp:1477,1500,11'], 8, []),
                 ('a car (cheat)', ['cheat:CQZIJMB'], 3, []), ('in the car', ['key:70'], 4, ['peek:b64788,58c,4c0']),
                 ('driving fast (speed blur)', ['gta:vspeed,0.8,400'], 2, ['framelog']), ('still fast', [], 1, []),
                 ('engine on fire', ['gta:vhealth,200'], 3, []), ('explosion', ['gta:vhealth,0'], 2, []), ('after', [], 3, [])],
    # controls on foot: the left stick moves, the right stick looks (pad: buttons, lx, ly, rx, ry; up is -1)
    'sa-controls': [('on foot', [], 2, []),
        ('left stick right (0.7 s)', ['pad:0,1,0,0,0'], 0.7, []), ('left stick right (2 s)', [], 1.3, ['pad:0,0,0,0,0']),
        ('settled', [], 1.5, []),
        ('right stick right (1 s)', ['pad:0,0,0,1,0'], 1, ['pad:0,0,0,0,0']),
        ('right stick up (1 s)', ['pad:0,0,0,0,-1'], 1, ['pad:0,0,0,0,0']),
        ('right stick down (1 s)', ['pad:0,0,0,0,1'], 1, ['pad:0,0,0,0,0']),
        ('left stick up (forward, 1 s)', ['pad:0,0,-1,0,0'], 1, ['pad:0,0,0,0,0']),
        ('left stick left (1 s)', ['pad:0,-1,0,0,0'], 1, ['pad:0,0,0,0,0'])],
    'gta3-controls': [('on foot', [], 2, []),
        ('left stick right (0.7 s)', ['pad:0,1,0,0,0'], 0.7, []), ('left stick right (2 s)', [], 1.3, ['pad:0,0,0,0,0']),
        ('settled', [], 1.5, []),
        ('right stick right (1 s)', ['pad:0,0,0,1,0'], 1, ['pad:0,0,0,0,0']),
        ('right stick up (1 s)', ['pad:0,0,0,0,-1'], 1, ['pad:0,0,0,0,0']),
        ('right stick down (1 s)', ['pad:0,0,0,0,1'], 1, ['pad:0,0,0,0,0']),
        ('left stick up (forward, 1 s)', ['pad:0,0,-1,0,0'], 1, ['pad:0,0,0,0,0']),
        ('left stick left (1 s)', ['pad:0,-1,0,0,0'], 1, ['pad:0,0,0,0,0'])],
    'vc-controls': [('out of the car', ['key:70'], 4, [])] + [('on foot', [], 2, []),
        ('left stick right (0.7 s)', ['pad:0,1,0,0,0'], 0.7, []), ('left stick right (2 s)', [], 1.3, ['pad:0,0,0,0,0']),
        ('settled', [], 1.5, []),
        ('right stick right (1 s)', ['pad:0,0,0,1,0'], 1, ['pad:0,0,0,0,0']),
        ('right stick up (1 s)', ['pad:0,0,0,0,-1'], 1, ['pad:0,0,0,0,0']),
        ('right stick down (1 s)', ['pad:0,0,0,0,1'], 1, ['pad:0,0,0,0,0']),
        ('left stick up (forward, 1 s)', ['pad:0,0,-1,0,0'], 1, ['pad:0,0,0,0,0']),
        ('left stick left (1 s)', ['pad:0,-1,0,0,0'], 1, ['pad:0,0,0,0,0'])],
    'sa-controls2': [('on foot', [], 2, []),
        ('camera turned a little (right stick)', ['pad:0,0,0,0.6,0'], 0.4, ['pad:0,0,0,0,0']), ('settled', [], 1.5, []),
        ('left stick right 0.3 s', ['pad:0,1,0,0,0'], 0.3, []), ('left stick right 0.8 s', [], 0.5, []), ('left stick right 1.5 s', [], 0.7, ['pad:0,0,0,0,0']),
        ('stopped', [], 1, []),
        ('left stick left 0.3 s', ['pad:0,-1,0,0,0'], 0.3, []), ('left stick left 0.8 s', [], 0.5, ['pad:0,0,0,0,0']),
        ('right stick up (look up)', ['pad:0,0,0,0,-1'], 0.6, ['pad:0,0,0,0,0']),
        ('right stick down (look down)', ['pad:0,0,0,0,1'], 1.2, ['pad:0,0,0,0,0'])],
    'gta3-controls2': [('on foot', [], 2, []),
        ('camera turned a little (right stick)', ['pad:0,0,0,0.6,0'], 0.4, ['pad:0,0,0,0,0']), ('settled', [], 1.5, []),
        ('left stick right 0.3 s', ['pad:0,1,0,0,0'], 0.3, []), ('left stick right 0.8 s', [], 0.5, []), ('left stick right 1.5 s', [], 0.7, ['pad:0,0,0,0,0']),
        ('stopped', [], 1, []),
        ('left stick left 0.3 s', ['pad:0,-1,0,0,0'], 0.3, []), ('left stick left 0.8 s', [], 0.5, ['pad:0,0,0,0,0']),
        ('right stick up (look up)', ['pad:0,0,0,0,-1'], 0.6, ['pad:0,0,0,0,0']),
        ('right stick down (look down)', ['pad:0,0,0,0,1'], 1.2, ['pad:0,0,0,0,0'])],
    'vc-controls2': [('out of the car', ['key:70'], 4, [])] + [('on foot', [], 2, []),
        ('camera turned a little (right stick)', ['pad:0,0,0,0.6,0'], 0.4, ['pad:0,0,0,0,0']), ('settled', [], 1.5, []),
        ('left stick right 0.3 s', ['pad:0,1,0,0,0'], 0.3, []), ('left stick right 0.8 s', [], 0.5, []), ('left stick right 1.5 s', [], 0.7, ['pad:0,0,0,0,0']),
        ('stopped', [], 1, []),
        ('left stick left 0.3 s', ['pad:0,-1,0,0,0'], 0.3, []), ('left stick left 0.8 s', [], 0.5, ['pad:0,0,0,0,0']),
        ('right stick up (look up)', ['pad:0,0,0,0,-1'], 0.6, ['pad:0,0,0,0,0']),
        ('right stick down (look down)', ['pad:0,0,0,0,1'], 1.2, ['pad:0,0,0,0,0'])],
    'gta3-vt': [('on foot', [], 2, ['peek:952628,0', 'peek:952628,0,20', 'peek:952628,0,2c'])],
    'vc-carlook': [('in the car', [], 2, []), ('right stick right (1 s)', ['pad:0,0,0,1,0'], 1, ['pad:0,0,0,0,0']), ('released', [], 1, []),
        ('right stick left (1.5 s)', ['pad:0,0,0,-1,0'], 1.5, ['pad:0,0,0,0,0']), ('driving, released (springs back)', ['gta:vspeed,0.3,120'], 2, []),
        ('right stick up (1 s)', ['pad:0,0,0,0,-1'], 1, ['pad:0,0,0,0,0']), ('right stick down (1 s)', ['pad:0,0,0,0,1'], 1, ['pad:0,0,0,0,0'])],
    'gta3-carlook': [('in the car', ['key:70'], 5, []), ('right stick right (1 s)', ['pad:0,0,0,1,0'], 1, ['pad:0,0,0,0,0']), ('released', [], 1, []),
        ('right stick up (1 s)', ['pad:0,0,0,0,-1'], 1, ['pad:0,0,0,0,0']), ('right stick down (1 s)', ['pad:0,0,0,0,1'], 1, ['pad:0,0,0,0,0'])],
    'sa-carlook': [('airport', ['gta:weather,0', hold((SA_HOUR, 13)), 'tp:1477,1500,11'], 8, []), ('a car', ['cheat:CQZIJMB'], 3, []),
                   ('in the car', ['key:70'], 4, []), ('right stick right (1 s)', ['pad:0,0,0,1,0'], 1, ['pad:0,0,0,0,0']), ('released', [], 1, []),
        ('right stick up (1 s)', ['pad:0,0,0,0,-1'], 1, ['pad:0,0,0,0,0']), ('right stick down (1 s)', ['pad:0,0,0,0,1'], 1, ['pad:0,0,0,0,0'])],
    'sa-fail': [('in the first mission', ['peek:b64788,540'], 3, []), ('on the bike', ['key:70'], 4, []),
                ('wasted (mission failed)', ['gta:phealth,0'], 4, []), ('after', [], 6, []), ('respawned', [], 8, []),
                ('wasted again', ['gta:phealth,0'], 4, []), ('after again', [], 10, [])],
    # Modern on foot, measured (gta:state after each step: the player's facing, the camera's): the left stick and WASD move
    # the player toward where they point, seen from the camera, turning him; the right stick and the mouse turn the camera
    'gta3-modern': None, 'vc-modern': None, 'sa-modern': None,
    'gta3-pedals': None, 'vc-pedals': None, 'sa-pedals': None,
    'sa-aim2': None,
    # the car camera's memory while driving (TheCamera, two dumps a second apart: finding CCam::Source and friends)
    'vc-camdump': [('driving', ['gta:vspeed,0.35,240'], 2, []), ('dumped', ['dump:7e3690,800,{out}/cam1.bin'], 1, []), ('again', ['dump:7e3690,800,{out}/cam2.bin'], 1, [])],
    'gta3-camdump': [('driving', ['gta:vspeed,0.35,240'], 2, []), ('dumped', ['dump:70be38,800,{out}/cam1.bin'], 1, []), ('again', ['dump:70be38,800,{out}/cam2.bin'], 1, [])],
    # Modern aiming (the host pad's bits: LT 0x10, RT 0x20, LB 0x40): a gun from the weapons cheat, aim, look, fire
    **{'%s-aim' % g: {'sa': [], 'vc': [('out of the car (Y, a tap: held, it gets back in)', ['pad:8,0,0,0,0'], 0.15, ['pad:0,0,0,0,0']), ('on foot', [], 3, [])],
                      'gta3': [('wasted: the first mission starts again, on foot beside the car (he cannot get out of it at first)', ['gta:phealth,0'], 14, [])]}[g] + [('weapons', ['cheat:' + cheat], 3, [])] +
                     [('next weapon (LB) %d' % k, ['pad:40,0,0,0,0'], 0.5, ['pad:0,0,0,0,0']) for k in range(1, presses + 1)] + [
                      ('aiming (LT)', ['pad:10,0,0,0,0'], 1.5, []), ('aiming, right stick right', ['pad:10,0,0,1,0'], 1, []),
                      ('aiming, right stick up', ['pad:10,0,0,0,-1'], 1, []), ('firing (LT + RT)', ['pad:30,0,0,0,0'], 1, ['pad:0,0,0,0,0']),
                      ('let go', [], 1, [])]
       for g, cheat, presses in (('gta3', 'GUNSGUNSGUNS', 3), ('vc', 'THUGSTOOLS', 4), ('sa', 'LXGIWYL', 6))},   # (to a gun)
    # San Andreas' screen effects by their CPostEffects switches (0xc30310 on: night and infrared vision, the grain,
    # the darkness filter, CCTV)
    'sa-effects3': [(name, [hold((addr, 1))], 3, [unhold(addr)]) for name, addr in
                    (('night vision', 0xc30310), ('infrared', 0xc30311), ('grain', 0xc3030c), ('darkness filter', 0xc3031c), ('CCTV', 0xc3031d))],
    # the start as a player has it (with --movies "a,b": the intro movies skipped that many seconds in), into play
    'gta3-start': [('in play after the intro movies', [], 3, [])],
    'vc-blip': [('start', [], 3, ['framelog']), ('later', [], 2, [])],   # the radar at the start (its draws in the frame log)
    'gta3-melee': [('1 fists: idle', ['gta:state,1,60'], 1, []), ('2 fists: aim (LT) + left stick right', ['pad:10,1,0,0,0', 'gta:state,2,120'], 2, ['pad:0,0,0,0,0']),
                   ('3 fists: LT + left stick back', ['pad:10,0,1,0,0', 'gta:state,3,120'], 2, ['pad:0,0,0,0,0'])],   # Modern: a melee weapon keeps the PS2 movement while LT is held
    'gta3-blip': [('start', [], 2, []), ('in the car', ['enter:'], 6, ['framelog']), ('later', [], 3, [])],   # the first mission's radar blip (the hideout), its draws in the frame log
    'sa-start': [('in play after the intro movies', [], 3, [])],
    # GTA III's and Vice City's soaks: places from their own maps (road_points)
    'gta3-soak': soak('gta3', 0x96e0df, [0, 1, 2, 3]),
    'gta3-soak2': soak('gta3', 0x96e0df, [0, 1, 2, 3], laps=2),   # twice round: memory that keeps growing on the second lap is a leak
    'vc-soak2': soak('vc', 0xa0fb75, [0, 1, 2, 3, 4, 5], laps=2),   # on foot (moving 8-Ball's car restarts the first mission); two drops are fatal
    'vc-soak': soak('vc', 0xa0fb75, [0, 1, 2, 3, 4, 5]),
    # a soak: the whole map streamed in turn, weather and time changing (crashes, leaks, hitches)
    'sa-soak': [(name, ['gta:weather,%d' % w, hold((SA_HOUR, h)), 'tp:%s' % xyz], 12, []) for name, w, h, xyz in [
        ('Grove Street', 0, 9, '2495,-1670,14'), ('downtown LS', 1, 12, '1480,-1730,14'), ('Santa Maria', 2, 15, '370,-1900,8'),
        ('Vinewood', 4, 18, '1380,-930,35'), ('Flint County', 13, 21, '-90,-1180,3'), ('Angel Pine', 15, 23, '-2140,-2400,31'),
        ('Mount Chiliad', 16, 3, '-2330,-1630,484'), ('San Fierro downtown', 9, 6, '-1980,620,35'), ('Doherty', 7, 10, '-2050,190,28'),
        ('Bayside', 5, 13, '-2500,2350,5'), ('Bone County', 17, 14, '-200,1200,20'), ('Las Venturas strip', 11, 20, '2040,1340,11'),
        ('LV airport', 10, 0, '1477,1500,11'), ('Verdant Meadows', 18, 15, '410,2500,17'), ('Las Barrancas', 19, 12, '-780,1550,27'),
        ('back to Grove Street', 0, 16, '2495,-1670,14')]],
    # the repository's pictures (README, media/): clear weather, the help text gone, places spread over each map
    'gta3-media': [('place %d' % k, ['gta:phealth,100', 'gta:weather,0', hold((0x96e0df, h)), 'tp:%.1f,%.1f,%.1f' % (x, y, z + 1.5)], 14, [])
                   for k, ((x, y, z), h) in enumerate(zip(road_points('gta3', 10), [12, 17, 9, 15, 18, 11, 16, 13, 19, 10]))],
    'vc-media': [('out of the car', ['key:70'], 4, [])] + [('place %d' % k, ['gta:phealth,100', 'gta:weather,0', hold((0xa0fb75, h)), 'tp:%.1f,%.1f,%.1f' % (x, y, z + 1.5)], 14, [])
                   for k, ((x, y, z), h) in enumerate(zip(road_points('vc', 10), [18, 12, 17, 9, 15, 19, 11, 16, 13, 10]))],
    'sa-media': [('on foot', ['leave'], 2, [])] + [(name, ['gta:weather,0', hold((SA_HOUR, h)), 'tp:%s' % xyz], 14, []) for name, h, xyz in [
        ('Grove Street', 18, '2495,-1670,14'), ('downtown LS', 12, '1480,-1730,14'), ('Santa Maria', 17, '370,-1900,8'),
        ('Vinewood', 19, '1380,-930,35'), ('Mount Chiliad', 13, '-2330,-1630,484'), ('San Fierro downtown', 11, '-1980,620,35'),
        ('Bayside', 16, '-2500,2350,5'), ('Las Venturas strip', 21, '2040,1340,11'), ('Las Barrancas', 18, '-780,1550,27')]],
    # the same from a vehicle (the camera behind it): each place, then a few seconds under way (San Andreas: the BMX CJ starts on)
    'gta3-media2': [('in the car', ['enter:'], 4, [])] + [x for k, ((px, py, pz), h) in enumerate(zip([p for p in road_points('gta3', 14) if p[2] > 3][:8], [12, 17, 9, 15, 18, 11, 16, 13]))
                   for x in [('place %d' % k, ['gta:vhealth,1000', 'gta:weather,0', hold((0x96e0df, h)), 'tp:%.1f,%.1f,%.1f' % (px, py, pz + 2)], 9, []),
                             ('place %d driving' % k, ['gta:vspeed,0.45,150'], 2, [])]],
    'sa-media2': [('on the BMX', [], 2, [])] + [x for k, (name, h, xyz) in enumerate([
        ('Grove Street', 18, '2480,-1660,13.5'), ('downtown LS', 12, '1480,-1730,14'), ('Santa Maria', 17, '370,-1900,8'),
        ('Vinewood', 19, '1380,-930,35'), ('San Fierro downtown', 11, '-1980,620,35'), ('Bayside', 16, '-2500,2350,5'),
        ('Las Venturas strip', 21, '2040,1340,11'), ('desert road', 18, '-780,1550,27')])
                   for x in [(name, ['gta:vhealth,1000', 'gta:phealth,100', 'cheat:ASNAEB', 'gta:weather,0', hold((SA_HOUR, h)), 'tp:%s' % xyz], 9, []),
                             (name + ' riding', ['gta:vspeed,0.3,150'], 2, [])]],
    # San Andreas on foot, the camera raised to the horizon (right stick) before each shot
    'sa-media3': [x for name, h, xyz in [('Grove Street', 18, '2495,-1670,14'), ('Santa Maria', 17, '370,-1900,8'), ('Mount Chiliad', 16, '-2330,-1630,484'),
                                         ('downtown LS', 12, '1480,-1730,14'), ('Las Venturas strip', 21, '2040,1340,11'), ('Vinewood', 19, '1380,-930,35')]
                  for x in [(name, ['gta:phealth,100', 'cheat:ASNAEB', 'gta:weather,0', hold((SA_HOUR, h)), 'tp:%s' % xyz], 9, []),
                            (name + ' looking up', ['pad:0,0,0,0,-0.18'], 0.5, ['pad:0,0,0,0,0']), (name + ' looking up more', ['pad:0,0,0,0,-0.18'], 0.5, ['pad:0,0,0,0,0'])]],
    # finding the weather: memory around the clock before and after a weather cheat
    'vc-weather-find': [('before', ['dump:a0e000,3000,{out}/before.bin'], 2, []), ('rain', ['cheat:CATSANDDOGS'], 3, ['dump:a0e000,3000,{out}/after.bin'])],
    'gta3-weather-find': [('before', ['dump:96c000,4000,{out}/before.bin'], 2, []), ('rain', ['cheat:ILOVESCOTLAND'], 3, ['dump:96c000,4000,{out}/after.bin'])],
    'sa-haze': [('noon very sunny', ['cheat:ICIKPYH', hold((SA_HOUR, 13))], 12, ['framelog']), ('after', [], 3, [])],
    # Vice City: CClock hours 0xa0fb75; weather cheats
    'vc-effects': [
        ('start (in the Admiral)', [], 3, []),
        ('rain', ['cheat:CATSANDDOGS'], 10, []),
        ('fog', ['cheat:CANTSEEATHING'], 10, []),
        ('overcast', ['cheat:ABITDRIEG'], 8, []),
        ('sunny noon', ['cheat:ALOVELYDAY', hold((0xa0fb75, 12))], 8, []),
        ('dusk', [hold((0xa0fb75, 19))], 8, []),
        ('night', [hold((0xa0fb75, 23))], 8, []),
        ('night rain', ['cheat:CATSANDDOGS'], 10, []),
        ('dawn', ['cheat:ALOVELYDAY', hold((0xa0fb75, 6))], 8, []),
    ],
    # Vice City's car lights at night (no CBrightLights boxes on the head and tail lights): in the Admiral, then beside it
    'vc-carlights': [
        ('night, behind the car', ['cheat:ALOVELYDAY', hold((0xa0fb75, 23))], 10, []),
        ('frame log', ['framelog'], 2, []),
        ('on foot beside it', ['key:70'], 6, []),
        ('frame log on foot', ['framelog'], 2, []),
    ],
    # GTA III: CClock hours 0x96e0df; weather cheats
    'gta3-effects': [
        ('start (night, in the car)', [], 3, []),
        ('rain', ['cheat:ILOVESCOTLAND'], 10, []),
        ('fog', ['cheat:PEASOUP'], 10, []),
        ('cloudy', ['cheat:ILIKESCOTLAND'], 8, []),
        ('sunny noon', ['cheat:SKINCANCERFORME', hold((0x96e0df, 12))], 8, []),
        ('dusk', [hold((0x96e0df, 19))], 8, []),
        ('night', [hold((0x96e0df, 23))], 8, []),
        ('dawn', [hold((0x96e0df, 6))], 8, []),
    ],
    # a save: the byte the games' own SHOW_SAVE_SCREEN script command sets (the hideout's), then Return through the save
    # menu; the file is in data/drive_c/Users/player/Documents (--keep)
    'gta3-save': save_plan(0x90705f, []), 'vc-save': save_plan(0x868673, ['key:40']), 'sa-save': save_plan(0xb8804f, ['key:40']),
    # San Andreas: each byte of CPostEffects' flag block held at 1 in turn (finding the effects' switches)
    'sa-flags': [('flag %x' % a, [hold((a, 1))], 3, [unhold(a)]) for a in range(0xc30310, 0xc30334)],
}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('game', choices=sorted(GAMES)); ap.add_argument('plan', choices=sorted(PLANS))
    ap.add_argument('--out', default=None); ap.add_argument('--mode', default='1600x1000'); ap.add_argument('--msaa', default='2')
    ap.add_argument('--light', default='ps2'); ap.add_argument('--controls', default='modern'); ap.add_argument('--keep', action='store_true', help='keep the run\'s data folder')
    ap.add_argument('--fps', default='60', help='the Frame Rate cap (GTA_FPS)')
    ap.add_argument('--movies', default=None, help='play the intro movies, skipping the nth that many seconds in: "0.5,3" (DS_MOVIE_SKIP)')
    ap.add_argument('--installed', default=None, metavar='APP', help='a set-up GTA Classics.app, in place of the build in work/')
    ap.add_argument('--home', default='~', help='with --installed: the home folder the game was set up in')
    ap.add_argument('--no-shots', action='store_true', help='no screenshots (they stall the renderer: hitch measurements)')
    a = ap.parse_args()
    if PLANS.get(a.plan, 0) is None: PLANS[a.plan] = pedal_plan(a.game) if a.plan.endswith('-pedals') else sa_aim_plan(a.game) if a.plan == 'sa-aim2' else modern_plan(a.game)
    g = GAMES[a.game]; out = os.path.abspath(a.out or os.path.join(WORK, 'qa', a.game + '-' + a.plan))
    shutil.rmtree(out, ignore_errors=True); os.makedirs(out)
    data = os.path.join(out, 'data'); os.makedirs(data); cmd = os.path.join(out, 'cmd.txt'); open(cmd, 'w').close()
    env = dict(os.environ, DS_TEST='1', DS_NO_LAUNCHER='1', W32_AUDIO_MUTE='1', GTA_NO_MOVIES='1', DS_MOVIE_SKIP=a.movies or '', DS_SHOT_FINAL='1', DS_CMDFILE=cmd,
               GTA_FAKE_PAD='0:0:0:0',   # a controller connected from the start (GTA III looks for one only then); "pad:" drives it
               GTA_MODE=a.mode, GTA_MSAA=a.msaa, D3D9_FRAMELOG_FILE=os.path.join(out, 'framelog.go'), GTA_LIGHTING=a.light, GTA_CONTROLS=a.controls, GTA_WIDESCREEN='1', GTA_FPS=a.fps)
    if a.movies: del env['GTA_NO_MOVIES']        # (any value turns them off)
    late = sum(float(v) + 1.5 for v in a.movies.split(',')) if a.movies else 0   # the movies' time: the intro's steps after them
    log = open(os.path.join(out, 'game.log'), 'w')
    binary, exe, game = os.path.join(WORK, g['bin']), os.path.join(WORK, g['exe']), os.path.expanduser(g['game'])
    if a.installed:                              # what the app itself does (setup_ui.m): the library setup built, from the game's folder
        name = os.path.basename(g['bin']); app = os.path.join(os.path.abspath(a.installed), 'Contents'); home = os.path.abspath(os.path.expanduser(a.home))
        folder = json.load(open(os.path.join(app, 'Resources/setup', name + '.json')))['folder']; root = os.path.join(home, 'Games', folder)
        binary, exe, game = os.path.join(app, 'MacOS', name), os.path.join(root, 'recomp', os.path.basename(g['exe'])), os.path.join(root, 'game-files')
        env.update(HOME=home, CFFIXED_USER_HOME=home, DYLD_LIBRARY_PATH=os.path.join(root, 'recomp'))
    p = subprocess.Popen([binary, '--exe', exe, '--game', game, '--data', data], env=env, stdout=log, stderr=subprocess.STDOUT)
    t0 = time.time(); ru = resource.getrusage(resource.RUSAGE_CHILDREN); cpu0 = ru.ru_utime + ru.ru_stime
    def at(t):
        d = t - (time.time() - t0)
        if d > 0: time.sleep(d)
    def send(*lines):
        for l in lines:
            if l == 'framelog':                       # this frame's draws into game.log (D3D9_FRAMELOG_FILE: once, as the file appears)
                open(os.path.join(out, 'framelog.go'), 'w').close(); continue
            if l.startswith('enter:'):               # into the nearest vehicle that isn't a bicycle (F), until the state says so (4 tries)
                for _ in range(4):
                    with open(cmd, 'a') as f: f.write('gta:state,98,1\n')
                    time.sleep(1.5)
                    st = re.findall(r'gta: state \[98\] .* veh ([0-9a-f]{8}) kind (-?\d+)', open(os.path.join(out, 'game.log'), errors='replace').read())
                    if st and int(st[-1][0], 16) and st[-1][1] != '10': break
                    with open(cmd, 'a') as f: f.write('hold:70,20\n')
                    time.sleep(6)
                continue
            if l.startswith('weapon:'):              # weapon:<type>: next weapon (LB) tapped until that one is in hand (the state's wep)
                for _ in range(12):
                    with open(cmd, 'a') as f: f.write('gta:state,96,1\n')
                    time.sleep(1.0)
                    st = re.findall(r'gta: state \[96\] .* wep (-?\d+)', open(os.path.join(out, 'game.log'), errors='replace').read())
                    if st and st[-1] == l[7:]: break
                    with open(cmd, 'a') as f: f.write('pad:40,0,0,0,0\n')
                    time.sleep(0.5)
                    with open(cmd, 'a') as f: f.write('pad:0,0,0,0,0\n')
                    time.sleep(0.6)
                continue
            if l == 'leave':                         # out of a vehicle (the start puts CJ on the BMX), until the state says so
                for _ in range(3):
                    with open(cmd, 'a') as f: f.write('gta:state,97,1\n')
                    time.sleep(1.5)
                    st = re.findall(r'gta: state \[97\] .* kind (-?\d+)', open(os.path.join(out, 'game.log'), errors='replace').read())
                    if st and st[-1] == '-1': break
                    with open(cmd, 'a') as f: f.write('hold:70,20\n')
                    time.sleep(4)
                continue
            if l.startswith('sleep:'):               # a pause between commands (quick taps)
                time.sleep(float(l[6:])); continue
            if l.startswith('cheat:'):               # a cheat: its letters as key presses, held a few frames each, 0.6 s apart (the host reads the file every 15 frames: two in one read would land together)
                for ch in l[6:].upper():
                    with open(cmd, 'a') as f: f.write('key:%d\n' % ord(ch))
                    time.sleep(0.6)
            else:
                if '{pos}' in l:                     # where the first traced state put the player (gta:state,19): back there
                    for _ in range(20):
                        if re.search(r'gta: state \[19\]', open(os.path.join(out, 'game.log'), errors='replace').read()): break
                        time.sleep(0.25)
                    st = re.findall(r'gta: state \[19\] f\d+ [\w ]+? at ([-\d.]+) ([-\d.]+) ([-\d.]+)', open(os.path.join(out, 'game.log'), errors='replace').read())
                    l = l.replace('{pos}', '%s,%s,%.2f' % (st[0][0], st[0][1], float(st[0][2]) + 0.6) if st else '0,0,0')
                if '{veh}' in l:                     # the player's vehicle, as the last state line gave it
                    vs = re.findall(r'gta: state \[\d+\] .* veh ([0-9a-f]{8}) kind', open(os.path.join(out, 'game.log'), errors='replace').read())
                    vs = [v for v in vs if int(v, 16)]
                    l = l.replace('{veh}', vs[-1] if vs else '0')
                if l.startswith('dump:'): l = l.replace('{out}', os.environ.get('QA_DUMP_DIR', out))   # (the host's dump path stops at a space)
                with open(cmd, 'a') as f: f.write(l.replace('{out}', out) + '\n')
    steps = list(INTRO[a.game])
    for k, ts in enumerate(x for x in os.environ.get('QA_INTRO_SHOTS', '').split(',') if x):   # QA_INTRO_SHOTS=<s>,...: shots during the intro (menus, loading screens)
        steps.append((float(ts), 'shot:' + os.path.join(out, 'intro_%02d_%ss.png' % (k, ts))))
    for t, c in sorted(steps, key=lambda x: x[0]):
        at(t + late)
        if c: send(c)
    for n in range(120):                              # the game behind (a slow machine): wait for the player to be there,
        send('gta:state,0,1'); time.sleep(1)          # Return now and then (a press the menus missed; skips the cutscene)
        if re.search(r'gta: state \[0\].* ctl 0 ', open(os.path.join(out, 'game.log'), errors='replace').read()): break   # (controls the player's)
        if n % 6 == 5: send('key:13')
    shots = []; t = time.time() - t0
    for k, (name, before, wait, after) in enumerate(PLANS[a.plan]):
        send(*before); t += wait; at(t)
        png = os.path.join(out, '%02d_%s.png' % (k, re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')))
        if not a.no_shots: send('shot:' + png)
        t += 1.5; at(t)
        send(*after); shots.append((name, png, time.time() - t0))
    at(t + 2); p.kill(); p.wait(); log.close()
    ru = resource.getrusage(resource.RUSAGE_CHILDREN); cpu = ru.ru_utime + ru.ru_stime - cpu0; wall = time.time() - t0
    text = open(os.path.join(out, 'game.log'), errors='replace').read()
    # memory in play (one stats line a second from the host; play starts when the intro's steps end): a steady climb is a leak
    heap = [float(m.group(1)) for m in re.finditer(r'; heap ([\d.]+) MB', text)][int(INTRO[a.game][-1][0] + late):]
    mem = ''
    if len(heap) >= 30:
        def slope_of(hs):   # MB a minute, least squares
            n = len(hs); mx = (n - 1) / 2; my = sum(hs) / n
            return sum((i - mx) * (h - my) for i, h in enumerate(hs)) / sum((i - mx) ** 2 for i in range(n)) * 60
        slope, late_slope = slope_of(heap), slope_of(heap[len(heap) // 2:])   # streaming fills up first, then levels off:
        mem = 'heap in play: %.1f -> %.1f MB (max %.1f), %+.1f MB a minute (%+.1f in the second half)%s' % (   # a leak keeps climbing
              heap[0], heap[-1], max(heap), slope, late_slope, '  GROWING (a leak?)' if late_slope > 3 and heap[-1] - heap[0] > 15 else '')
    fps = [(float(m.group(1)), float(m.group(2))) for m in re.finditer(r'frame (\d+) .*? ([\d.]+) fps;', text)]
    crash = re.findall(r'unhandled exception.*|The native host crashed.*|crash report written to .*|snapshot report written.*', text)   # the game's and the host's
    reports = os.path.join(data, 'CrashReports')                 # kept (the data folder goes)
    if os.path.isdir(reports) and os.listdir(reports): shutil.copytree(reports, os.path.join(out, 'CrashReports'), dirs_exist_ok=True)
    with open(os.path.join(out, 'index.txt'), 'w') as f:
        f.write('%s %s, %s, MSAA %s, %s lighting\n' % (a.game, a.plan, a.mode, a.msaa, a.light))
        for n, (name, png, ts) in enumerate(shots):
            f.write('%2d  %-34s %s%s\n' % (n, name, os.path.basename(png), '' if os.path.exists(png) else '  (no picture)'))
        f.write('crashes: %s\n' % (crash or 'none'))
        if fps: f.write('frame rate: min %.1f, last %.1f\n' % (min(r for _, r in fps[3:] or fps), fps[-1][1]))
        # the longest frame in play; the window hidden (another Space in front, the display asleep, the screen locked)
        # stalls its next picture for a second (none comes free): the Mac's, not the game's (#17)
        worst = [float(m.group(1)) for m in re.finditer(r'longest frame ([\d.]+) ms', text)][int(INTRO[a.game][-1][0] + late):]
        if worst: f.write('longest frame in play: %.0f ms (second %d)\n' % (max(worst), worst.index(max(worst))))
        waits = re.findall(r'host: the window had no picture free for (\d+) ms', text)
        dark = re.findall(r'host: (the display went to sleep|the screen was locked)', text)
        if waits: f.write('waits for the window: %s ms (%s): the window was hidden, a stall then is the Mac\'s, not the game\'s\n'
                          % (', '.join(waits), dark[0] if dark else 'not the display or the lock: another Space in front?'))
        if mem: f.write(mem + '\n')
        f.write('cpu: %.0f s in %.0f s (%.0f%% of a core)\n' % (cpu, wall, 100 * cpu / wall))
    if not a.keep: shutil.rmtree(data, ignore_errors=True)
    print(open(os.path.join(out, 'index.txt')).read(), end='')

if __name__ == '__main__':
    main()
