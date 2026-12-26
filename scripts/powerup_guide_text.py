"""Use the classroom's written Mandarin for narration, with short spoken variants for mixed prompts."""
import json
from pathlib import Path
import re

SOURCE = Path.home() / "Library/Application Support/com.jexceed.tinytales/courses/powerup-0"


def guide_texts(source=SOURCE):
    lines = json.loads(Path(__file__).with_name("powerup-guides.json").read_text())
    for path in sorted(source.glob("unit-??/unit.json")):
        if path.resolve() != path.absolute():
            raise ValueError("Linked unit manifest")
        for lesson in json.loads(path.read_text())["lessons"]:
            for card in lesson["cards"]:
                key = card["id"]
                if key in lines:
                    continue
                text = card["lilyGuideZh"].strip()
                for old, new in [
                    ("逐题点播放只听当前这一题的原声", "听一听"),
                    ("点播放听当前这一句原版台词", "听这句台词"),
                    ("点录音听", "听"),
                    ("选六个词开始，点「听原声」。", "选六个词，开始宾果。"),
                    ("（✓ 对 / ✗ 错）", ""), ("（✓ 或 ✗）", ""),
                ]:
                    text = text.replace(old, new)
                if re.search(r"[a-zA-Z/×→✓✗_·…+♥]|[0-9][.:-][0-9]", text):
                    raise ValueError(f"Add a spoken Mandarin version of {key} in powerup-guides.json")
                text = re.sub(r"[《》“”「」 ]", "", text).replace("–", "到").replace("：","，")
                text = text.replace("（", "，").replace("）", "，").replace("，！", "！")
                if text:
                    lines[key] = text
    return lines
