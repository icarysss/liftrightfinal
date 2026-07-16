"""
liftright_build_master.py
==================================================================
Concatenate every *_reps.csv in the sessions/ folder into one labeled master
table for ML training / analysis.

    python liftright_build_master.py                 # reads ./sessions
    python liftright_build_master.py --dir sessions --out master_labeled.csv

IDENTITY: the typed 'participant' field is UNRELIABLE and must not be used for
grouping (e.g. LOSO). When merging recordings from two laptops into one folder,
a leading 'l' gets prepended to the filename to avoid overwriting the other
laptop's same-named file -- but that only fixes the FILENAME, not the
'participant' column already baked into each _reps.csv, so the two silently
drift apart (a typo like '1p16' or a blank like 'anon' makes it worse). If you
group by the raw 'participant' column, the same person can land in two
different LOSO folds, which is undetectable leakage.

Instead this script derives canonical identity from the FILENAME every time:
    lp10_bicep_good_1_reps.csv  -> person=p10, limb=left
     p10_bicep_good_1_reps.csv  -> person=p10, limb=right
This is self-healing: as long as you keep using a leading 'l' to distinguish
the second laptop's files (do this consistently -- it's what makes merging
work), rebuilding the master will always recover the correct person/limb, even
if the participant field typed at record time was wrong.

Adds: person, limb (from filename), participant_raw (original typed value,
kept for audit), label_binary (good vs anything else). Prints coverage per
exercise x form x person so gaps are visible before training.
"""
import argparse
import re
from pathlib import Path
import pandas as pd


def _canon_identity(source_file: str):
    """Derive (person, limb) from a session filename's prefix.
    'l' prefix = second/left-side laptop -> limb='left'; else 'right'.
    Falls back to the raw prefix + limb='unknown' if it doesn't match p<N>."""
    prefix = str(source_file).split("_")[0]
    m = re.match(r"^(l?)(p\d+)$", prefix, re.IGNORECASE)
    if not m:
        return prefix, "unknown"
    is_left = m.group(1).lower() == "l"
    return m.group(2).lower(), ("left" if is_left else "right")


def build(folder="sessions", out="master_labeled.csv"):
    files = sorted(Path(folder).glob("*_reps.csv"))
    if not files:
        print(f"No *_reps.csv found in {folder}/.")
        return
    frames = []
    for f in files:
        d = pd.read_csv(f)
        d["source_file"] = f.name
        frames.append(d)
    master = pd.concat(frames, ignore_index=True)

    if "participant" in master.columns:
        master["participant_raw"] = master["participant"]
    identity = master["source_file"].apply(_canon_identity)
    master["person"] = [i[0] for i in identity]
    master["limb"] = [i[1] for i in identity]
    master["participant"] = master["person"]   # keep old column name usable too

    if "form_label" in master.columns:
        master["label_binary"] = master["form_label"].apply(
            lambda s: "good" if str(s).lower() == "good" else "bad")
    master.to_csv(out, index=False)
    print(f"Wrote {out}: {len(master)} reps from {len(files)} sessions, "
          f"{master['person'].nunique()} unique person(s).\n")

    unknown = master[master.limb == "unknown"]
    if len(unknown):
        print(f"!! {len(unknown)} rep(s) have an unrecognized filename prefix "
              f"(not p<N> or lp<N>) -- person/limb could not be determined:")
        print("   " + ", ".join(sorted(unknown.source_file.unique())))
        print()

    if {"exercise", "form_label", "person"}.issubset(master.columns):
        print("Coverage (reps per exercise x form x person):")
        cov = master.groupby(["exercise", "form_label", "person"]).size().unstack(fill_value=0)
        print(cov.to_string())
        print("\nParticipants per exercise:")
        print(master.groupby("exercise")["person"].nunique().to_string())
        print("\nLimb balance per person:")
        print(pd.crosstab(master.person, master.limb).to_string())
    return master


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default="sessions")
    ap.add_argument("--out", default="master_labeled.csv")
    args = ap.parse_args()
    build(args.dir, args.out)


if __name__ == "__main__":
    main()
