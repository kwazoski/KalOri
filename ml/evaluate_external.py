#!/usr/bin/env python3
"""
KalOri — Evaluate trained model on your own (external) test images.

Usage:
    python evaluate_external.py --model exported/food_model.tflite
    python evaluate_external.py --model exported/food_model.tflite --data-dir data/external_test

Expected folder structure:
    data/external_test/
    ├── Ayam Goreng/
    │   ├── foto1.jpg
    │   └── ...
    ├── Burger/
    └── ... (class names must match labels.txt)

If the folder is empty or doesn't exist, the script shows setup instructions
and exits gracefully (no error).
"""

import argparse
import json
import pathlib
import sys

import numpy as np
import tensorflow as tf

# Reuse helpers from evaluate.py (same directory)
SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from evaluate import (  # noqa: E402
    load_test_dataset,
    predict_keras,
    predict_tflite,
    measure_tflite_latency,
    compute_metrics,
    REPORT_DIR,
)

DEFAULT_EXTERNAL_DIR = SCRIPT_DIR / "data" / "external_test"


def print_setup_instructions(data_dir: pathlib.Path):
    """Show how to set up external test data."""
    print(f"""
╔═══════════════════════════════════════════════════════════════╗
║  📂  Cara menyiapkan data evaluasi eksternal                  ║
╠═══════════════════════════════════════════════════════════════╣
║                                                               ║
║  1. Buat folder: {str(data_dir):<41s} ║
║                                                               ║
║  2. Buat sub-folder untuk setiap kelas makanan:               ║
║       Ayam Goreng/  Burger/        French Fries/              ║
║       Gado-Gado/    Ikan Goreng/   Mie Goreng/               ║
║       Nasi Goreng/  Nasi Padang/   Pizza/                    ║
║       Rawon/        Rendang/       Sate/        Soto/        ║
║                                                               ║
║  3. Taruh foto-foto Anda di sub-folder yang sesuai.           ║
║                                                               ║
║  4. Jalankan ulang: python evaluate_external.py --model ...   ║
╚═══════════════════════════════════════════════════════════════╝
""")


def check_data(data_dir: pathlib.Path) -> bool:
    """Return True if external data directory is ready."""
    if not data_dir.exists():
        print(f"\n❌ Folder tidak ditemukan: {data_dir}")
        print_setup_instructions(data_dir)
        return False

    subdirs = sorted(d for d in data_dir.iterdir() if d.is_dir())
    if not subdirs:
        print(f"\n❌ Tidak ada sub-folder kelas di: {data_dir}")
        print_setup_instructions(data_dir)
        return False

    total = 0
    print(f"\n📂 Folder evaluasi eksternal: {data_dir}")
    for sd in subdirs:
        imgs = list(sd.glob("*.jpg")) + list(sd.glob("*.jpeg")) + list(sd.glob("*.png"))
        count = len(imgs)
        total += count
        print(f"   {sd.name}: {count} gambar")

    if total == 0:
        print("\n❌ Tidak ada gambar ditemukan.")
        print_setup_instructions(data_dir)
        return False

    print(f"\n   Total: {total} gambar di {len(subdirs)} kelas")
    return True


def main():
    parser = argparse.ArgumentParser(
        description="Evaluate KalOri model on external test images",
    )
    parser.add_argument("--model", required=True, help="Path to .keras or .tflite model")
    parser.add_argument(
        "--data-dir", default=str(DEFAULT_EXTERNAL_DIR),
        help="Path to external test folder (default: data/external_test)",
    )
    parser.add_argument("--name", default=None, help="Model name for report filenames")
    args = parser.parse_args()

    data_dir = pathlib.Path(args.data_dir)
    if not check_data(data_dir):
        sys.exit(0)  # Graceful — not an error

    model_path = pathlib.Path(args.model)
    assert model_path.exists(), f"Model not found: {model_path}"

    model_name = args.name or f"{model_path.stem}_external"

    # Load data
    test_ds, class_names = load_test_dataset(data_dir)
    print(f"Kelas ditemukan: {class_names}")

    # Load model & predict
    suffix = model_path.suffix.lower()
    latency_info = None

    if suffix in (".keras", ".h5"):
        model = tf.keras.models.load_model(str(model_path))
        y_probs, y_true = predict_keras(model, test_ds)
    elif suffix == ".tflite":
        interpreter = tf.lite.Interpreter(model_path=str(model_path))
        interpreter.allocate_tensors()
        y_probs, y_true = predict_tflite(interpreter, test_ds)
        avg_ms, std_ms = measure_tflite_latency(interpreter)
        latency_info = {"avg_ms": round(avg_ms, 2), "std_ms": round(std_ms, 2)}
        print(f"\n⏱️  Latency: {avg_ms:.2f} ± {std_ms:.2f} ms (CPU)")
    else:
        raise ValueError(f"Format tidak didukung: {suffix}")

    # Metrics
    results = compute_metrics(y_true, y_probs, class_names, model_name, REPORT_DIR)
    if latency_info:
        results["latency"] = latency_info

    results_path = REPORT_DIR / f"{model_name}_results.json"
    with open(results_path, "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2, default=str)
    print(f"\n📄 Results: {results_path}")


if __name__ == "__main__":
    main()
