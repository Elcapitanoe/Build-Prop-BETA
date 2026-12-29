import glob
import json
import os
import re
from pathlib import Path


PIXEL_MODEL_REGEX = re.compile(r"Pixel\s+(\d+)(a)?", re.IGNORECASE)


def _parse_int(value: object, default: int = 0) -> int:
    try:
        return int(str(value).strip())
    except (TypeError, ValueError):
        return default


def _pixel_rank(pif: dict) -> tuple[int, int, int, str, str]:
    """Rank PIF candidates to pick the newest, highest-tier Pixel flagship."""
    sdk_int = _parse_int(pif.get("DEVICE_INITIAL_SDK_INT"), 0)
    model = str(pif.get("MODEL", "")).strip()
    security_patch = str(pif.get("SECURITY_PATCH", "")).strip()
    product = str(pif.get("PRODUCT", "")).strip()

    match = PIXEL_MODEL_REGEX.search(model)
    gen_num = int(match.group(1)) if match else 0
    is_a_series = bool(match and match.group(2))

    lower_model = model.lower()
    if "tablet" in lower_model:
        variant_rank = 1
    elif is_a_series:
        variant_rank = 5
    elif "fold" in lower_model:
        variant_rank = 15
    elif "pro xl" in lower_model:
        variant_rank = 40
    elif "pro" in lower_model:
        variant_rank = 30
    else:
        variant_rank = 20

    return (sdk_int, gen_num, variant_rank, security_patch, product)


def select_flagship_pif(pif_paths: list[str]) -> tuple[Path, dict] | None:
    """Return the highest-ranked valid PIF file and its parsed payload."""
    candidates: list[tuple[tuple[int, int, int, str, str], Path, dict]] = []
    for raw_path in pif_paths:
        path = Path(raw_path)
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue

        if not isinstance(data, dict) or not data.get("FINGERPRINT"):
            continue

        candidates.append((_pixel_rank(data), path, data))

    if not candidates:
        return None

    _, best_path, best_data = max(candidates, key=lambda item: item[0])
    return best_path, best_data


def main() -> None:
    pif_files = sorted(glob.glob(os.getenv("PIF_GLOB", "new_modules/pif-*.json")))
    if not pif_files:
        print("No built pif-*.json files found, skipping module_files/pif.json update.")
        return

    selected = select_flagship_pif(pif_files)
    if selected is None:
        print("No valid PIF candidates found, skipping module_files/pif.json update.")
        return

    best_path, best_data = selected
    target_path = Path(os.getenv("TARGET_PIF_PATH", "module_files/pif.json"))
    new_content = json.dumps(best_data, indent=2) + "\n"

    if target_path.exists():
        current_content = target_path.read_text(encoding="utf-8")
        if current_content == new_content:
            print(f"{target_path} is already up to date ({best_data.get('MODEL')} / {best_data.get('ID')}).")
            return

    target_path.parent.mkdir(parents=True, exist_ok=True)
    target_path.write_text(new_content, encoding="utf-8")
    print(
        f"Updated {target_path} from {best_path.name}: "
        f"{best_data.get('MODEL')} ({best_data.get('PRODUCT')}) [{best_data.get('ID')}]"
    )


if __name__ == "__main__":
    main()