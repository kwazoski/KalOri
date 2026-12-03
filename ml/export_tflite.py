#!/usr/bin/env python3
"""
KalOri — Export Keras model to TensorFlow Lite (.tflite) with quantization options.

Usage:
    python export_tflite.py --model outputs/checkpoints/MobileNetV3Large_final.keras
    python export_tflite.py --model outputs/checkpoints/EfficientNetB0_final.keras --quantization float16
    python export_tflite.py --model outputs/checkpoints/MobileNetV3Large_final.keras --output-dir ../assets/models

Options:
    --model         Path to the trained Keras model (.keras)
    --quantization  'dynamic_range' (default, INT8 weights, float32 activations)
                    or 'float16' (FP16 weights) or 'none' (standard float32)
    --output-dir    Directory to save exported TFLite models (default: exported/ and ../assets/models)
"""

import argparse
import datetime
import json
import os
import pathlib
import sys
import shutil

import numpy as np
import tensorflow as tf

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent
DEFAULT_EXPORT_DIR = SCRIPT_DIR / "exported"
ASSETS_MODELS_DIR = PROJECT_ROOT / "assets" / "models"


def export_tflite(model_path: pathlib.Path, quantization: str = "dynamic_range"):
    """
    Convert a saved Keras model into TFLite format.
    Supports 'dynamic_range', 'float16', and 'none'.
    """
    print(f"Loading Keras model from: {model_path}")
    model = tf.keras.models.load_model(str(model_path))

    converter = tf.lite.TFLiteConverter.from_keras_model(model)

    if quantization == "dynamic_range":
        print("Applying Dynamic Range Quantization (Weight INT8, Act float32)...")
        converter.optimizations = [tf.lite.Optimize.DEFAULT]
    elif quantization == "float16":
        print("Applying Float16 Quantization...")
        converter.optimizations = [tf.lite.Optimize.DEFAULT]
        converter.target_spec.supported_types = [tf.float16]
    elif quantization == "none":
        print("Exporting unquantized Float32 model...")
    else:
        raise ValueError(f"Unknown quantization type: {quantization}")

    tflite_model = converter.convert()
    return tflite_model, model


def verify_tflite_model(tflite_path: pathlib.Path, input_shape=(1, 224, 224, 3)):
    """Runs a quick sanity check inference on the exported TFLite model."""
    print(f"Verifying {tflite_path.name} with sample inference...")
    interpreter = tf.lite.Interpreter(model_path=str(tflite_path))
    interpreter.allocate_tensors()

    input_details = interpreter.get_input_details()
    output_details = interpreter.get_output_details()

    dummy_input = np.random.uniform(0.0, 255.0, size=input_shape).astype(np.float32)
    interpreter.set_tensor(input_details[0]["index"], dummy_input)
    interpreter.invoke()

    output = interpreter.get_tensor(output_details[0]["index"])
    print(f"  Sanity check passed! Output shape: {output.shape}, sum of probs: {float(np.sum(output)):.4f}")
    return True


def update_metadata(
    metadata_path: pathlib.Path,
    model_name: str,
    quantization: str,
    tflite_path: pathlib.Path,
    accuracy_top1: float = None,
    accuracy_top3: float = None,
):
    """Updates model_metadata.json with export details."""
    if not metadata_path.exists():
        print(f"Warning: {metadata_path} not found. Skipping metadata update.")
        return

    try:
        with open(metadata_path, "r", encoding="utf-8") as f:
            metadata = json.load(f)
    except Exception as e:
        print(f"Warning: Failed to load {metadata_path}: {e}")
        return

    file_size_mb = round(tflite_path.stat().st_size / (1024 * 1024), 2)

    metadata["training_date"] = datetime.date.today().isoformat()
    metadata["architecture"] = model_name
    metadata["quantization"] = quantization
    if accuracy_top1 is not None:
        metadata["accuracy_top1"] = accuracy_top1
    if accuracy_top3 is not None:
        metadata["accuracy_top3"] = accuracy_top3

    if "tflite_variants" not in metadata:
        metadata["tflite_variants"] = {}

    metadata["tflite_variants"][quantization] = {
        "file": tflite_path.name,
        "size_mb": file_size_mb
    }

    with open(metadata_path, "w", encoding="utf-8") as f:
        json.dump(metadata, f, indent=2)

    print(f"Updated metadata at: {metadata_path}")


def main():
    parser = argparse.ArgumentParser(description="Export KalOri Keras model to TFLite")
    parser.add_argument("--model", required=True, help="Path to .keras model")
    parser.add_argument(
        "--quantization",
        choices=["dynamic_range", "float16", "none", "all"],
        default="dynamic_range",
        help="Quantization type (default: dynamic_range, or 'all' to export both dynamic_range and float16)",
    )
    parser.add_argument(
        "--output-dir",
        default=str(DEFAULT_EXPORT_DIR),
        help=f"Directory to save exported .tflite (default: {DEFAULT_EXPORT_DIR})",
    )
    parser.add_argument(
        "--copy-to-assets",
        action="store_true",
        default=True,
        help="Also copy primary model to assets/models/ for Flutter (default: True)",
    )
    args = parser.parse_args()

    model_path = pathlib.Path(args.model)
    if not model_path.exists():
        print(f"Error: Model not found at {model_path}")
        sys.exit(1)

    export_dir = pathlib.Path(args.output_dir)
    export_dir.mkdir(parents=True, exist_ok=True)
    ASSETS_MODELS_DIR.mkdir(parents=True, exist_ok=True)

    quant_types = ["dynamic_range", "float16"] if args.quantization == "all" else [args.quantization]

    for q in quant_types:
        print(f"\n==========================================")
        print(f"Exporting variant: {q}")
        print(f"==========================================")
        tflite_bytes, model = export_tflite(model_path, quantization=q)

        file_suffix = "" if q == "dynamic_range" else f"_{q}"
        tflite_filename = f"food_model{file_suffix}.tflite"
        tflite_file_path = export_dir / tflite_filename

        with open(tflite_file_path, "wb") as f:
            f.write(tflite_bytes)

        size_mb = tflite_file_path.stat().st_size / (1024 * 1024)
        print(f"Saved: {tflite_file_path} ({size_mb:.2f} MB)")

        verify_tflite_model(tflite_file_path)

        if args.copy_to_assets:
            dest = ASSETS_MODELS_DIR / tflite_filename
            shutil.copy2(tflite_file_path, dest)
            print(f"Copied to assets: {dest}")

            # Update assets metadata
            meta_path = ASSETS_MODELS_DIR / "model_metadata.json"
            update_metadata(meta_path, model_path.stem, q, dest)

    # Ensure labels.txt is in exported/ as well
    labels_src = ASSETS_MODELS_DIR / "labels.txt"
    if labels_src.exists():
        shutil.copy2(labels_src, export_dir / "labels.txt")
        print(f"Copied labels.txt to {export_dir}")

    print("\n✅ TFLite export complete!")


if __name__ == "__main__":
    main()
