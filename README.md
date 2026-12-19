# Vigil

**Automatic fall detection, SOS and live location for the people you care about.**

Vigil is a free safety app for iPhone and Android, built with Flutter and Firebase. A small neural network on the phone watches for falls. If someone falls and does not answer an *"Are you okay?"* check, everyone in their circles gets a full-screen alarm with their location, can tap *"I'm on my way"*, and sees when they are safe again.

It is meant for everyone, not only older adults: a cyclist who crashes, someone who faints at home alone, a student walking home late.

> Personal project by **Zaid Muzaffar** (BS Computer Science, COMSATS University Islamabad).
> Website: https://vigil-7fa6b.web.app · Case study: [`docs/CASE_STUDY.md`](docs/CASE_STUDY.md)
> **Download for Android:** [Vigil-arm64.apk](https://github.com/zaidmuzaffar/vigil/releases/latest/download/Vigil-arm64.apk) (almost all phones) · [all versions](https://github.com/zaidmuzaffar/vigil/releases)
> **How it works (PDF):** [`docs/Vigil_How_It_Works.pdf`](docs/Vigil_How_It_Works.pdf)

| Home | Your circles | SOS sent, helper on the way |
|:---:|:---:|:---:|
| <img src="docs/screenshots/home.png" width="200"> | <img src="docs/screenshots/circles.png" width="200"> | <img src="docs/screenshots/sos.png" width="200"> |
| **Alert on a circle member's phone** | **"Are you safe?"** | **A circle** |
| <img src="docs/screenshots/alert.png" width="200"> | <img src="docs/screenshots/safe.png" width="200"> | <img src="docs/screenshots/circle.png" width="200"> |

<sub>Map backgrounds are blurred to keep the location private.</sub>

---

## Features

| | |
|---|---|
| **AI fall detection** | A 1D CNN (TensorFlow Lite) reads the motion sensors at 50 Hz, fully on the phone. Movement data never leaves the device. |
| **"Are you okay?" check** | After a possible fall the phone rings and vibrates with a 15 / 30 / 60 s countdown. *I'm OK* cancels it; no answer sends the alert. |
| **SOS** | Hold the SOS button to alert your circles at once. Optionally choose which circles get it (sent automatically after 10 s), and call one of several emergency contacts. |
| **Full-screen alerts** | Circle members get an alarm over other apps and on the lock screen, with a map, directions (Apple / Google Maps), *I'm on my way*, and live distance of everyone coming to help. |
| **"I'm safe"** | The person, or a helper who has reached them, marks the alert resolved and every phone turns green. Old alerts never ring again. |
| **Circles like WhatsApp groups** | Several named circles with a photo (Family, Office, …). Join only by a 48-hour invite link or code. The creator can make admins with separate powers: remove people, change name and photo, invite, manage admins. |
| **Per-person privacy** | For each person you choose whether they see your location and whether they get your alerts. Pause sharing for an hour. |
| **Live map** | Everyone on one map, filtered by circle or by person, with location history paths and battery modes (Saver / Smart / Precise). |
| **Accounts** | Email and password or Google sign-in, so circles survive a new phone. |
| **Built-in data recorder** | Records labelled motion data (walking, stairs, phone drops, practice falls on a mattress…) with the phone in a pocket, hand, bag or on a table, to fine-tune the model for real phones. |

Everything runs on free tiers (Firebase Spark plan, OpenStreetMap). There is no paid server.

---

## How it works

```mermaid
flowchart LR
    subgraph A [Phone of the person]
        S[Accelerometer + gyroscope<br/>50 Hz] --> W[2.56 s window<br/>every 0.5 s]
        W --> G{Impact above 1.6 g?}
        G -- yes --> M[1D CNN<br/>TensorFlow Lite]
        M -- fall --> C[Countdown<br/>alarm + vibration]
        C -- no answer --> AL[Write alert]
        SOS[SOS button] --> AL
        GPS[GPS] --> LOC[Write location]
    end
    AL --> F[(Cloud Firestore<br/>+ security rules)]
    LOC --> F
    F --> B[Circle member: full-screen alarm,<br/>map, I'm on my way]
    B -- helper location, reached, safe --> F
```

* **On-device AI.** The model only runs when the window holds a real jolt (impact gate), which keeps battery use low. A 60 s cooldown follows each alert.
* **Realtime backend.** Firestore listeners deliver alerts and locations between phones in about a second.
* **Security rules do the access control.** Only members read a circle; a person's location is readable one document at a time and not by people they hid it from; admins can only do what their powers allow; joining needs a valid, unexpired invite. See [`docs/firestore.rules`](docs/firestore.rules).

More detail: [`docs/WORKFLOW.md`](docs/WORKFLOW.md) (how it works, step by step, with flow diagrams) and [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) (code and data).

---

## The fall-detection model

Notebooks in [`ml/`](ml/): `vigil_fall_detection.ipynb` (training on SisFall) and `vigil_finetune.ipynb` (fine-tuning on phone recordings). Details in [`ml/README.md`](ml/README.md).

* **Data:** [SisFall](https://doi.org/10.3390/s17010198) (38 people, 15 of them older adults; 19 daily activities and 15 fall types), plus own recordings made with the app.
* **Features:** magnitude of acceleration and rotation, so it does not matter how the phone sits in a pocket.
* **Model:** small 1D CNN (about 25k parameters), exported to TensorFlow Lite as a float model so it also runs on iOS.
* **Evaluation:** subject-independent split (test people never seen in training), and a simulation of the app's exact decision logic on held-out phone recordings: *falls caught* and *false alarms per hour*.
* **Threshold:** the strictest one that still catches at least 95% of validation falls. Missing a fall is worse than a false alarm the person can cancel.

| Model | Falls caught (SisFall test people) | False alarms on SisFall daily activities | False alarms per hour (phone, 14 min held-out) | Saved real false alarms it would still raise |
|---|---|---|---|---|
| 1D CNN, SisFall only | 96.8% | 0.4% | 17.1 | 5 of 5 |
| 1D CNN, fine-tuned on phone data | 96.2% | 0.6% | **4.3** | **1 of 5** |

Both models caught the practice fall in the held-out phone recordings (1 of 1). The phone test set is small (one person, about 14 minutes of daily movement and one fall), so these phone numbers show a direction rather than a final accuracy.

**Result:** fine-tuning on about 50 minutes of my own phone recordings cut false alarms on held-out phone data by about 4× (17.1 → 4.3 per hour), while recall on unseen SisFall people stayed almost the same (96.8% → 96.2%). The app ships the fine-tuned model.

---

## Tech stack

| Area | Used |
|---|---|
| App | Flutter / Dart, Material 3, iOS and Android |
| Backend | Firebase Authentication (email, Google), Cloud Firestore with security rules, Firebase Hosting (website, invite links) |
| Maps | flutter_map with OpenStreetMap tiles |
| Sensors and AI | sensors_plus, tflite_flutter |
| Background and alerts | foreground service (Android), flutter_local_notifications (full-screen alerts), custom alarm sound |
| ML | Python, TensorFlow / Keras, scikit-learn, pandas, Google Colab |

## Project structure

```
Vigil/
├── app/                Flutter app
│   ├── lib/
│   │   ├── screens/    home, map, activity, settings, circles, alert and fall screens, recorder
│   │   ├── services/   fall detector, alerts, help tracking, location, circles, alarm, recorder
│   │   ├── widgets/    SOS button, circle and member UI, pickers, map layers
│   │   └── state/      settings
│   └── assets/models/  vigil_fall_model.tflite + vigil_model_config.json
├── ml/                 training and fine-tuning notebooks
├── docs/               architecture, case study, Firestore rules, screenshots
└── web/                project website (Firebase Hosting)
```

## Run it yourself

1. Install Flutter (and Xcode for iPhone or Android Studio for Android).
2. Create a Firebase project with **Email/Password** and **Google** sign-in and **Cloud Firestore**. Paste [`docs/firestore.rules`](docs/firestore.rules) into *Firestore → Rules* and publish.
3. In `app/`:
   ```bash
   flutterfire configure          # creates lib/firebase_options.dart and the platform config files
   flutter pub get
   flutter run --release
   ```
4. For Google sign-in, add your SHA-1 (Android) in the Firebase project settings and the reversed client ID URL scheme (iOS) in `Info.plist`.

The Firebase config files are not in this repository; `flutterfire configure` creates them for your own project.

## Limitations and next steps

* **App fully closed:** alerts reach a phone while Vigil runs (normally always, thanks to the background service). Push notifications through Firebase Cloud Messaging would also cover a closed app, but sending them needs Cloud Functions, which are not in the free plan.
* **iPhone background:** iOS limits motion sensors in the background, so detection there is less continuous than on Android.
* **Model:** more phone recordings from more people, of different ages, is the main way to make it better.

## Acknowledgements

SisFall dataset: A. Sucerquia, J. D. López, J. F. Vargas-Bonilla, *SisFall: A Fall and Movement Dataset*, Sensors 17(1):198, 2017.

## License

MIT, see [`LICENSE`](LICENSE).
