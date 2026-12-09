#!/usr/bin/env python3
"""Local-only OS-04 archive inventory. Never transmits or modifies source files."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import stat
import sys
from collections import Counter
from datetime import datetime, timezone

def is_link(st):
    return stat.S_ISLNK(st.st_mode) or bool(getattr(st, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 1024))

def inventory(root):
    root = Path(root).absolute()
    if is_link(root.lstat()) or not root.is_dir():
        raise ValueError("Source must be a real directory, not a link")
    rows, errors = [], []
    def walk(directory):
        try:
            entries = sorted(directory.iterdir(), key=lambda p: p.name)
        except OSError:
            errors.append({"path": directory.relative_to(root).as_posix(), "reason": "directory_unreadable"})
            return
        for path in entries:
            rel = path.relative_to(root).as_posix()
            try:
                before = path.lstat()
                if is_link(before):
                    errors.append({"path": rel, "reason": "link_or_reparse_point_skipped"})
                    continue
                if stat.S_ISDIR(before.st_mode):
                    walk(path)
                    continue
                if not stat.S_ISREG(before.st_mode):
                    errors.append({"path": rel, "reason": "nonregular_file_skipped"})
                    continue
                h = hashlib.sha256()
                count = 0
                with path.open("rb") as f:
                    opened = os.fstat(f.fileno())
                    if (opened.st_dev, opened.st_ino, opened.st_size, opened.st_mtime_ns) != (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns):
                        raise OSError("source changed")
                    for chunk in iter(lambda: f.read(1024 * 1024), b""):
                        h.update(chunk)
                        count += len(chunk)
                    ended = os.fstat(f.fileno())
                after = path.lstat()
                def identity(st):
                    return st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns
                if is_link(after) or identity(before) != identity(ended) or identity(before) != identity(after) or count != before.st_size:
                    errors.append({"path": rel, "reason": "source_changed_during_read"})
                    continue
                rows.append({"path": rel, "bytes": count, "sha256": h.hexdigest()})
            except OSError:
                errors.append({"path": rel, "reason": "file_unreadable_or_changed"})
    walk(root)
    rows.sort(key=lambda x:x["path"])
    errors.sort(key=lambda x:(x["path"],x["reason"]))
    unique = {(r["sha256"], r["bytes"]) for r in rows}
    manifest = {"format": "omnidite-os-archive-inventory-v1", "files": rows, "exceptions": errors}
    summary = {"format": "omnidite-os-archive-inventory-summary-v1",
               "generated_at": datetime.now(timezone.utc).isoformat(),
               "file_count": len(rows), "total_bytes": sum(r["bytes"] for r in rows),
               "unique_blob_count": len(unique), "unique_blob_bytes": sum(size for _,size in unique),
               "duplicate_content_references": len(rows)-len(unique),
               "exception_count": len(errors), "exception_reasons": dict(Counter(x["reason"] for x in errors)),
               "complete_scan": not errors, "content_imported": False,
               "board_completeness_verified": False}
    return manifest, summary

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True)
    parser.add_argument("--output", required=True, help="A new directory outside the source tree")
    args = parser.parse_args()
    source = Path(args.source).resolve(strict=True)
    if is_link(Path(args.source).absolute().lstat()):
        parser.error("Source must not be a link")
    output = Path(args.output).resolve()
    if output == source or source in output.parents:
        parser.error("Output must be outside the source directory")
    if output.exists():
        parser.error("Output must be a new directory; no overwrite")
    manifest, summary = inventory(source)
    private_bytes = (json.dumps(manifest, ensure_ascii=False, sort_keys=True, indent=2)+"\n").encode("utf-8")
    summary["manifest_sha256"] = hashlib.sha256(private_bytes).hexdigest()
    output.mkdir(parents=True, exist_ok=False, mode=0o700)
    with (output/"PRIVATE-file-inventory.json").open("xb") as f:
        f.write(private_bytes)
    with (output/"SHARE-inventory-summary.json").open("x", encoding="utf-8") as f:
        json.dump(summary,f,indent=2,sort_keys=True)
        f.write("\n")
    print(json.dumps(summary, indent=2))
    print("Private manifest contains filenames. Keep it local; share only SHARE-inventory-summary.json.")
    return 0 if summary["complete_scan"] else 2

if __name__ == "__main__":
    sys.exit(main())
