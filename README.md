# Sorta

Sorta is a Flutter and Material 3 prototype for community plastic sorting and recycling pickup coordination.

## Run the app

Install Flutter and Android Studio (or Xcode on macOS), then run these commands from this folder:

```sh
flutter create --platforms=android,ios .
flutter pub get
flutter run
flutter build apk --debug
```

The debug APK is written to `build/app/outputs/flutter-apk/app-debug.apk`.

The camera package currently supports Android SDK 24+ and iOS 13+. If your generated platform project does not already declare them, add `android.permission.CAMERA` to `android/app/src/main/AndroidManifest.xml`, and add `NSCameraUsageDescription` and `NSMicrophoneUsageDescription` entries to `ios/Runner/Info.plist` (audio capture is disabled in Sorta). The camera plugin also requires camera lifecycle handling; the scanner releases the camera when the app backgrounds and reopens it when the app resumes.

The workspace initially contains the Flutter app source and package manifest; `flutter create` generates the native Android/iOS runner projects.

## What works in this prototype

- Create a member or recycling agency account, or sign in with any non-empty email and password.
- Members can scan one plastic item using an experimental, free hosted classifier and review its top class before confirming.
- The dashboard tracks scans, token balance, PET/HDPE item totals, and recent scan history.
- Members can list plastic quantities and a pickup area for local recyclers.
- Recycling agencies can search and filter available listings, mark a listing verified, and open a conversation.
- Members can browse sample agency profiles; both sides have a simple messaging interface.

Authentication, listings, messages, and tokens currently live in app memory. The demo accounts and listings reset when the app restarts; there is no deployed backend or real identity verification yet. Agency profiles and listing data are sample content. Scan photos are sent to a third-party hosted model; do not upload private or sensitive images. Its predictions are experimental and should not be used for recycling or safety decisions.

## Flutter MVVM structure

- `lib/models/` contains account, scan, pickup listing, detection, and chat data types.
- `lib/view_models/` owns app session and token state, authentication choices, listing filters, chat actions, and camera capture/classification flow. View models use `ChangeNotifier`; app, chat, and scan views observe them with `AnimatedBuilder`, while small form/filter selections trigger local view rebuilds.
- `lib/views/` contains the Material screens and widgets.
- `lib/services/` provides the plastic classifier interface, an explicit unconfigured implementation, and the experimental Hugging Face Space adapter.
- `lib/core/` contains the Material 3 theme; `lib/main.dart` wires the app and view models together.

## Plastic-recognition model

### Model selection

The app calls the public [Plastic Type Classification Space](https://huggingface.co/spaces/kalkidanalayu/plastic_classification), which declares an MIT license and currently advertises HDPE, PET, PP, and `LDPA`. That `LDPA` label is unclear, the model has no `other` class, and the Space has no published accuracy results. In an initial smoke test, a public PET-bottle image was labeled PP at 42.49% and rejected by the 60% top-score cutoff. This cutoff is not a validated accuracy threshold; the model has not passed real-world validation. Its free host may sleep or be unavailable. The app uploads each captured image to the Space; there is no local model and no API key in the app. Treat all output as experimental.

The closest ready-made PET/HDPE object detector we reviewed is [YOLOv11n PET vs HDPE](https://huggingface.co/AhmedKhaled391/yoloV11-plastic-classification), but it is licensed AGPL-3.0 and is not included. Other resin classifiers reviewed did not declare a model license, so they are not safe to redistribute in the app.

Use a compact, quantized **object detector** when one frame can contain multiple items and the app needs counts. A base model pretrained on generic objects is not a plastic sorter; it must be fine-tuned and evaluated on representative, locally sourced plastic data. Define supported classes explicitly (for example `PET_bottle`, `HDPE_container`, and `PP_cup`), label bounding boxes, and split data by source or physical item to prevent near-duplicate leakage. **HDPE** is the standard abbreviation for high-density polyethylene. Include an `unknown`/retry outcome for unsupported or low-confidence results.

Before production, replace the hosted experiment with a licensed, evaluated model or a controlled backend. For on-device inference, place a compatible model and labels under `assets/models/`, declare them in `pubspec.yaml`, and implement `PlasticClassifier` in `lib/services/`. Validate supported classes and confidence thresholds on representative local data before using results for recycling decisions.

## Production services to add

Replace the in-memory state in `SortaApp` with a backend before public release. A typical Flutter setup is Firebase Authentication for member/agency accounts, Firestore for verified agency profiles, pickup listings and conversations, Cloud Storage for optional scan images, and Firebase Cloud Messaging for new messages and pickup updates. Restrict agency-only verification actions with backend security rules and keep token awards server-validated so a modified client cannot mint tokens. Ask for location only when a member chooses to share a pickup area, and store the least precise location that still supports a collection.

