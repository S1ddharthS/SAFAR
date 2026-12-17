"""Exercise the sibling API in-process. Use only temporary demo data."""
import json
import os
from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'backend'))
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    os.environ.update(
        DATABASE_URL='sqlite:///' + (root / 'test.db').as_posix(),
        UPLOAD_DIR=str(root / 'uploads'), MODEL_DIR=str(root / 'models'),
        SUPABASE_URL='', SUPABASE_SERVICE_KEY='', ENABLE_VISION='false',
        ENABLE_COVERS='false', ENABLE_GEOCODING='false', SEED_DEMO='true',
        ENABLE_EMBEDDED_WORKER='false', ENABLE_FACE_MATCHING='false', ALLOW_DEMO_ACCOUNTS='true',
        OLLAMA_URL='http://127.0.0.1:9', GEMINI_API_KEY='', UNSPLASH_ACCESS_KEY='',
        JWT_SECRET='temporary-test-key-for-local-integration-only',
    )
    from app.main import app, engine
    from app.seed import DEMO_PASSWORD
    from fastapi.testclient import TestClient
    with TestClient(app) as api:
        assert engine.dialect.name == 'sqlite'
        login = api.post('/auth/login', json={'email':'arjun@safar.app','password':DEMO_PASSWORD})
        api.headers.update({'Authorization':'Bearer ' + login.json()['token']})
        trips = api.get('/trips').json()
        trip = next(t for t in trips if t['my_role'] == 'owner' and t['has_plan'])
        base = '/trips/' + trip['id']
        api.post(base + '/expenses', json={'amount':210,'title':'Bus'}).raise_for_status()
        api.post(base + '/checklist', json={'text':'Carry ID'}).raise_for_status()
        api.post(base + '/messages', json={'text':'Ready for the trip'}).raise_for_status()
        data = {'/trips':trips}
        for url in ['/me','/me/safety','/me/notifications','/me/join-requests','/me/invitations','/explore'] + [
            base + path for path in ['', '/expenses','/expenses/balances','/checklist','/messages?limit=200',
                '/live','/check-ins','/photos','/album/me','/proposals','/matches','/join-requests']
        ]:
            response = api.get(url)
            response.raise_for_status()
            data[url] = response.json()
        print(json.dumps({'base':base, 'data':data}))
    engine.dispose()
