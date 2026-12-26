"""Render the portable Power Up prompts with TinyTales' installed teacher, offline."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import wave

from powerup_guide_text import guide_texts

ROOT = Path(__file__).resolve().parents[1]
ENGINE = Path.home() / "Library/Application Support/com.jexceed.tinytales/qwen-tts"
WORKER = ROOT / "macos/Resources/TTS/qwen_worker.py"


def render(target: Path):
    lines = guide_texts()
    style = (ROOT / "macos/Sources/VoiceStyle.swift").read_text()
    delivery = re.search(r'localDelivery\s*=\s*"([^"]+)"', style)[1]
    speaker = re.search(r'==\s*"teacher"\s*\?\s*"([^"]+)"', style)[1]
    # Same Serena speaker. Retake only cues that needed a steadier delivery in listening checks.
    retakes = json.loads(Path(__file__).with_name("powerup-retakes.json").read_text())
    directions = [delivery, "请用自然、稳定的成年女老师声音，标准普通话，清晰连贯地朗读。语气温柔亲切，有轻微笑意，语速适中，保持自然音高。",
                  "用标准普通话连贯地说完这句话，像女教师在指导学生练习，语速正常，亲切、清晰、平稳。",
                  "温和自然的成年女性，普通话，语速适中，音高稳定，语调像日常说话。"]
    target.mkdir(parents=True, exist_ok=True)
    env = {k: os.environ[k] for k in ("HOME", "LANG", "TMPDIR", "USER", "PATH") if k in os.environ}
    env.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", PYTHONNOUSERSITE="1")
    process = subprocess.Popen([ENGINE / ".venv/bin/python", "-I", "-u", WORKER, "--engine-root", ENGINE],
                               cwd=ENGINE, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def send(message):
        process.stdin.write(json.dumps(message).encode() + b"\n")
        process.stdin.flush()

    try:
        ready = json.loads(process.stdout.readline())
        if ready.get("type") != "ready" or ready.get("sample_rate") != 24000:
            raise RuntimeError("Local Mandarin teacher is unavailable")
        for index, (key, text) in enumerate(lines.items()):
            if not re.fullmatch(r"[a-zA-Z0-9-]+", key) or not re.fullmatch(r"[0-9\u4e00-\u9fff，。！？、]+", text):
                raise ValueError(f"Invalid cue {key}")
            request = dict(type="speak", id=key, text=text, speaker=speaker, instructions=directions[retakes.get(key, 0)])
            digest = hashlib.sha256(json.dumps(request).encode() + WORKER.read_bytes()).hexdigest()
            audio = target / f"{key}.wav"
            stamp = target / f"{key}.sha256"
            if audio.is_file() and stamp.is_file() and stamp.read_text() == digest:
                continue
            send(request)
            pcm = bytearray()
            while True:
                response = json.loads(process.stdout.readline())
                if response.get("id") != key or response.get("type") not in ("done", "chunk"):
                    raise RuntimeError(f"Speech generation failed for {key}")
                if response["type"] == "done":
                    break
                pcm.extend(base64.b64decode(response["pcm"], validate=True))
            seconds = len(pcm) / 48000
            if not 0.6 < seconds < 15 or len(pcm) % 2:
                raise ValueError(f"Invalid duration for {key}: {seconds}")
            with wave.open(str(audio.with_suffix(".tmp")), "wb") as output:
                output.setparams((1, 2, 24000, 0, "NONE", "NONE"))
                output.writeframes(pcm)
            audio.with_suffix(".tmp").replace(audio)
            stamp.write_text(digest)
            print(f"{index+1}/{len(lines)} {key} {seconds:.2f}s", flush=True)
        (target / "index.json").write_text(json.dumps(lines, ensure_ascii=False, indent=2))
    finally:
        if process.poll() is None:
            send({"type": "shutdown"})
            process.wait(timeout=20)


if __name__ == "__main__":
    render(Path(sys.argv[1]).resolve())
