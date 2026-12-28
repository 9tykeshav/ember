"""Five players, one file at a time, fresh process each, same machine and method.

CPU is cumulative user plus system time of the player process over the window.
Totals add the decoder service, which does the hardware decoding for every
player outside its own process. Instructions show the work done. CPU time also
depends on which cores macOS picks and how fast they run. Memory is the player's physical footprint.
"""
import argparse, csv, ctypes, json, os, re, socket, subprocess, tempfile, threading, time
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parents[2]
P = ROOT/'build/work15/players'
APPS = {
    'Ember': ROOT/'build/EmberTests.app/Contents/MacOS/Ember',
    'Ember 0.1.4': ROOT/'build/0.1.4/Bench.app/Contents/MacOS/Ember',
    'QuickTime': Path('/System/Applications/QuickTime Player.app/Contents/MacOS/QuickTime Player'),
    'IINA': Path('/Applications/IINA.app/Contents/MacOS/IINA'),
    'VLC': P/'VLC.app/Contents/MacOS/VLC',
    'FFWD': P/'FFWD.app/Contents/MacOS/FFWD',
}
lib = ctypes.CDLL('/usr/lib/libproc.dylib')
class Tb(ctypes.Structure): _fields_ = [('n', ctypes.c_uint32), ('d', ctypes.c_uint32)]
tb = Tb(); ctypes.CDLL(None).mach_timebase_info(ctypes.byref(tb))

def usage(pid):
    b = (ctypes.c_uint64*64)()
    if lib.proc_pid_rusage(pid, 6, ctypes.byref(b)): raise ProcessLookupError(pid)
    v = b[2:]  # after the 16-byte uuid
    return dict(cpu=(v[0]+v[1])*tb.n/tb.d/1e9, wake=v[2]+v[3], mb=v[7]/1e6, ins=v[29], cyc=v[30], fast=v[38], mj=v[40]/1e6)

def pids(path):
    out = subprocess.run(['ps', '-axo', 'pid=,comm='], capture_output=True, text=True).stdout
    return {int(l.split(None, 1)[0]) for l in out.splitlines() if l.split(None, 1)[1] == str(path)}

def started(exe, before):
    for _ in range(80):
        new = pids(exe)-before
        if new: return max(new)
        time.sleep(.1)
    raise RuntimeError('did not start')

def services():
    out = subprocess.run(['ps', '-axo', 'pid=,comm='], capture_output=True, text=True).stdout
    r = {}
    for l in out.splitlines():
        pid, path = l.split(None, 1)
        if path.endswith('VTDecoderXPCService'):
            try: r[int(pid)] = usage(int(pid))
            except ProcessLookupError: pass
    return r

def daemons():
    # Root-owned, so only ps can read them, in 10 ms steps. They serve every app.
    out = subprocess.run(['ps', '-axo', 'time=,comm='], capture_output=True, text=True).stdout
    t = {'WindowServer': 0, 'coreaudiod': 0}
    for l in out.splitlines():
        clock, path = l.split(None, 1)
        if path.rsplit('/', 1)[-1] in t: t[path.rsplit('/', 1)[-1]] += int(clock.split(':')[0])*60+float(clock.split(':')[1])
    return t

def osa(s):
    r = subprocess.run(['osascript', '-e', s], capture_output=True, text=True, timeout=20)
    if r.returncode: raise RuntimeError(r.stderr.strip())
    return r.stdout.strip()

def mpv(path, *props):
    # Ask IINA's own player core. A missing reply fails the run.
    with socket.socket(socket.AF_UNIX) as c:
        c.settimeout(2); c.connect(path); f = c.makefile('rw'); out = []
        for i, k in enumerate(props):
            f.write(json.dumps({'command': ['get_property', k], 'request_id': i+1})+'\n'); f.flush()
            while True:
                r = json.loads(f.readline())
                if r.get('request_id') == i+1: out.append(r.get('data')); break
        return out

def run(name, clip, length, settle):
    exe, before, proc, vlc, note = APPS[name], pids(APPS[name]), None, None, ''
    ipc = tempfile.mktemp(prefix='ember-bench-', dir='/tmp')
    qt = f'tell application "QuickTime Player" to tell (first document whose name is "{clip.name}")'
    if name.startswith('Ember'):
        # Launch Services starts every player here. A process started from a
        # shell can land on slower cores, which inflates its CPU time.
        out = tempfile.NamedTemporaryFile(mode='r', prefix='ember-bench-', dir='/tmp')
        env = {**{k: v for k, v in os.environ.items() if k.startswith('EMBER_')}, 'EMBER_TEST': 1, 'EMBER_PLAYBACK_BENCH': length, 'EMBER_VISIBLE': 1, 'EMBER_FRONT': 1}
        proc = subprocess.Popen(['open', '-n', '-W', '-a', exe.parents[2], '--stdout', out.name,
                                 *(x for k, v in env.items() for x in ('--env', f'{k}={v}')), '--args', str(clip)])
        pid = started(exe, before)
    elif name == 'QuickTime':
        osa(f'tell application "QuickTime Player" to open POSIX file "{clip}"')
        time.sleep(1)
        osa(qt+'\nset audio volume to 0\nplay\nend tell')
        pid = max(pids(exe))
    elif name == 'VLC':
        log = tempfile.TemporaryFile(mode='w+')
        vlc = subprocess.Popen([exe, '--no-video-title-show', '--no-macosx-video-autoresize', '--no-embedded-video',
            '--macosx-control-itunes=0', '--no-macosx-recentitems', '--extraintf=rc', '--rc-fake-tty', '--gain=0', clip],
            stdin=subprocess.PIPE, stdout=log, stderr=subprocess.DEVNULL, text=True)
        pid = vlc.pid
    else:
        extra = ['--args', '--no-stdin', '--mpv-mute=yes', f'--mpv-input-ipc-server={ipc}', str(clip)] if name == 'IINA' else []
        subprocess.run(['open', '-n', '-a', exe.parents[2], *([str(clip)] if name == 'FFWD' else []), *extra], check=True)
        pid = started(exe, before)
    def ready(tries=24):
        # Slow starters get up to twelve seconds before the first reading.
        for i in range(tries):
            try: return probe()
            except (OSError, TypeError, ValueError, RuntimeError):
                if i == tries-1: raise
                time.sleep(.5)
    def probe():
        t = time.time()
        if name == 'QuickTime': p = [float(osa(qt+' to get current time'))]
        elif name == 'IINA': p = mpv(ipc, 'time-pos', 'frame-drop-count', 'hwdec-current')
        elif name == 'VLC':
            log.seek(0, 2); at = log.tell()
            vlc.stdin.write('stats\nget_time\n'); vlc.stdin.flush(); time.sleep(.4)
            log.seek(at); text = log.read()
            shown = re.search(r'frames displayed\s*:\s*(\d+)', text); lost = re.search(r'frames lost\s*:\s*(\d+)', text)
            p = [int(shown[1]), int(lost[1])]
        else: return None
        return (t+time.time())/2, p
    try:
        time.sleep(settle)
        p0 = None if proc else ready()
        s0, d0, a, t0, mem = services(), daemons(), usage(pid), time.time(), []
        while time.time()-t0 < length-.3:
            time.sleep(.25); mem.append(usage(pid)['mb'])
        b, t1, s1, d1 = usage(pid), time.time(), services(), daemons()
        p1 = None if proc else probe()
        if p1:
            wall = p1[0]-p0[0]; d = p1[1][0]-p0[1][0]
            if name == 'VLC':
                if d < 20*wall: raise RuntimeError(f'only {d} frames displayed in {wall:.1f} s')
                note = f'{d} frames {p1[1][1]-p0[1][1]} lost in {wall:.1f} s'
            else:
                if abs(d-wall) > 1: raise RuntimeError(f'moved {d:.1f} of {wall:.1f} s')
                note = f'moved {d:.1f} of {wall:.1f} s'
                if name == 'IINA': note += f' {p1[1][1]-p0[1][1]} drops {p1[1][2]}'
        elif not proc: note = 'playhead not checked'
        if proc:
            proc.wait(timeout=20)
            rows = [r.split(',') for r in out.read().split()]
            if len(rows) < 2: raise RuntimeError('Ember failed')
            note = f'{int(rows[1][4])-int(rows[0][4])} frames {int(rows[1][5])-int(rows[0][5])} drops visible {rows[0][2]}{rows[1][2]}'
        dt = t1-t0
        # One playback uses one decoder service. The busiest is this movie's.
        k = max(s1, key=lambda k: s1[k]['ins']-s0.get(k, s1[k])['ins'])
        svc = {f: s1[k][f]-s0.get(k, s1[k])[f] for f in ('cpu', 'ins', 'cyc', 'mj')}
        if svc['ins']/dt < 2e6: svc, k = dict(cpu=0, ins=0, cyc=0, mj=0), None
        cpu = (b['cpu']-a['cpu'])/dt*100
        ins, cyc = b['ins']-a['ins'], b['cyc']-a['cyc']
        return [round(cpu, 3), round(cpu+svc['cpu']/dt*100, 3), round(median(mem), 1), round(s1[k]['mb'], 1) if k else 0,
                round((b['wake']-a['wake'])/dt, 1), round(ins/dt/1e6, 1), round((ins+svc['ins'])/dt/1e6, 1),
                round(cyc/dt/1e6, 1), round((cyc+svc['cyc'])/dt/1e6, 1),
                round((b['mj']-a['mj'])/dt, 2), round((b['mj']-a['mj']+svc['mj'])/dt, 2), round((b['fast']-a['fast'])/max(ins, 1)*100),
                *(round((d1[k]-d0[k])/dt*100, 1) for k in d0), note]
    finally:
        if name == 'QuickTime': osa(qt+' to close saving no')
        elif not proc:
            os.kill(pid, 15); time.sleep(1.2)
            if pid in pids(exe): os.kill(pid, 9)
            if vlc: vlc.wait()
            Path(ipc).unlink(missing_ok=True)
        elif proc.poll() is None: os.kill(pid, 9)

if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--players', default='Ember,QuickTime,IINA,VLC,FFWD')
    cli.add_argument('--seconds', type=int, default=8)
    cli.add_argument('--settle', type=float, default=5)
    cli.add_argument('--round', default='1')
    cli.add_argument('--out', type=Path, required=True)
    cli.add_argument('clips', type=Path, nargs='+')
    o = cli.parse_args()
    with o.out.open('a') as f:
        table = csv.writer(f)
        for clip in o.clips:
            for name in o.players.split(','):
                try: row = run(name, clip.resolve(), o.seconds, o.settle)
                except Exception as e: row = ['']*14+[f'FAILED {type(e).__name__} {e}'[:160]]
                table.writerow([o.round, name, clip.name, *row]); f.flush()
                print(o.round, name, clip.name, *row, flush=True)
                time.sleep(.6)
