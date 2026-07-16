"""Builds a flat feature table from raw session JSON files + your label CSV.

Usage:
    python extract_features.py

Reads every *.json file in data/raw_sessions/, pulls each rep's
rep_form_summaries block (the same features _resolve_live_coaching in app.py
consumes), joins them against data/labels.csv on
(session_id, set_id, exercise_name, rep_name), and writes
data/features_dataset.csv for train_rep_quality_model.py to consume.

Reps with no matching label row are skipped, so you can label incrementally.
"""
import csv
import glob
import json
import os

DATA_DIR = os.path.join(os.path.dirname(__file__), 'data')
RAW_SESSIONS_DIR = os.path.join(DATA_DIR, 'raw_sessions')
LABELS_PATH = os.path.join(DATA_DIR, 'labels.csv')
OUTPUT_PATH = os.path.join(DATA_DIR, 'features_dataset.csv')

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


def load_labels():
    labels = {}
    if not os.path.exists(LABELS_PATH):
        return labels
    with open(LABELS_PATH, newline='', encoding='utf-8') as f:
        for row in csv.DictReader(f):
            key = (row['session_id'], row['set_id'], row['exercise_name'], row['rep_name'])
            labels[key] = {'severity': row['severity'], 'condition': row.get('condition', '')}
    return labels


def extract_rows():
    labels = load_labels()
    rows = []
    for path in glob.glob(os.path.join(RAW_SESSIONS_DIR, '*.json')):
        with open(path, encoding='utf-8') as f:
            session = json.load(f)

        session_id = str(session.get('session_id'))
        set_id = str(session.get('set_id'))
        exercise_name = session.get('exercise_name')
        summaries = session.get('rep_form_summaries', {})

        for rep_name, summary in summaries.items():
            key = (session_id, set_id, exercise_name, rep_name)
            label = labels.get(key)
            if label is None:
                continue

            row = {col: summary.get(col) for col in FEATURE_COLUMNS}
            row['session_id'] = session_id
            row['set_id'] = set_id
            row['exercise_name'] = exercise_name
            row['rep_name'] = rep_name
            row['severity'] = label['severity']
            row['condition'] = label['condition']
            rows.append(row)

    return rows


def main():
    rows = extract_rows()
    if not rows:
        print('No labeled reps found. Fill in data/labels.csv (see labels_template.csv) and rerun.')
        return

    fieldnames = ['session_id', 'set_id', 'exercise_name', 'rep_name'] + FEATURE_COLUMNS + ['severity', 'condition']
    with open(OUTPUT_PATH, 'w', newline='', encoding='utf-8') as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    print(f'Wrote {len(rows)} labeled reps to {OUTPUT_PATH}')


if __name__ == '__main__':
    main()
