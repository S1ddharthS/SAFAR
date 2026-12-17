"""Optional trip-only local face matching and scene/person triage.

Privacy & safety invariants:
- Never sends face data or selfies to any text-generation / cloud LLM service.
- Source selfies are processed in-memory only and discarded immediately.
- Face templates are encrypted at rest with Fernet (AES-CBC + HMAC-SHA256)
  and scoped strictly to consenting members of a single trip within its matching window.
- Ambiguous, partial, low-score, unknown-face, document/screen, or person-without-face
  detections stay in `check_these` and NEVER default to `scenery`.
- Suggestions NEVER create PhotoGrant rows; only explicit uploader confirmation grants access.
"""

from __future__ import annotations

import base64
import hashlib
import logging
from datetime import datetime, timedelta
from typing import Protocol

import numpy as np
from cryptography.fernet import Fernet, InvalidToken

from app.config import settings
from app.models import Trip, TripFaceProfile, utcnow

log = logging.getLogger("safar.face")

CONSENT_VERSION = "v1"
MODEL_VERSION = "sface-yunet-2023"

# Tuned cosine similarity thresholds for 128-d SFace L2-normalized embeddings.
MIN_FACE_SCORE = 0.42
MIN_FACE_MARGIN = 0.08

_YUNET_URL = (
    "https://github.com/opencv/opencv_zoo/raw/main/models/face_detection_yunet/"
    "face_detection_yunet_2023mar.onnx"
)
_SFACE_URL = (
    "https://github.com/opencv/opencv_zoo/raw/main/models/face_recognition_sface/"
    "face_recognition_sface_2021dec.onnx"
)

_DOCUMENT_TAGS = {"document", "ticket", "receipt", "screen", "airport"}
_PERSON_TAGS = {"group photo", "selfie", "portrait"}
_SCENERY_SAFE_TAGS = {
    "beach", "mountains", "waterfall", "lake", "river", "backwaters", "forest",
    "tea plantation", "desert", "snow", "sunset", "sunrise", "night city lights",
    "temple", "church", "mosque", "fort", "palace", "museum", "street", "market",
    "food", "street food", "cafe", "hotel room", "swimming pool", "boat", "train",
    "road trip", "wildlife", "flowers", "architecture",
}


class FaceEnrollmentError(ValueError):
    pass


class FaceEngineProtocol(Protocol):
    model_version: str

    def detect_people_count(self, image_bytes: bytes) -> int: ...

    def extract_face_embeddings(self, image_bytes: bytes) -> list[np.ndarray]: ...


def _fernet() -> Fernet:
    raw_secret = settings.face_template_key or settings.jwt_secret
    digest = hashlib.sha256(f"safar-yaadein-face-v1:{raw_secret}".encode("utf-8")).digest()
    return Fernet(base64.urlsafe_b64encode(digest))


def encrypt_template(vec: np.ndarray) -> bytes:
    arr = np.asarray(vec, dtype=np.float32).reshape(-1)
    norm = float(np.linalg.norm(arr))
    if norm > 0:
        arr = arr / norm
    return _fernet().encrypt(arr.tobytes())


def decrypt_template(blob: bytes) -> np.ndarray | None:
    try:
        raw = _fernet().decrypt(blob)
        arr = np.frombuffer(raw, dtype=np.float32)
        if arr.size == 0:
            return None
        norm = float(np.linalg.norm(arr))
        return arr / norm if norm > 0 else None
    except (InvalidToken, ValueError):
        return None


class _LocalOpenCVFaceEngine:
    model_version = MODEL_VERSION

    def __init__(self) -> None:
        self._loaded = False
        self._failed = False
        self._detector = None
        self._recognizer = None
        self._hog = None

    def _ensure_hog(self):
        if self._hog is None:
            import cv2

            hog = cv2.HOGDescriptor()
            hog.setSVMDetector(cv2.HOGDescriptor_getDefaultPeopleDetector())
            self._hog = hog
        return self._hog

    def _ensure_face_models(self) -> bool:
        if self._loaded or self._failed:
            return self._loaded
        if not settings.enable_face_matching or not settings.enable_vision:
            self._failed = True
            return False
        try:
            import cv2
            import httpx

            yunet_path = settings.model_dir / "face_detection_yunet_2023mar.onnx"
            sface_path = settings.model_dir / "face_recognition_sface_2021dec.onnx"
            for url, path in ((_YUNET_URL, yunet_path), (_SFACE_URL, sface_path)):
                if not path.exists():
                    resp = httpx.get(url, follow_redirects=True, timeout=60.0)
                    resp.raise_for_status()
                    path.write_bytes(resp.content)
            self._detector = cv2.FaceDetectorYN.create(str(yunet_path), "", (320, 320), 0.75, 0.3, 50)
            self._recognizer = cv2.FaceRecognizerSF.create(str(sface_path), "")
            self._loaded = True
        except Exception as exc:
            log.info("Local face matching models unavailable, keeping manual review: %s", exc)
            self._failed = True
        return self._loaded

    def _decode_bgr(self, image_bytes: bytes):
        import cv2

        arr = np.frombuffer(image_bytes, dtype=np.uint8)
        img = cv2.imdecode(arr, cv2.IMREAD_COLOR)
        if img is None:
            return None
        h, w = img.shape[:2]
        max_side = max(h, w)
        if max_side > 1024:
            scale = 1024.0 / max_side
            img = cv2.resize(img, (int(w * scale), int(h * scale)), interpolation=cv2.INTER_AREA)
        return img

    def detect_people_count(self, image_bytes: bytes) -> int:
        if not settings.enable_face_matching:
            return 0
        try:
            img = self._decode_bgr(image_bytes)
            if img is None:
                return 0
            h, w = img.shape[:2]
            if w < 64 or h < 128:
                return 0
            hog = self._ensure_hog()
            rects, weights = hog.detectMultiScale(
                img, winStride=(8, 8), padding=(8, 8), scale=1.05
            )
            if weights is None or len(rects) == 0:
                return 0
            return sum(1 for wt in np.ravel(weights) if float(wt) >= 0.6)
        except Exception:
            return 0

    def extract_face_embeddings(self, image_bytes: bytes) -> list[np.ndarray]:
        if not self._ensure_face_models():
            return []
        img = self._decode_bgr(image_bytes)
        if img is None:
            return []
        h, w = img.shape[:2]
        self._detector.setInputSize((w, h))
        _, faces = self._detector.detect(img)
        if faces is None or len(faces) == 0:
            return []
        embeddings: list[np.ndarray] = []
        for face in faces:
            aligned = self._recognizer.alignCrop(img, face)
            feat = self._recognizer.feature(aligned).reshape(-1).astype(np.float32)
            norm = float(np.linalg.norm(feat))
            if norm > 0:
                embeddings.append(feat / norm)
        return embeddings


_engine: FaceEngineProtocol = _LocalOpenCVFaceEngine()


def set_engine_for_test(engine: FaceEngineProtocol | None) -> None:
    global _engine
    _engine = engine if engine is not None else _LocalOpenCVFaceEngine()


def matching_window_end(trip: Trip, now: datetime | None = None) -> datetime:
    now = now or utcnow()
    if trip.end_date is not None:
        return datetime.combine(trip.end_date, datetime.max.time()).replace(microsecond=0) + timedelta(days=7)
    return now + timedelta(days=30)


def is_within_matching_window(trip: Trip, profile_expires_at: datetime, now: datetime | None = None) -> bool:
    now = now or utcnow()
    return now <= profile_expires_at and now <= matching_window_end(trip, now)


def enroll_selfie_template(selfie_bytes: bytes) -> tuple[bytes, str]:
    """Extract and encrypt a single-face template from an in-memory selfie."""
    embeddings = _engine.extract_face_embeddings(selfie_bytes)
    if len(embeddings) == 0:
        raise FaceEnrollmentError("No clear face detected in selfie. Try bright lighting facing the camera.")
    if len(embeddings) > 1:
        raise FaceEnrollmentError("Multiple faces detected. Please use a solo selfie.")
    return encrypt_template(embeddings[0]), getattr(_engine, "model_version", MODEL_VERSION)


def match_face_embedding(
    face_vec: np.ndarray,
    candidates: list[tuple[str, np.ndarray]],
    min_score: float = MIN_FACE_SCORE,
    min_margin: float = MIN_FACE_MARGIN,
) -> tuple[str, float] | None:
    """Match one detected face against trip-scoped consenting templates with score & margin checks."""
    if not candidates:
        return None
    norm = float(np.linalg.norm(face_vec))
    if norm <= 0:
        return None
    q = face_vec / norm
    scored = sorted(
        ((member_id, float(np.dot(q, tmpl))) for member_id, tmpl in candidates),
        key=lambda item: item[1],
        reverse=True,
    )
    best_id, best_score = scored[0]
    second_score = scored[1][1] if len(scored) > 1 else -1.0
    if best_score < min_score:
        return None
    if len(scored) > 1 and (best_score - second_score) < min_margin:
        return None
    return best_id, round(best_score, 3)


def analyze_photo_for_review(
    image_bytes: bytes,
    tags: list[str],
    trip: Trip,
    profiles: list[TripFaceProfile],
    active_member_ids: set[str],
) -> tuple[list[dict], str]:
    """Produce non-binding suggested recipients and a review bucket.

    Returns (suggestions, suggested_bucket) where bucket is one of:
    'person' | 'group' | 'scenery' | 'check_these'.
    """
    tag_set = {str(t).lower() for t in (tags or [])}
    if tag_set & _DOCUMENT_TAGS:
        return [], "check_these"

    now = utcnow()
    candidates: list[tuple[str, np.ndarray]] = []
    for prof in profiles:
        if prof.member_id not in active_member_ids:
            continue
        if not is_within_matching_window(trip, prof.expires_at, now):
            continue
        vec = decrypt_template(prof.encrypted_template)
        if vec is not None:
            candidates.append((prof.member_id, vec))

    people_count = 0
    face_vecs: list[np.ndarray] = []
    model_failed = False
    if settings.enable_face_matching:
        try:
            people_count = _engine.detect_people_count(image_bytes)
            face_vecs = _engine.extract_face_embeddings(image_bytes)
        except Exception as exc:
            log.warning("Face/person triage failed: %s", exc)
            model_failed = True

    if model_failed:
        return [], "check_these"

    # Match faces locally if consenting templates exist.
    matched: dict[str, dict] = {}
    unresolved_faces = 0
    for vec in face_vecs:
        hit = match_face_embedding(vec, candidates) if candidates else None
        if hit is None:
            unresolved_faces += 1
        else:
            mid, score = hit
            prev = matched.get(mid)
            if prev is None or score > prev["score"]:
                matched[mid] = {"member_id": mid, "score": score, "source": "face"}

    suggestions = sorted(matched.values(), key=lambda x: x["score"], reverse=True)

    # Safety rules: silhouettes, unknown faces, partial/ambiguous matches, or person tags without
    # full confident resolution must NEVER default to scenery.
    if unresolved_faces > 0 or (people_count > len(matched)) or (tag_set & _PERSON_TAGS and not matched):
        return suggestions, "check_these"

    if len(matched) == 1 and people_count <= 1:
        return suggestions, "person"
    if len(matched) >= 2:
        return suggestions, "group"

    # Only categorize as scenery when zero people/faces were detected and scene tags are confident.
    if people_count == 0 and len(face_vecs) == 0 and (tag_set & _SCENERY_SAFE_TAGS):
        return [], "scenery"

    return suggestions, "check_these"
