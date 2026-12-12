#!/usr/bin/env python3
"""
KalOri — Evaluate trained model on the built-in test set.

Usage:
    python evaluate.py --model outputs/checkpoints/MobileNetV3Large_final.keras
    python evaluate.py --model exported/food_model.tflite
    python evaluate.py --model exported/food_model.tflite --data-dir /path/to/dataset_gambar

Automatically detects Keras (.keras) vs TFLite (.tflite) model format.
"""

import argparse
import json
import os
import pathlib
import time

import numpy as np
import pandas as pd

import matplotlib
matplotlib.use("Agg")  # Non-interactive backend
import matplotlib.pyplot as plt
import seaborn as sns

import tensorflow as tf
from sklearn.metrics import classification_report, confusion_matrix


# ─── Default Paths ──────────────────────────────────────────────────────────
IMG_SIZE = 224
BATCH_SIZE = 32

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent
_DEFAULT_CANDIDATES = [
    SCRIPT_DIR / "data" / "dataset_gambar",
    PROJECT_ROOT,
    PROJECT_ROOT / "dataset_gambar",
]
_DETECTED_DATA_DIR = next(
    (c for c in _DEFAULT_CANDIDATES if (c / "test").exists()),
    SCRIPT_DIR / "data" / "dataset_gambar",
)
DATA_DIR = pathlib.Path(os.environ.get("KALORI_DATA_DIR", str(_DETECTED_DATA_DIR)))
TEST_DIR = DATA_DIR / "test"
REPORT_DIR = SCRIPT_DIR / "outputs" / "reports"


# ─── Data Loading ───────────────────────────────────────────────────────────
def load_test_dataset(test_dir: pathlib.Path):
    """Load center-cropped test images. Returns (tf.data.Dataset, class_names)."""
    ds = tf.keras.utils.image_dataset_from_directory(
        str(test_dir),
        image_size=(IMG_SIZE, IMG_SIZE),
        batch_size=BATCH_SIZE,
        label_mode="int",
        shuffle=False,
        crop_to_aspect_ratio=True,
    )
    return ds, ds.class_names


# ─── Prediction Helpers ────────────────────────────────────────────────────
def predict_keras(model, dataset):
    """Predict with a Keras model. Returns (probabilities, true_labels)."""
    all_probs, all_labels = [], []
    for images, labels in dataset:
        probs = model.predict(images, verbose=0)
        all_probs.append(probs)
        all_labels.append(labels.numpy())
    return np.concatenate(all_probs), np.concatenate(all_labels)


def predict_tflite(interpreter, dataset):
    """Predict with a TFLite interpreter. Returns (probabilities, true_labels)."""
    input_details = interpreter.get_input_details()
    output_details = interpreter.get_output_details()

    all_probs, all_labels = [], []
    for images, labels in dataset:
        for i in range(images.shape[0]):
            img = np.expand_dims(images[i].numpy(), axis=0).astype(np.float32)
            interpreter.set_tensor(input_details[0]["index"], img)
            interpreter.invoke()
            probs = interpreter.get_tensor(output_details[0]["index"])[0].copy()
            all_probs.append(probs)
        all_labels.append(labels.numpy())

    return np.array(all_probs), np.concatenate(all_labels)


def measure_tflite_latency(interpreter, num_runs=100):
    """Measure TFLite CPU inference latency (ms). Returns (mean, std)."""
    inp = interpreter.get_input_details()
    dummy = np.random.rand(*inp[0]["shape"]).astype(np.float32) * 255.0

    # Warm-up
    for _ in range(10):
        interpreter.set_tensor(inp[0]["index"], dummy)
        interpreter.invoke()

    times = []
    for _ in range(num_runs):
        t0 = time.perf_counter()
        interpreter.set_tensor(inp[0]["index"], dummy)
        interpreter.invoke()
        times.append((time.perf_counter() - t0) * 1000)

    return float(np.mean(times)), float(np.std(times))


# ─── Metrics & Reports ─────────────────────────────────────────────────────
def compute_metrics(y_true, y_probs, class_names, model_name, report_dir):
    """Compute top-1/top-3 accuracy, classification report, confusion matrix.

    Saves PNG + CSV to *report_dir* and returns a results dict.
    """
    report_dir.mkdir(parents=True, exist_ok=True)
    y_pred = np.argmax(y_probs, axis=1)

    # Top-1
    top1 = float(np.mean(y_pred == y_true))

    # Top-3
    top3_indices = np.argsort(y_probs, axis=1)[:, -3:]
    top3 = float(np.mean([y_true[i] in top3_indices[i] for i in range(len(y_true))]))

    # Classification report
    report_str = classification_report(y_true, y_pred, target_names=class_names)
    report_dict = classification_report(
        y_true, y_pred, target_names=class_names, output_dict=True,
    )
    report_df = pd.DataFrame(report_dict).transpose()
    report_csv = report_dir / f"{model_name}_classification_report.csv"
    report_df.to_csv(report_csv)

    # Confusion matrix
    cm = confusion_matrix(y_true, y_pred)
    cm_df = pd.DataFrame(cm, index=class_names, columns=class_names)
    cm_csv = report_dir / f"{model_name}_confusion_matrix.csv"
    cm_df.to_csv(cm_csv)

    fig, ax = plt.subplots(figsize=(12, 10))
    sns.heatmap(
        cm, annot=True, fmt="d", cmap="Blues",
        xticklabels=class_names, yticklabels=class_names, ax=ax,
    )
    ax.set_xlabel("Predicted", fontsize=12)
    ax.set_ylabel("True", fontsize=12)
    ax.set_title(f"Confusion Matrix — {model_name}", fontsize=14)
    plt.tight_layout()
    cm_png = report_dir / f"{model_name}_confusion_matrix.png"
    fig.savefig(cm_png, dpi=150)
    plt.close(fig)

    # Console summary
    print(f"\n{'=' * 60}")
    print(f"  Evaluation Report: {model_name}")
    print(f"{'=' * 60}")
    print(f"  Top-1 Accuracy : {top1:.4f} ({top1 * 100:.2f}%)")
    print(f"  Top-3 Accuracy : {top3:.4f} ({top3 * 100:.2f}%)")
    print(f"\n{report_str}")
    print(f"  Saved → {report_csv.name}, {cm_csv.name}, {cm_png.name}")

    return {
        "model_name": model_name,
        "top1_accuracy": top1,
        "top3_accuracy": top3,
        "per_class": report_dict,
    }


# ─── Main ───────────────────────────────────────────────────────────────────
def main():
    parser = argparse.ArgumentParser(description="Evaluate KalOri model on test set")
    parser.add_argument("--model", required=True, help="Path to .keras or .tflite model")
    parser.add_argument("--data-dir", default=None, help="Override dataset root (contains train/valid/test)")
    parser.add_argument("--name", default=None, help="Model name for report filenames")
    args = parser.parse_args()

    model_path = pathlib.Path(args.model)
    assert model_path.exists(), f"Model not found: {model_path}"

    test_dir = pathlib.Path(args.data_dir) / "test" if args.data_dir else TEST_DIR
    assert test_dir.exists(), f"Test directory not found: {test_dir}. Set --data-dir or KALORI_DATA_DIR."

    model_name = args.name or model_path.stem

    # Load test data
    print(f"Loading test data from: {test_dir}")
    test_ds, class_names = load_test_dataset(test_dir)
    print(f"Classes ({len(class_names)}): {class_names}")

    # Load model & predict
    suffix = model_path.suffix.lower()
    latency_info = None

    if suffix in (".keras", ".h5"):
        print(f"\nLoading Keras model: {model_path}")
        model = tf.keras.models.load_model(str(model_path))
        y_probs, y_true = predict_keras(model, test_ds)

    elif suffix == ".tflite":
        print(f"\nLoading TFLite model: {model_path}")
        interpreter = tf.lite.Interpreter(model_path=str(model_path))
        interpreter.allocate_tensors()
        y_probs, y_true = predict_tflite(interpreter, test_ds)

        avg_ms, std_ms = measure_tflite_latency(interpreter)
        latency_info = {"avg_ms": round(avg_ms, 2), "std_ms": round(std_ms, 2)}
        print(f"\n⏱️  TFLite latency: {avg_ms:.2f} ± {std_ms:.2f} ms (CPU, 100 runs)")

    else:
        raise ValueError(f"Unsupported model format: {suffix}. Use .keras or .tflite")

    # Compute & save metrics
    results = compute_metrics(y_true, y_probs, class_names, model_name, REPORT_DIR)
    if latency_info:
        results["latency"] = latency_info

    results_path = REPORT_DIR / f"{model_name}_results.json"
    with open(results_path, "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2, default=str)
    print(f"\n📄 Results JSON: {results_path}")


if __name__ == "__main__":
    main()
