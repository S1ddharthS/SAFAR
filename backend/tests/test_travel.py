from datetime import date, timedelta
from app.seed import kerala_plan


def setup_trip(client, make_user):
    a,b,c = [make_user(n) for n in ("Lead","Driver","Walker")]
    start = date.today()
    tid = client.post("/trips", json={"title":"Tour","destination":"Kerala","start_date":str(start),
        "end_date":str(start+timedelta(days=3)), "plan":kerala_plan(start)}, headers=a["headers"]).json()["id"]
    path = "/trips/" + tid
    for m in [b,c]:
        code = client.post(path+"/invites",headers=a["headers"]).json()["code"]
        client.post("/invites/"+code+"/accept",headers=m["headers"]).raise_for_status()
    return path,a,b,c


def test_group_roles_and_pins(client,make_user):
    p,a,b,c=setup_trip(client,make_user)
    def edit(who,action,**kw):
        return client.post(p+"/coordination",json=dict(action=action,**kw), headers=who["headers"])
    assert edit(b,"leader",target=b["id"]).status_code==403
    edit(a,"team",target=c["id"],value="Walkers").raise_for_status()
    edit(a,"leader",target=b["id"]).raise_for_status()
    client.post(p+"/start",headers=a["headers"]).raise_for_status()
    assert client.post(p+"/stops/1/0/reach",headers=a["headers"]).status_code==409
    client.post(p+"/stops/1/0/reach",headers=b["headers"]).raise_for_status()
    assert client.get(p+"/live",headers=c["headers"]).json()["current_index"] is None
    assert client.get(p+"/live",headers=a["headers"]).json()["current_index"]==0
    edit(a,"deputy",target=a["id"],value="yes").raise_for_status()
    client.post(p+"/stops/1/0/leave",headers=a["headers"]).raise_for_status()
    edit(b,"pin",lat=10,lon=76).raise_for_status()
    edit(b,"reaction",value="Waiting").raise_for_status()
    data=client.get(p+"/dashboard",headers=c["headers"]).json()
    assert any(m["pin"] and m["reaction"]=="Waiting" for m in data["members"])
    edit(b,"stop_pin").raise_for_status()
    assert not any(m["pin"] for m in client.get(p+"/dashboard",headers=c["headers"]).json()["members"])


def test_schedule_and_expense_retry(client,make_user):
    p,a,b,c=setup_trip(client,make_user)
    data=client.get(p+"/dashboard?day=1",headers=a["headers"]).json()
    body={"version":data["revision"],"delay":20,"fixed":[0]}
    url=p+"/days/1/schedule"
    preview=client.post(url,json=body,headers=a["headers"]).json()
    assert preview["items"][0]["time"]==preview["items"][0]["before"]
    assert client.post(url,json=body,headers=b["headers"]).status_code==403
    body["apply"]=True
    client.post(url,json=body,headers=a["headers"]).raise_for_status()
    assert client.post(url,json=body,headers=a["headers"]).status_code==409
    updated=client.get(p+"/dashboard?day=1",headers=a["headers"]).json()
    assert updated["can_undo"]
    client.post(url,json={"version":updated["revision"],"undo":True},headers=a["headers"]).raise_for_status()
    restored=client.get(p+"/dashboard?day=1",headers=a["headers"]).json()
    assert restored["revision"]==data["revision"] and not restored["can_undo"]
    alt=kerala_plan(date.today())["days"][1]["items"][0]
    body.update(apply=False,replacements={"0":alt})
    assert client.post(url,json=body,headers=a["headers"]).status_code==409
    body.update(fixed=[])
    client.post(url,json=body,headers=a["headers"]).raise_for_status()
    for _ in range(2):
        client.post(p+"/expenses",json={"title":"Lunch","request_id":"lunch_123","amount":300},headers=b["headers"]).raise_for_status()
    assert client.get(p+"/dashboard",headers=a["headers"]).json()["spent"]==300


def test_private_bookings(client,make_user):
    p,a,b,c=setup_trip(client,make_user)
    url=p+"/documents"
    for shared in (False,True):
        r=client.post(url,data={"title":"Ticket","shared":shared},files={"file":("ticket.pdf",b"%PDF-1.4")},headers=a["headers"])
        r.raise_for_status()
        doc=url+"/"+r.json()["id"]
        assert client.get(doc,headers=b["headers"]).status_code==(200 if shared else 404)
        assert client.delete(doc,headers=b["headers"]).status_code==404
        assert client.delete(doc,headers=a["headers"]).status_code==204


def test_private_money_wallet_and_percent(client,make_user):
    p,a,b,c=setup_trip(client,make_user)
    def pay(person, **fields):
        return client.post(p+"/expenses",headers=person["headers"],json={"amount":99.99,"title":"Tea",**fields})
    r=pay(b,scope="personal")
    r.raise_for_status()
    assert not client.get(p+"/expenses",headers=a["headers"]).json()["items"]
    assert client.delete("/expenses/"+r.json()["id"],headers=a["headers"]).status_code==404
    assert pay(a,scope="withdrawal").status_code==409
    pay(b,scope="deposit").raise_for_status()
    assert pay(b,scope="withdrawal").status_code==403
    pay(a,scope="withdrawal").raise_for_status()
    r=pay(a,percentages={a["id"]:50,b["id"]:50})
    r.raise_for_status()
    assert round(sum(s["amount"] for s in r.json()["shares"]),2)==99.99
    assert pay(a,percentages={a["id"]:90}).status_code==422
    data=client.get(p+"/expenses/balances",headers=b["headers"]).json()
    assert data["personal"]==99.99 and data["total"]==199.98 and data["wallet"]==0


def test_socket_refresh_and_auth(client,make_user):
    p,a,b,c=setup_trip(client,make_user)
    token=a["headers"]["Authorization"].split()[1]
    with client.websocket_connect(p+"/updates") as ws:
        ws.send_text(token)
        assert ws.receive_text()=="ready"
        client.post(p+"/coordination",headers=b["headers"],json={"action":"reaction","value":"Ready"}).raise_for_status()
        assert ws.receive_text()=="refresh"
    with client.websocket_connect(p+"/updates") as ws:
        ws.send_text("invalid")
        assert ws.receive()["code"]==1008


def test_receipt_requires_consent(client,make_user,monkeypatch):
    import io
    from PIL import Image
    from app import ai
    p,a,_,_=setup_trip(client,make_user)
    buf=io.BytesIO()
    Image.new("RGB",(16,16)).save(buf,"PNG")
    files={"file":("bill.png",buf.getvalue(),"image/png")}
    def scan(prompt, schema, instruction, images, temperature):
        assert images[0].startswith(b"\xff\xd8")
        return schema(title="Cafe",amount=170), "mock"
    monkeypatch.setattr(ai,"generate",scan)
    assert client.post(p+"/receipt",files=files,headers=a["headers"]).status_code==422
    result=client.post(p+"/receipt",files=files,data={"consent":"true"},headers=a["headers"])
    assert result.json()["amount"]==170


def test_edit_itinerary_and_close_invites(client,make_user):
    p,a,b,_=setup_trip(client,make_user)
    h=a["headers"]
    trip=client.get(p,headers=h).json()
    edits=[dict(d["items"][0],day=d["day"],index=0,tip="Bring water",est_cost=45)
           for d in trip["plan"]["days"][:2]]
    edits[0]["name"]="New cafe"
    body={"version":trip["plan_version"],"edits":edits}
    assert client.patch(p+"/itinerary",json=body,headers=b["headers"]).status_code==403
    client.patch(p+"/itinerary",json=body,headers=h).raise_for_status()
    assert client.patch(p+"/itinerary",json=body,headers=h).status_code==409
    saved=client.get(p,headers=h).json()
    assert all(d["items"][0]["tip"]=="Bring water" for d in saved["plan"]["days"][:2])
    assert "New+cafe" in saved["plan"]["days"][0]["items"][0]["maps_url"]
    body.update(version=saved["plan_version"])
    code=client.post(p+"/invites",headers=h).json()["code"]
    client.post(p+"/start",headers=h).raise_for_status()
    client.post(p+"/stops/1/0/reach",headers=h).raise_for_status()
    assert "1:0" in client.get(p,headers=h).json()["protected_stops"]
    assert client.patch(p+"/itinerary",json=body,headers=h).status_code==409
    client.post(p+"/end",headers=h).raise_for_status()
    assert client.post(p+"/invites",headers=h).status_code==409
    assert client.get(p+"/invite",headers=h).status_code==409
    assert client.post("/invites/"+code+"/accept",headers=make_user("Late")["headers"]).status_code==409
    assert client.post(p+"/coordination",json={"action":"meetup","value":"Here"},headers=h).status_code==409
    assert client.get(p+"/expenses/balances",headers=h).status_code==200


def test_ended_trip_hides_pending_invitations_and_requests(client, make_user):
    path, host, _, _ = setup_trip(client, make_user)
    guest = make_user("Guest")
    h, g = host["headers"], guest["headers"]
    client.patch(path, headers=h, json={"is_public": True, "max_members": 6}).raise_for_status()
    client.post(path + "/join-requests", headers=g, json={}).raise_for_status()
    invitation = client.post(path + "/invitations", headers=h, json={"user_id": guest["id"]})
    invitation.raise_for_status()
    assert client.get("/me/join-requests", headers=h).json()["incoming"]
    assert client.get("/me/invitations", headers=g).json()
    client.post(path + "/start", headers=h).raise_for_status()
    client.post(path + "/end", headers=h).raise_for_status()
    assert not client.get("/me/join-requests", headers=h).json()["incoming"]
    assert not client.get("/me/join-requests", headers=g).json()["sent"]
    assert not client.get("/me/invitations", headers=g).json()
    assert client.post("/invitations/" + invitation.json()["id"] + "/accept", headers=g).status_code == 409


def test_offline_map_includes_streets(client,make_user,monkeypatch):
    import base64
    from app import nearby
    p,a,_,_=setup_trip(client,make_user)
    monkeypatch.setattr(nearby,"_query",lambda *args,**kwargs:[
        {"tags":{"name":"Main Road"},"geometry":[{"lat":9.9686,"lon":76.2418},{"lat":9.969,"lon":76.242}]}])
    r=client.get(p+"/days/1/offline-map",headers=a["headers"])
    r.raise_for_status()
    assert r.json()["covered"]>=1
    assert base64.b64decode(r.json()["png"]).startswith(b"\x89PNG")
    monkeypatch.setattr(nearby,"_query",lambda *args,**kwargs:[])
    assert client.get(p+"/days/1/offline-map",headers=a["headers"]).status_code==503


def test_tracking_pin_and_traffic_adjustment(client,make_user,monkeypatch):
    from app import travel_tools
    from app.config import settings
    from datetime import datetime
    p,a,b,_=setup_trip(client,make_user)
    h=a["headers"]
    client.post(p+"/start",headers=h).raise_for_status()
    client.post(p+"/coordination",headers=h,json={"action":"pin","tracking":True,"start":True,"stream":"session","lat":12,"lon":76}).raise_for_status()
    def dashboard():
        return client.get(p+"/dashboard?day=1",headers=h).json()
    pin=next(m["pin"] for m in dashboard()["members"] if m["pin"])
    assert pin["tracking"] and (datetime.fromisoformat(pin["until"])-datetime.fromisoformat(pin["at"][:-1])).seconds==75
    client.post(p+"/coordination",headers=h,json={"action":"stop_pin","tracking":True,"stream":"session"}).raise_for_status()
    assert not any(m["pin"] for m in dashboard()["members"])
    assert client.post(p+"/coordination",headers=h,json={"action":"pin","tracking":True,"stream":"session","lat":12,"lon":76}).status_code==409
    url=p+"/days/1/traffic"
    before=dashboard()
    demo=client.post(url,json={"index":0,"demo":True},headers=h).json()
    assert demo["changes"] and not demo["applied"] and before["revision"]==dashboard()["revision"]
    assert client.post(url,json={"index":1},headers=b["headers"]).status_code==403
    monkeypatch.setattr(settings,"tomtom_api_key","test")
    class Morning(datetime):
        @classmethod
        def now(cls,tz=None):
            return cls(2026,12,1,10,0,tzinfo=tz)
    monkeypatch.setattr(travel_tools,"datetime",Morning)
    monkeypatch.setattr(travel_tools,"traffic",lambda a,b:(15,90))
    client.post(p+"/stops/1/0/reach",headers=h).raise_for_status()
    client.post(p+"/stops/1/0/leave",headers=h).raise_for_status()
    result=client.post(url,json={"index":1},headers=h)
    result.raise_for_status()
    assert result.json()["applied"]
    assert not client.post(url,json={"index":1},headers=h).json()["applied"]
    assert dashboard()["can_undo"]
    assert before["stops"][0]["time"]==dashboard()["stops"][0]["time"]


def test_protected_stop_traffic_conflict():
    from app.travel_tools import shift
    stops=[{"name":"Cafe","time":"09:00","duration_min":50},{"name":"Train","time":"10:00","fixed":True}]
    assert shift(stops,0,15,set())[0]==[]
    assert len(shift(stops,0,5,set())[0])==1
    assert shift(stops,0,15,{0})[0]==[]


def test_traffic_provider_parses_live_delay(monkeypatch):
    import io
    from app import travel_tools
    monkeypatch.setattr(travel_tools.settings, "tomtom_api_key", "test-key")
    def provider(url, timeout):
        assert "traffic=true" in url and "routeRepresentation=summaryOnly" in url
        return io.BytesIO(b'{"routes":[{"summary":{"trafficDelayInSeconds":630,"travelTimeInSeconds":1940}}]}')
    monkeypatch.setattr(travel_tools, "urlopen", provider)
    assert travel_tools.traffic((10,76),(11,76)) == (11,33)


def test_offline_replay(client, make_user):
    from datetime import datetime, timezone
    p,a,b,_=setup_trip(client,make_user)
    h=a['headers']
    client.post(p+'/start',headers=h).raise_for_status()
    path=p+'/offline'
    snap=client.get(path,headers=h).json()
    stop=dict(name=snap['plan']['days'][0]['items'][0]['name'],at=datetime.now(timezone.utc).isoformat())
    payload=dict(version=snap['version'],request_id="batch123",changes=[
        dict(stop,action='reach'),dict(stop,action='memory',note='Great',rating=4),
        dict(stop,action='leave'),dict(stop,action='add',name='Tea')])
    assert client.post(path,json=payload,headers=b['headers']).status_code==409
    res=client.post(path,json=payload,headers=h)
    assert res.is_success,res.text
    again=client.post(path,json=payload,headers=h).json()
    assert again['visits']['1:0']['rating']==4
    assert sum(t['text']=='Tea' for t in again['checklist'])==1
    assert client.get(path,headers=b['headers']).json()['visits']['1:0']['status']=='left'
    assert client.post(path,json=dict(payload,request_id='batch124'),headers=h).status_code==409


def test_offline_photo(client,make_user):
    import io
    from PIL import Image
    p,a,_,_=setup_trip(client,make_user)
    h=a['headers']
    buf=io.BytesIO()
    Image.new('RGB',(16,16)).save(buf,'PNG')
    files={'files':('pic.png',buf.getvalue(),'image/png')}
    data=dict(request_id='upload123',stop_day=1,stop_index=0,expected_stop='Wrong')
    assert client.post(p+'/photos',headers=h,data=data,files=files).status_code==409
    data['expected_stop']=client.get(p+'/offline',headers=h).json()['plan']['days'][0]['items'][0]['name']
    first=client.post(p+'/photos',headers=h,data=data,files=files).json()
    second=client.post(p+'/photos',headers=h,data=data,files=files).json()
    assert second['replayed'] and first['uploaded'][0]['id']==second['uploaded'][0]['id']
