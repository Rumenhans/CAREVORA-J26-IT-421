"""
CAREVORA Phase V5 — Isolation Manifest, SHA-256 Integrity & Readiness Audit Script
===================================================================================
Strictly isolated inside `carevora-ai-service/experimental_phase_v5/scripts/`.
Performs read-only audits of:
  1. Git working tree & uncommitted/untracked entries
  2. Production configuration defaults (`DEFAULT_VOICE_PIPELINE`, `pilot_enabled`)
  3. SHA-256 digests of 16 protected production files, 13 frozen V3.9 files,
     key V4.0 artifacts, and key V4.1 artifacts
  4. Compute hardware (CPU, RAM, GPU/CUDA, free disk), Python dependencies,
     local Hugging Face cache, dataset eligibility, and institutional ethics gates

Usage:
  python run_v5_isolation_and_readiness_audit.py pre
  python run_v5_isolation_and_readiness_audit.py post
"""

from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import platform
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List

import psutil

SCRIPTS_DIR = Path(__file__).resolve().parent
V5_DIR = SCRIPTS_DIR.parent
AI_DIR = V5_DIR.parent
REPO_ROOT = AI_DIR.parent

MANIFESTS_DIR = V5_DIR / "manifests"
OUTPUTS_DIR = V5_DIR / "outputs"
MANIFESTS_DIR.mkdir(parents=True, exist_ok=True)
OUTPUTS_DIR.mkdir(parents=True, exist_ok=True)

V35_SAFETY_JSON = AI_DIR / "experimental_phase_v3_5" / "outputs" / "phase_v3_5_safety_verification.json"
V40_FREEZE_JSON = AI_DIR / "experimental_phase_v4_0" / "outputs" / "phase_v4_0_v3_9_freeze_manifest.json"
V41_SAFETY_POST = AI_DIR / "experimental_phase_v4_1" / "outputs" / "phase_v4_1_safety_manifest_post.json"
V41_MANIFEST_JSON = AI_DIR / "experimental_phase_v4_1" / "manifests" / "phase_v4_1_dataset_eligibility_manifest.json"


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _inspect_git_state() -> Dict[str, Any]:
    try:
        branch = subprocess.check_output(
            ["git", "branch", "--show-current"], cwd=str(REPO_ROOT), text=True
        ).strip()
        status_lines = [
            ln for ln in subprocess.check_output(
                ["git", "status", "--short"], cwd=str(REPO_ROOT), text=True
            ).splitlines()
            if ln.strip()
        ]
        modified_tracked = [ln for ln in status_lines if not ln.startswith("??")]
        untracked = [ln[3:] for ln in status_lines if ln.startswith("??")]
        return {
            "branch": branch,
            "modified_tracked_files": modified_tracked,
            "untracked_entries": untracked,
            "clean_tracked_production_tree": len(modified_tracked) == 0,
        }
    except Exception as exc:
        return {"error": str(exc), "clean_tracked_production_tree": False}


def _inspect_production_defaults() -> Dict[str, Any]:
    aa_text = (AI_DIR / "audio_analyzer.py").read_text(encoding="utf-8", errors="ignore")
    default_pipeline = "legacy" if 'DEFAULT_VOICE_PIPELINE = "legacy"' in aa_text else "NON_LEGACY"
    cfg = json.loads((AI_DIR / "pilot_voice_config.json").read_text(encoding="utf-8"))
    pilot_enabled = bool(cfg.get("pilot_enabled", True))
    global_default = str(cfg.get("global_default", "UNKNOWN"))
    return {
        "DEFAULT_VOICE_PIPELINE": default_pipeline,
        "pilot_voice_config_global_default": global_default,
        "pilot_enabled": pilot_enabled,
        "defaults_safe": (default_pipeline == "legacy" and global_default == "legacy" and pilot_enabled is False),
    }


def _collect_dir_file_hashes(base_dir: Path, patterns: List[str]) -> List[Dict[str, str]]:
    files: List[Path] = []
    for pat in patterns:
        files.extend(sorted(base_dir.glob(pat)))
    seen = set()
    rows = []
    for fp in sorted(files):
        if fp.is_file() and fp not in seen:
            seen.add(fp)
            rows.append({
                "relative_path": str(fp.relative_to(AI_DIR)).replace("\\", "/"),
                "sha256": _sha256_file(fp),
                "size_bytes": fp.stat().st_size,
            })
    return rows


def _verify_protected_and_frozen(stage: str) -> Dict[str, Any]:
    v35_ref = json.loads(V35_SAFETY_JSON.read_text(encoding="utf-8"))
    v40_ref = json.loads(V40_FREEZE_JSON.read_text(encoding="utf-8"))

    # 1. 16 protected production files
    prot_checks = []
    for rel_str, expected_hex in v35_ref["hashes"].items():
        fp = REPO_ROOT / rel_str
        actual = _sha256_file(fp) if fp.is_file() else "MISSING"
        prot_checks.append({
            "file": rel_str,
            "expected_sha256": expected_hex.lower(),
            "actual_sha256": actual,
            "match": actual == expected_hex.lower(),
        })

    # 2. 13 frozen V3.9 files
    v39_checks = []
    for item in v40_ref["artifacts"]:
        rel_str = item["relative_path"]
        expected_hex = item["sha256"].lower()
        fp = AI_DIR / rel_str
        actual = _sha256_file(fp) if fp.is_file() else "MISSING"
        v39_checks.append({
            "relative_path": rel_str,
            "expected_sha256": expected_hex,
            "actual_sha256": actual,
            "match": actual == expected_hex,
        })

    # 3. Completed V4.0 and V4.1 artifact hashes (snapshotted in pre, verified exact in post)
    v40_files = _collect_dir_file_hashes(
        AI_DIR / "experimental_phase_v4_0",
        ["*.md", "outputs/*.json", "scripts/*.py"],
    )
    v41_files = _collect_dir_file_hashes(
        AI_DIR / "experimental_phase_v4_1",
        ["*.md", "config/*.json", "manifests/*.json", "outputs/*.json", "engine/*.py", "scripts/*.py", "tests/*.py", "artifacts/*.joblib"],
    )

    v40_diff = []
    v41_diff = []
    pre_manifest_path = MANIFESTS_DIR / "phase_v5_isolation_manifest_pre.json"
    if stage == "post" and pre_manifest_path.is_file():
        pre_data = json.loads(pre_manifest_path.read_text(encoding="utf-8"))
        pre_v40 = {r["relative_path"]: r["sha256"] for r in pre_data.get("v4_0_artifacts", [])}
        cur_v40 = {r["relative_path"]: r["sha256"] for r in v40_files}
        for k, v in pre_v40.items():
            if cur_v40.get(k) != v:
                v40_diff.append({"relative_path": k, "pre": v, "post": cur_v40.get(k, "MISSING")})

        pre_v41 = {r["relative_path"]: r["sha256"] for r in pre_data.get("v4_1_artifacts", [])}
        cur_v41 = {r["relative_path"]: r["sha256"] for r in v41_files}
        for k, v in pre_v41.items():
            if cur_v41.get(k) != v:
                v41_diff.append({"relative_path": k, "pre": v, "post": cur_v41.get(k, "MISSING")})

    return {
        "protected_production_files_checked": len(prot_checks),
        "all_protected_production_hashes_match": all(x["match"] for x in prot_checks),
        "protected_checks": prot_checks,
        "v3_9_frozen_files_checked": len(v39_checks),
        "all_v3_9_frozen_hashes_match": all(x["match"] for x in v39_checks),
        "v3_9_checks": v39_checks,
        "v4_0_files_tracked": len(v40_files),
        "v4_0_artifacts": v40_files,
        "v4_0_unintended_diffs": v40_diff,
        "all_v4_0_unchanged": len(v40_diff) == 0,
        "v4_1_files_tracked": len(v41_files),
        "v4_1_artifacts": v41_files,
        "v4_1_unintended_diffs": v41_diff,
        "all_v4_1_unchanged": len(v41_diff) == 0,
    }


def _inspect_compute_deps_and_cache() -> Dict[str, Any]:
    pkgs = [
        "numpy", "scipy", "sklearn", "librosa", "torch", "torchaudio",
        "transformers", "onnx", "onnxruntime", "joblib", "psutil", "soundfile",
    ]
    versions: Dict[str, Any] = {}
    for p in pkgs:
        if importlib.util.find_spec(p) is None:
            versions[p] = None
        else:
            mod = __import__(p)
            versions[p] = getattr(mod, "__version__", "installed")

    import torch

    hub = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub"
    hf_entries = sorted([d.name for d in hub.iterdir()]) if hub.is_dir() else []
    disk = shutil.disk_usage(str(REPO_ROOT.drive or "C:\\"))
    vm = psutil.virtual_memory()

    # Check whether proposed V5 multilingual backbones are cached locally
    backbone_cache_status = {
        "microsoft/wavlm-base-plus": any("wavlm-base-plus" in e.lower() for e in hf_entries),
        "facebook/hubert-base-ls960": any("hubert-base" in e.lower() for e in hf_entries),
        "facebook/wav2vec2-xls-r-300m": any("xls-r-300m" in e.lower() for e in hf_entries),
        "superb/wav2vec2-base-superb-er": any("wav2vec2-base-superb-er" in e.lower() for e in hf_entries),
    }

    return {
        "hardware": {
            "os": platform.platform(),
            "processor": platform.processor(),
            "python_version": platform.python_version(),
            "physical_cores": psutil.cpu_count(logical=False),
            "logical_cores": psutil.cpu_count(logical=True),
            "total_ram_gb": round(vm.total / 1e9, 2),
            "available_ram_gb": round(vm.available / 1e9, 2),
            "disk_free_gb": round(disk.free / 1e9, 2),
            "disk_total_gb": round(disk.total / 1e9, 2),
            "cuda_available": bool(torch.cuda.is_available()),
        },
        "packages": versions,
        "hf_cache_entries": hf_entries,
        "v5_backbone_local_cache_status": backbone_cache_status,
        "backbone_feasibility_assessment": {
            "microsoft/wavlm-base-plus": {
                "approx_params_m": 94.7,
                "approx_disk_mb": 380,
                "approx_fp32_cpu_ram_gb": 1.4,
                "locally_cached": backbone_cache_status["microsoft/wavlm-base-plus"],
                "download_allowed_without_approval": False,
                "cpu_frozen_inference_feasible": True,
                "cpu_partial_finetune_feasible": "BORDERLINE_SLOW_CPU_ONLY",
            },
            "facebook/hubert-base-ls960": {
                "approx_params_m": 94.7,
                "approx_disk_mb": 380,
                "approx_fp32_cpu_ram_gb": 1.4,
                "locally_cached": backbone_cache_status["facebook/hubert-base-ls960"],
                "download_allowed_without_approval": False,
                "cpu_frozen_inference_feasible": True,
                "cpu_partial_finetune_feasible": "BORDERLINE_SLOW_CPU_ONLY",
            },
            "facebook/wav2vec2-xls-r-300m": {
                "approx_params_m": 317.4,
                "approx_disk_mb": 1270,
                "approx_fp32_cpu_ram_gb": 4.2,
                "locally_cached": backbone_cache_status["facebook/wav2vec2-xls-r-300m"],
                "download_allowed_without_approval": False,
                "cpu_frozen_inference_feasible": "TIGHT_RAM_5GB_AVAIL_GPU_RECOMMENDED",
                "cpu_partial_finetune_feasible": "NOT_FEASIBLE_ON_CPU_5GB_AVAIL_RAM",
            },
        },
    }


def _inspect_ethics_and_datasets() -> Dict[str, Any]:
    v41_manifest = json.loads(V41_MANIFEST_JSON.read_text(encoding="utf-8"))
    v41_post = json.loads(V41_SAFETY_POST.read_text(encoding="utf-8"))
    return {
        "inherited_v4_1_decision": v41_manifest["sinhala_multi_speaker_labeled_eligibility_status"],
        "genuine_sinhala_elderly_clips": 0,
        "genuine_sinhala_elderly_speakers": 0,
        "quarantined_local_sinhala_corpora": {
            "data/sinhala_emotional": {
                "n_files": 499,
                "n_unique_speakers": 1,
                "eligible_for_v5_training_or_accuracy": False,
                "reason": "SINGLE_SPEAKER_ONLY",
            },
            "data/sinhala_multispeaker": {
                "n_files": 540,
                "n_unique_speakers": 8,
                "eligible_for_v5_training_or_accuracy": False,
                "reason": "SYNTHETIC_EDGE_TTS_ZERO_REAL_HUMANS",
            },
        },
        "ethics_gate": v41_post["ethics_gate"],
        "blockers_b1_to_b8_status": "NOT_VERIFIED",
        "v5_training_permitted_now": False,
        "v5_human_collection_permitted_now": False,
    }


def main() -> None:
    stage = sys.argv[1].lower() if len(sys.argv) >= 2 else "pre"
    if stage not in ("pre", "post"):
        raise SystemExit("Usage: python run_v5_isolation_and_readiness_audit.py [pre|post]")

    manifest = {
        "phase_id": "CAREVORA_PHASE_V5_ISOLATION_MANIFEST",
        "research_title": "An Age-Adaptive, Uncertainty-Aware Hybrid Speech Emotion Recognition Framework for Sinhala-Speaking Elderly Individuals",
        "stage": stage,
        "timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "isolation_root": "carevora-ai-service/experimental_phase_v5/",
        "git_state": _inspect_git_state(),
        "production_config": _inspect_production_defaults(),
        "integrity_verification": _verify_protected_and_frozen(stage),
        "ethics_and_dataset_gate": _inspect_ethics_and_datasets(),
    }

    out_manifest = MANIFESTS_DIR / f"phase_v5_isolation_manifest_{stage}.json"
    out_manifest.write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    if stage == "pre":
        readiness = {
            "phase_id": "CAREVORA_PHASE_V5_COMPUTE_AND_READINESS_AUDIT",
            "timestamp_utc": manifest["timestamp_utc"],
            "compute_and_dependencies": _inspect_compute_deps_and_cache(),
            "ethics_and_dataset_gate": manifest["ethics_and_dataset_gate"],
        }
        (OUTPUTS_DIR / "phase_v5_compute_and_readiness_audit.json").write_text(
            json.dumps(readiness, indent=2), encoding="utf-8"
        )

    iv = manifest["integrity_verification"]
    summary = {
        "stage": stage,
        "git_branch": manifest["git_state"].get("branch"),
        "clean_tracked_production_tree": manifest["git_state"].get("clean_tracked_production_tree"),
        "defaults_safe": manifest["production_config"]["defaults_safe"],
        "protected_16_ok": iv["all_protected_production_hashes_match"],
        "v3_9_13_ok": iv["all_v3_9_frozen_hashes_match"],
        "v4_0_tracked_ok": f"{iv['v4_0_files_tracked']} files / unchanged={iv['all_v4_0_unchanged']}",
        "v4_1_tracked_ok": f"{iv['v4_1_files_tracked']} files / unchanged={iv['all_v4_1_unchanged']}",
        "ethics_status": manifest["ethics_and_dataset_gate"]["ethics_gate"]["erc_irb_approval_status"],
        "v5_training_permitted_now": manifest["ethics_and_dataset_gate"]["v5_training_permitted_now"],
    }
    print(json.dumps(summary, indent=2))
    assert manifest["production_config"]["defaults_safe"], "Production defaults unsafe!"
    assert iv["all_protected_production_hashes_match"], "Protected production SHA-256 mismatch!"
    assert iv["all_v3_9_frozen_hashes_match"], "Frozen V3.9 SHA-256 mismatch!"
    assert iv["all_v4_0_unchanged"], f"V4.0 unintended diff: {iv['v4_0_unintended_diffs']}"
    assert iv["all_v4_1_unchanged"], f"V4.1 unintended diff: {iv['v4_1_unintended_diffs']}"


if __name__ == "__main__":
    main()
