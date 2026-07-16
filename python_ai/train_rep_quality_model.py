"""Trains a rep-quality classifier from data/features_dataset.csv
(produced by extract_features.py from your labeled reps).

Trains one model per exercise_name found in the dataset, since feature
scales/meanings (e.g. tempo_ratio, engagement_ratio) differ by movement.
Saves each to models/rep_quality/<exercise_slug>.joblib.

Usage:
    python extract_features.py        # build the dataset from labels.csv
    python train_rep_quality_model.py # train + save models
"""
import os
import re

import joblib
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import train_test_split
from sklearn.metrics import classification_report

DATA_PATH = os.path.join(os.path.dirname(__file__), 'data', 'features_dataset.csv')
MODEL_DIR = os.path.join(os.path.dirname(__file__), 'models', 'rep_quality')

FEATURE_COLUMNS = [
    'concentric_ms',
    'eccentric_ms',
    'tempo_ratio',
    'max_anchor_deviation_deg',
    'engagement_ratio',
    'fast_eccentric',
    'excessive_sway',
    'low_engagement',
]


def slugify(name):
    return re.sub(r'[^a-z0-9]+', '_', name.lower()).strip('_')


def main():
    if not os.path.exists(DATA_PATH):
        print(f'{DATA_PATH} not found. Run extract_features.py first.')
        return

    df = pd.read_csv(DATA_PATH)
    for col in ('fast_eccentric', 'excessive_sway', 'low_engagement'):
        df[col] = df[col].astype(bool).astype(int)

    os.makedirs(MODEL_DIR, exist_ok=True)

    for exercise_name, group in df.groupby('exercise_name'):
        if group['severity'].nunique() < 2:
            print(f'Skipping {exercise_name}: needs at least 2 distinct severity labels, got {group["severity"].unique().tolist()}')
            continue

        x = group[FEATURE_COLUMNS]
        y = group['severity']

        x_train, x_test, y_train, y_test = train_test_split(
            x, y, test_size=0.2, random_state=42, stratify=y if y.value_counts().min() > 1 else None,
        )

        model = RandomForestClassifier(n_estimators=200, random_state=42, class_weight='balanced')
        model.fit(x_train, y_train)

        print(f'\n=== {exercise_name} ({len(group)} labeled reps) ===')
        if len(x_test) > 0:
            print(classification_report(y_test, model.predict(x_test)))

        out_path = os.path.join(MODEL_DIR, f'{slugify(exercise_name)}.joblib')
        joblib.dump({'model': model, 'feature_columns': FEATURE_COLUMNS}, out_path)
        print(f'Saved {out_path}')


if __name__ == '__main__':
    main()
