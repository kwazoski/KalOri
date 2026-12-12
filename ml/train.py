#!/usr/bin/env python3
"""
KalOri — High-Accuracy Model Training Pipeline for Indonesian Food Classification (13 Classes)

Key Accuracy Improvements (v2.0):
  - Aspect-ratio-preserving center crop (crop_to_aspect_ratio=True) matching Flutter camera/file pipeline
  - Phone-camera-realistic data augmentation (flip, rotation, zoom in/out, translation, brightness, contrast)
  - Stronger classification head (GlobalAvgPool -> BatchNorm -> Dropout(0.35) -> Dense(256, swish) -> Dropout(0.25))
  - 2-stage transfer learning with deep fine-tuning (top 45% backbone layers unfrozen, BatchNorm frozen)
  - CosineDecay learning rate schedule (5e-5 -> 5e-7) + label smoothing (0.1)
  - Automatic Float16 TFLite export + TFLite test-set accuracy verification + sync to kalori/assets/models/

Usage:
  python train.py --arch mobilenet --epochs-stage1 15 --epochs-stage2 25
  python train.py --arch efficientnet
  python train.py --arch both
"""

import argparse
import datetime
import json
import pathlib
import shutil
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
import seaborn as sns
import tensorflow as tf
from sklearn.metrics import classification_report, confusion_matrix

from export_tflite import (
    FLUTTER_ASSETS_MODELS_DIR,
    ROOT_ASSETS_MODELS_DIR,
    export_tflite,
    update_metadata,
)

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent

CANDIDATE_DATA_DIRS = [
    SCRIPT_DIR / "data" / "dataset_gambar",
    PROJECT_ROOT,
    PROJECT_ROOT / "dataset_gambar",
]

DEFAULT_DATA_DIR = next(
    (c for c in CANDIDATE_DATA_DIRS if (c / "train").exists() and (c / "test").exists()),
    SCRIPT_DIR / "data" / "dataset_gambar",
)

IMG_SIZE = (224, 224)
BATCH_SIZE = 32
NUM_CLASSES = 13
AUTOTUNE = tf.data.AUTOTUNE


def get_data_augmentation():
    """Camera-realistic augmentation operating on [0, 255] RGB pixels."""
    return tf.keras.Sequential(
        [
            tf.keras.layers.RandomFlip("horizontal"),
            tf.keras.layers.RandomRotation(0.10),
            tf.keras.layers.RandomZoom(height_factor=(-0.20, 0.15)),
            tf.keras.layers.RandomTranslation(0.10, 0.10),
            tf.keras.layers.RandomBrightness(0.20),
            tf.keras.layers.RandomContrast(0.20),
        ],
        name="data_augmentation",
    )


def load_datasets(data_dir: pathlib.Path):
    """Load center-cropped train, valid, test datasets."""
    train_dir = data_dir / "train"
    valid_dir = data_dir / "valid"
    test_dir = data_dir / "test"

    print(f"Loading data (crop_to_aspect_ratio=True) from: {data_dir}")

    train_ds = tf.keras.utils.image_dataset_from_directory(
        str(train_dir),
        image_size=IMG_SIZE,
        batch_size=BATCH_SIZE,
        label_mode="categorical",
        shuffle=True,
        seed=42,
        crop_to_aspect_ratio=True,
    )
    class_names = train_ds.class_names
    num_train_batches = tf.data.experimental.cardinality(train_ds).numpy()

    valid_ds = tf.keras.utils.image_dataset_from_directory(
        str(valid_dir),
        image_size=IMG_SIZE,
        batch_size=BATCH_SIZE,
        label_mode="categorical",
        shuffle=False,
        crop_to_aspect_ratio=True,
    )

    test_ds = tf.keras.utils.image_dataset_from_directory(
        str(test_dir),
        image_size=IMG_SIZE,
        batch_size=BATCH_SIZE,
        label_mode="categorical",
        shuffle=False,
        crop_to_aspect_ratio=True,
    )

    train_ds = train_ds.prefetch(buffer_size=AUTOTUNE)
    valid_ds = valid_ds.prefetch(buffer_size=AUTOTUNE)
    test_ds = test_ds.prefetch(buffer_size=AUTOTUNE)

    return train_ds, valid_ds, test_ds, class_names, max(int(num_train_batches), 1)


def build_model(arch: str, num_classes: int = NUM_CLASSES):
    """Build transfer learning model with regularized Swish classification head."""
    inputs = tf.keras.Input(shape=(224, 224, 3), name="input_image")
    x = get_data_augmentation()(inputs)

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

    # Upgraded Classification Head
    x = tf.keras.layers.GlobalAveragePooling2D(name="avg_pool")(x)
    x = tf.keras.layers.BatchNormalization(name="head_bn")(x)
    x = tf.keras.layers.Dropout(0.35, name="top_dropout_1")(x)
    x = tf.keras.layers.Dense(256, activation="swish", name="fc_256")(x)
    x = tf.keras.layers.Dropout(0.25, name="top_dropout_2")(x)
    outputs = tf.keras.layers.Dense(
        num_classes, activation="softmax", dtype="float32", name="predictions"
    )(x)

    model = tf.keras.Model(inputs, outputs, name=model_name)
    return model, base_model, model_name


def unfreeze_backbone(base_model, unfreeze_percent=0.45):
    """Unfreeze top percentage of backbone layers while keeping BatchNormalization frozen."""
    base_model.trainable = True
    num_layers = len(base_model.layers)
    freeze_until = int(num_layers * (1.0 - unfreeze_percent))

    for layer in base_model.layers[:freeze_until]:
        layer.trainable = False
    for layer in base_model.layers[freeze_until:]:
        if isinstance(layer, tf.keras.layers.BatchNormalization):
            layer.trainable = False
        else:
            layer.trainable = True

    trainable_count = sum(
        np.prod(v.shape.as_list()) for v in base_model.trainable_weights
    )
    print(
        f"  Unfroze last {num_layers - freeze_until}/{num_layers} layers "
        f"({unfreeze_percent * 100:.0f}%). Trainable params: {trainable_count:,}"
    )


def evaluate_tflite_on_dataset(tflite_path: pathlib.Path, test_ds):
    """Measure exact Top-1 and Top-3 accuracy of exported .tflite on test_ds."""
    interpreter = tf.lite.Interpreter(model_path=str(tflite_path))
    interpreter.allocate_tensors()
    in_idx = interpreter.get_input_details()[0]["index"]
    out_idx = interpreter.get_output_details()[0]["index"]

    all_probs, all_true = [], []
    for imgs, lbls in test_ds:
        imgs_np = imgs.numpy().astype(np.float32)
        lbls_np = np.argmax(lbls.numpy(), axis=1)
        for i in range(imgs_np.shape[0]):
            interpreter.set_tensor(in_idx, imgs_np[i : i + 1])
            interpreter.invoke()
            all_probs.append(interpreter.get_tensor(out_idx)[0].copy())
        all_true.append(lbls_np)

    y_probs = np.array(all_probs)
    y_true = np.concatenate(all_true)
    y_pred = np.argmax(y_probs, axis=1)
    top1 = float(np.mean(y_pred == y_true))
    top3_idx = np.argsort(y_probs, axis=1)[:, -3:]
    top3 = float(np.mean([y_true[i] in top3_idx[i] for i in range(len(y_true))]))
    return top1, top3, y_true, y_pred


def plot_history(histories, model_name: str, output_path: pathlib.Path):
    """Combine and plot Stage 1 + Stage 2 loss and accuracy curves."""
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


def train_pipeline(arch: str, data_dir: pathlib.Path, epochs_s1: int = 15, epochs_s2: int = 25):
    """Execute 2-stage training, evaluate, and export Float16 TFLite to Flutter assets."""
    train_ds, valid_ds, test_ds, class_names, steps_per_epoch = load_datasets(data_dir)

    outputs_dir = SCRIPT_DIR / "outputs"
    checkpoints_dir = outputs_dir / "checkpoints"
    figures_dir = outputs_dir / "figures"
    reports_dir = outputs_dir / "reports"
    export_dir = SCRIPT_DIR / "exported"

    for d in [checkpoints_dir, figures_dir, reports_dir, export_dir]:
        d.mkdir(parents=True, exist_ok=True)

    model, base_model, model_name = build_model(arch, num_classes=len(class_names))
    loss_fn = tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.1)

    print(f"\n==========================================")
    print(f" [Stage 1] Head Warmup: {model_name}")
    print(f"==========================================")
    model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=1e-3),
        loss=loss_fn,
        metrics=[
            "accuracy",
            tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_accuracy"),
        ],
    )

    ckpt_stage1 = checkpoints_dir / f"{model_name}_stage1_best.keras"
    callbacks_s1 = [
        tf.keras.callbacks.EarlyStopping(
            monitor="val_loss", patience=4, restore_best_weights=True
        ),
        tf.keras.callbacks.ReduceLROnPlateau(
            monitor="val_loss", factor=0.5, patience=2, min_lr=1e-6
        ),
        tf.keras.callbacks.ModelCheckpoint(
            str(ckpt_stage1), monitor="val_accuracy", save_best_only=True
        ),
    ]

    h1 = model.fit(train_ds, validation_data=valid_ds, epochs=epochs_s1, callbacks=callbacks_s1)
    histories = [h1]
    ckpt_final = checkpoints_dir / f"{model_name}_final.keras"

    if epochs_s2 > 0:
        print(f"\n==========================================")
        print(f" [Stage 2] Deep Fine-Tuning (CosineDecay): {model_name}")
        print(f"==========================================")
        unfreeze_backbone(base_model, unfreeze_percent=0.45)

        cosine_lr = tf.keras.optimizers.schedules.CosineDecay(
            initial_learning_rate=5e-5,
            decay_steps=max(epochs_s2 * steps_per_epoch, 1),
            alpha=0.01,  # final lr = 5e-7
        )
        model.compile(
            optimizer=tf.keras.optimizers.Adam(learning_rate=cosine_lr),
            loss=loss_fn,
            metrics=[
                "accuracy",
                tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_accuracy"),
            ],
        )

        callbacks_s2 = [
            tf.keras.callbacks.EarlyStopping(
                monitor="val_accuracy", patience=6, restore_best_weights=True
            ),
            tf.keras.callbacks.ModelCheckpoint(
                str(ckpt_final), monitor="val_accuracy", save_best_only=True
            ),
        ]

        h2 = model.fit(
            train_ds, validation_data=valid_ds, epochs=epochs_s2, callbacks=callbacks_s2
        )
        histories.append(h2)

    if not ckpt_final.exists():
        model.save(str(ckpt_final))
    else:
        # Load the best validation checkpoint saved during training
        model = tf.keras.models.load_model(str(ckpt_final))

    plot_history(histories, model_name, figures_dir / f"{model_name}_history.png")

    # Export Float16 TFLite & evaluate TFLite accuracy directly on test set
    tflite_bytes, _ = export_tflite(ckpt_final, quantization="float16")
    tflite_out = export_dir / "food_model.tflite"
    with open(tflite_out, "wb") as f:
        f.write(tflite_bytes)

    print(f"\nEvaluating exported Float16 TFLite ({tflite_out.name}) on Test Set...")
    top1, top3, y_true, y_pred = evaluate_tflite_on_dataset(tflite_out, test_ds)
    print(f"  TFLite Top-1 Accuracy: {top1:.4f} ({top1 * 100:.2f}%)")
    print(f"  TFLite Top-3 Accuracy: {top3:.4f} ({top3 * 100:.2f}%)")

    # Save confusion matrix & classification report
    cm = confusion_matrix(y_true, y_pred)
    fig, ax = plt.subplots(figsize=(12, 10))
    sns.heatmap(
        cm, annot=True, fmt="d", cmap="Blues",
        xticklabels=class_names, yticklabels=class_names, ax=ax,
    )
    ax.set_title(f"Confusion Matrix (TFLite Float16) — {model_name}")
    ax.set_xlabel("Predicted")
    ax.set_ylabel("True")
    plt.tight_layout()
    fig.savefig(reports_dir / f"{model_name}_confusion_matrix.png", dpi=150)
    plt.close(fig)

    cr_df = pd.DataFrame(
        classification_report(y_true, y_pred, target_names=class_names, output_dict=True)
    ).transpose()
    cr_df.to_csv(reports_dir / f"{model_name}_classification_report.csv")

    # Sync model, labels, and measured metadata to root assets/models and kalori/assets/models
    labels_txt = "\n".join(class_names) + "\n"
    (export_dir / "labels.txt").write_text(labels_txt, encoding="utf-8")

    for target_dir in [ROOT_ASSETS_MODELS_DIR, FLUTTER_ASSETS_MODELS_DIR]:
        target_dir.mkdir(parents=True, exist_ok=True)
        dest_tflite = target_dir / "food_model.tflite"
        shutil.copy2(tflite_out, dest_tflite)
        (target_dir / "labels.txt").write_text(labels_txt, encoding="utf-8")
        update_metadata(
            target_dir / "model_metadata.json",
            model_name,
            "float16",
            dest_tflite,
            accuracy_top1=round(top1, 4),
            accuracy_top3=round(top3, 4),
        )

    summary = {
        "model_name": model_name,
        "checkpoint": str(ckpt_final),
        "quantization": "float16",
        "top1_accuracy": round(top1, 4),
        "top3_accuracy": round(top3, 4),
    }
    with open(reports_dir / f"{model_name}_summary.json", "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2)

    return summary


def main():
    parser = argparse.ArgumentParser(description="KalOri High-Accuracy Training Pipeline")
    parser.add_argument(
        "--arch",
        choices=["mobilenet_small", "mobilenet", "efficientnet", "both"],
        default="mobilenet",
        help="Model architecture (default: mobilenet = MobileNetV3Large)",
    )
    parser.add_argument("--data-dir", default=str(DEFAULT_DATA_DIR), help="Dataset root directory")
    parser.add_argument("--epochs-stage1", type=int, default=15, help="Stage 1 max epochs")
    parser.add_argument("--epochs-stage2", type=int, default=25, help="Stage 2 max epochs")
    args = parser.parse_args()

    data_dir = pathlib.Path(args.data_dir)
    if not (data_dir / "train").exists():
        print(f"Error: Dataset train directory not found at: {data_dir / 'train'}")
        sys.exit(1)

    archs = ["mobilenet", "efficientnet"] if args.arch == "both" else [args.arch]
    results = [
        train_pipeline(arch, data_dir, args.epochs_stage1, args.epochs_stage2)
        for arch in archs
    ]

    if len(results) > 1:
        df = pd.DataFrame(results)[["model_name", "top1_accuracy", "top3_accuracy"]]
        print("\nMODEL COMPARISON SUMMARY\n" + df.to_string(index=False))
        df.to_csv(SCRIPT_DIR / "outputs" / "reports" / "model_comparison.csv", index=False)


if __name__ == "__main__":
    main()
