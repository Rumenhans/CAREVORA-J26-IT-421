"""
CAREVORA Workstream #6: Independent Train / Validation / Locked-Test FER-2013 Dataset Builder
=============================================================================================
Read-only with respect to original datasets, model weights, camera code, and prior reports.
Inspects C:\\Users\\HP\\Downloads\\archive (1).zip, clusters exact, mirrored, and near-duplicate
images via connected components, quarantines label-conflicted clusters, and materializes a
separate lossless PNG split directory + reproducible manifests and protocol config.
"""

import os
os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import csv
import io
import json
import time
import random
import hashlib
import zipfile
from datetime import datetime, timezone
from collections import defaultdict, Counter

import numpy as np
from PIL import Image

FER_ZIP = r"C:\Users\HP\Downloads\archive (1).zip"
OUT_DIR = os.path.dirname(os.path.abspath(__file__))
IMAGES_DIR = os.path.join(OUT_DIR, "images")
MANIFESTS_DIR = os.path.join(OUT_DIR, "manifests")

SEED = 42
EMOTIONS7 = ["angry", "disgust", "fear", "happy", "neutral", "sad", "surprise"]
FIVE_CLASSES = ["happy", "sad", "angry", "fear", "calm"]
FIVE_FROM_SEVEN_MAP = {
    "happy": "happy",
    "sad": "sad",
    "angry": "angry",
    "fear": "fear",
    "neutral": "calm",
}


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def load_fer_records(zip_path: str):
    records = []
    with zipfile.ZipFile(zip_path, "r") as z:
        for name in sorted(z.namelist()):
            parts = name.split("/")
            if len(parts) >= 4 and parts[0] == "images1" and name.endswith((".jpg", ".png")):
                split, emo = parts[1], parts[2]
                if emo not in EMOTIONS7 or split not in ("train", "test"):
                    continue
                raw = z.read(name)
                file_md5 = hashlib.md5(raw).hexdigest()
                im = Image.open(io.BytesIO(raw)).convert("L")
                im_std = im.resize((48, 48), Image.Resampling.BILINEAR) if im.size != (48, 48) else im
                arr = np.asarray(im_std, dtype=np.uint8)
                px_sha = hashlib.sha256(arr.tobytes()).hexdigest()
                px_flip_sha = hashlib.sha256(np.fliplr(arr).tobytes()).hexdigest()
                canon_sha = min(px_sha, px_flip_sha)

                im16 = im_std.resize((16, 16), Image.Resampling.BILINEAR)
                v16 = np.asarray(im16, dtype=np.float32).ravel()
                v16_c = v16 - v16.mean()
                nrm = float(np.linalg.norm(v16_c))
                v16_n = (v16_c / nrm) if nrm > 1e-6 else np.zeros_like(v16_c)

                v16_f = np.fliplr(np.asarray(im16, dtype=np.float32)).ravel()
                v16_fc = v16_f - v16_f.mean()
                nrm_f = float(np.linalg.norm(v16_fc))
                v16_fn = (v16_fc / nrm_f) if nrm_f > 1e-6 else np.zeros_like(v16_fc)

                base = os.path.basename(name)
                subsplit = (
                    "PublicTest" if base.startswith("PublicTest")
                    else ("PrivateTest" if base.startswith("PrivateTest") else "Training")
                )
                records.append({
                    "id": len(records),
                    "zip_path": name,
                    "orig_split": split,
                    "subsplit": subsplit,
                    "label": emo,
                    "file_md5": file_md5,
                    "px_sha": px_sha,
                    "canon_sha": canon_sha,
                    "arr48": arr,
                    "v16": v16_n,
                    "v16_f": v16_fn,
                })
    return records


def find_clusters(records):
    n = len(records)
    md5_groups = defaultdict(list)
    px_groups = defaultdict(list)
    canon_groups = defaultdict(list)
    for idx, r in enumerate(records):
        md5_groups[r["file_md5"]].append(idx)
        px_groups[r["px_sha"]].append(idx)
        canon_groups[r["canon_sha"]].append(idx)

    rep_idxs = [idxs[0] for idxs in canon_groups.values()]
    m = len(rep_idxs)
    M = np.vstack([records[i]["v16"] for i in rep_idxs]).astype(np.float32)
    MF = np.vstack([records[i]["v16_f"] for i in rep_idxs]).astype(np.float32)

    near_pairs = []
    for s in range(0, m, 512):
        e = min(m, s + 512)
        sim_max = np.maximum(M[s:e] @ M.T, M[s:e] @ MF.T)
        rows, cols = np.where(sim_max >= 0.94)
        for rr, cc in zip(rows, cols):
            gi, gj = s + int(rr), int(cc)
            if gi >= gj:
                continue
            ri, rj = records[rep_idxs[gi]], records[rep_idxs[gj]]
            a48 = ri["arr48"].ravel().astype(np.float32)
            b48_o = rj["arr48"].ravel().astype(np.float32)
            b48_f = np.fliplr(rj["arr48"]).ravel().astype(np.float32)

            def pair_stats(a, b):
                mad = float(np.mean(np.abs(a - b)))
                ac, bc = a - a.mean(), b - b.mean()
                dn = float(np.linalg.norm(ac) * np.linalg.norm(bc))
                corr = float(np.dot(ac, bc) / dn) if dn > 1e-6 else 0.0
                return mad, corr

            mo, co = pair_stats(a48, b48_o)
            mf, cf = pair_stats(a48, b48_f)
            mad, corr, orient = (mo, co, "orig") if co >= cf else (mf, cf, "flip")
            if corr >= 0.95 or mad <= 8.0:
                near_pairs.append({
                    "idx_a": rep_idxs[gi],
                    "idx_b": rep_idxs[gj],
                    "mad": round(mad, 3),
                    "corr": round(corr, 5),
                    "orient": orient,
                })

    parent = list(range(n))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    def union(a, b):
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[rb] = ra

    for idxs in canon_groups.values():
        for k in idxs[1:]:
            union(idxs[0], k)
    for np_item in near_pairs:
        union(np_item["idx_a"], np_item["idx_b"])

    clusters = defaultdict(list)
    for idx in range(n):
        clusters[find(idx)].append(idx)

    return md5_groups, px_groups, canon_groups, near_pairs, clusters


def group_summary(groups, records):
    multi = {k: v for k, v in groups.items() if len(v) > 1}
    within_train = 0
    within_test = 0
    cross = 0
    conflicts = 0
    cross_conflicts = 0
    extra_copies = 0
    for idxs in multi.values():
        extra_copies += len(idxs) - 1
        splits = {records[i]["orig_split"] for i in idxs}
        labels = {records[i]["label"] for i in idxs}
        if len(labels) > 1:
            conflicts += 1
        if splits == {"train"}:
            within_train += 1
        elif splits == {"test"}:
            within_test += 1
        else:
            cross += 1
            if len(labels) > 1:
                cross_conflicts += 1
    return {
        "duplicate_groups": len(multi),
        "redundant_copies": extra_copies,
        "within_train_groups": within_train,
        "within_test_groups": within_test,
        "cross_train_test_groups": cross,
        "label_conflict_groups": conflicts,
        "cross_split_label_conflict_groups": cross_conflicts,
    }


def assign_splits(records, clusters):
    rng = random.Random(SEED)
    train_items = []
    pure_test_by_cls = {emo: [] for emo in EMOTIONS7}
    quarantined = []
    cluster_log = []

    sorted_clusters = sorted(clusters.values(), key=lambda idxs: records[idxs[0]]["zip_path"])
    for cid_num, idxs in enumerate(sorted_clusters):
        cluster_id = f"FER_CLU_{cid_num:05d}"
        splits = sorted({records[i]["orig_split"] for i in idxs})
        labels = sorted({records[i]["label"] for i in idxs})
        members = [records[i]["zip_path"] for i in idxs]

        if len(labels) > 1:
            quarantined.append({
                "cluster_id": cluster_id,
                "reason": "label_conflict_across_duplicates",
                "orig_splits": "|".join(splits),
                "conflicting_labels": "|".join(labels),
                "member_count": len(idxs),
                "members": "|".join(members),
            })
            continue

        lbl = labels[0]
        # Deterministic canonical representative (sorted zip_path first)
        rep_idx = sorted(idxs, key=lambda i: records[i]["zip_path"])[0]
        entry = {
            "cluster_id": cluster_id,
            "rep_idx": rep_idx,
            "label_7": lbl,
            "label_5": FIVE_FROM_SEVEN_MAP.get(lbl, ""),
            "orig_splits": splits,
            "member_count": len(idxs),
            "members": members,
        }

        if splits == ["test"]:
            pure_test_by_cls[lbl].append(entry)
        else:
            # Pure train OR cross-split train+test same-label -> stays in train (never leaks into val/locked_test)
            entry["assigned_split"] = "train"
            entry["origin_category"] = "pure_train" if splits == ["train"] else "cross_train_test_absorbed_to_train"
            train_items.append(entry)

    val_items = []
    locked_test_items = []
    odd_toggle = 0
    for emo in EMOTIONS7:
        pool = list(pure_test_by_cls[emo])
        rng.shuffle(pool)
        half = len(pool) // 2
        if len(pool) % 2 == 1:
            val_n = half + (odd_toggle % 2)
            odd_toggle += 1
        else:
            val_n = half
        for it in pool[:val_n]:
            it["assigned_split"] = "val"
            it["origin_category"] = "pure_test_only"
            val_items.append(it)
        for it in pool[val_n:]:
            it["assigned_split"] = "locked_test"
            it["origin_category"] = "pure_test_only"
            locked_test_items.append(it)

    return train_items, val_items, locked_test_items, quarantined


def export_dataset(records, train_items, val_items, locked_test_items, quarantined):
    os.makedirs(MANIFESTS_DIR, exist_ok=True)
    for sp in ("train", "val", "locked_test"):
        for emo in EMOTIONS7:
            os.makedirs(os.path.join(IMAGES_DIR, sp, emo), exist_ok=True)

    all_items = train_items + val_items + locked_test_items
    rows_7 = []
    rows_5 = []
    split_counts_7 = defaultdict(Counter)
    split_counts_5 = defaultdict(Counter)

    for it in all_items:
        rec = records[it["rep_idx"]]
        sp = it["assigned_split"]
        lbl7 = it["label_7"]
        lbl5 = it["label_5"]
        fname = f"{it['cluster_id']}_{os.path.splitext(os.path.basename(rec['zip_path']))[0]}.png"
        rel_img_path = os.path.join("images", sp, lbl7, fname).replace("\\", "/")
        abs_img_path = os.path.join(OUT_DIR, rel_img_path)

        # Save lossless 48x48 grayscale PNG (preserving original pixel matrix without JPEG recompression)
        Image.fromarray(rec["arr48"], mode="L").save(abs_img_path, format="PNG")
        split_counts_7[sp][lbl7] += 1

        row_base = {
            "cluster_id": it["cluster_id"],
            "split": sp,
            "label_7": lbl7,
            "label_5": lbl5 if lbl5 else "EXCLUDED_7ONLY",
            "relative_path": rel_img_path,
            "source_zip_path": rec["zip_path"],
            "origin_category": it["origin_category"],
            "cluster_member_count": it["member_count"],
            "canonical_pixel_sha256": rec["canon_sha"],
            "source_file_md5": rec["file_md5"],
        }
        rows_7.append(row_base)
        if lbl5:
            split_counts_5[sp][lbl5] += 1
            rows_5.append({
                "cluster_id": it["cluster_id"],
                "split": sp,
                "label_5": lbl5,
                "source_label_7": lbl7,
                "relative_path": rel_img_path,
                "source_zip_path": rec["zip_path"],
                "origin_category": it["origin_category"],
                "cluster_member_count": it["member_count"],
                "canonical_pixel_sha256": rec["canon_sha"],
            })

    # Write CSV manifests
    def write_csv(path, fieldnames, rows):
        with open(path, "w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=fieldnames)
            w.writeheader()
            w.writerows(rows)

    write_csv(
        os.path.join(MANIFESTS_DIR, "fer2013_7class_manifest.csv"),
        ["cluster_id", "split", "label_7", "label_5", "relative_path", "source_zip_path", "origin_category", "cluster_member_count", "canonical_pixel_sha256", "source_file_md5"],
        rows_7,
    )
    write_csv(
        os.path.join(MANIFESTS_DIR, "fer2013_5class_manifest.csv"),
        ["cluster_id", "split", "label_5", "source_label_7", "relative_path", "source_zip_path", "origin_category", "cluster_member_count", "canonical_pixel_sha256"],
        rows_5,
    )
    write_csv(
        os.path.join(MANIFESTS_DIR, "quarantined_label_conflicts.csv"),
        ["cluster_id", "reason", "orig_splits", "conflicting_labels", "member_count", "members"],
        quarantined,
    )

    return split_counts_7, split_counts_5


def verify_zero_cross_split_leakage(records, train_items, val_items, locked_test_items):
    # Independently re-verify zero cluster_id, zero canonical pixel SHA256, zero file MD5, and zero near-dup cross-edges
    by_sp = {"train": train_items, "val": val_items, "locked_test": locked_test_items}
    cids = {sp: {it["cluster_id"] for it in items} for sp, items in by_sp.items()}
    shas = {sp: {records[it["rep_idx"]]["canon_sha"] for it in items} for sp, items in by_sp.items()}
    md5s = {sp: {records[it["rep_idx"]]["file_md5"] for it in items} for sp, items in by_sp.items()}

    cid_ov = {
        "train_vs_val": len(cids["train"] & cids["val"]),
        "train_vs_locked_test": len(cids["train"] & cids["locked_test"]),
        "val_vs_locked_test": len(cids["val"] & cids["locked_test"]),
    }
    sha_ov = {
        "train_vs_val": len(shas["train"] & shas["val"]),
        "train_vs_locked_test": len(shas["train"] & shas["locked_test"]),
        "val_vs_locked_test": len(shas["val"] & shas["locked_test"]),
    }
    md5_ov = {
        "train_vs_val": len(md5s["train"] & md5s["val"]),
        "train_vs_locked_test": len(md5s["train"] & md5s["locked_test"]),
        "val_vs_locked_test": len(md5s["val"] & md5s["locked_test"]),
    }

    # Verify near-duplicate cosine similarity between val/locked_test against train and each other
    def rep_vecs(items):
        M = np.vstack([records[it["rep_idx"]]["v16"] for it in items]).astype(np.float32)
        MF = np.vstack([records[it["rep_idx"]]["v16_f"] for it in items]).astype(np.float32)
        return M, MF

    M_tr, _ = rep_vecs(train_items)
    M_val, MF_val = rep_vecs(val_items)
    M_te, MF_te = rep_vecs(locked_test_items)

    def count_cross_near(items_a, items_b, Ma, Mb, MFb):
        hits = 0
        for s in range(0, len(items_a), 512):
            e = min(len(items_a), s + 512)
            sim = np.maximum(Ma[s:e] @ Mb.T, Ma[s:e] @ MFb.T)
            rs, cs = np.where(sim >= 0.94)
            for rr, cc in zip(rs, cs):
                ri = records[items_a[s + int(rr)]["rep_idx"]]
                rj = records[items_b[int(cc)]["rep_idx"]]
                a48 = ri["arr48"].ravel().astype(np.float32)
                bo = rj["arr48"].ravel().astype(np.float32)
                bf = np.fliplr(rj["arr48"]).ravel().astype(np.float32)
                for b in (bo, bf):
                    mad = float(np.mean(np.abs(a48 - b)))
                    ac, bc = a48 - a48.mean(), b - b.mean()
                    dn = float(np.linalg.norm(ac) * np.linalg.norm(bc))
                    corr = float(np.dot(ac, bc) / dn) if dn > 1e-6 else 0.0
                    if corr >= 0.95 or mad <= 8.0:
                        hits += 1
                        break
        return hits

    near_ov = {
        "train_vs_val_near_dups": count_cross_near(val_items, train_items, M_val, M_tr, rep_vecs(train_items)[1]),
        "train_vs_locked_test_near_dups": count_cross_near(locked_test_items, train_items, M_te, M_tr, rep_vecs(train_items)[1]),
        "val_vs_locked_test_near_dups": count_cross_near(val_items, locked_test_items, M_val, M_te, MF_te),
    }

    return {
        "cluster_id_overlap": cid_ov,
        "canonical_pixel_sha256_overlap": sha_ov,
        "file_md5_overlap": md5_ov,
        "near_duplicate_cross_split_pairs": near_ov,
        "zero_leakage_verified": (
            sum(cid_ov.values()) == 0
            and sum(sha_ov.values()) == 0
            and sum(md5_ov.values()) == 0
            and sum(near_ov.values()) == 0
        ),
    }


def main():
    t0 = time.time()
    zip_sha_before = sha256_file(FER_ZIP)
    print(f"Source FER-2013 SHA-256: {zip_sha_before}", flush=True)

    records = load_fer_records(FER_ZIP)
    print(f"Loaded {len(records)} raw FER-2013 images in {time.time()-t0:.1f}s", flush=True)

    md5_g, px_g, canon_g, near_pairs, clusters = find_clusters(records)
    train_items, val_items, locked_test_items, quarantined = assign_splits(records, clusters)
    split_counts_7, split_counts_5 = export_dataset(records, train_items, val_items, locked_test_items, quarantined)
    leak_proof = verify_zero_cross_split_leakage(records, train_items, val_items, locked_test_items)
    zip_sha_after = sha256_file(FER_ZIP)

    dup_audit = {
        "source_dataset_path": FER_ZIP,
        "source_dataset_sha256": zip_sha_before,
        "source_preserved_unchanged": (zip_sha_before == zip_sha_after),
        "raw_total_images": len(records),
        "raw_train_images": sum(1 for r in records if r["orig_split"] == "train"),
        "raw_test_images": sum(1 for r in records if r["orig_split"] == "test"),
        "exact_file_md5_stats": group_summary(md5_g, records),
        "exact_pixel_sha256_stats": group_summary(px_g, records),
        "exact_and_mirrored_pixel_stats": group_summary(canon_g, records),
        "verified_near_duplicate_pairs_among_unique_reps": len(near_pairs),
        "near_duplicate_criteria": "16x16 cosine >= 0.94 prefilter + 48x48 verification (Pearson corr >= 0.95 OR MAD <= 8.0 across orig & mirrored)",
        "total_connected_clusters": len(clusters),
        "redundant_copies_removed": len(records) - len(clusters),
        "quarantined_label_conflict_clusters": len(quarantined),
        "unambiguous_usable_clusters": len(train_items) + len(val_items) + len(locked_test_items),
        "sample_near_duplicate_pairs": [
            {
                "a": f"{records[p['idx_a']]['orig_split']}/{records[p['idx_a']]['label']}/{os.path.basename(records[p['idx_a']]['zip_path'])}",
                "b": f"{records[p['idx_b']]['orig_split']}/{records[p['idx_b']]['label']}/{os.path.basename(records[p['idx_b']]['zip_path'])}",
                "mad": p["mad"],
                "corr": p["corr"],
                "orient": p["orient"],
            }
            for p in near_pairs[:25]
        ],
    }

    with open(os.path.join(OUT_DIR, "duplicate_audit.json"), "w", encoding="utf-8") as f:
        json.dump(dup_audit, f, indent=2)

    leakage_audit = {
        "audit_timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "historical_script_leakage_findings": [
            {
                "script": "carevora-ai-service/train_emotion_model.py",
                "output_checkpoint": "emotion_model.pth",
                "data_leakage": "Trained directly on raw FER-2013 train (28,044) with 524 exact MD5 overlaps and 694 total exact+near-duplicate clusters shared with FER-2013 test.",
                "checkpoint_selection_leakage": "None (saves final epoch 2), but lacks any validation split.",
            },
            {
                "script": "carevora-ai-service/fast_train_model.py",
                "output_checkpoint": "emotion_model.pth (alternative trainer)",
                "data_leakage": "Loads FER-2013 train and test directly without deduplication or validation split.",
                "checkpoint_selection_leakage": "Evaluates test_loader every epoch; no separate validation split.",
            },
            {
                "script": "carevora-ai-service/train_synthetic_cnn.py",
                "output_checkpoint": "emotion_model_synthetic.pth",
                "data_leakage": "Warm-started from emotion_model.pth on raw FER-2013 train without deduplicating 694 cross-split clusters.",
                "checkpoint_selection_leakage": "CRITICAL (line 271): `if fer_acc > best_fer:` selects saved model checkpoint directly on FER-2013 test split + 5 senior stock portraits.",
            },
            {
                "script": "carevora-ai-service/train_synthetic_resnet.py",
                "output_checkpoint": "resnet18_emotion_synthetic.pth",
                "data_leakage": "Trained on raw FER-2013 train (1,500/class/epoch) without deduplicating cross-split clusters.",
                "checkpoint_selection_leakage": "CRITICAL (line 223): `if fer_acc > best_fer:` selects saved model checkpoint directly on FER-2013 test split (2,000 samples).",
            },
            {
                "script": "carevora-ai-service/train_synthetic_ensemble.py",
                "output_checkpoint": "emotion_synthetic_calibrator.joblib",
                "data_leakage": "Trained on raw FER-2013 train without deduplicating cross-split clusters.",
                "checkpoint_selection_leakage": "MLP uses sklearn internal early_stopping=True; no independent validation benchmark saved; evaluated on FER-2013 test + 5 senior portraits.",
            },
            {
                "script": "carevora-ai-service/train_clean_seed_synthetic.py",
                "output_checkpoint": "clean_seed_emotion.pth (earlier iteration)",
                "data_leakage": "Uses only 13 clean_faces images with 80/20 split (~3 validation images).",
                "checkpoint_selection_leakage": "Insufficient validation sample size; saves weights without persisted metrics.",
            },
            {
                "script": "carevora-ai-service/train_multi_domain_synthetic.py",
                "output_checkpoint": "clean_seed_emotion.pth (active)",
                "data_leakage": "Samples 500/class from raw FER-2013 train + up to 220/class from archive.zip color (100% of color fear=168); 14 train portrait seeds vs 5 held-out portraits.",
                "checkpoint_selection_leakage": "CRITICAL (lines 254-262): `comb = unseen_acc * 0.5 + fer_acc * 0.5`; `if comb > best_score:` selects saved weights using n=5 held-out portraits and 1,250 FER-2013 test images every epoch.",
            },
        ],
        "zero_leakage_verification_new_splits": leak_proof,
    }

    with open(os.path.join(OUT_DIR, "leakage_audit.json"), "w", encoding="utf-8") as f:
        json.dump(leakage_audit, f, indent=2)

    protocol_cfg = {
        "protocol_name": "CAREVORA_FER2013_INDEPENDENT_V1",
        "version": "1.0.0",
        "created_at_utc": datetime.now(timezone.utc).isoformat(),
        "deterministic_seed": SEED,
        "dataset_directory": OUT_DIR,
        "source_archive": FER_ZIP,
        "source_archive_sha256": zip_sha_before,
        "split_design": {
            "train": {
                "rule": "Pure FER-2013 train clusters plus 630 same-label cross-train/test clusters (absorbed into train so zero train pixels ever enter val or locked_test).",
                "total_7class": sum(split_counts_7["train"].values()),
                "per_class_7": {e: split_counts_7["train"][e] for e in EMOTIONS7},
                "total_5class": sum(split_counts_5["train"].values()),
                "per_class_5": {c: split_counts_5["train"][c] for c in FIVE_CLASSES},
            },
            "val": {
                "rule": "50% stratified cluster-level holdout from pure test-only clusters (0 overlap with train, 0 overlap with locked_test). Sole split permitted for hyperparameter tuning, checkpoint selection, and calibration fitting.",
                "total_7class": sum(split_counts_7["val"].values()),
                "per_class_7": {e: split_counts_7["val"][e] for e in EMOTIONS7},
                "total_5class": sum(split_counts_5["val"].values()),
                "per_class_5": {c: split_counts_5["val"][c] for c in FIVE_CLASSES},
            },
            "locked_test": {
                "rule": "Remaining 50% stratified cluster-level holdout from pure test-only clusters. Strictly write-once locked benchmark; NEVER used for epoch selection, threshold tuning, or calibration.",
                "total_7class": sum(split_counts_7["locked_test"].values()),
                "per_class_7": {e: split_counts_7["locked_test"][e] for e in EMOTIONS7},
                "total_5class": sum(split_counts_5["locked_test"].values()),
                "per_class_5": {c: split_counts_5["locked_test"][c] for c in FIVE_CLASSES},
            },
        },
        "label_mappings": {
            "seven_class_labels": EMOTIONS7,
            "five_class_labels": FIVE_CLASSES,
            "direct_five_class_filter": FIVE_FROM_SEVEN_MAP,
            "excluded_from_5class_eval": ["disgust", "surprise"],
            "seven_to_five_prob_projection": {
                "happy": "p[happy]",
                "sad": "p[sad] + 0.35 * p[disgust]",
                "angry": "p[angry] + 0.65 * p[disgust]",
                "fear": "p[fear] + 0.55 * p[surprise]",
                "calm": "p[neutral] + 0.25 * p[surprise] (renormalized to sum=1.0)",
            },
            "comparison_rule": "7-class metrics (chance 14.29%) and 5-class metrics (chance 20.00%) must always be reported in separate tables.",
        },
        "metrics_specification": [
            "overall_accuracy_percent",
            "per_class_accuracy_recall_percent",
            "per_class_precision_percent",
            "per_class_f1_percent",
            "macro_f1_percent",
            "weighted_f1_percent",
            "confusion_matrix",
            "expected_calibration_error_ece",
            "low_confidence_rate_below_0.35",
        ],
    }

    with open(os.path.join(OUT_DIR, "eval_protocol_config.json"), "w", encoding="utf-8") as f:
        json.dump(protocol_cfg, f, indent=2)

    print("\n=== BUILD COMPLETE ===", flush=True)
    print(f"Source SHA-256 unchanged: {zip_sha_before == zip_sha_after}", flush=True)
    print(f"7-Class Totals -> train={protocol_cfg['split_design']['train']['total_7class']}, val={protocol_cfg['split_design']['val']['total_7class']}, locked_test={protocol_cfg['split_design']['locked_test']['total_7class']} (quarantined={len(quarantined)})", flush=True)
    print(f"5-Class Totals -> train={protocol_cfg['split_design']['train']['total_5class']}, val={protocol_cfg['split_design']['val']['total_5class']}, locked_test={protocol_cfg['split_design']['locked_test']['total_5class']}", flush=True)
    print(f"Zero Leakage Proof: {leak_proof}", flush=True)


if __name__ == "__main__":
    main()
