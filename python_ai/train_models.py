import os
import numpy as np
import tensorflow as tf
from app import (
    GOAL_MAPPING,
    MODEL_DIR,
    RECOMMENDATION_MODEL_PATH,
    POSE_MODEL_PATH,
    build_pose_model,
    build_recommendation_model,
    create_pose_dataset,
    create_recommendation_dataset,
    ensure_model_dir,
)


def train_and_save_models():
    ensure_model_dir()

    rec_model = build_recommendation_model()
    x_train, y_train = create_recommendation_dataset()
    rec_model.fit(x_train, y_train, epochs=20, batch_size=32, verbose=1)
    rec_model.save(RECOMMENDATION_MODEL_PATH)
    print(f'Recommendation model saved at {RECOMMENDATION_MODEL_PATH}')

    pose_model = build_pose_model()
    x_train, y_train = create_pose_dataset()
    pose_model.fit(x_train, y_train, epochs=20, batch_size=32, verbose=1)
    pose_model.save(POSE_MODEL_PATH)
    print(f'Pose model saved at {POSE_MODEL_PATH}')


if __name__ == '__main__':
    train_and_save_models()
