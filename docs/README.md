# LIFTRIGHT - Fitness Tracking App

A comprehensive fitness tracking app built with Flutter, featuring AI-powered workout recommendations and pose analysis.

## Features

- User authentication and profile management
- Exercise selection and tracking
- Bluetooth device connectivity
- AI-powered workout recommendations
- Pose analysis for form correction
- Workout history and progress tracking
- Cross-platform support (Android, iOS, Web, Desktop)

## Setup

### Prerequisites

- Flutter SDK (3.11.5 or higher)
- Python 3.8+ (for AI backend)
- Firebase account (for cloud features)

### Flutter App Setup

1. Clone the repository
2. Run `flutter pub get` to install dependencies
3. Configure Firebase (see FIREBASE_DEPLOY_SETUP.md)
4. Run the app: `flutter run`

### AI Backend Setup

The app includes an optional Python/TensorFlow backend for advanced AI features.

1. Navigate to the `python_ai` directory
2. Create a virtual environment: `python -m venv venv`
3. Activate it:
   - Windows: `venv\Scripts\activate`
   - macOS/Linux: `source venv/bin/activate`
4. Install dependencies: `pip install -r requirements.txt`
5. Run the backend: `python app.py`

The backend will start on `http://127.0.0.1:5000`.

### Platform-Specific Notes

- **Web**: Backend runs on localhost
- **Android Emulator**: Backend accessed via `http://10.0.2.2:5000`
- **iOS Simulator/Physical Devices**: Run backend on your machine and connect via network IP
- **Desktop**: Backend runs on localhost

If the backend is not running, the app will use local AI fallbacks.

## Building

- Debug build: `flutter build apk` (Android) or `flutter build ios` (iOS)
- Web build: `flutter build web`
- Desktop builds: `flutter build windows`, `flutter build linux`, `flutter build macos`

## Contributing

See ENHANCEMENTS.md for planned features and improvements.
