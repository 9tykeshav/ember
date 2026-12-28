"""Generate synthetic clips locally and exercise Ember's native renderer on each one."""
import argparse
import csv
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'build/formats'
TEST = OUT / 'format-test'
# Reuse the exact H.264 stream in several normal containers. A source filename
# here means remux only the picture and encode a fresh tone for the new track.
HD = 'Everyday.mp4'
CASES = [
    (HD, '1920x1080', 'libx264 -preset veryfast -x264-params bframes=3:b-adapt=0:scenecut=0', 'aac'),
    ('Camera.mov', HD, 'copy', 'aac'),
    ('Series.mkv', HD, 'copy', 'ac3'),
    ('Surround.mkv', HD, 'copy', 'eac3 -ac 6 -b:a 384k'),
    ('Lossless.mkv', HD, 'copy', 'flac'),
    ('Broadcast.ts', HD, 'copy', 'aac'),
    ('Screen.m4v', '1280x720', 'libx264 -preset ultrafast -bf 0', 'aac -ar 44100'),
    ('Mobile.mp4', '720x1280', 'hevc_videotoolbox -tag:v hvc1 -b:v 2M', 'aac'),
    ('Download.webm', '1280x720', 'libvpx-vp9 -deadline realtime -cpu-used 8 -b:v 2M', 'libopus'),
    ('Web.webm', '640x360', 'libvpx -deadline realtime -cpu-used 8 -b:v 1M', 'libvorbis'),
    ('Archive.avi', '640x480', 'mpeg4 -q:v 6', 'libmp3lame'),
    ('Capture.avi', '640x480', 'mjpeg -q:v 6 -pix_fmt yuvj420p', 'pcm_s16le'),
    ('Edit.mov', '640x360', 'prores_ks -profile:v 0 -pix_fmt yuv422p10le', 'pcm_s24le'),
    ('Disc.mpg', '720x576', 'mpeg2video -bf 2 -q:v 6 -f mpeg', 'mp2'),
    ('Older.wmv', '640x360', 'wmv2 -b:v 1M', 'wmav2'),
    ('Flash.flv', '640x360', 'flv -b:v 1M', 'libmp3lame -ar 44100'),
    ('Phone.3gp', '352x288', 'h263 -b:v 512k', 'aac'),
    ('Theora.ogv', '320x180', 'libtheora -q:v 5', 'libvorbis'),
    ('New.webm', '320x180', 'libaom-av1 -usage realtime -cpu-used 8 -crf 35', 'libopus'),
    ('Ten.mkv', '640x360', 'libaom-av1 -usage realtime -cpu-used 8 -crf 36 -pix_fmt yuv420p10le', 'libopus'),
    ('Large.mp4', '1280x720', 'libaom-av1 -usage realtime -cpu-used 8 -crf 36', 'aac'),
]


def generate(folder, case):
    name, source, video, audio = case
    if video == 'copy':
        inputs = ['-i', folder/source]
    else:
        pattern = (f'testsrc2=size={source}:rate=25:duration=3.2,'
                   'drawbox=x=0:y=0:w=iw/2:h=ih:c=gray:t=fill,'
                   "drawbox=x=0:y=0:w=iw/2:h=ih:c=black:t=fill:enable='lt(t,.16)',"
                   "drawbox=x=0:y=0:w=iw/2:h=ih:c=0x404040:t=fill:enable='between(t,.2,.64)',"
                   "drawbox=x=0:y=0:w=iw/2:h=ih:c=white:t=fill:enable='between(t,2.2,2.68)'")
        inputs = ['-f', 'lavfi', '-i', pattern]
    args = [] if video == 'copy' else ['-g', '25', '-threads:v', '2']
    channels = [] if '-ac' in audio.split() else ['-ac', '2']
    subprocess.run(['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-y',
                    '-filter_threads', '1', '-threads', '1', *inputs, '-f', 'lavfi', '-i',
                    'sine=frequency=330:duration=3.2:sample_rate=48000,volume=0.04',
                    '-map', '0:v', '-map', '1:a', *args, '-c:v', *video.split(),
                    *channels, '-c:a', *audio.split(), folder/name], check=True, timeout=90)


def describe(path):
    streams = json.loads(subprocess.check_output(['ffprobe', '-v', 'error', '-of', 'json',
        '-show_entries', 'stream=codec_type,codec_name,width,height,pix_fmt,has_b_frames,channels',
        path]))['streams']
    v = next(s for s in streams if s['codec_type'] == 'video')
    a = next(s for s in streams if s['codec_type'] == 'audio')
    return [path.name, f"{v['width']}x{v['height']}", v['codec_name'], v['pix_fmt'],
            v['has_b_frames'], a['codec_name'], a['channels']]


def run():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--keep', action='store_true', help='Keep generated files for further tests')
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    subprocess.run(['./scripts/build-core.sh'], cwd=ROOT, check=True)
    lib = ROOT/'.tools/av/lib'
    if not (lib/'libembermedia.1.dylib').is_file():
        parser.error('Build the player first to prepare its media library')
    subprocess.run(['clang', '-Oz', '-Wall', '-Wextra', '-Wno-unused-parameter', '-mmacosx-version-min=15.0',
                    '-DEMBER_AUDIO_PROBE', '-DEMBER_PIXEL_PROBE', '-fobjc-arc', '-Inative', '-Ibuild', '-I.tools/av/include',
                    f'-Wl,-rpath,{lib}', str(lib/'libembermedia.1.dylib'),
                    '-framework', 'Cocoa', '-framework', 'QuartzCore',
                    '-framework', 'AVFoundation', '-framework', 'VideoToolbox', '-framework', 'CoreMedia',
                    '-framework', 'CoreVideo', '-framework', 'AudioToolbox', 'tests/FormatTest.m', 'native/ReelMedia.m',
                    'native/VideoPackets.m', 'native/Bridge.m', 'build/libember.a', '-o', TEST], cwd=ROOT, check=True)
    with tempfile.TemporaryDirectory(dir=OUT) as tmp, (OUT/'results.csv').open('w') as result:
        folder = OUT if args.keep else Path(tmp)
        rows = csv.writer(result, lineterminator='\n')
        rows.writerow(['clip', 'resolution', 'video', 'pixel_format', 'reorder_depth', 'audio',
                       'channels', 'status', 'initial_y', 'playing_y', 'forward_y',
                       'backward_y', 'pcm', 'resumed_pcm'])
        failures = 0
        for case in CASES:
            path = folder/case[0]
            generate(folder, case)
            info = describe(path)
            if case[0] == HD and not info[4]:
                raise RuntimeError('Expected reordered H.264')
            if path.name == 'Ten.mkv' and info[3] != 'yuv420p10le':
                raise RuntimeError('Expected a 10-bit AV1 stream')
            try:
                with (OUT/(path.name+'.log')).open('w') as log:
                    proc = subprocess.run([TEST, path], text=True, stdout=subprocess.PIPE, stderr=log, timeout=15)
                readings = proc.stdout.strip().split(',')
                if len(readings) != 7 or (proc.returncode != 0 and readings[0] == 'pass'):
                    readings = [f'exit {proc.returncode}'] + ['']*6
            except subprocess.TimeoutExpired:
                readings = ['timeout'] + ['']*6
            if readings[0] != 'pass':
                failures += 1
            print(*info, *readings, flush=True)
            rows.writerow([*info, *readings])
            result.flush()
    print('Results:', OUT/'results.csv')
    return int(failures > 0)


if __name__ == '__main__':
    raise SystemExit(run())
