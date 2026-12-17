"""Copy the imported Level A assets into a new private app, before signing."""
import json
from pathlib import Path
import re
import shutil
import sys


def bundle(source: Path, target: Path):
    if source.resolve() != source.absolute():
        raise ValueError("Expected a local Level A directory, not a symlink")

    def copy(relative: Path):
        asset = source / relative
        if asset.resolve() != asset or not asset.is_file():
            raise ValueError(f"Missing or linked book asset: {relative}")
        shutil.copyfile(asset, target / relative)
        (target / relative).chmod(0o644)

    def level_a_json(relative: Path):
        copy(relative)
        data = json.loads((target / relative).read_bytes())
        if data["series"] != "RAZ" or data["level"] != "A":
            raise ValueError(f"Unexpected catalog or lesson: {relative}")
        return data

    target.mkdir(parents=True, exist_ok=False)
    entries = level_a_json(Path("catalog.json"))["books"]
    if len(entries) != 99 or {e["order"] for e in entries} != set(range(1, 100)):
        raise ValueError("Expected all 99 Level A lessons")
    for entry in entries:
        folder = Path(f"raz-a-{entry['order']:02d}")
        (target / folder).mkdir()
        book = level_a_json(folder / "book.json")
        if (book["id"] != folder.name or not book["audioAligned"] or
                len(book["pages"]) != entry["pageCount"] or
                any(book[k] != entry[k] for k in ("id", "order", "level", "series", "coverImage"))):
            raise ValueError(f"Incomplete lesson: {folder}")
        names = {book["coverImage"], book["audioFile"], *(p["image"] for p in book["pages"])}
        names.update(c["image"] for q in book["quiz"] for c in q["choices"] if c.get("image"))
        for name in names:
            if not re.fullmatch(r"(?:p[0-9]+|quiz-[0-9]+-[ab])\.jpg|audio\.(?:mp3|m4a)", name):
                raise ValueError(f"Unexpected asset in {folder}")
            copy(folder / name)
    print("Bundled 99 Level A picture books.")


if __name__ == "__main__":
    bundle(Path.home() / "Library/Application Support/com.jexceed.tinytales/books/raz-a", Path(sys.argv[1]))
