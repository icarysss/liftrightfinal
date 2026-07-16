# LIFTRIGHT Python AI Backend

This backend provides TensorFlow-powered workout recommendations and pose feedback for the LIFTRIGHT app.

## Setup

1. Create a virtual environment:
   ```bash
   python -m venv venv
   ```
2. Activate the environment:
   - Windows: `venv\\Scripts\\activate`
   - macOS / Linux: `source venv/bin/activate`
3. Install dependencies:
   ```bash
   pip install -r requirements.txt
   ```

## Run the backend

```bash
python app.py
```

The service will start on port `5000`.

## Endpoints

- `POST /recommendation`
  - Inputs: `age`, `sex`, `height`, `weight`, `activity_level`, `fitness_level`, `goal`, `current_progress`.
  - Returns: `recommendation`, `confidence`, `strategy`.

- `POST /pose-analysis`
  - Inputs: `exercise`, `knee_angle`, `hip_angle`, `shoulder_angle`, `torso_angle`, `symmetry`.
  - Returns: `feedback`, `confidence`, `assessment`.

## Notes

The backend trains lightweight synthetic models automatically if no saved model exists, so you can start using it with the Flutter app immediately.
