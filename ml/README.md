# Vigil · Machine learning

| Notebook | What it does |
|---|---|
| `vigil_fall_detection.ipynb` | Trains the fall model on SisFall and exports `vigil_fall_model.tflite` + `vigil_model_config.json` for the app. |
| `vigil_finetune.ipynb` | Retrains the same model, then fine-tunes it on recordings made with the app's recorder, compares both models on held-out phone recordings and exports the new model. |

Both run on Google Colab (free T4 GPU). `build_notebook.py` / `build_finetune.py` generate the notebooks, and `test_pipeline.py` / `test_finetune.py` run their data steps on synthetic data as a quick check.

## Pipeline

1. **Signals:** accelerometer (g) and gyroscope (rad/s), resampled to 50 Hz.
2. **Features:** the magnitude of each vector, so the phone's orientation does not matter.
3. **Windows:** 128 samples (2.56 s). Falls: several windows around each impact, shifted by up to ±0.5 s. Daily activities: sliding windows plus the strongest jolt (hard negatives such as sitting down quickly).
4. **Model:** 1D CNN with a built-in normalisation layer, class-weighted binary cross-entropy, early stopping on validation PR-AUC.
5. **Threshold:** the strictest one that still catches at least 95% of validation falls.
6. **Export:** TensorFlow Lite with default optimisation; the config file tells the app the window size, step and threshold.

## Evaluation

* **Subject-independent split** on SisFall (train / validation / test people never overlap).
* **Event-level metrics:** a recording counts as detected if any 0.5 s check passes, and any check passing on a daily activity is a false alarm.
* **Phone data:** split by recording; the app's exact logic (1.6 g impact gate, 0.5 s checks, 60 s cooldown) is simulated to report *falls caught* and *false alarms per hour*.

## Phone recording format

Files written by the app (`Settings → Record movement data`). Activities: walking, stairs, jogging, sit and stand, sit down hard, lie down, drop the phone, toss onto bed or sofa, pick up and put down, using the phone, normal day, practice fall.

```
# activity=walking
# class=daily            (fall | daily | unknown)
# placement=pocket       (pocket | hand | bag | table)
t_ms,ax,ay,az,gx,gy,gz,acc_g,gyro
```

Windows saved after an *I'm OK* tap contain only `t_ms,acc_g,gyro` (128 rows) and are labelled `false_alarm`.
