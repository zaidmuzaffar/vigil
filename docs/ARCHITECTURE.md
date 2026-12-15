# Vigil · Architecture

## Overview

Vigil has no server code of its own. Each phone talks directly to Cloud Firestore, and Firestore **security rules** decide who may read or change what. This keeps the project on the free Firebase plan, and it means the rules are the real security boundary, so they are written carefully and kept in [`firestore.rules`](firestore.rules).

```mermaid
flowchart TB
    subgraph Phone [Flutter app]
        UI[Screens and widgets]
        FD[FallDetector<br/>sensors + TFLite]
        AS[AlertService]
        HT[HelpTracker]
        LS[LocationService]
        CS[CircleService]
        AL[AlarmService<br/>sound + vibration]
        ST[AppSettings<br/>on-device preferences]
    end
    FD -- possible fall --> UI
    UI -- no answer / SOS --> AS
    AS <--> FS[(Cloud Firestore)]
    LS <--> FS
    CS <--> FS
    HT <--> FS
    AS -- incoming alert --> AL
    AUTH[Firebase Auth<br/>email, Google] --> Phone
    WEB[Firebase Hosting<br/>website + invite links] -.-> CS
```

## App layers

| Folder | Role |
|---|---|
| `screens/` | One file per screen: start (login, welcome, name), the four tabs (Home, Map, Activity, Settings), circle page, invite and join, fall countdown, help sent, incoming alert, location history, recorder, splash. |
| `widgets/` | Reusable pieces: SOS hold button, circle icon and member rows, member sheet, circle picker, emergency contacts, map layers. |
| `services/` | Everything that is not UI: sensors and the model, Firestore reads and writes, the alarm, the background service, deep links, the data recorder. |
| `state/` | `AppSettings`, preferences kept on the phone (countdown length, sensitivity, location mode, emergency contacts, who sees my location, which circles get my alerts). |

## Fall detection on the phone

1. `sensors_plus` streams the accelerometer and gyroscope. Samples are put on a 50 Hz grid.
2. Each sample becomes two numbers: the magnitude of acceleration (g) and of rotation (rad/s). Magnitudes do not depend on how the phone is turned.
3. A window of 128 samples (2.56 s) is checked every 0.5 s.
4. **Impact gate:** the model only runs if the window contains a peak above 1.6 g. Most of the day nothing comes close, so the model rarely runs and the battery is spared.
5. The TFLite model returns a fall probability. Above the threshold from `vigil_model_config.json` (chosen in the notebook), the fall countdown opens.
6. A 60 s cooldown follows each alert so one fall does not cause several.

Window size, step and threshold come from the config file, so a new model from the notebook drops in without code changes.

## Alert flow

```mermaid
sequenceDiagram
    participant P as Person's phone
    participant F as Firestore
    participant H as Helper's phone
    P->>P: Fall detected → countdown (alarm, vibration)
    P->>F: alerts/{id} {type: fall, status: active, lat, lng}
    F-->>H: listener fires → full-screen alarm + map
    H->>F: helpers.{uid} = {status: coming, distanceM}
    F-->>P: "Ali is on his way · 1.2 km"
    H->>F: helpers.{uid}.status = arrived
    P->>F: status: resolved, resolvedBy
    F-->>H: everyone sees "safe" (green)
```

* An alert goes to every circle the person chose in *Settings → Who gets my alerts* (or picked when pressing SOS), and is skipped for people they hid their alerts from.
* A phone only rings for alerts younger than 10 minutes. Older open alerts appear in the list but stay quiet, so a phone switched on after a long time does not suddenly ring.

## Data model

```
users/{uid}                        { name }
circles/{circleId}                 { name, ownerId, memberIds[], admins{uid: {remove, rename, invite, makeAdmin}},
                                     inviteCode, photo (small JPEG as text) }
invites/{code}                     { circleId, circleName, ownerName, createdBy, expiresAt }   48 h
circles/{id}/locations/{uid}       { lat, lng, speed, battery, sharing, hiddenFrom[], updatedAt }
circles/{id}/alerts/{alertId}      { uid, name, type: fall|sos, status: active|resolved, lat, lng,
                                     helpers{uid: {name, status: coming|arrived, distanceM}}, resolvedBy, hiddenFrom[], createdAt }
circles/{id}/trails/{uid_yyyyMMdd} { uid, points[] }   location history, one document per person per day
```

## Security rules, in words

* **Circles:** only members can read one. The creator can do anything; an admin only what their powers allow (e.g. an admin with *remove* cannot remove another admin or the creator). Anyone can leave, except the creator, who deletes the circle instead.
* **Joining:** a person may add only themselves, and only with an invite code that exists, belongs to that circle and has not expired.
* **Locations:** readable one person at a time (`list` is blocked), never by someone in that person's `hiddenFrom`. Each person writes only their own.
* **Alerts:** members can read; you can only create alerts as yourself. A helper may change only their own helper entry. Resolving is allowed for the sender, or for a member who writes their own name as the resolver.
* **Invites:** looked up by exact code, never listed.

## Free-plan decisions

| Need | Usual way | What Vigil does, and why |
|---|---|---|
| Circle photos | Cloud Storage | Storage needs a paid plan, so a small JPEG (320 px, under 200 KB as text) is kept in the circle document. |
| Alerts to a closed app | Cloud Functions + FCM | Functions need a paid plan; a background service keeps listeners alive instead (limitation noted in the README). |
| Maps | Google Maps SDK | OpenStreetMap tiles with flutter_map, no API key or billing. Directions open the phone's Apple or Google Maps app. |
| Invite links | Paid link service | Firebase Hosting serves the invite page and the app opens the code. |
