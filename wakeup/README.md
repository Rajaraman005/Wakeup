# Wake Up — Smart Travel Alarm

> Never miss your stop again. Wake Up tracks your journey and wakes you before you arrive.

## 🚀 Quick Start

### Prerequisites

- Flutter SDK 3.2+ ([install](https://docs.flutter.dev/get-started/install))
- Google Cloud account with API keys enabled
- Android Studio / Xcode

### 1. Clone & Install

```bash
cd "c:\Users\Sugan001\Desktop\Wake up\wakeup"
flutter pub get
```

### 2. Google API Setup

1. Go to [Google Cloud Console](https://console.cloud.google.com/)
2. Create a project (or select existing)
3. Enable these APIs:
   - **Maps SDK for Android**
   - **Maps SDK for iOS**
   - **Places API**
   - **Directions API**
4. Create an API key and restrict it to your app's package name

### 3. Configure API Key

**Option A: Build-time define (Recommended)**

```bash
flutter run --dart-define=MAPS_API_KEY=YOUR_API_KEY_HERE
```

**Option B: Android Manifest**
Edit `android/app/src/main/AndroidManifest.xml` and add inside `<application>`:

```xml
<meta-data
    android:name="com.google.android.geo.API_KEY"
    android:value="YOUR_API_KEY_HERE"/>
```

**Option C: iOS AppDelegate**
Edit `ios/Runner/AppDelegate.swift`:

```swift
GMSServices.provideAPIKey("YOUR_API_KEY_HERE")
```

### 4. Add Alarm Sound

Place your alarm sound file at:

```
assets/sounds/alarm.mp3
```

### 5. Run

```bash
flutter run --dart-define=MAPS_API_KEY=YOUR_KEY
```

---

## 🏗️ Architecture

```
lib/
├── main.dart              # Entry point
├── config/
│   └── api_config.dart    # Secure API key management
├── core/
│   ├── result.dart        # Sealed Result<T> type
│   ├── app_error.dart     # Typed error system
│   ├── retry.dart         # Exponential backoff
│   ├── app_logger.dart    # Structured logging
│   └── analytics_service.dart  # Firebase Analytics
├── models/
│   ├── journey.dart       # Journey state model
│   └── place.dart         # Place search models
├── services/
│   ├── location_service.dart   # GPS + Kalman filter
│   ├── route_service.dart      # Directions API + cache
│   ├── alarm_service.dart      # Sound + vibration + notification
│   └── background_service.dart # Foreground Service
├── providers/
│   ├── journey_provider.dart   # Central orchestrator
│   └── places_provider.dart    # Places autocomplete
├── screens/
│   ├── home_screen.dart        # Destination + buffer
│   ├── tracking_screen.dart    # Live map + ETA
│   └── alarm_screen.dart       # WAKE UP alert
├── widgets/
│   ├── glassmorphism_card.dart
│   ├── gradient_button.dart
│   ├── buffer_time_chip.dart
│   ├── eta_display.dart
│   ├── place_search_field.dart
│   ├── status_bar.dart
│   └── error_states.dart
└── theme/
    └── app_theme.dart     # Dark theme + glassmorphism
```

## 🔥 Key Features

| Feature              | Implementation                                       |
| -------------------- | ---------------------------------------------------- |
| Background tracking  | Android Foreground Service + iOS Background Location |
| Adaptive GPS polling | 5s–60s based on speed + activity                     |
| GPS smoothing        | Kalman filter reduces drift                          |
| Traffic-aware ETA    | Google Directions API `duration_in_traffic`          |
| Route deviation      | Auto-recalculate when >500m off route                |
| Offline fallback     | Cached route + speed-based ETA estimate              |
| Reliable alarm       | Sound + Vibration + Critical Notification            |
| App-kill recovery    | Persisted journey state + service restart            |
| Error handling       | Sealed Result type + exponential backoff             |
| Analytics            | Firebase Analytics + Crashlytics ready               |

## 📱 Permissions

### Android (`AndroidManifest.xml`)

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
<uses-permission android:name="android.permission.ACCESS_BACKGROUND_LOCATION"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION"/>
<uses-permission android:name="android.permission.VIBRATE"/>
<uses-permission android:name="android.permission.WAKE_LOCK"/>
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
```

### iOS (`Info.plist`)

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Wake Up needs your location to track your journey.</string>
<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
<string>Wake Up needs background location to alert you before arrival.</string>
<key>UIBackgroundModes</key>
<array>
    <string>location</string>
    <string>fetch</string>
</array>
```
