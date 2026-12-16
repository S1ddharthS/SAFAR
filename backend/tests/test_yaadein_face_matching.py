from datetime import date, timedelta
from io import BytesIO

import numpy as np
from PIL import Image

from app import face_matching, worker
from app.config import settings
from app.db import SessionLocal
from app.models import TripFaceProfile, utcnow
from app.seed import kerala_plan


def _img_bytes(tag_color: tuple[int, int, int]) -> bytes:
    img = Image.new("RGB", (320, 240), tag_color)
    buf = BytesIO()
    img.save(buf, "JPEG")
    return buf.getvalue()


class _FakeFaceEngine:
    model_version = "fake-sface-eval-v1"

    def __init__(self, behaviors: dict[tuple[int, int, int], tuple[int, list[np.ndarray]]]):
        self.behaviors = behaviors

    def _color_key(self, data: bytes) -> tuple[int, int, int]:
        with Image.open(BytesIO(data)) as im:
            r, g, b = im.convert("RGB").getpixel((10, 10))
        return (round(r / 10) * 10, round(g / 10) * 10, round(b / 10) * 10)

    def detect_people_count(self, image_bytes: bytes) -> int:
        return self.behaviors.get(self._color_key(image_bytes), (0, []))[0]

    def extract_face_embeddings(self, image_bytes: bytes) -> list[np.ndarray]:
        return self.behaviors.get(self._color_key(image_bytes), (0, []))[1]


def _unit(seed_idx: int) -> np.ndarray:
    v = np.zeros(128, dtype=np.float32)
    v[seed_idx] = 1.0
    return v


def test_face_enrollment_encryption_evaluation_and_withdrawal(client, make_user, monkeypatch):
    monkeypatch.setattr(settings, "enable_face_matching", True)
    va = _unit(0)
    vb = _unit(1)
    v_stranger = _unit(2)
    # Ambiguous vector equally close to A and B (cosine ~0.707 each -> margin 0 < 0.08!)
    v_ambig = (va + vb) / np.linalg.norm(va + vb)
    # Slightly noisy vector for A in group lighting (cosine ~0.95 -> margin ~0.65!)
    v_a_group = (0.95 * va + 0.31 * _unit(5))
    v_a_group = v_a_group / np.linalg.norm(v_a_group)

    fake = _FakeFaceEngine({
        (200, 50, 50): (1, [va]),               # A selfie
        (50, 200, 50): (1, [vb]),               # B selfie
        (220, 60, 60): (1, [v_a_group]),        # Clear A photo
        (100, 100, 220): (2, [v_a_group, vb]),  # Group A + B
        (50, 50, 50): (1, [v_stranger]),        # Unknown face
        (120, 120, 120): (1, []),               # Silhouette / person facing away (no face)
        (180, 180, 50): (1, [v_ambig]),         # Ambiguous face
        (20, 150, 200): (0, []),                # Pure scenery (no person, no face)
        (10, 10, 10): (1, [va, vb]),            # Multi-face selfie -> must fail enrollment
    })
    face_matching.set_engine_for_test(fake)
    try:
        a = make_user("Arjun")
        b = make_user("Neha")
        start = date.today()
        trip = client.post(
            "/trips",
            json={"title": "Coorg", "destination": "Coorg", "start_date": start.isoformat(), "end_date": (start + timedelta(days=2)).isoformat(), "plan": kerala_plan(start)},
            headers=a["headers"],
        ).json()
        tid = trip["id"]
        code = client.post(f"/trips/{tid}/invites", headers=a["headers"]).json()["code"]
        client.post(f"/invites/{code}/accept", headers=b["headers"])

        # Consent required
        no_consent = client.put(
            f"/trips/{tid}/album/me/face-profile",
            files={"selfie": ("s.jpg", _img_bytes((200, 50, 50)), "image/jpeg")},
            data={"consent_accepted": "false"},
            headers=a["headers"],
        )
        assert no_consent.status_code == 422

        # Multi-face selfie rejected
        multi = client.put(
            f"/trips/{tid}/album/me/face-profile",
            files={"selfie": ("s.jpg", _img_bytes((10, 10, 10)), "image/jpeg")},
            data={"consent_accepted": "true"},
            headers=a["headers"],
        )
        assert multi.status_code == 422

        # A & B enroll cleanly; template encrypted at rest, GET never exposes template
        assert client.put(
            f"/trips/{tid}/album/me/face-profile",
            files={"selfie": ("s.jpg", _img_bytes((200, 50, 50)), "image/jpeg")},
            data={"consent_accepted": "true"},
            headers=a["headers"],
        ).status_code == 200
        assert client.put(
            f"/trips/{tid}/album/me/face-profile",
            files={"selfie": ("s.jpg", _img_bytes((50, 200, 50)), "image/jpeg")},
            data={"consent_accepted": "true"},
            headers=b["headers"],
        ).status_code == 200

        st = client.get(f"/trips/{tid}/album/me/face-profile", headers=a["headers"]).json()
        assert st["enrolled"] is True and "encrypted_template" not in st
        with SessionLocal() as db:
            prof = db.query(TripFaceProfile).filter(TripFaceProfile.trip_id == tid, TripFaceProfile.member_id == a["id"]).first()
            assert prof is not None
            assert va.tobytes() not in prof.encrypted_template

        # Upload 5 photos: clear A, group A+B, unknown face, silhouette, ambiguous face
        up = client.post(
            f"/trips/{tid}/photos",
            files=[
                ("files", ("a_clear.jpg", _img_bytes((220, 60, 60)), "image/jpeg")),
                ("files", ("ab_group.jpg", _img_bytes((100, 100, 220)), "image/jpeg")),
                ("files", ("stranger.jpg", _img_bytes((50, 50, 50)), "image/jpeg")),
                ("files", ("silhouette.jpg", _img_bytes((120, 120, 120)), "image/jpeg")),
                ("files", ("ambig.jpg", _img_bytes((180, 180, 50)), "image/jpeg")),
            ],
            headers=a["headers"],
        ).json()
        worker.drain_jobs()

        # Suggestions exist ONLY for confident matches; NO PhotoGrants were auto-created!
        assert client.get(f"/trips/{tid}/album/me/gallery", headers=b["headers"]).json()["items"] == []
        rev = client.get(f"/trips/{tid}/photos/review", headers=a["headers"]).json()["items"]
        by_name = {it["id"]: it for it in rev}
        ids = [u["id"] for u in up["uploaded"]]
        p_clear, p_group, p_stranger, p_silh, p_ambig = ids

        assert by_name[p_clear]["suggested_bucket"] == "person"
        assert [s["member_id"] for s in by_name[p_clear]["suggestions"]] == [a["id"]]

        assert by_name[p_group]["suggested_bucket"] == "group"
        assert {s["member_id"] for s in by_name[p_group]["suggestions"]} == {a["id"], b["id"]}

        # Unknown face, silhouette, and ambiguous face NEVER default to scenery -> check_these!
        for pid in (p_stranger, p_silh, p_ambig):
            assert by_name[pid]["suggested_bucket"] == "check_these"
            assert by_name[pid]["suggestions"] == []

        # Confirm p_group manually first, then withdraw B's face profile
        client.put(
            f"/trips/{tid}/photos/{p_group}/audience",
            json={"recipient_ids": [a["id"], b["id"]], "category": "group", "export_allowed": True},
            headers=a["headers"],
        )

        # Evaluate pure analyzer with document tag -> check_these even with 0 faces
        sugg_doc, buck_doc = face_matching.analyze_photo_for_review(
            _img_bytes((20, 150, 200)), ["document"], db_trip := None or type("T", (), {"end_date": None})(), [], {a["id"]}
        )
        assert sugg_doc == [] and buck_doc == "check_these"

        # Withdraw B -> deletes B's template, clears B from pending suggestions, keeps confirmed p_group grant!
        assert client.delete(f"/trips/{tid}/album/me/face-profile", headers=b["headers"]).status_code == 200
        assert client.get(f"/trips/{tid}/album/me/face-profile", headers=b["headers"]).json()["enrolled"] is False
        assert {it["id"] for it in client.get(f"/trips/{tid}/album/me/gallery", headers=b["headers"]).json()["items"]} == {p_group}

        # Expired matching window -> late upload stays manual (no suggestions)
        with SessionLocal() as db:
            prof_a = db.query(TripFaceProfile).filter(TripFaceProfile.trip_id == tid, TripFaceProfile.member_id == a["id"]).first()
            prof_a.expires_at = utcnow() - timedelta(hours=1)
            db.commit()

        late = client.post(
            f"/trips/{tid}/photos",
            files=[("files", ("late.jpg", _img_bytes((220, 60, 60)), "image/jpeg"))],
            headers=a["headers"],
        ).json()
        worker.drain_jobs()
        late_id = late["uploaded"][0]["id"]
        late_rev = next(it for it in client.get(f"/trips/{tid}/photos/review", headers=a["headers"]).json()["items"] if it["id"] == late_id)
        assert late_rev["suggestions"] == [] and late_rev["suggested_bucket"] == "check_these"
    finally:
        face_matching.set_engine_for_test(None)
