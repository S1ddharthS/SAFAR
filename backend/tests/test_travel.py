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
