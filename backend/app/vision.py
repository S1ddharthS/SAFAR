"""Local photo analysis on the laptop GPU (falls back to CPU).

- Sharpness / exposure: OpenCV, no model.
- Embedding: OpenAI CLIP ViT-B/32 via open_clip (~600 MB download on first use).
- Aesthetic 1-10: LAION aesthetic linear head on the CLIP embedding; if it can't be
  downloaded, a CLIP zero-shot "good photo vs bad photo" score is used instead.
- Scene tags: CLIP zero-shot against SCENE_LABELS.
- Near-duplicates: cosine similarity of embeddings.
"""

from __future__ import annotations

import logging
import threading
from pathlib import Path

import numpy as np

from app.config import settings

log = logging.getLogger("safar.vision")

SCENE_LABELS = [
    "beach", "mountains", "waterfall", "lake", "river", "backwaters", "forest", "tea plantation",
    "desert", "snow", "sunset", "sunrise", "night city lights", "temple", "church", "mosque", "fort",
    "palace", "museum", "street", "market", "food", "street food", "cafe", "hotel room",
    "swimming pool", "boat", "train", "road trip", "airport", "group photo", "selfie", "portrait",
    "wildlife", "flowers", "architecture", "festival", "shopping", "hiking", "camping",
]

_AESTHETIC_URL = (
    "https://github.com/LAION-AI/aesthetic-predictor/raw/main/sa_0_4_vit_b_32_linear.pth"
)
BLUR_THRESHOLD = 60.0  # Laplacian variance on a 512px image
DUPLICATE_COSINE = 0.95  # CLIP B/32: bursts/re-shots ~0.96+, different shots of one scene ~0.85-0.93


class _Engine:
    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.loaded = False
        self.failed = False
        self.device = "cpu"
        self.model = None
        self.preprocess = None
        self.text_features = None
        self.quality_features = None
        self.aesthetic_head = None

    def load(self) -> bool:
        if self.loaded or self.failed:
            return self.loaded
        if not settings.enable_vision:
            self.failed = True
            return False
        try:
            import open_clip
            import torch

            self.device = "cuda" if torch.cuda.is_available() else "cpu"
            model, _, preprocess = open_clip.create_model_and_transforms(
                "ViT-B-32-quickgelu", pretrained="openai", cache_dir=str(settings.model_dir)
            )
            model = model.to(self.device).eval()
            if self.device == "cuda":
                model = model.half()
            tokenizer = open_clip.get_tokenizer("ViT-B-32-quickgelu")
            with torch.no_grad():
                prompts = [f"a travel photo of {label}" for label in SCENE_LABELS]
                tf = model.encode_text(tokenizer(prompts).to(self.device)).float()
                self.text_features = tf / tf.norm(dim=-1, keepdim=True)
                qp = [
                    "a stunning, sharp, well composed professional travel photograph",
                    "a blurry, dark, badly framed, low quality snapshot",
                ]
                qf = model.encode_text(tokenizer(qp).to(self.device)).float()
                self.quality_features = qf / qf.norm(dim=-1, keepdim=True)
            self.model, self.preprocess = model, preprocess
            self.aesthetic_head = self._load_aesthetic(torch)
            self.loaded = True
            log.info("Vision ready on %s (aesthetic head: %s)", self.device, self.aesthetic_head is not None)
        except Exception as exc:
            log.warning("Vision models unavailable, using basic analysis only: %s", exc)
            self.failed = True
        return self.loaded

    def _load_aesthetic(self, torch):
        path = settings.model_dir / "sa_0_4_vit_b_32_linear.pth"
        try:
            if not path.exists():
                import httpx

                resp = httpx.get(_AESTHETIC_URL, follow_redirects=True, timeout=60)
                resp.raise_for_status()
                path.write_bytes(resp.content)
            head = torch.nn.Linear(512, 1)
            head.load_state_dict(torch.load(path, map_location="cpu"))
            return head.to(self.device).eval()
        except Exception as exc:
            log.info("Aesthetic head not available (%s); using zero-shot quality score", exc)
            return None


_engine = _Engine()


def status() -> dict:
    return {
        "enabled": settings.enable_vision,
        "loaded": _engine.loaded,
        "device": _engine.device if _engine.loaded else None,
        "aesthetic_model": "laion-linear" if _engine.aesthetic_head is not None else "zero-shot",
    }


def warm_up() -> None:
    with _engine.lock:
        _engine.load()


def _basic_quality(path: "Path | bytes") -> tuple[float, float]:
    """Return (sharpness, brightness) using OpenCV."""
    import cv2

    if isinstance(path, (bytes, bytearray)):
        data = np.frombuffer(path, dtype=np.uint8)
    else:
        data = np.fromfile(str(path), dtype=np.uint8)
    img = cv2.imdecode(data, cv2.IMREAD_GRAYSCALE)
    if img is None:
        return 0.0, 0.0
    h, w = img.shape[:2]
    scale = 512.0 / max(h, w)
    if scale < 1:
        img = cv2.resize(img, (int(w * scale), int(h * scale)), interpolation=cv2.INTER_AREA)
    sharpness = float(cv2.Laplacian(img, cv2.CV_64F).var())
    brightness = float(img.mean())
    return sharpness, brightness


def analyze(path: "Path | bytes") -> dict:
    """Analyse one image. Always returns a result, even without the GPU models."""
    sharpness, brightness = _basic_quality(path)
    bad_exposure = brightness < 35 or brightness > 235
    result = {
        "sharpness": sharpness,
        "brightness": brightness,
        "is_blurry": sharpness < BLUR_THRESHOLD or bad_exposure,
        "aesthetic": _fallback_aesthetic(sharpness, brightness),
        "tags": [],
        "embedding": None,
    }
    with _engine.lock:
        if not _engine.load():
            return result
        try:
            import torch
            from PIL import Image, ImageOps

            from io import BytesIO

            src = BytesIO(path) if isinstance(path, (bytes, bytearray)) else path
            with Image.open(src) as img:
                img = ImageOps.exif_transpose(img).convert("RGB")
                tensor = _engine.preprocess(img).unsqueeze(0).to(_engine.device)
            if _engine.device == "cuda":
                tensor = tensor.half()
            with torch.no_grad():
                feat = _engine.model.encode_image(tensor).float()
                feat = feat / feat.norm(dim=-1, keepdim=True)
                if _engine.aesthetic_head is not None:
                    score = float(_engine.aesthetic_head(feat).item())
                else:
                    logits = 100.0 * feat @ _engine.quality_features.T
                    good = float(logits.softmax(dim=-1)[0, 0].item())
                    score = 2.0 + 7.0 * good
                probs = (100.0 * feat @ _engine.text_features.T).softmax(dim=-1)[0]
                top = torch.topk(probs, 3)
            tags = [
                SCENE_LABELS[i]
                for p, i in zip(top.values.tolist(), top.indices.tolist())
                if p >= 0.08
            ]
            # Blurry or badly exposed shots lose points even if the scene is pretty.
            if result["is_blurry"]:
                score -= 1.5
            result.update(
                aesthetic=float(max(1.0, min(10.0, score))),
                tags=tags,
                embedding=feat.cpu().numpy().astype(np.float16).tobytes(),
            )
        except Exception as exc:
            log.warning("Vision analysis failed for %s: %s", getattr(path, "name", "bytes"), exc)
    return result


def _fallback_aesthetic(sharpness: float, brightness: float) -> float:
    sharp = min(sharpness / 400.0, 1.0)
    exposure = 1.0 - min(abs(brightness - 125.0) / 125.0, 1.0)
    return round(3.0 + 4.0 * sharp + 2.0 * exposure, 2)


def to_vector(blob: bytes | None) -> np.ndarray | None:
    if not blob:
        return None
    return np.frombuffer(blob, dtype=np.float16).astype(np.float32)


def remove_near_duplicates(photos: list, threshold: float = DUPLICATE_COSINE) -> list:
    """Keep the best-scored photo of every group of near-identical shots."""
    kept: list = []
    kept_vecs: list[np.ndarray] = []
    for photo in sorted(photos, key=lambda p: p.aesthetic, reverse=True):
        vec = to_vector(photo.embedding)
        if vec is not None and any(float(vec @ other) >= threshold for other in kept_vecs):
            continue
        kept.append(photo)
        if vec is not None:
            kept_vecs.append(vec)
    return kept
