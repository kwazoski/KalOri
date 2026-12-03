#!/usr/bin/env python3
"""
KalOri — Model Training Pipeline for Indonesian Food Classification (13 Classes)

Supports two architectures:
  1. MobileNetV3Large
  2. EfficientNetB0

Strategy:
  - 2-stage transfer learning (Freeze backbone -> Fine-tune top layers)
  - Data augmentation (flip, rotation, zoom, brightness, contrast)
  - Callbacks: EarlyStopping, ReduceLROnPlateau, ModelCheckpoint, TensorBoard
  - Loss: CategoricalCrossentropy with label smoothing (0.1)

Usage:
  python train.py --arch mobilenet --epochs-stage1 20 --epochs-stage2 30
  python train.py --arch efficientnet
  python train.py --arch both
"""

import argparse
import datetime
import json
import os
import pathlib
import sys
import time

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
import seaborn as sns
import tensorflow as tf
from sklearn.metrics import classification_report, confusion_matrix

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent

# Detect data directory: check ml/data/dataset_gambar, fallback to parent directory
CANDIDATE_DATA_DIRS = [
    SCRIPT_DIR / "data" / "dataset_gambar",
    PROJECT_ROOT,
    PROJECT_ROOT / "dataset_gambar",
]

DEFAULT_DATA_DIR = None
for candidate in CANDIDATE_DATA_DIRS:
    if (candidate / "train").exists() and (candidate / "test").exists():
        DEFAULT_DATA_DIR = candidate
        break

if DEFAULT_DATA_DIR is None:
    DEFAULT_DATA_DIR = SCRIPT_DIR / "data" / "dataset_gambar"

# Constants
IMG_SIZE = (224, 224)
BATCH_SIZE = 32
NUM_CLASSES = 13
AUTOTUNE = tf.data.AUTOTUNE


def get_data_augmentation():
    """Returns data augmentation sequential layer."""
    return tf.keras.Sequential([
        tf.keras.layers.RandomFlip("horizontal"),
        tf.keras.layers.RandomRotation(0.08),  # ~29 deg
        tf.keras.layers.RandomZoom(0.15),
        tf.keras.layers.RandomBrightness(0.15),
        tf.keras.layers.RandomContrast(0.15),
    ], name="data_augmentation")


def load_datasets(data_dir: pathlib.Path):
    """Loads train, valid, test datasets using image_dataset_from_directory."""
    train_dir = data_dir / "train"
    valid_dir = data_dir / "valid"
    test_dir = data_dir / "test"

    print(f"Loading data from: {data_dir}")
    print(f"  Train : {train_dir}")
    print(f"  Valid : {valid_dir}")
    print(f"  Test  : {test_dir}")

    train_ds = tf.keras.utils.image_dataset_from_directory(
        str(train_dir),
        image_size=IMG_SIZE,
        batch_size=BATCH_SIZE,
        label_mode="categorical",
        shuffle=True,
        seed=42,
    )

    class_names = train_ds.class_names

    valid_ds = tf.keras.utils.image_dataset_from_directory(
        str(valid_dir),
        image_size=IMG_SIZE,
        batch_size=BATCH_SIZE,
        label_mode="categorical",
        shuffle=False,
    )

    test_ds = tf.keras.utils.image_dataset_from_directory(
        str(test_dir),
        image_size=IMG_SIZE,
        batch_size=BATCH_SIZE,
        label_mode="categorical",
        shuffle=False,
    )

    train_ds = train_ds.prefetch(buffer_size=AUTOTUNE)
    valid_ds = valid_ds.prefetch(buffer_size=AUTOTUNE)
    test_ds = test_ds.prefetch(buffer_size=AUTOTUNE)

    return train_ds, valid_ds, test_ds, class_names


def build_model(arch: str, num_classes: int = NUM_CLASSES):
    """
    Builds transfer learning model.
    Arch: 'mobilenet' (MobileNetV3Large) or 'efficientnet' (EfficientNetB0).
    """
    inputs = tf.keras.Input(shape=(224, 224, 3), name="input_image")

    # Augmentation (applied only during training, operates on [0, 255])
    augmentation = get_data_augmentation()
    x = augmentation(inputs)

    # Backbone (both expect [0, 255] input when preprocessing is included)
    if arch == "mobilenet_small":
        base_model = tf.keras.applications.MobileNetV3Small(
            input_shape=(224, 224, 3),
            include_top=False,
            weights="imagenet",
            include_preprocessing=True,
        )
        model_name = "MobileNetV3Small"
    elif arch == "mobilenet":
        base_model = tf.keras.applications.MobileNetV3Large(
            input_shape=(224, 224, 3),
            include_top=False,
            weights="imagenet",
            include_preprocessing=True,
        )
        model_name = "MobileNetV3Large"
    elif arch == "efficientnet":
        base_model = tf.keras.applications.EfficientNetB0(
            input_shape=(224, 224, 3),
            include_top=False,
            weights="imagenet",
        )
        model_name = "EfficientNetB0"
    else:
        raise ValueError(f"Unknown architecture: {arch}")

    base_model.trainable = False
    x = base_model(x, training=False)

    # Classification Head
    x = tf.keras.layers.GlobalAveragePooling2D(name="avg_pool")(x)
    x = tf.keras.layers.Dropout(0.3, name="top_dropout_1")(x)
    x = tf.keras.layers.Dense(128, activation="relu", name="fc_1")(x)
    x = tf.keras.layers.Dropout(0.2, name="top_dropout_2")(x)
    outputs = tf.keras.layers.Dense(num_classes, activation="softmax", dtype="float32", name="predictions")(x)

    model = tf.keras.Model(inputs, outputs, name=model_name)
    return model, base_model, model_name


def unfreeze_backbone(base_model, unfreeze_percent=0.3):
    """Unfreezes top percentage of backbone layers for fine-tuning."""
    base_model.trainable = True
    num_layers = len(base_model.layers)
    freeze_until = int(num_layers * (1.0 - unfreeze_percent))

    for layer in base_model.layers[:freeze_until]:
        layer.trainable = False
    for layer in base_model.layers[freeze_until:]:
        if isinstance(layer, tf.keras.layers.BatchNormalization):
            layer.trainable = False  # Keep BatchNorm frozen for stability
        else:
            layer.trainable = True

    trainable_count = sum(np.prod(v.get_shape().as_list()) for v in base_model.trainable_weights)
    print(f"  Unfroze last {num_layers - freeze_until}/{num_layers} layers ({unfreeze_percent*100:.0f}%).")
    print(f"  Trainable backbone parameters: {trainable_count:,}")


def plot_history(histories, model_name: str, output_path: pathlib.Path):
    """Combines and plots Stage 1 + Stage 2 loss and accuracy curves."""
    acc, val_acc, loss, val_loss = [], [], [], []
    for h in histories:
        acc.extend(h.history.get("accuracy", []))
        val_acc.extend(h.history.get("val_accuracy", []))
        loss.extend(h.history.get("loss", []))
        val_loss.extend(h.history.get("val_loss", []))

    epochs = range(1, len(acc) + 1)

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14, 5))

    ax1.plot(epochs, acc, "b-", label="Training Acc")
    ax1.plot(epochs, val_acc, "r-", label="Validation Acc")
    ax1.set_title(f"{model_name} — Accuracy")
    ax1.set_xlabel("Epochs")
    ax1.set_ylabel("Accuracy")
    ax1.legend()
    ax1.grid(True)

    ax2.plot(epochs, loss, "b-", label="Training Loss")
    ax2.plot(epochs, val_loss, "r-", label="Validation Loss")
    ax2.set_title(f"{model_name} — Loss")
    ax2.set_xlabel("Epochs")
    ax2.set_ylabel("Loss")
    ax2.legend()
    ax2.grid(True)

    plt.tight_layout()
    fig.savefig(output_path, dpi=150)
    plt.close(fig)
    print(f"  Training curve saved: {output_path}")


def train_pipeline(arch: str, data_dir: pathlib.Path, epochs_s1: int = 30, epochs_s2: int = 50):
    """Executes full 2-stage training for given architecture."""
    train_ds, valid_ds, test_ds, class_names = load_datasets(data_dir)

    outputs_dir = SCRIPT_DIR / "outputs"
    checkpoints_dir = outputs_dir / "checkpoints"
    figures_dir = outputs_dir / "figures"
    reports_dir = outputs_dir / "reports"
    logs_dir = outputs_dir / "logs"

    for d in [checkpoints_dir, figures_dir, reports_dir, logs_dir]:
        d.mkdir(parents=True, exist_ok=True)

    model, base_model, model_name = build_model(arch, num_classes=len(class_names))
    print(f"\n==========================================")
    print(f" Starting Training: {model_name}")
    print(f"==========================================")

    loss_fn = tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.1)

    # ── STAGE 1: Train Head Only ──
    print(f"\n[Stage 1] Training classification head (Frozen backbone)...")
    model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=1e-3),
        loss=loss_fn,
        metrics=["accuracy", tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_accuracy")],
    )

    ckpt_stage1 = checkpoints_dir / f"{model_name}_stage1_best.keras"
    callbacks_s1 = [
        tf.keras.callbacks.EarlyStopping(monitor="val_loss", patience=5, restore_best_weights=True),
        tf.keras.callbacks.ReduceLROnPlateau(monitor="val_loss", factor=0.5, patience=2, min_lr=1e-6),
        tf.keras.callbacks.ModelCheckpoint(str(ckpt_stage1), monitor="val_accuracy", save_best_only=True),
    ]

    h1 = model.fit(
        train_ds,
        validation_data=valid_ds,
        epochs=epochs_s1,
        callbacks=callbacks_s1,
    )

    histories = [h1]
    ckpt_final = checkpoints_dir / f"{model_name}_final.keras"

    if epochs_s2 > 0:
        # ── STAGE 2: Fine-Tuning ──
        print(f"\n[Stage 2] Fine-tuning with unfrozen top backbone layers...")
        unfreeze_backbone(base_model, unfreeze_percent=0.3)

        model.compile(
            optimizer=tf.keras.optimizers.Adam(learning_rate=1e-5),
            loss=loss_fn,
            metrics=["accuracy", tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_accuracy")],
        )

        callbacks_s2 = [
            tf.keras.callbacks.EarlyStopping(monitor="val_loss", patience=8, restore_best_weights=True),
            tf.keras.callbacks.ReduceLROnPlateau(monitor="val_loss", factor=0.5, patience=3, min_lr=1e-7),
            tf.keras.callbacks.ModelCheckpoint(str(ckpt_final), monitor="val_accuracy", save_best_only=True),
            tf.keras.callbacks.TensorBoard(log_dir=str(logs_dir / f"{model_name}_{datetime.datetime.now().strftime('%Y%m%d_%H%M%S')}")),
        ]

        h2 = model.fit(
            train_ds,
            validation_data=valid_ds,
            epochs=epochs_s2,
            callbacks=callbacks_s2,
        )
        histories.append(h2)

    # Save final model
    model.save(str(ckpt_final))
    print(f"\nFinal model saved to: {ckpt_final}")

    # Plot training history
    plot_history(histories, model_name, figures_dir / f"{model_name}_history.png")

    # Evaluate on test set
    print(f"\nEvaluating {model_name} on Test Set...")
    all_preds, all_labels = [], []
    for imgs, lbls in test_ds:
        preds = model.predict(imgs, verbose=0)
        all_preds.append(preds)
        all_labels.append(lbls.numpy())

    y_probs = np.concatenate(all_preds)
    y_true_cat = np.concatenate(all_labels)
    y_true = np.argmax(y_true_cat, axis=1)
    y_pred = np.argmax(y_probs, axis=1)

    top1 = float(np.mean(y_pred == y_true))
    top3_idx = np.argsort(y_probs, axis=1)[:, -3:]
    top3 = float(np.mean([y_true[i] in top3_idx[i] for i in range(len(y_true))]))

    print(f"  Top-1 Accuracy: {top1:.4f} ({top1*100:.2f}%)")
    print(f"  Top-3 Accuracy: {top3:.4f} ({top3*100:.2f}%)")

    # Confusion matrix
    cm = confusion_matrix(y_true, y_pred)
    fig, ax = plt.subplots(figsize=(12, 10))
    sns.heatmap(cm, annot=True, fmt="d", cmap="Blues", xticklabels=class_names, yticklabels=class_names, ax=ax)
    ax.set_title(f"Confusion Matrix — {model_name}")
    ax.set_xlabel("Predicted")
    ax.set_ylabel("True")
    plt.tight_layout()
    fig.savefig(reports_dir / f"{model_name}_confusion_matrix.png", dpi=150)
    plt.close(fig)

    # Classification report
    cr_df = pd.DataFrame(classification_report(y_true, y_pred, target_names=class_names, output_dict=True)).transpose()
    cr_df.to_csv(reports_dir / f"{model_name}_classification_report.csv")

    summary = {
        "model_name": model_name,
        "checkpoint": str(ckpt_final),
        "top1_accuracy": top1,
        "top3_accuracy": top3,
    }
    with open(reports_dir / f"{model_name}_summary.json", "w") as f:
        json.dump(summary, f, indent=2)

    return summary


def main():
    parser = argparse.ArgumentParser(description="KalOri Model Training Pipeline")
    parser.add_argument("--arch", choices=["mobilenet_small", "mobilenet", "efficientnet", "both"], default="mobilenet_small", help="Model architecture")
    parser.add_argument("--data-dir", default=str(DEFAULT_DATA_DIR), help="Dataset root directory")
    parser.add_argument("--epochs-stage1", type=int, default=8, help="Stage 1 max epochs")
    parser.add_argument("--epochs-stage2", type=int, default=0, help="Stage 2 max epochs (0 to skip fine-tuning)")
    args = parser.parse_args()

    data_dir = pathlib.Path(args.data_dir)
    if not (data_dir / "train").exists():
        print(f"Error: Dataset train directory not found at: {data_dir / 'train'}")
        print("Please check data path or pass --data-dir.")
        sys.exit(1)

    archs = ["mobilenet", "efficientnet"] if args.arch == "both" else [args.arch]
    results = []

    for arch in archs:
        res = train_pipeline(arch, data_dir, args.epochs_stage1, args.epochs_stage2)
        results.append(res)

    if len(results) > 1:
        print("\n" + "=" * 60)
        print("MODEL COMPARISON SUMMARY")
        print("=" * 60)
        df = pd.DataFrame(results)[["model_name", "top1_accuracy", "top3_accuracy"]]
        print(df.to_string(index=False))
        df.to_csv(SCRIPT_DIR / "outputs" / "reports" / "model_comparison.csv", index=False)


if __name__ == "__main__":
    main()
