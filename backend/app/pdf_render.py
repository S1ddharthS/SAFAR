"""Server-side SAFAR Yaadein photo book PDF renderer using fpdf2."""

from __future__ import annotations

from io import BytesIO
from pathlib import Path

from fpdf import FPDF
from PIL import Image
from sqlalchemy.orm import Session

from app import geo, policy
from app.album_engine import BOOK_STYLES
from app.models import Photo
from app.storage import StorageError, storage

_LORA_PATH = (
    Path(__file__).resolve().parent.parent.parent / "app" / "assets" / "fonts" / "Lora-Variable.ttf"
)


def _hex_rgb(code: str) -> tuple[int, int, int]:
    clean = code.lstrip("#")
    return int(clean[0:2], 16), int(clean[2:4], 16), int(clean[4:6], 16)


def _safe_text(text: str, unicode_font: bool) -> str:
    s = (text or "").replace("\r", " ").replace("\n", " ").strip()
    if unicode_font:
        return s.replace("₹", "INR ")
    # Latin-1 safe fallback for core Helvetica
    s = (
        s.replace("–", "-")
        .replace("—", "-")
        .replace("·", " | ")
        .replace("’", "'")
        .replace("‘", "'")
        .replace("“", '"')
        .replace("”", '"')
        .replace("₹", "INR ")
    )
    return s.encode("latin-1", "replace").decode("latin-1")


def _load_export_image(db: Session, viewer_id: str, photo_id: str) -> tuple[bytes, int, int] | None:
    """Authorize export rights and load stripped image bytes."""
    photo = db.get(Photo, photo_id)
    if not policy.allowed(db, viewer_id, photo, "export"):
        return None
    assert photo is not None
    rel = photo.display_path or photo.thumb_path or photo.file_path
    try:
        raw = storage.read(rel)
        # Always guarantee stripped JPEG bytes even if legacy display_path wasn't materialized yet.
        if not photo.display_path:
            raw = geo.stripped_display_bytes(raw)
        with Image.open(BytesIO(raw)) as img:
            return raw, img.width, img.height
    except (StorageError, Exception):
        return None


def _fit_box(img_w: int, img_h: int, box_w: float, box_h: float) -> tuple[float, float]:
    if img_w <= 0 or img_h <= 0:
        return box_w, box_h
    ratio = min(box_w / img_w, box_h / img_h)
    return img_w * ratio, img_h * ratio


def render_album_pdf(db: Session, viewer_id: str, manifest: dict) -> bytes:
    """Render a SAFAR Yaadein personal photo book PDF from an export-filtered manifest."""
    style = BOOK_STYLES.get(manifest.get("style", ""), BOOK_STYLES["ink_amber"])
    paper = _hex_rgb(style["paper"])
    surface = _hex_rgb(style["surface"])
    ink = _hex_rgb(style["ink"])
    muted = _hex_rgb(style["muted"])
    accent = _hex_rgb(style["accent"])
    secondary = _hex_rgb(style["secondary"])

    pdf = FPDF(orientation="P", unit="mm", format="A4")
    pdf.set_auto_page_break(auto=False)
    unicode_font = False
    if _LORA_PATH.is_file():
        try:
            pdf.add_font("SafarSerif", "", str(_LORA_PATH))
            pdf.add_font("SafarSerif", "B", str(_LORA_PATH))
            pdf.add_font("SafarSerif", "I", str(_LORA_PATH))
            unicode_font = True
        except Exception:
            unicode_font = False

    serif = "SafarSerif" if unicode_font else "Helvetica"
    sans = "SafarSerif" if unicode_font else "Helvetica"

    def txt(value: str) -> str:
        return _safe_text(value, unicode_font)

    def paint_bg() -> None:
        pdf.set_fill_color(*paper)
        pdf.rect(0, 0, 210, 297, style="F")

    def draw_photo(photo_id: str, x: float, y: float, w: float, h: float, caption: str = "", contain: bool = False) -> float:
        loaded = _load_export_image(db, viewer_id, photo_id)
        pdf.set_fill_color(*surface)
        pdf.set_draw_color(*muted)
        pdf.set_line_width(0.2)
        pdf.rect(x, y, w, h, style="FD")
        if loaded is not None:
            raw, iw, ih = loaded
            if contain:
                dw, dh = _fit_box(iw, ih, w - 4, h - 4)
                dx = x + (w - dw) / 2
                dy = y + (h - dh) / 2
            else:
                dw, dh = _fit_box(iw, ih, w, h)
                dx = x + (w - dw) / 2
                dy = y + (h - dh) / 2
            pdf.image(BytesIO(raw), x=dx, y=dy, w=dw, h=dh)
        bottom = y + h
        if caption:
            pdf.set_xy(x, bottom + 2)
            pdf.set_font(sans, "I", 8.5)
            pdf.set_text_color(*muted)
            pdf.multi_cell(w, 4, txt(caption))
            bottom = pdf.get_y()
        return bottom

    # ---- Cover page
    cover = manifest.get("cover") or {}
    pdf.add_page()
    paint_bg()
    pdf.set_fill_color(*accent)
    pdf.rect(18, 18, 174, 1.2, style="F")
    pdf.set_xy(18, 25)
    pdf.set_font(sans, "B", 10)
    pdf.set_text_color(*accent)
    pdf.cell(174, 6, txt("SAFAR YAADEIN"))

    cover_pid = cover.get("photo_id")
    if cover_pid:
        draw_photo(cover_pid, 18, 36, 174, 162, contain=True)

    pdf.set_xy(18, 210)
    pdf.set_font(serif, "B", 26)
    pdf.set_text_color(*ink)
    pdf.multi_cell(174, 11, txt(cover.get("title") or "Journey"))

    pdf.set_xy(18, pdf.get_y() + 2)
    pdf.set_font(sans, "I", 13)
    pdf.set_text_color(*secondary)
    pdf.multi_cell(174, 7, txt(cover.get("subtitle") or ""))

    if cover.get("dates"):
        pdf.set_xy(18, pdf.get_y() + 3)
        pdf.set_font(sans, "", 10)
        pdf.set_text_color(*muted)
        pdf.cell(174, 6, txt(cover["dates"]))

    # ---- Chapters
    chapters = manifest.get("chapters") or []
    for idx, ch in enumerate(chapters, start=1):
        pdf.add_page()
        paint_bg()
        y = 18.0
        pdf.set_xy(18, y)
        pdf.set_font(sans, "B", 9.5)
        pdf.set_text_color(*accent)
        eyebrow = f"STOP {idx}" if not ch.get("is_shared_section") else "SHARED MOMENTS"
        if ch.get("caption"):
            eyebrow = f"{eyebrow}  ·  {ch['caption']}"
        pdf.cell(174, 5, txt(eyebrow))
        y += 7

        pdf.set_xy(18, y)
        pdf.set_font(serif, "B", 20)
        pdf.set_text_color(*ink)
        pdf.multi_cell(174, 8.5, txt(ch.get("title") or f"Chapter {idx}"))
        y = pdf.get_y() + 2

        if ch.get("story"):
            pdf.set_xy(18, y)
            pdf.set_font(sans, "", 10.5)
            pdf.set_text_color(*muted)
            pdf.multi_cell(174, 5.2, txt(ch["story"]))
            y = pdf.get_y() + 4

        if ch.get("note"):
            pdf.set_fill_color(*surface)
            pdf.set_draw_color(*accent)
            pdf.set_xy(20, y)
            pdf.set_font(serif, "I", 10)
            pdf.set_text_color(*ink)
            pdf.multi_cell(170, 5.5, txt(f'"{ch["note"]}"'), border="L", fill=True)
            y = pdf.get_y() + 5

        photos = ch.get("photos") or []
        layout = ch.get("layout", "hero")
        i = 0
        while i < len(photos):
            if y > 220:
                pdf.add_page()
                paint_bg()
                y = 20.0

            remaining = len(photos) - i
            if layout in {"diptych", "comparison"} and remaining >= 2:
                b1 = draw_photo(photos[i]["photo_id"], 18, y, 84, 72, photos[i].get("caption", ""), contain=True)
                b2 = draw_photo(photos[i + 1]["photo_id"], 108, y, 84, 72, photos[i + 1].get("caption", ""), contain=True)
                y = max(b1, b2) + 8
                i += 2
            elif layout in {"trio", "film_strip", "curated_strip"} and remaining >= 3:
                w3 = 55.0
                b_max = y
                for k in range(3):
                    bk = draw_photo(
                        photos[i + k]["photo_id"],
                        18 + k * (w3 + 4.5),
                        y,
                        w3,
                        55,
                        photos[i + k].get("caption", ""),
                        contain=True,
                    )
                    b_max = max(b_max, bk)
                y = b_max + 8
                i += 3
            elif layout == "together_frame":
                y = draw_photo(photos[i]["photo_id"], 22, y, 166, 98, photos[i].get("caption", ""), contain=True) + 8
                i += 1
            else:
                h = 108 if (i == 0 and layout in {"hero", "hero_details"}) else 84
                y = draw_photo(photos[i]["photo_id"], 18, y, 174, h, photos[i].get("caption", ""), contain=True) + 8
                i += 1

    # ---- Postcard
    postcard = manifest.get("postcard")
    if postcard and postcard.get("photo_id"):
        pdf.add_page()
        paint_bg()
        pdf.set_xy(18, 22)
        pdf.set_font(sans, "B", 10)
        pdf.set_text_color(*accent)
        pdf.cell(174, 6, txt("POSTCARD FROM THE ROAD"))

        y = draw_photo(postcard["photo_id"], 18, 32, 174, 120, contain=True) + 12

        stops = [str(s) for s in (postcard.get("stops") or []) if s]
        if stops:
            pdf.set_draw_color(*accent)
            pdf.set_line_width(0.8)
            line_y = y + 4
            pdf.line(24, line_y, 186, line_y)
            step = 162.0 / max(len(stops) - 1, 1)
            for idx, name in enumerate(stops[:6]):
                cx = 24.0 + (idx * step if len(stops) > 1 else 81.0)
                pdf.set_fill_color(*accent)
                pdf.ellipse(cx - 1.8, line_y - 1.8, 3.6, 3.6, style="F")
                pdf.set_xy(max(14.0, cx - 16), line_y + 4)
                pdf.set_font(sans, "", 7.5)
                pdf.set_text_color(*muted)
                pdf.multi_cell(32, 3.5, txt(name[:26]), align="C")
            y = line_y + 18

        pdf.set_xy(18, max(y, 195))
        pdf.set_font(serif, "I", 15)
        pdf.set_text_color(*ink)
        pdf.multi_cell(174, 8, txt(postcard.get("closing_line") or ""))

    return bytes(pdf.output())
