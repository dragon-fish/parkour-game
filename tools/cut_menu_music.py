"""Cuts the menu's two music files out of the master track.

The numbers are not guesses. The tempo was measured three ways and two of
them agreed exactly -- a beat comb over a spectral-flux onset envelope, and a
least-squares fit through 203 detected kick onsets -- while a plain waveform
autocorrelation gave 132.63 and was the outlier. The structure settles it: at
132.5076 BPM the drums enter at exactly bar 16 and the chorus at exactly bar
32, with the first downbeat at 0.000 s. Nothing else lands on whole bars.

THE TWO PIECES ARE BUILT DIFFERENTLY because they are used differently.

The held title fragment is an opening of eight bars, heard once, and then the
eight after it, which loop. One file: the engine plays it from zero and comes
back to the ninth bar (MenuMusic.LOOP_FROM). The last moment of its tail is
crossfaded into what LEADS UP TO the ninth bar in the master, so the jump back
lands on its own continuation. The blend is in the tail and not in the head:
the head's first hearing already follows on from the opening.

The other piece is the whole record. It covers two of the menu's three
moments by itself: entered at bar 32 it IS "from the chorus onward", and
entered at zero it is the track from the top. Cutting a separate chorus file
would have stored the same three minutes twice. It needs no head treatment --
the master already ends by decaying to silence, and a rest cannot click.

    uv run --with numpy tools/cut_menu_music.py <master.mp3>

Needs ffmpeg on PATH. The master is not in this repo: it is a one-off
generation that cannot be reproduced, so it belongs in the private submodule
rather than here. What is here is these two cuts and this script.
"""
import subprocess
import sys
import os
import numpy as np

SR = 44100
BAR = 1.811217              # 132.5076 BPM in 4/4
FADE = 0.025                # kills the join without softening the downbeat

# name -> (length in bars or None for "to the last sample", bar the loop returns to)
PIECES = {
    "menu_loop": (16, 8),       # opening, then the restrained figure, before the drums
    "menu_full": (None, 0),     # the record: entered at the chorus, or at the top
}


def decode(path: str) -> np.ndarray:
    raw = subprocess.run(
        ["ffmpeg", "-v", "quiet", "-i", path, "-ac", "2", "-ar", str(SR),
         "-f", "f32le", "-"],
        stdout=subprocess.PIPE, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32).astype(np.float64).reshape(-1, 2)


def cut(x: np.ndarray, bars, loop_bar: int) -> np.ndarray:
    """One piece. `bars` None means "to the last sample of the master".

    A piece with a bar count is one that will LOOP, from its end back to
    `loop_bar`, so its tail is crossfaded with what precedes that bar -- equal
    power because two halves of a linear crossfade sum to a dip. A piece
    that runs to the end is played whole and rested after, so it is taken
    exactly as it is: the master already decays to silence, and a rest cannot
    click."""
    if bars is None:
        return x.copy()
    n = int(round(bars * BAR * SR))
    f = int(FADE * SR)
    back = int(round(loop_bar * BAR * SR))
    seg = x[:n].copy()
    t = np.linspace(0.0, 1.0, f)[:, None]
    seg[-f:] = seg[-f:] * np.sqrt(1.0 - t) + x[back - f:back] * np.sqrt(t)
    return seg


def encode(seg: np.ndarray, path: str) -> None:
    subprocess.run(
        ["ffmpeg", "-v", "quiet", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2",
         "-i", "-", "-c:a", "libvorbis", "-qscale:a", "6", path],
        input=np.clip(seg, -1.0, 1.0).astype(np.float32).tobytes(), check=True)


def join_quality(seg: np.ndarray, loop_bar: int) -> float:
    """How the wrap compares with an ordinary sample-to-sample step. Below 1
    means the loop point is smoother than the music already is, i.e. silent.
    Meaningless for a piece that is rested rather than looped."""
    step = float(np.max(np.abs(seg[-1] - seg[int(round(loop_bar * BAR * SR))])))
    idx = np.random.default_rng(0).integers(1000, len(seg) - 1000, 4000)
    typical = float(np.mean([np.max(np.abs(seg[i + 1] - seg[i])) for i in idx]))
    return step / max(typical, 1e-9)


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    master = sys.argv[1]
    out_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                           "assets", "audio")
    os.makedirs(out_dir, exist_ok=True)
    x = decode(master)
    print("master %.2f s" % (len(x) / SR))
    for name, (bars, loop_bar) in PIECES.items():
        seg = cut(x, bars, loop_bar)
        encode(seg, os.path.join(out_dir, name + ".ogg"))
        if bars is None:
            print("%-12s whole  %8.4f s  ends at %.6f (decays to silence)"
                  % (name, len(seg) / SR,
                     float(np.max(np.abs(seg[-int(SR * 0.001):])))))
        else:
            print("%-12s %2d bars, loops from bar %d  %8.4f s  join %.2f x a normal step"
                  % (name, bars, loop_bar, len(seg) / SR,
                     join_quality(seg, loop_bar)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
