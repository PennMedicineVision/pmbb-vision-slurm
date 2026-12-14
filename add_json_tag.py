import argparse
import json
from pathlib import Path


def prepend_tag_to_json(file_path: Path, key: str, value: str) -> None:
    with file_path.open("r", encoding="utf-8") as f:
        data = json.load(f)

    if not isinstance(data, dict):
        raise ValueError("Top-level JSON structure must be an object (dictionary).")

    # Placing the new key-value pair first preserves its position at the front
    updated_data = {key: value, **data}

    with file_path.open("w", encoding="utf-8") as f:
        json.dump(updated_data, f, indent=4)


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Add a key-value tag to the front of a JSON file."
    )
    parser.add_argument(
        "file",
        type=Path,
        help="Path to the target JSON file.",
    )
    parser.add_argument(
        "-k",
        "--key",
        required=True,
        help="The tag key to insert at the top.",
    )
    parser.add_argument(
        "-v",
        "--value",
        required=True,
        help="The value associated with the tag key.",
    )

    args = parser.parse_args()
    prepend_tag_to_json(args.file, args.key, args.value)


if __name__ == "__main__":
    main()




