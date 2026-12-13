# CAREVORA – Deployed 149-Feature RALPA Model Reliability Report

**Component:** `carevora-ai-service/ralpa_engine.py`  
**Deployed Artifacts Inspected:**
- `carevora-ai-service/models/carevora_high_risk_model.joblib`
- `carevora-ai-service/models/carevora_trajectory_model.joblib`

---

## 1. Direct Artifact & Compatibility Inspection (Verified via Python)

| Check | High-Risk Artifact (`carevora_high_risk_model.joblib`) | Trajectory Artifact (`carevora_trajectory_model.joblib`) |
|---|---|---|
| **Top-Level Keys** | `['models', 'features', 'threshold']` | `['models', 'features', 'classes']` |
| **Ensemble Members** | 4 models: `lgb` (`LGBMClassifier`), `lgb2` (`LGBMClassifier`), `lr` (`Pipeline`), `hgb` (`HistGradientBoostingClassifier`) | 3 models: `LGBMClassifier`, `LGBMClassifier`, `Pipeline` |
| **Decision Threshold / Classes** | `threshold = 0.31` | `classes = ['deteriorating', 'improving', 'stable']` |
| **Feature Count** | `149` | `149` |
| **Exact Column Order Match vs. `RALPAEngine._build_feature_row`** | **`True`** (all 149 columns match in exact order) | **`True`** (all 149 columns match in exact order) |
| **Training vs. Runtime `scikit-learn` Version** | Pickled in `1.6.1`, runtime is `1.9.1` (`lightgbm 4.7.0`) | Pickled in `1.6.1`, runtime is `1.9.1` (`lightgbm 4.7.0`) |
| **Direct `joblib.load()` without Shim** | **FAILS** (`ModuleNotFoundError: No module named '_loss'`) | Emits `InconsistentVersionWarning` |
| **Load via `RALPAEngine()` (with `_loss` shim)** | **SUCCEEDS** (with `InconsistentVersionWarning`) | **SUCCEEDS** (with `InconsistentVersionWarning`) |

---

## 2. Root-Cause Investigation of Cross-Distribution Performance

In Phase 3, evaluating the actual deployed 149-feature ensembles on the held-out synthetic test split (without refitting) produced:
- **Binary High-Risk:** Accuracy `81.0%`, Precision `69.4%`, Recall `57.6%`, F1 `63.0%`, ROC-AUC **`0.8687`**
- **3-Class Trajectory:** Accuracy `51.0%`, Macro F1 **`37.8%`**, OVR ROC-AUC **`0.6408`**
- **Continuous Next-Visit Risk (causal linear extrapolation):** MAE `3.211`, RMSE `4.137`

### Identified Technical Root Causes
1. **Training vs. Target Distribution Shift:** The deployed Colab v2 artifacts were trained on an external synthetic generator (`carevora_training_colab_v2.ipynb`) whose trajectory labeling boundaries, drift magnitudes, and class priors differ from the Phase 3 cohort. Binary risk ordering generalized reasonably well (`ROC-AUC = 0.8687`), whereas the 3-class trajectory decision boundaries shifted severely (especially `improving` recall: `2 / 28` in the Phase 3 confusion matrix `[[23, 24, 23], [12, 2, 14], [23, 7, 82]]`).
2. **Threshold Miscalibration Under Shift:** The fixed `0.31` high-risk threshold tuned on Colab v2 is not recalibrated for shifted base rates, depressing binary recall (`57.6%`) relative to its underlying ranking ability (`ROC-AUC = 0.8687`).
3. **149-Feature Sparsity Sensitivity in Live Production:** When real assessments lack historical granular vocal/facial/behavioral columns (see `REAL_WORLD_DATA_READINESS.md`), `RALPAEngine._build_feature_row` supplies `NaN` for missing lags/deviations (per Phase 1 non-fabrication rules), relying on LightGBM's missing-value routing and the LR pipeline's `SimpleImputer(strategy="median")` learned on synthetic training medians.
4. **Serialization Fragility (`sklearn 1.6.1` vs `1.9.1`):** Relying on an internal `sys.modules["_loss"]` monkey-patch is brittle across future scikit-learn upgrades.

---

## 3. Mitigations Already Active (Phase 2) & Reproducible Retraining Pipeline (Phase 4)

- **Active Runtime Safeguard (Phase 2):** `ralpa_engine.py` explicitly harmonizes ML trajectory outputs with empirical longitudinal slope/deviation (`trajectory_harmonization`), preserves the raw ML prediction for transparency, flags conflicts (`CONFLICT_EMPIRICAL_PRIORITY`), reduces confidence by `0.15`, and never fabricates slopes.
- **New Reproducible Retraining & Recalibration Pipeline (Phase 4):** Created `carevora-ai-service/retrain_ralpa_pipeline.py`, which provides:
  - Resident-level 60/20/20 zero-overlap split enforcement.
  - Strictly causal feature construction.
  - Validation-only Platt/sigmoid probability calibration (`CalibratedClassifierCV(FrozenEstimator(est), method="sigmoid")`) with Brier score diagnostics.
  - Validation-only F1-optimal threshold tuning (`select_optimal_threshold_on_validation`) — never touching held-out test data.
  - Runtime version manifest (`scikit_learn`, `lightgbm`, `numpy`, `pandas`) saved alongside candidate artifacts without overwriting production `.joblib` models.

*Note:* No clinical improvement is claimed from this pipeline until it is trained and evaluated on ethically approved real elderly-care longitudinal data.
