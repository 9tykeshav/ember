"""Launch VLC in a separate video window and record its own progress counters."""
import subprocess, sys, time
from pathlib import Path
vlc=Path('build/players/VLC.app/Contents/MacOS/VLC').resolve()
Path('build/vlc-bench').mkdir(exist_ok=True)
for f in sys.argv[1:]:
    if f not in ['Bench-4K.mp4','Bench-HD.mp4','Bench-VP9.webm','Bench-4K.mkv']:
        raise ValueError('Only generated benchmark files may be used')
    clip=Path('build/bench-clips',f).resolve()
    assert clip.is_file()
    base='build/vlc-bench/'+f
    with open(base+'.txt','wb') as log:
        p=subprocess.Popen([vlc,'--no-embedded-video','--no-macosx-video-autoresize','--macosx-control-itunes=0','--no-macosx-recentitems','--extraintf=rc','--rc-fake-tty','--play-and-exit','--run-time=24','-v',clip],stdin=subprocess.PIPE,stdout=log,stderr=subprocess.STDOUT)
        print('start',p.pid,time.time(),f,flush=True)
        try:
            for d in (5,13,21):
                time.sleep(5 if d==5 else 8)
                print('check',d,p.poll(),time.time(),flush=True)
                if p.poll() is not None: break
                p.stdin.write(b'get_time\nstatus\nstats\n');p.stdin.flush()
            print('exit',p.wait(timeout=7),flush=True)
        except subprocess.TimeoutExpired:
            p.terminate()
            print('timeout',flush=True)
            try: p.wait(timeout=4)
            except subprocess.TimeoutExpired: p.kill(); p.wait()
