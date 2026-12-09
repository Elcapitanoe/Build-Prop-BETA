import datetime
import glob
import json
import os
from pathlib import Path


def main() -> None:
    metadata_files = sorted(glob.glob("new_modules/metadata-*.json"))
    if not metadata_files:
        print("No metadata files found.")
        return

    entries: list[str] = []
    seen: set[str] = set()
    for file_path in metadata_files:
        try:
            data = json.loads(Path(file_path).read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as err:
            print(f"Skipping invalid metadata file {file_path}: {err}")
            continue

        dev = data.get("device_name", "")
        cname = data.get("codename", "")
        zname = data.get("zip_name", "")
        s256 = data.get("sha256", "")
        bdesc = data.get("build_desc", "")

        if not zname or zname in seen:
            continue
        seen.add(zname)

        line = f"- **{dev} ({cname.capitalize()})**: `{zname}`\n  - SHA256: `{s256}`\n"
        if bdesc:
            line += f"  - Build: `{bdesc}`\n"
        entries.append(line)

    if not entries:
        print("No valid metadata entries found.")
        return

    today = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
    block = f"## [{today}]\n" + "".join(entries) + "\n"

    changelog_path = Path(os.getenv("CHANGELOG_PATH", "CHANGELOG.md"))
    if not changelog_path.exists():
        changelog_path.write_text(f"# Changelog\n\n{block}", encoding="utf-8")
        return

    body = changelog_path.read_text(encoding="utf-8")

    if f"## [{today}]" in body:
        print("Today's changelog block already exists, skipping.")
        return

    if "\n## " in body:
        idx = body.index("\n## ")
        body = body[: idx + 1] + block + body[idx + 1 :]
    else:
        body = body.rstrip() + "\n\n" + block

    changelog_path.write_text(body, encoding="utf-8")
    print("CHANGELOG.md updated successfully.")


if __name__ == "__main__":
    main()
