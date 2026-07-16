# LiftRight App - Runtime Issues & Fixes

## Current Issues

### 1. ❌ AI Recommendation Error
**Error**: `ClientException with SocketException: Connection refused (OS Error: Connection refused, errno = 111)`  
**Location**: `localhost:8000/health`  
**Cause**: Python AI backend is not running

### 2. ❌ Workout Save Error
**Error**: "Unable to save workout at the moment"  
**Cause**: Database connectivity or SyncManager issue

---

## 🔧 Fix #1: Start Python AI Backend

The Flutter app is trying to connect to a Python backend that provides AI workout recommendations, but it's not running.

### Step 1: Open Terminal/PowerShell

Navigate to the Python AI directory:
```bash
cd python_ai
```

### Step 2: Create Virtual Environment (First Time Only)

```bash
python -m venv venv
```

### Step 3: Activate Virtual Environment

**Windows (PowerShell):**
```bash
venv\Scripts\Activate.ps1
```

**Windows (Command Prompt):**
```bash
venv\Scripts\activate.bat
```

**macOS/Linux:**
```bash
source venv/bin/activate
```

### Step 4: Install Dependencies

```bash
pip install -r requirements.txt
```

This will install:
- `flask>=2.2.0` - Web server
- `numpy>=1.24.0` - Data processing
- `tensorflow>=2.12.0` - AI models

**⏳ First installation may take 5-10 minutes**

### Step 5: Start the Backend

```bash
python app.py
```

**Expected output:**
```
WARNING:tensorflow:...
* Running on http://127.0.0.1:5000
```

✅ **The backend is now running on port 5000**

### Step 6: Verify Backend is Working

In another terminal, test the health endpoint:

**Windows PowerShell:**
```bash
Invoke-WebRequest -Uri http://localhost:5000/health
```

**macOS/Linux/Git Bash:**
```bash
curl http://localhost:5000/health
```

**Expected response:**
```json
{
  "status": "ok",
  "version": "1.0"
}
```

---

## 🔧 Fix #2: Resolve Workout Save Error

The "Unable to save workout" error is caused by the SyncManager. This can happen if:

1. **Database not initialized** - SQLite database file is missing or corrupted
2. **No internet connection** - Firebase sync failing (but SQLite should still work)
3. **User not properly authenticated** - Session issue

### Solution A: Clear App Data and Reinstall

1. **Stop Flutter app**
   - Press `Ctrl+C` in Flutter terminal

2. **Clear app data:**
   ```bash
   flutter clean
   ```

3. **Reinstall app:**
   ```bash
   flutter pub get
   flutter run
   ```

### Solution B: Check Database Initialization

The app initializes the database in `main.dart` at startup:

```dart
final dbManager = DatabaseManager();
await dbManager.initialize();
```

This creates SQLite database at:
- **Android**: `/data/data/com.liftright.app/databases/liftright.db`
- **iOS**: `/Library/Caches/liftright.db`

If the database file is corrupted, delete it and restart the app.

### Solution C: Ensure User is Logged In

The `saveWorkoutSession` requires:
```dart
if (_currentUser == null) return false;  // Check in auth_service.dart:341
```

Make sure you're logged in and the user is properly authenticated.

---

## ✅ Expected Behavior After Fixes

### With Backend Running (Optimal)
- ✅ AI Recommendation shows: "AI Backend Online" (green)
- ✅ Personalized workout tips appear
- ✅ "Retry AI connection" button works
- ✅ Workout save succeeds

### Without Backend (Fallback)
- ⚠️ AI Recommendation shows: "Using Local AI" (orange)
- ✅ Local AI rules still generate tips
- ✅ Workout save still succeeds (uses SQLite)
- ✅ App is fully functional

---

## 📋 Startup Checklist

- [ ] Python backend running on `http://127.0.0.1:5000`
- [ ] Backend health check returns `{"status": "ok"}`
- [ ] Flutter app can see "AI Backend Online" (green indicator)
- [ ] User is logged in
- [ ] Can successfully save a workout
- [ ] Workout appears in history

---

## 🛠️ Troubleshooting

### "Port 5000 already in use"
```bash
# Find process using port 5000
netstat -ano | findstr :5000  # Windows
lsof -i :5000                  # macOS/Linux

# Kill the process (Windows)
taskkill /PID <PID> /F
```

### "Module not found: tensorflow"
```bash
# Reinstall dependencies
pip install --upgrade pip
pip install tensorflow numpy flask
```

### "Cannot locate backend"
The app tries these ports in order: **5000, 8080, 8000**  
Make sure backend is running on one of these ports

### Database lock error
```bash
flutter clean
flutter pub get
flutter run
```

---

## 📱 Port Configuration

The app checks for backend on these addresses:

**Windows/macOS/Linux:**
- `127.0.0.1:5000`
- `127.0.0.1:8080`
- `127.0.0.1:8000`
- `localhost:5000`
- `localhost:8080`
- `localhost:8000`

**Android Emulator:**
- `10.0.2.2:5000` (special address for Android emulator)
- `10.0.2.2:8080`
- `10.0.2.2:8000`

---

## 🚀 Next Steps

1. **Start Python backend** using the steps above
2. **Restart Flutter app** - it will auto-detect the backend
3. **Watch for "AI Backend Online" indicator** to turn green
4. **Try saving a workout** - should now succeed
5. **Check AI Recommendation** - should show personalized tips

---

## 📞 If Issues Persist

1. Check terminal output for error messages
2. Verify backend is running: `curl http://localhost:5000/health`
3. Check Flutter app logs: Look for `[AI]`, `[Database]`, or `[Sync]` messages
4. Ensure you're logged in: User profile should show in app
5. Check network connectivity: Backend needs to be reachable

---

**Status**: Once you complete these steps, both errors should be resolved! ✅

