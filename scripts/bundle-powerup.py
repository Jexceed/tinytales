"""Assemble the referenced Power Up Starter materials in a fresh app before signing."""
import json
from pathlib import Path
import re
import shutil
import sys
import wave

from powerup_guide_text import guide_texts

COURSE = "powerup-0"
ASSET = re.compile(r"(?:(?:cards|pages)/[\w.-]+\.jpg|audio/[\w.-]+\.mp3|videos/[\w.-]+\.(?:mp4|vtt)|docs/[\w.-]+\.pdf)")
ASSET_FIELDS = {
    "image", "audio", "optionImages", "referenceImage", "file", "printablePdf", "activityAudio",
    "activityAudio2", "previewImages", "pageImages", "videoFile", "vttFile", "missionAudio",
    "rightImage", "altAudioFile", "homeBookletPages", "leftImage", "craftPdf", "craftPreviewImage",
    "paperImage", "chantAudio",
}


def references(value, field=None):
    if isinstance(value, list):
        for item in value:
            yield from references(item, field)
    elif isinstance(value, dict):
        for key, item in value.items():
            yield from references(item, key)
    elif isinstance(value, str) and field in ASSET_FIELDS:
        if ".." in value or not ASSET.fullmatch(value):
            raise ValueError(f"Unexpected asset in {field}")
        yield value


def copy(source, target):
    if source.resolve() != source.absolute() or not source.is_file() or source.stat().st_size == 0:
        raise ValueError(f"Missing or linked asset: {source.name}")
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)
    target.chmod(0o644)


def bundle(source: Path, target: Path, guides: Path):
    target.mkdir(parents=True, exist_ok=False)
    copy(source / "course.json", target / "course.json")
    manifest = json.loads((target / "course.json").read_bytes())
    if manifest["courseID"] != COURSE or [u["unitNumber"] for u in manifest["units"]] != list(range(10)):
        raise ValueError("Expected the full Starter syllabus from Hello to Unit 9")
    lines = guide_texts(source)
    count = lessons = 0
    required = {"correct", "matched", "found", "family", "complete", "last"}
    for entry in manifest["units"]:
        name = f"unit-{entry['unitNumber']:02d}"
        if not entry["available"] or entry["folder"] != name or entry["id"] != name:
            raise ValueError(f"Invalid course entry for {name}")
        copy(source / name / "unit.json", target / name / "unit.json")
        unit = json.loads((target / name / "unit.json").read_bytes())
        if (unit["courseID"] != COURSE or unit["id"] != name or unit["unitNumber"] != entry["unitNumber"]
                or len(unit["lessons"]) != entry["lessonCount"]
                or any(not lesson["cards"] or lesson["id"] not in lines for lesson in unit["lessons"])):
            raise ValueError(f"Incomplete lessons for {name}")
        for lesson in unit["lessons"]:
            for key in [lesson["id"], *(card["id"] for card in lesson["cards"])]:
                if key in required or key not in lines:
                    raise ValueError(f"Duplicate or missing teacher prompt: {key}")
                required.add(key)
        files = set(references(unit))
        if entry["coverImage"] not in {f"{name}/{file}" for file in files}:
            raise ValueError(f"Missing cover for {name}")
        for file in sorted(files):
            copy(source / name / file, target / name / file)
        count += len(files)
        lessons += len(unit["lessons"])
    if lessons != 100:
        raise ValueError("Expected all 100 lessons")
    if set(lines) != required:
        raise ValueError(f"Unexpected or missing teacher prompts: {set(lines) ^ required}")
    copy(guides / "index.json", target / "guides/index.json")
    if json.loads((target / "guides/index.json").read_bytes()) != lines:
        raise ValueError("Render current teacher prompts before packaging")
    for key in lines:
        if not re.fullmatch(r"[a-zA-Z0-9-]+", key):
            raise ValueError("Invalid teacher prompt name")
        audio = target / "guides" / f"{key}.wav"
        copy(guides / audio.name, audio)
        with wave.open(str(audio), "rb") as clip:
            if clip.getparams()[:3] != (1, 2, 24000) or not 14400 < clip.getnframes() < 360000:
                raise ValueError(f"Invalid audio for {key}")
    print(f"Power Up Starter: {lessons} lessons, {count} course assets, {len(lines)} teacher prompts.")


if __name__ == "__main__":
    bundle(Path.home() / "Library/Application Support/com.jexceed.tinytales/courses" / COURSE,
           Path(sys.argv[1]), Path(sys.argv[2]).resolve())
