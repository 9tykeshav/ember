"""Compare submitted PCM and Apple-decoded compressed buffers to an independent FFmpeg decode."""
import math
import os
import subprocess
from array import array
from pathlib import Path
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[1]


def check(path, mode='pcm', expected_frames=None):
    env = dict(os.environ, EMBER_PCM_DUMP='1')
    if expected_frames and path.name == "hold.mp4":
        env['EMBER_REQUIRE_RUNWAY']='1'
    if mode == 'aac':
        env['EMBER_REQUIRE_AAC'] = subprocess.check_output(['ffprobe', '-v', 'error',
            '-count_packets', '-select_streams', 'a:0', '-show_entries', 'stream=nb_read_packets',
            '-of', 'default=nk=1:nw=1', path], text=True).strip()
    if mode in ('recovery', 'read-ahead'):
        env['EMBER_REJECT_AAC'] = '1'
    if mode == 'read-ahead':
        env['EMBER_REJECT_FIRST_AHEAD'] = '1'
    decoded = array('f', subprocess.check_output([root/'build/media-test', path], env=env))
    reference = array('f', subprocess.check_output(['ffmpeg', '-v', 'error', '-nostdin', '-i', path,
                      '-map', '0:a:0', '-ac', '2', '-f', 'f32le', '-']))
    if expected_frames:
        if len(reference) < expected_frames*2:
            raise SystemExit('Truncated audio reference')
        # FFmpeg may emit all 1024 decoded samples of the last packet.
        del reference[expected_frames*2:]
    if not reference or len(decoded) != len(reference):
        raise SystemExit(f'{path.name} expected {len(reference)} samples, received {len(decoded)}')
    if not all(math.isfinite(x) for x in decoded):
        raise SystemExit(f'{path.name} contained invalid audio')
    error = max(abs(x-y) for x,y in zip(decoded, reference))
    if error > 1e-5:
        raise SystemExit(f'{path.name} maximum sample error was {error:.7g}')
    print(f'PASS {path.name} {mode} {len(decoded)//2} stereo frames, maximum sample error {error:.7g}', flush=True)


for ext in ('mp4', 'mkv'):
    check(root/'build/fixtures'/('paired.' + ext),expected_frames=288000 if ext=='mp4' else None)

# Separate tone in each channel so a channel swap or collapse also fails.
with TemporaryDirectory(dir=root/'build') as temp:
    for rate, ext in ((48000, 'mp4'), (44100, 'mkv')):
        path = Path(temp)/('stereo.'+ext)
        source = Path(temp)/f'stereo-{rate}.mp4'
        subprocess.run(['ffmpeg', '-v', 'error', '-nostdin', '-f', 'lavfi', '-i',
            'testsrc2=size=320x180:duration=6:rate=24', '-f', 'lavfi', '-i',
            f'aevalsrc=0.005*sin(2*PI*196*t)|0.005*sin(2*PI*293*t):s={rate}:d=6',
            '-map', '0:v', '-map', '1:a', '-map', '1:a', '-c:v', 'libx264',
            '-threads', '2', '-preset', 'ultrafast', '-c:a', 'aac', source], check=True)
        if ext == 'mkv':
            subprocess.run(['ffmpeg', '-v', 'error', '-nostdin', '-i', source,
                            '-map', '0', '-c', 'copy', path], check=True)
        else:
            path = source
        length=6*rate if ext=='mp4' else None
        check(path, 'aac',length)
        check(path, 'recovery',length)
        if ext == 'mp4':
            check(path, 'read-ahead', length)
            # After playback has begun the renderer flushes its pending queue.
            # Previously submitted samples overlap the restart, so assert the
            # fallback is audible and playback finishes exactly once.
            subprocess.run([root/'build/media-test', path], check=True, stdout=subprocess.DEVNULL,
                           env=dict(os.environ, EMBER_PCM_DUMP='1', EMBER_REJECT_AAC='60'))
            print(f'PASS {path.name} midstream recovery', flush=True)

    # 7.125 s is not an integer number of AAC packets. The two-second video
    # hold also forces the reader to find audio past a long VFR sample.
    path = Path(temp)/'hold.mp4'
    subprocess.run(['ffmpeg', '-v', 'error', '-nostdin', '-f', 'lavfi', '-i',
        'testsrc2=size=640x360:rate=30:duration=7.125', '-f','lavfi','-i',
        'aevalsrc=0.005*sin(2*PI*196*t)|0.005*sin(2*PI*293*t):s=48000:d=7.125',
        '-vf', r'select=not(between(t\,2\,4))', '-fps_mode', 'vfr', '-map', '0:v', '-map', '1:a',
        '-map', '1:a', '-c:v', 'libx264', '-threads', '2', '-preset', 'ultrafast',
        '-bf', '0', '-c:a', 'aac', path],check=True)
    check(path, 'aac', 342000)
