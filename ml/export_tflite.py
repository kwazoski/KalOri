#!/usr/bin/env python3
"""
KalOri — Export Keras model to TensorFlow Lite (.tflite) with quantization options
and automatic sync to both root assets/models/ and Flutter kalori/assets/models/.

Usage:
    python export_tflite.py --model outputs/checkpoints/MobileNetV3Large_final.keras
    python export_tflite.py --model outputs/checkpoints/MobileNetV3Large_final.keras --quantization float16
    python export_tflite.py --model outputs/checkpoints/MobileNetV3Large_final.keras --quantization all
"""

import argparse
import datetime
import json
import pathlib
import shutil
import sys

import numpy as np
import tensorflow as tf

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent
DEFAULT_EXPORT_DIR = SCRIPT_DIR / "exported"
ROOT_ASSETS_MODELS_DIR = PROJECT_ROOT / "assets" / "models"
FLUTTER_ASSETS_MODELS_DIR = PROJECT_ROOT / "kalori" / "assets" / "models"


def export_tflite(model_path: pathlib.Path, quantization: str = "float16"):
    """Convert a saved Keras model into TFLite format."""
    print(f"Loading Keras model from: {model_path}")
    model = tf.keras.models.load_model(str(model_path))

    converter = tf.lite.TFLiteConverter.from_keras_model(model)

    if quantization == "float16":
        print("Applying Float16 Quantization (zero accuracy loss, ~50% smaller)...")
        converter.optimizations = [tf.lite.Optimize.DEFAULT]
        converter.target_spec.supported_types = [tf.float16]
    elif quantization == "dynamic_range":
        print("Applying Dynamic Range Quantization (Weight INT8, Act float32)...")
        converter.optimizations = [tf.lite.Optimize.DEFAULT]
    elif quantization == "none":
        print("Exporting unquantized Float32 model...")
    else:
        raise ValueError(f"Unknown quantization type: {quantization}")

    tflite_model = converter.convert()
    return tflite_model, model


def verify_tflite_model(tflite_path: pathlib.Path, input_shape=(1, 224, 224, 3)):
    """Run a quick sanity-check inference on the exported TFLite model."""
    print(f"Verifying {tflite_path.name} with sample inference...")
    interpreter = tf.lite.Interpreter(model_path=str(tflite_path))
    interpreter.allocate_tensors()

    input_details = interpreter.get_input_details()
    output_details = interpreter.get_output_details()

    dummy_input = np.random.uniform(0.0, 255.0, size=input_shape).astype(np.float32)
    interpreter.set_tensor(input_details[0]["index"], dummy_input)
    interpreter.invoke()

    output = interpreter.get_tensor(output_details[0]["index"])
    print(
        f"  Sanity check passed! Output shape: {output.shape}, "
        f"sum of probs: {float(np.sum(output)):.4f}"
    )
    return True


def update_metadata(
    metadata_path: pathlib.Path,
    model_name: str,
    quantization: str,
    tflite_path: pathlib.Path,
    accuracy_top1: float = None,
    accuracy_top3: float = None,
):
    """Create or update model_metadata.json with export details."""
    metadata = {
        "app_name": "KalOri",
        "model_version": "2.0.0",
        "training_date": datetime.date.today().isoformat(),
        "architecture": model_name,
        "input_shape": [1, 224, 224, 3],
        "input_dtype": "float32",
        "preprocessing": {
            "resize": [224, 224],
            "crop_to_aspect_ratio": True,
            "exif_orientation_baked": True,
            "normalization": "built_in_model_graph",
            "input_range": [0.0, 255.0],
            "color_space": "RGB",
            "description": "Center-crop square, resize 224x224, pass raw RGB pixel values in [0, 255] as float32.",
        },
        "num_classes": 13,
        "labels_file": "labels.txt",
        "accuracy_top1": accuracy_top1,
        "accuracy_top3": accuracy_top3,
        "quantization": quantization,
        "tflite_variants": {},
        "notes": "Trained on Indonesian Food Dataset (Kaggle), 13 classes with 2-stage fine-tuning.",
    }

    if metadata_path.exists():
        try:
            with open(metadata_path, "r", encoding="utf-8") as f:
                existing = json.load(f)
            if accuracy_top1 is None:
                metadata["accuracy_top1"] = existing.get("accuracy_top1")
            if accuracy_top3 is None:
                metadata["accuracy_top3"] = existing.get("accuracy_top3")
            metadata["tflite_variants"] = existing.get("tflite_variants", {})
        except Exception as e:
            print(f"Warning: Failed to read existing {metadata_path}: {e}")

    file_size_mb = round(tflite_path.stat().st_size / (1024 * 1024), 2)
    metadata["tflite_variants"][quantization] = {
        "file": tflite_path.name,
        "size_mb": file_size_mb,
    }

    metadata_path.parent.mkdir(parents=True, exist_ok=True)
    with open(metadata_path, "w", encoding="utf-8") as f:
        json.dump(metadata, f, indent=2)

    print(f"Updated metadata at: {metadata_path}")


def main():
    parser = argparse.ArgumentParser(description="Export KalOri Keras model to TFLite")
    parser.add_argument("--model", required=True, help="Path to .keras model")
    parser.add_argument(
        "--quantization",
        choices=["float16", "dynamic_range", "none", "all"],
        default="float16",
        help="Quantization type (default: float16 for maximum accuracy)",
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
        help="Also copy primary model to assets/models/ and kalori/assets/models/",
    )
    parser.add_argument("--top1", type=float, default=None, help="Measured Top-1 accuracy")
    parser.add_argument("--top3", type=float, default=None, help="Measured Top-3 accuracy")
    args = parser.parse_args()

    model_path = pathlib.Path(args.model)
    if not model_path.exists():
        print(f"Error: Model not found at {model_path}")
        sys.exit(1)

    export_dir = pathlib.Path(args.output_dir)
    export_dir.mkdir(parents=True, exist_ok=True)

    quant_types = (
        ["float16", "dynamic_range"] if args.quantization == "all" else [args.quantization]
    )
    primary_quant = quant_types[0]

    for idx, q in enumerate(quant_types):
        print("\n==========================================")
        print(f"Exporting variant: {q}")
        print("==========================================")
        tflite_bytes, _ = export_tflite(model_path, quantization=q)

        # Primary exported model is always named food_model.tflite for Flutter
        tflite_filename = "food_model.tflite" if idx == 0 else f"food_model_{q}.tflite"
        tflite_file_path = export_dir / tflite_filename

        with open(tflite_file_path, "wb") as f:
            f.write(tflite_bytes)

        size_mb = tflite_file_path.stat().st_size / (1024 * 1024)
        print(f"Saved: {tflite_file_path} ({size_mb:.2f} MB)")

        verify_tflite_model(tflite_file_path)

        if args.copy_to_assets:
            for target_dir in [ROOT_ASSETS_MODELS_DIR, FLUTTER_ASSETS_MODELS_DIR]:
                target_dir.mkdir(parents=True, exist_ok=True)
                dest = target_dir / tflite_filename
                shutil.copy2(tflite_file_path, dest)
                print(f"Copied to: {dest}")
                if q == primary_quant:
                    update_metadata(
                        target_dir / "model_metadata.json",
                        model_path.stem.replace("_final", ""),
                        q,
                        dest,
                        accuracy_top1=args.top1,
                        accuracy_top3=args.top3,
                    )

    # Sync labels.txt across exported/, assets/models/, and kalori/assets/models/
    for src_candidate in [FLUTTER_ASSETS_MODELS_DIR / "labels.txt", ROOT_ASSETS_MODELS_DIR / "labels.txt"]:
        if src_candidate.exists():
            for dst_dir in [export_dir, ROOT_ASSETS_MODELS_DIR, FLUTTER_ASSETS_MODELS_DIR]:
                dst = dst_dir / "labels.txt"
                if src_candidate.resolve() != dst.resolve():
                    shutil.copy2(src_candidate, dst)
            break

    print("\nTFLite export & Flutter asset sync complete!")


if __name__ == "__main__":
    main()
