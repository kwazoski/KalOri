#!/usr/bin/env python3
r"""
KalOri — Download Indonesian Food Dataset from Kaggle.

Prerequisites:
    1. pip install kaggle
    2. Place your kaggle.json API token at:
       - Linux/Mac: ~/.kaggle/kaggle.json
       - Windows:   %USERPROFILE%\.kaggle\kaggle.json
       Get it from: https://www.kaggle.com/settings → "Create New Token"

Usage:
    python download_dataset.py
    python download_dataset.py --output data/dataset_gambar
"""

import argparse
import os
import pathlib
import subprocess
import sys
import zipfile


DATASET_SLUG = "rizkyyk/indonesian-food-dataset-13-classes"
DEFAULT_OUTPUT = pathlib.Path(__file__).resolve().parent / "data" / "dataset_gambar"


def check_kaggle_cli():
    """Verify kaggle CLI is installed and authenticated."""
    try:
        result = subprocess.run(
            [sys.executable, "-m", "kaggle", "--version"],
            capture_output=True, text=True,
        )
        if result.returncode != 0:
            print("❌ Kaggle CLI not found. Install with: pip install kaggle")
            return False
        print(f"✅ {result.stdout.strip()}")
    except FileNotFoundError:
        print("❌ Kaggle CLI not found. Install with: pip install kaggle")
        return False

    # Check authentication
    kaggle_json = pathlib.Path.home() / ".kaggle" / "kaggle.json"
    if not kaggle_json.exists():
        win_path = pathlib.Path(os.environ.get("USERPROFILE", "")) / ".kaggle" / "kaggle.json"
        if not win_path.exists():
            print(f"❌ kaggle.json not found at {kaggle_json}")
            print("   Download from: https://www.kaggle.com/settings → 'Create New Token'")
            return False
    return True


def download_dataset(output_dir: pathlib.Path):
    """Download and extract the dataset."""
    output_dir.mkdir(parents=True, exist_ok=True)
    zip_dir = output_dir.parent  # Download zip to parent

    print(f"\n📥 Downloading: {DATASET_SLUG}")
    print(f"   Destination: {output_dir}")

    result = subprocess.run(
        [
            sys.executable, "-m", "kaggle", "datasets", "download",
            "-d", DATASET_SLUG,
            "-p", str(zip_dir),
            "--unzip",
        ],
        capture_output=True, text=True,
    )

    if result.returncode != 0:
        print(f"❌ Download failed:\n{result.stderr}")
        return False

    print(result.stdout)

    # Verify expected structure
    expected_dirs = ["train", "valid", "test"]
    for d in expected_dirs:
        path = output_dir / d
        if not path.exists():
            # Check if extracted into a subfolder
            for child in output_dir.parent.iterdir():
                if child.is_dir() and (child / d).exists():
                    print(f"   Moving {child / d} → {path}")
                    (child / d).rename(path)

    # Final check
    ok = all((output_dir / d).exists() for d in expected_dirs)
    if ok:
        for d in expected_dirs:
            n = len(list((output_dir / d).rglob("*.jpg")))
            print(f"   ✅ {d}: {n} images")
        print(f"\n🎉 Dataset ready at: {output_dir}")
    else:
        print(f"⚠️  Expected train/valid/test folders not found in {output_dir}")
        print("   You may need to reorganize the extracted files manually.")

    return ok


def main():
    parser = argparse.ArgumentParser(
        description="Download Indonesian Food Dataset from Kaggle"
    )
    parser.add_argument(
        "--output", type=str, default=str(DEFAULT_OUTPUT),
        help=f"Output directory (default: {DEFAULT_OUTPUT})",
    )
    args = parser.parse_args()

    if not check_kaggle_cli():
        sys.exit(1)

    download_dataset(pathlib.Path(args.output))


if __name__ == "__main__":
    main()
