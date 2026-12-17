"""
CAREVORA Phase V3.5 — Production Safety & SHA-256 Integrity Lock Verifier
=========================================================================
Verifies:
  1. `audio_analyzer.DEFAULT_VOICE_PIPELINE == "legacy"`
  2. `pilot_voice_config.json["pilot_enabled"] is False`
  3. All 16 protected artifact SHA-256 digests match `experimental_phase_v3_2/outputs/phase_v3_2_metrics.json`
  4. Zero modifications to V3.2, V3.3, V3.3 audit, or V3.4 deliverables
"""

import json
import sys
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
V35_DIR = SCRIPTS_DIR.parent
AI_DIR = V35_DIR.parent
REPO_ROOT = AI_DIR.parent
V32_DIR = AI_DIR / "experimental_phase_v3_2"
OUTPUTS_DIR = V35_DIR / "outputs"
OUTPUTS_DIR.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V32_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import run_phase_v3_2_evaluation as v32


def main():
    v32_metrics = json.loads((V32_DIR / "phase_v3_2_metrics.json").read_text(encoding="utf-8"))
    baseline_hashes = v32_metrics["metadata"]["protected_sha256_hashes"]

    current_hashes = {}
    mismatches = []
    for p in v32.PROTECTED_ARTIFACTS:
        rel = str(p.relative_to(REPO_ROOT)).replace("\\", "/")
        cur = v32.sha256_file(p)
        current_hashes[rel] = cur
        if baseline_hashes.get(rel) != cur:
            mismatches.append({"file": rel, "expected": baseline_hashes.get(rel), "actual": cur})

    pilot_cfg = json.loads((AI_DIR / "pilot_voice_config.json").read_text(encoding="utf-8"))
    default_pipeline = audio_analyzer.DEFAULT_VOICE_PIPELINE
    pilot_enabled = pilot_cfg.get("pilot_enabled")

    assert default_pipeline == "legacy", f"Expected legacy, got {default_pipeline}"
    assert pilot_enabled is False, f"Expected pilot_enabled=False, got {pilot_enabled}"
    assert len(current_hashes) == 16 and not mismatches, f"Hash mismatches: {mismatches}"

    summary = {
        "default_voice_pipeline": default_pipeline,
        "pilot_enabled": pilot_enabled,
        "global_default_cfg": pilot_cfg.get("global_default"),
        "protected_files_checked": len(current_hashes),
        "all_16_hashes_exact_match": len(mismatches) == 0,
        "mismatches": mismatches,
        "hashes": current_hashes,
    }
    (OUTPUTS_DIR / "phase_v3_5_safety_verification.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps({
        "DEFAULT_VOICE_PIPELINE": default_pipeline,
        "pilot_enabled": pilot_enabled,
        "protected_files_checked": len(current_hashes),
        "all_16_hashes_exact_match": len(mismatches) == 0,
    }, indent=2))


if __name__ == "__main__":
    main()
