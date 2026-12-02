#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["Pillow"]
# ///
"""Optimize bundled SQLite tile archives (PNG -> WebP) and generate pre-rendered sheet previews."""

from __future__ import annotations

import argparse
import io
from pathlib import Path
import sqlite3

from PIL import Image

# Keep deskew angles synchronized with HistoricalMapArchive.swift.
BUNDLED_MAPS: list[tuple[str, str, int, float]] = [
    ("shanghai1946", "Shanghai1946.sqlite", 13, -13.1),
    ("beijing1930", "Beijing1930.sqlite", 13, -1.0),
    ("paris1811", "Paris1811.sqlite", 13, 22.7),
    ("london1765", "London1765.sqlite", 13, -1.2),
]

WEBP_QUALITY = 82
WEBP_METHOD = 4
PREVIEW_MAX_LONG_EDGE = 1200
PREVIEW_JPEG_QUALITY = 86


def is_jpeg(data: bytes) -> bool:
    return len(data) >= 2 and data[:2] == b"\xff\xd8"


def is_webp(data: bytes) -> bool:
    return len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP"


def optimize_archive(sqlite_path: Path) -> dict[str, int]:
    """Re-encode non-JPEG (PNG alpha) tile blobs in-place to lossy WebP with alpha, then VACUUM."""
    before_bytes = sqlite_path.stat().st_size
    with sqlite3.connect(sqlite_path) as db:
        before_count = db.execute("SELECT COUNT(*) FROM tiles").fetchone()[0]
        rows = db.execute("SELECT z, x, y, data FROM tiles").fetchall()

        reencoded: list[tuple[bytes, int, int, int]] = []
        skipped_jpeg = 0
        skipped_webp = 0
        before_alpha_bytes = 0
        after_alpha_bytes = 0

        for z, x, y, data in rows:
            if is_jpeg(data):
                skipped_jpeg += 1
                continue
            if is_webp(data):
                skipped_webp += 1
                continue

            before_alpha_bytes += len(data)
            with Image.open(io.BytesIO(data)) as img:
                has_alpha = img.mode in ("RGBA", "LA", "PA") or "transparency" in img.info
                converted = img.convert("RGBA" if has_alpha else "RGB")
                buf = io.BytesIO()
                converted.save(buf, format="WEBP", quality=WEBP_QUALITY, method=WEBP_METHOD)
                webp_bytes = buf.getvalue()

            after_alpha_bytes += len(webp_bytes)
            reencoded.append((webp_bytes, z, x, y))

        if reencoded:
            db.executemany(
                "UPDATE tiles SET data = ? WHERE z = ? AND x = ? AND y = ?",
                reencoded,
            )
            db.commit()

        db.execute("VACUUM")

        after_count = db.execute("SELECT COUNT(*) FROM tiles").fetchone()[0]
        if after_count != before_count:
            raise RuntimeError(
                f"{sqlite_path.name}: tile count mismatch after optimization "
                f"({before_count} -> {after_count})"
            )

        # Verify a sample of WebP tiles decode cleanly.
        webp_samples = db.execute(
            "SELECT z, x, y, data FROM tiles WHERE substr(data, 1, 4) = X'52494646' LIMIT 12"
        ).fetchall()
        for z, x, y, blob in webp_samples:
            if not is_webp(blob):
                raise RuntimeError(f"{sqlite_path.name}: unexpected RIFF header at ({z},{x},{y})")
            with Image.open(io.BytesIO(blob)) as verified:
                verified.load()
                if verified.size != (256, 256):
                    raise RuntimeError(
                        f"{sqlite_path.name}: unexpected tile size {verified.size} at ({z},{x},{y})"
                    )

    after_bytes = sqlite_path.stat().st_size
    return {
        "before_bytes": before_bytes,
        "after_bytes": after_bytes,
        "tile_count": after_count,
        "reencoded": len(reencoded),
        "skipped_jpeg": skipped_jpeg,
        "skipped_webp": skipped_webp,
        "before_alpha_bytes": before_alpha_bytes,
        "after_alpha_bytes": after_alpha_bytes,
        "verified_webp_samples": len(webp_samples),
    }


def _trim_alpha_bounds(image: Image.Image, alpha_threshold: int) -> Image.Image:
    width, height = image.size
    alpha_bytes = image.getchannel("A").tobytes()
    top, bottom = height, -1
    left, right = width, -1

    for row in range(height):
        row_start = row * width
        row_slice = alpha_bytes[row_start : row_start + width]
        if max(row_slice) <= alpha_threshold:
            continue
        if row < top:
            top = row
        if row > bottom:
            bottom = row
        for col, a in enumerate(row_slice):
            if a > alpha_threshold:
                if col < left:
                    left = col
                break
        for col in range(width - 1, -1, -1):
            if row_slice[col] > alpha_threshold:
                if col > right:
                    right = col
                break

    if right > left and bottom > top:
        return image.crop((left, top, right + 1, bottom + 1))
    return image


def _deskew_and_trim(image: Image.Image, degrees: float) -> Image.Image:
    if abs(degrees) <= 0.1:
        return image

    src_w, src_h = image.size
    # Both CoreGraphics (bottom-up CGContext.rotate) and Pillow (Image.rotate)
    # define positive angles as counter-clockwise, so the sign matches directly.
    rotated = image.rotate(
        degrees,
        resample=Image.Resampling.BICUBIC,
        expand=True,
        fillcolor=(0, 0, 0, 0),
    )

    canvas_w, canvas_h = rotated.size
    alpha_bytes = rotated.getchannel("A").tobytes()
    row_threshold = max(32, int(src_w * 0.45))
    col_threshold = max(32, int(src_h * 0.45))

    top, bottom = canvas_h, 0
    for row in range(canvas_h):
        row_start = row * canvas_w
        row_slice = alpha_bytes[row_start : row_start + canvas_w]
        opaque_count = sum(1 for a in row_slice if a > 200)
        if opaque_count >= row_threshold:
            if row < top:
                top = row
            if row > bottom:
                bottom = row

    left, right = canvas_w, 0
    for col in range(canvas_w):
        col_slice = alpha_bytes[col::canvas_w]
        opaque_count = sum(1 for a in col_slice if a > 200)
        if opaque_count >= col_threshold:
            if col < left:
                left = col
            if col > right:
                right = col

    inset = 4
    crop_x = left + inset
    crop_y = top + inset
    crop_w = (right - left) - inset * 2
    crop_h = (bottom - top) - inset * 2
    if crop_w > 32 and crop_h > 32:
        return rotated.crop((crop_x, crop_y, crop_x + crop_w, crop_y + crop_h))
    return rotated


def generate_preview(
    sqlite_path: Path,
    output_path: Path,
    zoom: int,
    deskew_degrees: float,
) -> tuple[tuple[int, int], int]:
    """Stitch zoom-level tiles, alpha-trim, deskew, cap long edge to 1200px, and save JPEG."""
    with sqlite3.connect(f"file:{sqlite_path}?mode=ro", uri=True) as db:
        rows = db.execute(
            "SELECT x, y, data FROM tiles WHERE z = ?",
            (zoom,),
        ).fetchall()

    if not rows:
        raise RuntimeError(f"{sqlite_path.name}: no tiles found at zoom {zoom}")

    xs = [r[0] for r in rows]
    ys = [r[1] for r in rows]
    min_x, max_x = min(xs), max(xs)
    min_y, max_y = min(ys), max(ys)

    tile_size = 256
    canvas = Image.new(
        "RGBA",
        ((max_x - min_x + 1) * tile_size, (max_y - min_y + 1) * tile_size),
        (0, 0, 0, 0),
    )

    for x, y, blob in rows:
        with Image.open(io.BytesIO(blob)) as tile_img:
            rgba = tile_img.convert("RGBA")
            canvas.paste(rgba, ((x - min_x) * tile_size, (y - min_y) * tile_size))

    trimmed = _trim_alpha_bounds(canvas, alpha_threshold=20)
    straightened = _deskew_and_trim(trimmed, deskew_degrees)

    # Composite onto a warm paper backdrop so any residual semi-transparent edge pixels stay clean.
    backdrop = Image.new("RGBA", straightened.size, (238, 232, 218, 255))
    composited = Image.alpha_composite(backdrop, straightened).convert("RGB")

    w, h = composited.size
    long_edge = max(w, h)
    if long_edge > PREVIEW_MAX_LONG_EDGE:
        scale = PREVIEW_MAX_LONG_EDGE / long_edge
        new_size = (max(1, round(w * scale)), max(1, round(h * scale)))
        composited = composited.resize(new_size, resample=Image.Resampling.LANCZOS)

    composited.save(
        output_path,
        format="JPEG",
        quality=PREVIEW_JPEG_QUALITY,
        optimize=True,
    )
    return composited.size, output_path.stat().st_size


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--resources-dir",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "Mapfolio" / "Resources",
        help="Path to Mapfolio/Resources directory",
    )
    parser.add_argument(
        "--previews-only",
        action="store_true",
        help="Only regenerate preview JPEGs without modifying SQLite archives",
    )
    args = parser.parse_args()

    res_dir: Path = args.resources_dir
    if not res_dir.is_dir():
        raise SystemExit(f"Resources directory not found: {res_dir}")

    total_before = 0
    total_after = 0

    for map_id, filename, preview_zoom, deskew in BUNDLED_MAPS:
        sqlite_path = res_dir / filename
        if not sqlite_path.exists():
            raise SystemExit(f"Missing SQLite archive: {sqlite_path}")

        if not args.previews_only:
            stats = optimize_archive(sqlite_path)
            total_before += stats["before_bytes"]
            total_after += stats["after_bytes"]
            print(
                f"{filename:22s} "
                f"{stats['before_bytes'] / 1048576:6.2f} MB -> {stats['after_bytes'] / 1048576:6.2f} MB "
                f"(tiles={stats['tile_count']}, reencoded={stats['reencoded']}, "
                f"jpeg={stats['skipped_jpeg']}, webp_already={stats['skipped_webp']}, "
                f"verified={stats['verified_webp_samples']})"
            )

        preview_path = res_dir / f"{map_id}-preview.jpg"
        size, preview_bytes = generate_preview(sqlite_path, preview_path, preview_zoom, deskew)
        print(
            f"  -> {preview_path.name:26s} {size[0]}x{size[1]} ({preview_bytes / 1024:.1f} KB)"
        )

    if not args.previews_only:
        saved = total_before - total_after
        print(
            f"\nSQLite subtotal (4 archives): "
            f"{total_before / 1048576:.2f} MB -> {total_after / 1048576:.2f} MB "
            f"(saved {saved / 1048576:.2f} MB)"
        )


if __name__ == "__main__":
    main()
