"""Measure fresh-process time to an offscreen frame, optionally against another test app."""
import argparse
import os
import selectors
import statistics
import subprocess
import time
from pathlib import Path


def first_frame(binary, movie):
    env = dict(os.environ, EMBER_TEST="1", EMBER_MEASURE="1")
    start = time.monotonic()
    with subprocess.Popen([binary, movie], env=env, stdout=subprocess.PIPE) as app:
        try:
            with selectors.DefaultSelector() as ready:
                ready.register(app.stdout, selectors.EVENT_READ)
                if not ready.select(8):
                    raise TimeoutError(movie)
                if app.stdout.readline().strip() != b"frame":
                    raise RuntimeError(f"No frame for {movie} from {binary}")
            elapsed = (time.monotonic() - start) * 1000
            if app.wait(timeout=5):
                raise RuntimeError(f"App failed to exit cleanly for {movie}")
            return elapsed
        finally:
            if app.poll() is None:
                app.kill()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", type=Path, help="Earlier EmberTests.app bundle")
    parser.add_argument("--runs", type=int, default=7)
    parser.add_argument("files", nargs="+", type=Path)
    args = parser.parse_args()
    files = [f.resolve() for f in args.files]
    if args.runs < 1 or not all(f.is_file() for f in files):
        parser.error("Specify existing files and a positive run count")
    root = Path(__file__).resolve().parents[1]
    builds = [("current", root / "build/EmberTests.app")]
    if args.baseline:
        builds.insert(0, ("baseline", args.baseline.resolve()))
    runs = {(f, label): [] for f in files for label, _ in builds}
    # Reverse the order of both files and builds in each successive round.
    for i in range(args.runs):
        for f in (files if i % 2 == 0 else reversed(files)):
            for label, bundle in (builds if i % 2 == 0 else reversed(builds)):
                elapsed = first_frame(bundle / "Contents/MacOS/Ember", f)
                print(label, f.name, round(elapsed, 1), "ms", flush=True)
                runs[f, label].append(elapsed)
    for (f, label), ts in runs.items():
        print(label, f.name, "median", round(statistics.median(ts), 1),
              "ms, worst", round(max(ts), 1), "ms")


if __name__ == "__main__":
    main()
