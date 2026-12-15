# Case study · Vigil

**Building an on-device fall detector and a realtime safety network, alone, on free tools.**

Zaid Muzaffar · 2026 · Flutter, Firebase, TensorFlow Lite

---

## 1. The problem

Falls are the second leading cause of accidental injury deaths worldwide (WHO). After a fall the time until help arrives matters a lot. Someone who lies on the floor for a long time is at greater risk, and many people who fall cannot reach a phone or are not conscious enough to call.

It is not only older adults. A cyclist who crashes on an empty road, someone who faints at home alone, a worker on a site: in all these cases the person may not be able to ask for help.

Existing options have gaps:

* **Smartwatch fall detection** works well, but needs an expensive watch that many people, especially in countries like Pakistan, do not own.
* **Medical alert pendants** are a paid subscription and mostly for older adults.
* **Location-sharing apps** show where someone is, but do not notice that something has happened.

**Goal:** a free app that uses the phone people already carry to notice a fall, check whether the person is okay, and if not, bring the right people to them quickly, while respecting privacy.

## 2. Who it is for

* **The person at risk**, who wants protection without thinking about it, and without false alarms that embarrass them.
* **Their people** (family, friends, colleagues), who want to know at once when something is wrong, where, and whether someone is already going.

These two views shaped most decisions: the person needs control over who sees what; helpers need an alert that cannot be missed and tells them what to do.

## 3. What I built

* On-device **fall detection** with a 1D CNN, an *"Are you okay?"* countdown and an alarm.
* **SOS** with a choice of circles and emergency contacts.
* **Circles** like WhatsApp groups: several per person, invite links, admins with separate powers, photos.
* **Full-screen alerts** for helpers with a map, *I'm on my way*, live distance and *safe* when it is over.
* **Live map** with history paths, filters and battery modes.
* **Per-person privacy** for location and alerts.
* A **data recorder** inside the app to collect my own training data.
* A **website** for the project and invite links.

## 4. Key decisions

### 4.1 Run the model on the phone

Sending sensor data to a server would cost money, need a connection, and expose movement data. A small 1D CNN (about 25k parameters, under 100 KB) runs on the phone in milliseconds. The motion data never leaves the device; only an alert does.

To save battery, the model does not run all the time. An **impact gate** first checks whether the last 2.56 s contain a jolt above 1.6 g, and only then asks the model. During normal use this is rare.

### 4.2 Catch falls first, and let people cancel false alarms

A missed fall can be dangerous; a false alarm is annoying. So the threshold is set to catch at least 95% of validation falls, and the **countdown** is the safety net for false alarms: the phone rings, and *I'm OK* stops it before anyone is bothered.

### 4.3 Measure what the app actually does

Accuracy per window would look good but say little. The evaluation:

* uses a **subject-independent split**: the people in the test set never appear in training, as with a new user;
* **simulates the app's exact logic** (impact gate, a check every 0.5 s, 60 s cooldown) on whole recordings and reports **falls caught** and **false alarms per hour**, which is what a user feels.

### 4.4 Security in the rules, not in the app

Vigil has no server of its own. Any rule written only in the app could be bypassed, so all access control lives in **Firestore security rules**: only members read a circle; a location can be read one person at a time and not by people it is hidden from; an admin can only do what their powers allow; joining needs a valid, unexpired invite.

### 4.5 Build within the free plan

Everything had to be free. This forced alternatives:

* circle photos as a small JPEG inside the circle document instead of Cloud Storage;
* OpenStreetMap instead of the Google Maps SDK;
* a background service to keep alerts flowing instead of Cloud Functions and push notifications (the main remaining limitation).

## 5. Challenges

### Domain shift: waist sensor vs. phone in a pocket

The model was first trained on **SisFall**, where the sensor sits on the waist. A phone in a pocket, a hand or a bag moves differently. In my own testing this caused real false alarms, for example when the phone was put down quickly or picked up.

**What I did:**

1. Built a **recorder** into the app: you choose an activity (walking, stairs, sitting down hard, dropping or tossing the phone, using it normally, practice falls onto a mattress) and where the phone is (pocket, hand, bag, table), and it saves labelled sensor data. Only the placements that make sense for each activity are offered.
2. When a user taps *I'm OK*, the window that caused the false alarm can be saved, a source of real *hard negatives*.
3. A **fine-tuning notebook** continues training the SisFall model on SisFall + phone data (phone windows weighted more, SisFall kept in the mix so the model does not forget), and compares the old and new model on held-out phone recordings.

### Clean labels matter more than more data

In one recording session I mixed my own practice falls with simply dropping the phone onto the mattress, all under the label *fall*. Looking at the signals showed it: many "falls" started with half a second of true free fall (about 0 g), which a phone in the pocket of a falling person does not show, but a dropped phone does. Training on them would have taught the model that a dropped phone is a fallen person, the opposite of the goal. I left those three recordings out instead of guessing, and kept unanswered alerts whose cause I did not know out of training as well.

### The model would not load on iPhone

The quantized TFLite model worked on Android but failed on iOS with *"Unable to create interpreter"*, because the TensorFlow Lite version on iOS did not support some quantized operations. Exporting a **float model** fixed it. At this size the file is still tiny, so nothing was lost.

### Old alerts ringing again

A phone that had been off would, when switched on, find alerts that were still marked open and ring for all of them. I added an age limit: phones only ring for alerts from the last 10 minutes. Older ones stay visible in the history but quiet, and a person's own forgotten alert is offered to be closed.

### An alert that is easy to understand under stress

A helper who gets an alert is scared and in a hurry. The alert screen therefore shows only what matters: who, what happened, a map, *Directions*, *I'm on my way*, and the live distance of others who are coming, so not everyone drives there.

### iPhone without a paid developer account

With a free Apple account, the app must be reinstalled every 7 days, and some iOS capabilities are limited. I designed around this (e.g. sound and vibration that work without special entitlements) and documented the steps.

## 6. Results

| Model | Falls caught (SisFall test people) | False alarms on SisFall daily activities | False alarms per hour (phone, 14 min held-out) | Saved real false alarms it would still raise |
|---|---|---|---|---|
| 1D CNN, SisFall only | 96.8% | 0.4% | 17.1 | 5 of 5 |
| 1D CNN, fine-tuned on phone data | 96.2% | 0.6% | **4.3** | **1 of 5** |

Both models caught the practice fall in the held-out phone recordings (1 of 1). The phone test set is small (one person, about 14 minutes of daily movement and one fall), so these phone numbers show a direction rather than a final accuracy.

* **Phone data:** about 50 minutes recorded with the app by one person: 30 minutes of normal days (pocket, hand, bag), walking, jogging, stairs, sitting, lying down, phone use, pick-ups, drops and tosses, practice falls onto a mattress, and 16 real false alarms saved with *I'm OK*.
* **Held out for testing:** whole recordings, never used in training (about 14 minutes of daily movement).
* **What changed:** false alarms on real phone use went down about 4× (17.1 → 4.3 per hour). Of the 5 held-out real false alarms, the old model would have raised all 5, the fine-tuned one only 1. On SisFall people the model never saw, recall moved from 96.8% to 96.2%, so it did not forget what falls look like.
* **Decision:** the fine-tuned model replaced the SisFall-only one in the app.

## 7. What I learned

* **Labels are part of the model.** Inspecting the raw signals caught mislabelled recordings before they did damage.
* **A model is only as good as its data matches reality.** The biggest gain did not come from a bigger network but from recording data the way the phone is really carried.
* **Evaluate the product, not just the model.** Simulating the app's decision logic gave numbers that mean something to a user.
* **Security belongs on the server side.** Writing the Firestore rules made me think through every role and every change a user could try.
* **Constraints lead to design.** The free plan ruled out the usual tools and pushed me to simpler solutions.
* **Small UX details matter in emergencies.** Big buttons, clear words, and no alarm for something that is already over.

## 8. Next steps

* Collect phone data from more people, of different ages, and repeat the evaluation.
* Push notifications for a fully closed app when a server plan is possible.
* A smartwatch companion that uses the same model.
* A small user study with older adults and their families.

---

Code: this repository · Architecture: [`ARCHITECTURE.md`](ARCHITECTURE.md) · Model: [`../ml/README.md`](../ml/README.md)
