#!/usr/bin/env python3
"""Optional Voice Pack generator & family recording checklist for Super Tux Kids (STK).

Generates crisp local voice clips into Godot's user data folder:
  Linux:   ~/.local/share/godot/app_userdata/Super Tux Kids/voice_pack/
  macOS:   ~/Library/Application Support/Godot/app_userdata/Super Tux Kids/voice_pack/
  Windows: %APPDATA%/Godot/app_userdata/Super Tux Kids/voice_pack/

Supported engines:
  - piper     (Recommended! Warm, natural offline neural voice; pass --model /path/to/voice.onnx)
  - espeak-ng (Offline fallback available on most Linux systems)
  - --list    Prints all cue IDs and exact read-along phrases so parents can record their own!

Zero external assets are committed to git; VoiceCoach automatically uses any .ogg or .wav
clips placed in `user://voice_pack/` and falls back cleanly to native OS TTS otherwise.
"""

import argparse
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

CUES = [
    ("lesson1_start", "Drive to green pad one and stop!"),
    ("slow_down", "Slow down! Brake!"),
    ("brake_stop", "Brake! Stop here!"),
    ("hold_still", "Hold still!"),
    ("great_stop", "Great stop! Next pad!"),
    ("too_fast", "Too fast! Stop in the green pad!"),
    ("lesson2_start", "Collect all the gold stars!"),
    ("last_star", "Last gold star!"),
    ("lesson3_start", "Follow blue and orange arcs!"),
    ("steer_blue", "Steer blue! Left!"),
    ("steer_orange", "Steer orange! Right!"),
    ("pass_b", "Half aids! You can do it!"),
    ("pass_c", "Final pass! Headlights only!"),
    ("try_again", "Try again! Slow and steady!"),
    ("lesson4_start", "Drive the figure eight!"),
    ("lesson5_start", "Weave around the cones!"),
    ("park_garage", "Park in the blue garage!"),
    ("slow_park", "Slow down! Park here!"),
    ("brake_garage", "Brake! Stop in the garage!"),
    ("lesson6_start", "Race time! Go Tux!"),
    ("use_powerup", "Use power up!"),
    ("final_lap", "Final lap! Go Tux!"),
    ("wrong_way", "Wrong way! Turn around!"),
    ("countdown_3", "Three!"),
    ("countdown_2", "Two!"),
    ("countdown_1", "One!"),
    ("countdown_go", "Go!"),
    ("lesson_complete", "Awesome! Lesson complete!"),
    ("race_finish", "Great race! You finished!"),
    ("big_wheels", "Big wheels! Awesome!"),
    ("mega_wheels", "Mega big wheels!"),
]


def default_output_dir() -> Path:
    sys_name = platform.system()
    if sys_name == "Darwin":
        return Path.home() / "Library/Application Support/Godot/app_userdata/Super Tux Kids/voice_pack"
    if sys_name == "Windows":
        appdata = Path(os.environ.get("APPDATA", Path.home()))
        return appdata / "Godot/app_userdata/Super Tux Kids/voice_pack"
    xdg = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
    return xdg / "godot/app_userdata/Super Tux Kids/voice_pack"


def synthesize_piper(text: str, out_wav: Path, model: str) -> None:
    cmd = ["piper", "--model", model, "--output_file", str(out_wav)]
    subprocess.run(cmd, input=text.encode("utf-8"), check=True)


def synthesize_espeak(text: str, out_wav: Path, voice: str) -> None:
    bin_name = shutil.which("espeak-ng") or shutil.which("espeak")
    if not bin_name:
        raise RuntimeError("espeak-ng/espeak not found in PATH")
    subprocess.run([bin_name, "-v", voice, "-s", "145", "-p", "58", "-w", str(out_wav), text], check=True)


def maybe_convert_ogg(wav_path: Path, keep_wav: bool) -> Path:
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        return wav_path
    ogg_path = wav_path.with_suffix(".ogg")
    subprocess.run(
        [ffmpeg, "-y", "-loglevel", "error", "-i", str(wav_path), "-c:a", "libvorbis", "-q:a", "3", str(ogg_path)],
        check=True,
    )
    if not keep_wav:
        wav_path.unlink(missing_ok=True)
    return ogg_path


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate or list optional Super Tux Kids voice pack clips.")
    parser.add_argument("--list", action="store_true", help="Print cue IDs & phrases for custom family recording")
    parser.add_argument("--out-dir", type=Path, default=default_output_dir(), help="Target voice_pack directory")
    parser.add_argument("--engine", choices=["auto", "piper", "espeak-ng"], default="auto")
    parser.add_argument("--model", default="", help="Path to Piper .onnx voice model (for --engine piper)")
    parser.add_argument("--voice", default="en-gb", help="Voice name for espeak-ng (default: en-gb)")
    parser.add_argument("--keep-wav", action="store_true", help="Keep .wav files even if ffmpeg converts to .ogg")
    args = parser.parse_args()

    if args.list:
        print(f"Optional Voice Pack directory:\n  {args.out_dir}\n")
        print("Record or place .ogg or .wav files with these exact names:\n")
        for cue_id, phrase in CUES:
            print(f"  {cue_id:18s} -> \"{phrase}\"")
        return 0

    engine = args.engine
    if engine == "auto":
        if shutil.which("piper") and args.model:
            engine = "piper"
        elif shutil.which("espeak-ng") or shutil.which("espeak"):
            engine = "espeak-ng"
        else:
            print("Error: No local CLI TTS engine found (install 'piper' + --model, or 'espeak-ng').", file=sys.stderr)
            print("Tip: Run with --list to see filenames for recording your own family voice pack!", file=sys.stderr)
            return 1

    if engine == "piper" and not args.model:
        print("Error: --model /path/to/voice.onnx is required when using --engine piper.", file=sys.stderr)
        return 2

    args.out_dir.mkdir(parents=True, exist_ok=True)
    print(f"Generating {len(CUES)} clips with {engine} into {args.out_dir}...")
    for cue_id, phrase in CUES:
        wav_path = args.out_dir / f"{cue_id}.wav"
        if engine == "piper":
            synthesize_piper(phrase, wav_path, args.model)
        else:
            synthesize_espeak(phrase, wav_path, args.voice)
        final_path = maybe_convert_ogg(wav_path, args.keep_wav)
        print(f"  [OK] {final_path.name}: \"{phrase}\"")

    print("Done! Restart Super Tux Kids to use your new voice pack.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
