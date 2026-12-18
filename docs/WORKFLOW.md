# How Vigil works

This page follows Vigil from the first launch to the moment help arrives: what the person sees, what the app does in the background, and what every other phone in the circle shows. For the code structure, see [ARCHITECTURE.md](ARCHITECTURE.md); for the story behind the decisions, see [CASE_STUDY.md](CASE_STUDY.md).

**Contents**

1. [The big picture](#1-the-big-picture)
2. [First launch and setup](#2-first-launch-and-setup)
3. [Circles: who looks after whom](#3-circles-who-looks-after-whom)
4. [Live location and privacy](#4-live-location-and-privacy)
5. [Fall detection, step by step](#5-fall-detection-step-by-step)
6. [SOS](#6-sos)
7. [What the circle sees: the alert](#7-what-the-circle-sees-the-alert)
8. [Helping: on my way → reached → safe](#8-helping-on-my-way--reached--safe)
9. [After the alert](#9-after-the-alert)
10. [Timings and limits](#10-timings-and-limits)
11. [Edge cases](#11-edge-cases)

---

## 1. The big picture

```mermaid
flowchart TD
    A([Person carries the phone]) --> B{Something happens}
    B -- "Phone detects a fall" --> C["Are you okay?<br/>countdown + alarm"]
    B -- "Person holds SOS 3 s" --> E
    C -- "I'm OK" --> D([Nothing is sent])
    C -- "No answer" --> E["Alert written to<br/>the chosen circles"]
    E --> F["Every member's phone:<br/>full-screen alarm + map"]
    F --> G["Helper: I'm on my way"]
    G --> H["Person sees helper live<br/>on a map, distance, ETA"]
    H --> I["Helper: I've reached them → Mark safe"]
    I --> J{"Person: Are you safe?"}
    J -- Yes --> K([Alert closed for everyone])
    J -- "No, I still need help" --> E
```

Three things make this work:

- **The model runs on the phone.** Motion data never leaves the device; only an alert does.
- **Cloud Firestore carries the alert.** Every phone in the circle listens and gets it in about a second.
- **Security rules decide who sees what.** There is no server of Vigil's own; access control lives in [`firestore.rules`](firestore.rules).

---

## 2. First launch and setup

```mermaid
flowchart TD
    S([Open Vigil]) --> SP[Opening animation]
    SP --> L{Signed in?}
    L -- No --> AUTH["Sign in or create an account<br/>(email + password, or Google)"]
    AUTH --> N{Has a name?}
    L -- Yes --> N
    N -- No --> NAME[Enter your name]
    NAME --> W[Welcome: what Vigil does]
    N -- Yes --> H
    W --> P["Allow: motion sensors, location<br/>(always), notifications, contacts (optional)"]
    P --> H([Home])
```

On Home the person sees:

| Part | What it does |
|---|---|
| **You're protected** card | Shows that fall detection and live location are on, and who will be alerted. Both can be switched off here. |
| **SOS** button | Press and hold for 3 seconds to send an SOS. |
| **Your circles** | Every circle the person is in, with how many people are sharing now. |
| **New circle / Join a circle** | Create a circle or join one with a link or code. |
| **Your SOS is open** | Appears only if this person has an alert still open, with a button to close it. |

**Settings** holds: countdown length (15 / 30 / 60 s), fall sensitivity, location mode, location history, pause sharing for an hour, which circles get my alerts, ask which circles on every SOS, emergency contacts, name, and sign-out.

---

## 3. Circles: who looks after whom

A circle works like a WhatsApp group: a named group of people (Family, Office, Cycling group…) with a photo. A person can be in several circles.

```mermaid
sequenceDiagram
    participant A as Creator
    participant F as Firestore
    participant B as New member
    A->>F: Create circle "Family"
    A->>F: Invite people → invites/{code}, valid 48 h
    A-->>B: Share link or code (WhatsApp, SMS…)
    B->>F: Look up the code
    F-->>B: "Family", invited by Zaid
    B->>F: Join (rules check: code exists, belongs to this circle, not expired)
    F-->>A: Member list updates live
```

**Roles**

| Role | Can do |
|---|---|
| **Creator** | Everything: rename, photo, invite, remove anyone, make or remove admins, delete the circle. |
| **Admin** | Only the powers the creator gave: *remove people*, *change name and photo*, *invite*, *manage admins*. An admin can never remove the creator. |
| **Member** | See the circle, get its alerts, leave it. |

Leaving a circle removes the person's location and history from it. Deleting a circle (creator only) removes it for everyone; people stay in their other circles.

---

## 4. Live location and privacy

```mermaid
flowchart LR
    GPS[Phone GPS] --> M{Moved enough<br/>for the chosen mode?}
    M -- yes --> U[Write my location<br/>to each of my circles]
    M -- no --> HB[Every 10 min: heartbeat<br/>so the circle knows the phone is alive]
    U --> R{Rules: is the reader<br/>in this circle and not<br/>in my hiddenFrom list?}
    HB --> R
    R -- yes --> V[Shown on their map]
    R -- no --> X[Not readable]
```

**Location modes**

| Mode | Update after moving | At most every |
|---|---|---|
| Battery saver | 100 m | 5 min |
| Smart (default) | 25 m | 30 s |
| Precise | 5 m | 10 s |

**Privacy controls**

- **Per person:** for each member, choose whether they *see my location* and whether they *get my alerts*.
- **Pause sharing for 1 hour:** the circle sees the last place until sharing resumes.
- **Location history:** the circle can see paths of the last 7 days; switching it off deletes the history.
- **Clear history** on a person's sheet clears what *this phone* shows, not their data.

The **Map** tab shows everyone, or one circle, or one person (with search), on satellite or street tiles, with a button to fly back to your own position.

---

## 5. Fall detection, step by step

```mermaid
flowchart TD
    S[Accelerometer + gyroscope] --> R[Resample to 50 Hz]
    R --> F["Two features per sample:<br/>|acceleration| in g, |rotation| in rad/s"]
    F --> W["Window of 128 samples = 2.56 s,<br/>checked every 0.5 s"]
    W --> G{"Impact gate:<br/>peak above 1.6 g?"}
    G -- no --> W
    G -- yes --> M["1D CNN (TensorFlow Lite)<br/>→ fall probability"]
    M --> T{"Above the threshold<br/>(adjusted by sensitivity)?"}
    T -- no --> W
    T -- yes --> CD{"Cooldown: last alert<br/>less than 60 s ago?"}
    CD -- yes --> W
    CD -- no --> SCR[Fall screen opens]
```

**Why the impact gate?** Most of the day the phone never sees a jolt above 1.6 g, so the neural network rarely runs. This keeps the battery cost low.

**Sensitivity** (Settings) moves the threshold: *Low* is stricter (fewer false alarms), *High* catches more (more false alarms).

**The "Are you okay?" screen**

```mermaid
stateDiagram-v2
    [*] --> Countdown: possible fall
    Countdown: Alarm + vibration, countdown 15 / 30 / 60 s
    Countdown --> Cancelled: I'm OK
    Countdown --> HelpNow: Send help now
    Countdown --> HelpNow: time runs out
    Cancelled --> [*]: nothing is sent (the window can be saved as a false alarm for training)
    HelpNow --> AlertSent
    AlertSent --> [*]
```

On iPhone, when the app is in the background, the person only gets a notification (iOS allows no full screen there), so the countdown is at least 60 seconds.

---

## 6. SOS

```mermaid
flowchart TD
    H["Hold the SOS button"] --> P{"Held for 3 s?"}
    P -- "let go / moved finger" --> C([Cancelled, nothing sent])
    P -- yes --> Q{"'Ask me when I press SOS'<br/>on, and more than one circle?"}
    Q -- no --> SEND["Send to the circles chosen in<br/>Settings → Who gets my alerts"]
    Q -- yes --> PICK["Choose circles<br/>(sends by itself after 10 s)"]
    PICK -- "Cancel SOS" --> C
    PICK --> SEND
    SEND --> HS["SOS sent screen:<br/>map, who is coming, Call for help, I'm safe now"]
```

- **Call for help** dials the emergency number or lets the person choose one of their emergency contacts.
- If nobody ticks any circle, the alert goes to all circles; it never goes to nobody.

---

## 7. What the circle sees: the alert

Each alert is written once per chosen circle:

```
circles/{circleId}/alerts/{alertId}
  uid, name, type: fall | sos, status: active,
  lat, lng, createdAt, helpers: {}, hiddenFrom: [...]
```

```mermaid
sequenceDiagram
    participant P as Person's phone
    participant F as Firestore
    participant M as Member's phone
    P->>F: Write alert (one copy per circle)
    F-->>M: Listener fires
    M->>M: Skip if: my own alert · hidden from me · older than 10 min · a copy of one already shown
    M->>M: Full-screen alarm: sound + vibration, map, Directions, I'm on my way
```

- **One alert, one alarm.** If a member is in two of the person's circles, the copies are recognised (same person, same type, written within 20 s) and the phone rings only once.
- **Old alerts stay quiet.** A phone that was off for hours does not suddenly ring; alerts older than 10 minutes appear in Activity without sound.
- **Directions** open Apple Maps or Google Maps with the person's position.

---

## 8. Helping: on my way → reached → safe

```mermaid
sequenceDiagram
    participant M as Helper
    participant F as Firestore
    participant P as Person
    M->>F: I'm on my way → helpers.{uid} = coming
    loop every 40 m moved or 20 s
        M->>F: helper's lat, lng, speed, distance
        F-->>P: Map shows helper moving · "1.2 km away · about 6 min"
    end
    M->>F: I've reached them (or automatically within 80 m)
    F-->>P: "Ali has reached you."
    M->>F: Mark as safe → status: resolved (all copies this helper can see)
    F-->>P: "Ali marked you as safe. Are you safe?"
    alt Yes, I'm safe
        P->>F: Close every remaining copy in the person's circles
        F-->>M: Everyone sees "is safe" (green)
    else No, I still need help
        P->>F: Send a new alert to the same circles
        F-->>M: Every phone rings again
    end
```

**ETA** is a rough estimate: the straight-line distance × 1.3 (roads are not straight) ÷ the helper's current speed. It is shown only while the helper is moving.

Other helpers see who is already on the way, so not everyone drives there.

---

## 9. After the alert

| Who | Sees |
|---|---|
| Person | Home returns to normal. If any alert copy is still open, a red **Your SOS is open** card offers to close it. |
| Helpers | A green **is safe** screen with who resolved it, then OK. |
| Everyone | The alert in **Activity** with time, type, who helped and who marked it safe. Activity can be cleared on this phone only. |

---

## 10. Timings and limits

| What | Value |
|---|---|
| Sensor rate · window · step | 50 Hz · 2.56 s (128 samples) · every 0.5 s |
| Impact gate | 1.6 g |
| Cooldown after an alert | 60 s |
| Fall countdown | 15, 30 (default) or 60 s; at least 60 s on iPhone in the background |
| SOS hold | 3 s |
| SOS circle chooser | sends by itself after 10 s |
| Alerts that ring | younger than 10 min |
| Open alerts shown on Home | up to 6 h |
| Own forgotten alert offered to close | after 15 min |
| Copies of one alert treated as one | written within 20 s |
| Helper updates | every 40 m moved or 20 s |
| "Reached" automatically | within 80 m |
| Invite link valid | 48 h |
| Location history kept | 7 days |
| Location heartbeat | every 10 min |
| Circle photo | small JPEG kept in the circle document (under 200 KB) |

---

## 11. Edge cases

| Situation | What happens |
|---|---|
| False alarm (phone dropped, sat down hard) | The person taps **I'm OK**; nothing is sent. The window can be saved and used to fine-tune the model. |
| Person cannot answer | The countdown ends and the alert is sent automatically. |
| No internet when the alert is due | Firestore keeps the write and sends it as soon as the phone is online again. **Call for help** still works over the phone network. |
| Helper marks safe but the person still needs help | The person taps **No, I still need help**; a new alert rings on every phone. |
| Person is in several circles | Alert goes to the circles chosen in Settings, or picked on SOS; members in more than one of them get it once. |
| Member I hid my alerts from | The alert carries a `hiddenFrom` list and their phone does not show or ring it. |
| Phone switched off for a day | Old alerts show in Activity but do not ring. |
| App fully closed (swiped away) | Alerts reach it when it is opened again. Push notifications for a closed app would need Cloud Functions, which are not in Firebase's free plan. |
| iPhone in the background | Motion sensors are limited by iOS, so detection is less continuous than on Android; the fall countdown is at least 60 s. |
