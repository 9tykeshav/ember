"""Compare independent thumbnail readers from two local Ember source trees."""
import argparse
import csv
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def compile_test(source, output):
    av = ROOT/'.tools/av'
    if source == ROOT:
        libs = [av/'lib/libembermedia.1.dylib', ROOT/'build/libember.a']
    else:
        old = source/'Ember.app/Contents/Frameworks'
        if not old.is_dir():
            old = source/'dist/Ember.app/Contents/Frameworks'
        libs = sorted(old.glob('*.dylib'))
        if len(libs) != 5:
            raise ValueError('Supply 0.1.3 sources and their compiled Ember.app')
    native = source/'native'
    subprocess.run(['clang', '-arch', 'arm64', '-Oz', '-mmacosx-version-min=15.0', '-fobjc-arc',
                    '-Wl,-dead_strip', f'-Wl,-rpath,{libs[0].parent}', '-I'+str(native),
                    '-I'+str(av/'include'), '-I'+str(ROOT/'build'), *libs, '-framework', 'AppKit',
                    '-framework', 'QuartzCore', '-framework', 'CoreMedia', '-framework', 'CoreVideo',
                    '-framework', 'VideoToolbox', ROOT/'tests/bench/previews.m', native/'EmberThumb.m',
                    native/'VideoPackets.m', '-o', output], check=True)


def compare(a, b):
    # Compare each corresponding sRGB thumbnail separately. Allow for differing
    # color conversions and the hardware scaler's filter kernel.
    span = 90*160*4
    if len(a) != 12*span or len(b) != len(a):
        raise ValueError('Unexpected image size')
    return max(sum(abs(x-y) for x,y in zip(a[i:i+span],b[i:i+span]))/(90*160*3)
               for i in range(0,len(a),span))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--runs', type=int, default=4)
    parser.add_argument('clips', type=Path, nargs='+')
    args = parser.parse_args()
    subprocess.run(['./scripts/build-core.sh'],cwd=ROOT,check=True)
    with tempfile.TemporaryDirectory(dir=ROOT/'build') as tmp, args.out.open('w') as f:
        t = Path(tmp)
        compile_test(args.baseline.resolve(), t/'baseline')
        compile_test(ROOT, t/'current')
        writer=csv.writer(f,lineterminator='\n')
        writer.writerow(['clip','run','build','first_ms','all_ms','cpu_ms','max_sampled_MB',
                         'increase_MB','distinct','worst_pair_mean_RGB_error'])
        for run in range(args.runs):
            builds=('baseline','current')
            for clip in (reversed(args.clips) if run%2 else args.clips):
                readings={}
                for label in (reversed(builds) if run%2 else builds):
                    result=subprocess.check_output([t/label,clip,t/(label+'.rgba')],text=True,timeout=12)
                    readings[label]=result.strip().split(',')
                error=compare(*[(t/(b+'.rgba')).read_bytes() for b in builds])
                for label,row in readings.items():
                    values=[clip.name,run+1,label,*row,round(error,3)]
                    writer.writerow(values)
                    print(*values,flush=True)
                f.flush()
                if error > 18 or readings['current'][-1]!=readings['baseline'][-1]:
                    raise ValueError('Inspect changed preview content or cache behavior')


if __name__ == '__main__':
    main()
