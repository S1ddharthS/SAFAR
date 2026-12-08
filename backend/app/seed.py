"""Demo users and public trips so the app isn't empty on first run.

All demo accounts use the password `demo1234`. Plans here are hand-written sample
plans (marked provider "demo-seed"), so the demo works even without an AI key.
"""

from datetime import date, datetime, timedelta, timezone
from urllib.parse import quote_plus

from sqlalchemy.orm import Session

from app.auth import hash_password
from app.models import JoinRequest, Trip, TripMember, User

DEMO_PASSWORD = "demo1234"


def _item(time, slot, name, kind, area, desc, minutes, cost, tip, lat, lon):
    return {
        "time": time, "slot": slot, "name": name, "type": kind, "area": area,
        "description": desc, "duration_min": minutes, "est_cost": cost, "tip": tip,
        "lat": lat, "lon": lon, "geo_verified": False,
        "maps_url": "https://www.google.com/maps/search/?api=1&query=" + quote_plus(f"{name}, {area}"),
    }


def _day(n, start, title, base, items):
    return {"day": n, "date": (start + timedelta(days=n - 1)).isoformat() if start else "",
            "title": title, "base": base, "items": items}


def _plan(title, destination, region, summary, travellers, days, stays, getting_there, budget, tips, packing, best):
    return {
        "title": title, "destination": destination, "region": region, "summary": summary,
        "currency": "INR", "travellers": travellers, "days": days, "stays": stays,
        "getting_there": getting_there, "budget_breakdown": budget,
        "transport_tips": tips, "packing_tips": packing, "best_time_note": best,
        "_meta": {"provider": "demo-seed", "generated_at": "",
                  "disclaimer": "Sample plan. Check opening hours, prices and bookings before you go."},
    }


def kerala_plan(start: date, travellers: int = 2) -> dict:
    return _plan(
        "Kerala: Backwaters, Hills & Spice Markets", "Kerala", "Kerala, India",
        "Colonial Fort Kochi, misty tea hills of Munnar and a houseboat night on the Alleppey backwaters.",
        travellers,
        [
            _day(1, start, "Old-world Fort Kochi", "Fort Kochi", [
                _item("09:00", "morning", "Chinese Fishing Nets", "sight", "Fort Kochi", "Iconic cantilevered fishing nets on the harbour front.", 45, 0, "Go early to watch the fishermen haul the nets.", 9.9686, 76.2418),
                _item("10:30", "morning", "St. Francis Church", "sight", "Fort Kochi", "India's oldest European church, once Vasco da Gama's resting place.", 40, 0, "Dress modestly; closed for Sunday services.", 9.9658, 76.2421),
                _item("12:30", "afternoon", "Kashi Art Cafe", "food", "Fort Kochi", "Relaxed courtyard cafe with art on the walls.", 60, 450, "Try the Kerala-style breakfast all day.", 9.9660, 76.2430),
                _item("14:30", "afternoon", "Mattancherry Palace & Jew Town", "sight", "Mattancherry", "Dutch Palace murals, Paradesi Synagogue and spice shops.", 150, 50, "Synagogue is closed Fridays, Saturdays and Jewish holidays.", 9.9583, 76.2594),
                _item("18:00", "evening", "Kathakali show at Kerala Kathakali Centre", "activity", "Fort Kochi", "Classical dance-drama; watch the make-up session before.", 120, 500, "Arrive 1 hour early for the make-up demo.", 9.9650, 76.2440),
                _item("20:30", "night", "Seafood dinner at Fort House", "food", "Fort Kochi", "Karimeen pollichathu (pearl spot fish) by the water.", 75, 700, "Ask for the catch of the day.", 9.9670, 76.2455),
            ]),
            _day(2, start, "Up into the tea hills", "Munnar", [
                _item("07:30", "morning", "Drive Kochi to Munnar", "transport", "Kochi → Munnar", "4-hour scenic drive past Cheeyappara and Valara waterfalls.", 240, 1500, "Book a cab for the day; stop at the waterfalls.", 10.0300, 76.9000),
                _item("13:00", "afternoon", "Lunch at Saravana Bhavan Munnar", "food", "Munnar Town", "Reliable South Indian meals.", 60, 250, "Order a banana-leaf meal.", 10.0889, 77.0595),
                _item("14:30", "afternoon", "Tata Tea Museum", "sight", "Nallathanni, Munnar", "How tea is processed, with tasting.", 75, 200, "Closed on Mondays.", 10.0950, 77.0620),
                _item("16:30", "evening", "Mattupetty Dam & Echo Point", "nature", "Mattupetty", "Lake views and boating in the hills.", 120, 300, "Carry a light jacket, it gets cold.", 10.1063, 77.1240),
                _item("20:00", "night", "Dinner at Rapsy Restaurant", "food", "Munnar Bazaar", "Famous for Spanish omelette and porottas.", 60, 300, "Small place, expect a short wait.", 10.0880, 77.0600),
            ]),
            _day(3, start, "Eravikulam and the backwaters", "Alleppey houseboat", [
                _item("07:30", "morning", "Eravikulam National Park", "nature", "Rajamala, Munnar", "Rolling grasslands and the endangered Nilgiri tahr.", 150, 200, "Buy tickets online; closed Feb–Mar for calving.", 10.1950, 77.0470),
                _item("11:00", "morning", "Drive Munnar to Alleppey", "transport", "Munnar → Alappuzha", "About 4.5 hours down to the coast.", 270, 2000, "Leave by 11 to board the houseboat by 3pm.", 9.7000, 76.6000),
                _item("15:00", "afternoon", "Overnight houseboat cruise", "stay", "Alappuzha backwaters", "Kettuvallam cruise through palm-lined canals, meals on board.", 1080, 4500, "Choose a licensed operator; check AC timings.", 9.4981, 76.3388),
                _item("19:30", "night", "Houseboat dinner", "food", "Alappuzha backwaters", "Fresh Kerala meal cooked on board.", 60, 0, "Included with most houseboats.", 9.4981, 76.3388),
            ]),
        ],
        [
            {"name": "Heritage homestay in Fort Kochi", "area": "Fort Kochi", "nights": 1, "price_per_night": 2500, "category": "mid-range", "why": "Walkable to every sight in the old town."},
            {"name": "Tea-estate cottage in Munnar", "area": "Chithirapuram, Munnar", "nights": 1, "price_per_night": 3500, "category": "mid-range", "why": "Wake up to views over the plantations."},
            {"name": "Premium houseboat, Alleppey", "area": "Alappuzha", "nights": 1, "price_per_night": 9000, "category": "premium", "why": "The signature Kerala experience, all meals included."},
        ],
        "Fly into Cochin International Airport (COK) or take a train to Ernakulam Junction. Hire a cab with driver for Kochi → Munnar → Alleppey.",
        {"stay": 15000, "food": 6000, "transport": 7000, "activities": 2500, "total": 30500},
        ["Uber/Ola work in Kochi; hire a driver for the hills.", "Ferries from Fort Kochi to Ernakulam cost under ₹10."],
        ["Light cottons", "A warm layer for Munnar", "Mosquito repellent", "Rain jacket in monsoon"],
        "October to March is pleasant; June–August is lush but very rainy.",
    )


def goa_plan(start: date, travellers: int = 4) -> dict:
    return _plan(
        "Goa: Beaches, Forts & Feni", "Goa", "Goa, India",
        "North Goa beaches and nightlife, Portuguese Old Goa and the Latin quarter of Panjim.",
        travellers,
        [
            _day(1, start, "North Goa beaches", "Calangute", [
                _item("10:00", "morning", "Fort Aguada", "sight", "Candolim", "17th-century Portuguese fort and lighthouse.", 75, 0, "Go before noon to beat the heat.", 15.4920, 73.7737),
                _item("12:30", "afternoon", "Lunch at Britto's", "food", "Baga", "Beach shack classic for Goan prawn curry.", 75, 800, "Try the bebinca dessert.", 15.5553, 73.7517),
                _item("15:00", "afternoon", "Baga & Calangute beach time", "nature", "Baga", "Water sports and lazy sun loungers.", 180, 1000, "Agree water-sport prices up front.", 15.5440, 73.7550),
                _item("19:00", "evening", "Sunset at Vagator & Chapora Fort", "sight", "Vagator", "The 'Dil Chahta Hai' fort with sea views.", 90, 0, "Wear shoes with grip for the climb.", 15.6060, 73.7360),
                _item("21:30", "night", "Saturday Night Market, Arpora", "shopping", "Arpora", "Live music, food stalls and crafts (Saturdays, season only).", 120, 500, "Carry cash.", 15.5700, 73.7650),
            ]),
            _day(2, start, "Old Goa & Panjim", "Calangute", [
                _item("09:30", "morning", "Basilica of Bom Jesus", "sight", "Old Goa", "UNESCO baroque church holding St. Francis Xavier's relics.", 60, 0, "Cover shoulders and knees.", 15.5009, 73.9116),
                _item("11:00", "morning", "Se Cathedral", "sight", "Old Goa", "One of Asia's largest churches.", 40, 0, "Right across from Bom Jesus.", 15.5038, 73.9122),
                _item("13:00", "afternoon", "Lunch at Viva Panjim", "food", "Fontainhas, Panjim", "Home-style Goan food in an old house.", 75, 600, "Order the xacuti.", 15.4970, 73.8330),
                _item("15:00", "afternoon", "Fontainhas Latin Quarter walk", "sight", "Panjim", "Colourful Portuguese houses and art galleries.", 90, 0, "Great for photos in the late afternoon light.", 15.4989, 73.8317),
                _item("18:30", "evening", "Mandovi river sunset cruise", "activity", "Panjim jetty", "Hour-long cruise with Goan folk dance.", 60, 500, "Pick the 6pm sailing for sunset.", 15.5010, 73.8270),
            ]),
        ],
        [{"name": "Boutique guesthouse in Calangute", "area": "Calangute", "nights": 2, "price_per_night": 3000, "category": "mid-range", "why": "Central for both beaches and Panjim."}],
        "Fly into Goa (GOI or GOX) or take a train to Madgaon/Thivim. Rent scooters (₹400/day) or use GoaMiles cabs.",
        {"stay": 6000, "food": 8000, "transport": 4000, "activities": 6000, "total": 24000},
        ["Scooters are the easiest way around; carry your licence.", "GoaMiles is the official app cab."],
        ["Swimwear", "Sunscreen", "Light cotton clothes", "Modest outfit for churches"],
        "November to February is peak season; monsoon (June–Sept) is green and quiet.",
    )


def manali_plan(start: date, travellers: int = 5) -> dict:
    return _plan(
        "Manali: Snow, Cafes & Old Manali", "Manali", "Himachal Pradesh, India",
        "Cedar forests, Solang Valley snow, Hadimba temple and the cafe culture of Old Manali.",
        travellers,
        [
            _day(1, start, "Settle into Manali", "Old Manali", [
                _item("11:00", "morning", "Hadimba Devi Temple", "sight", "Dhungri, Manali", "Wooden pagoda temple in a deodar forest.", 60, 0, "Rent a Himachali outfit for photos nearby.", 32.2486, 77.1806),
                _item("13:00", "afternoon", "Lunch at Cafe 1947", "food", "Old Manali", "Riverside cafe with live music.", 75, 600, "Ask for a table by the river.", 32.2560, 77.1800),
                _item("15:00", "afternoon", "Manu Temple & Old Manali walk", "sight", "Old Manali", "Village lanes, apple orchards and old houses.", 120, 0, "Steep walk; wear good shoes.", 32.2585, 77.1770),
                _item("19:00", "evening", "Mall Road", "shopping", "Manali", "Shawls, woollens and street food.", 120, 500, "Bargain at the Tibetan market.", 32.2432, 77.1892),
            ]),
            _day(2, start, "Solang Valley adventure", "Old Manali", [
                _item("08:30", "morning", "Solang Valley", "activity", "Solang", "Snow play, paragliding and the ropeway.", 300, 2500, "Paragliding is best in the morning.", 32.3166, 77.1572),
                _item("14:30", "afternoon", "Lunch at a Solang dhaba", "food", "Solang", "Maggi, momos and hot chai in the snow.", 45, 250, "Simple and cheap.", 32.3160, 77.1570),
                _item("17:00", "evening", "Vashisht hot springs", "nature", "Vashisht", "Natural hot springs and an old stone temple.", 90, 0, "Separate bathing areas for men and women.", 32.2690, 77.1880),
            ]),
            _day(3, start, "Waterfall hike & departure", "Manali", [
                _item("09:00", "morning", "Jogini Waterfall trek", "nature", "Vashisht", "Easy 2-hour hike to a 150 ft waterfall.", 180, 0, "Start early to avoid the crowds.", 32.2650, 77.1990),
                _item("13:00", "afternoon", "Lunch at Johnson's Cafe", "food", "Circuit House Road", "Famous trout and apple pie.", 75, 800, "Their trout is the house speciality.", 32.2420, 77.1880),
                _item("16:00", "evening", "Volvo bus to Delhi", "transport", "Manali bus stand", "Overnight bus back to Delhi (12–14 h).", 780, 1500, "Book HRTC/private Volvo in advance.", 32.2400, 77.1890),
            ]),
        ],
        [{"name": "Riverside guesthouse in Old Manali", "area": "Old Manali", "nights": 2, "price_per_night": 2200, "category": "budget", "why": "Cafes and the river at your doorstep."}],
        "Overnight Volvo bus from Delhi (12–14 h) or fly to Bhuntar (Kullu) and drive 50 km.",
        {"stay": 8800, "food": 9000, "transport": 15000, "activities": 12500, "total": 45300},
        ["Local taxis have fixed union rates.", "Rohtang/Atal Tunnel permits are needed for some routes."],
        ["Thermals", "Waterproof jacket", "Trekking shoes", "Lip balm and sunscreen"],
        "December–February for snow; March–June for pleasant weather.",
    )


def seed(db: Session) -> None:
    if db.query(User).count() > 0:
        return
    today = date.today()
    pw = hash_password(DEMO_PASSWORD)

    def user(name, email, city, bio, interests):
        u = User(name=name, email=email, password_hash=pw, home_city=city, bio=bio, interests=interests)
        db.add(u)
        return u

    arjun = user("Arjun Mehta", "arjun@safar.app", "Bengaluru", "Weekend trekker and street-food hunter.", ["nature", "food", "photography", "trekking"])
    priya = user("Priya Sharma", "priya@safar.app", "Mumbai", "Beach person. Will plan your whole trip in a spreadsheet.", ["beaches", "food", "nightlife", "photography"])
    rohan = user("Rohan Iyer", "rohan@safar.app", "Chennai", "Mountains > beaches. Always up for snow.", ["mountains", "trekking", "adventure", "cafes"])
    ananya = user("Ananya Rao", "ananya@safar.app", "Hyderabad", "Solo traveller, slow travel, temples and tea.", ["culture", "nature", "food", "photography"])
    db.flush()

    def trip(owner, title, destination, region, start, days, budget, travellers, public, max_members, desc, interests, plan, lat, lon):
        t = Trip(owner_id=owner.id, title=title, destination=destination, region=region,
                 start_date=start, end_date=start + timedelta(days=days - 1), budget=budget,
                 travellers=travellers, is_public=public, max_members=max_members,
                 description=desc, interests=interests, plan_json=plan, lat=lat, lon=lon)
        db.add(t)
        db.flush()
        db.add(TripMember(trip_id=t.id, user_id=owner.id, role="owner"))
        return t

    k_start = today + timedelta(days=20)
    kerala = trip(arjun, "Kerala with the gang", "Kerala", "Kerala, India", k_start, 3, 30000, 2, False, 4,
                  "Backwaters, tea hills and seafood.", ["nature", "food"], kerala_plan(k_start, 2), 9.9312, 76.2673)

    a_start = today + timedelta(days=21)
    ananya_trip = trip(ananya, "Slow Kerala: Munnar & Alleppey", "Munnar, Kerala", "Kerala, India", a_start, 4, 25000, 1, True, 3,
                       "Solo trip, happy to share cabs and a houseboat with 1–2 people.", ["nature", "culture", "photography"],
                       kerala_plan(a_start, 1), 10.0889, 77.0595)

    g_start = today + timedelta(days=35)
    goa = trip(priya, "Goa New Year Escape", "Goa", "Goa, India", g_start, 2, 24000, 4, True, 6,
               "Looking for 2–3 fun people to split a villa and scooters. Beaches by day, markets by night.",
               ["beaches", "nightlife", "food"], goa_plan(g_start, 4), 15.5440, 73.7550)

    m_start = today + timedelta(days=50)
    manali = trip(rohan, "Manali Snow Trip", "Manali", "Himachal Pradesh, India", m_start, 3, 45000, 5, True, 6,
                  "Snow, paragliding and cafe hopping. Have 2 friends, need 2–3 more to share a tempo traveller.",
                  ["mountains", "adventure", "cafes"], manali_plan(m_start, 5), 32.2432, 77.1892)

    db.add(TripMember(trip_id=kerala.id, user_id=priya.id, role="member"))
    db.add(TripMember(trip_id=manali.id, user_id=arjun.id, role="member"))
    db.add(JoinRequest(trip_id=goa.id, user_id=rohan.id, message="Hey! I'm from Chennai, love beaches too. Can I join?"))
    db.add(JoinRequest(trip_id=ananya_trip.id, user_id=priya.id, message="I'd love the houseboat part!", status="declined"))
    db.commit()
    seed_extras(db)


def seed_extras(db: Session) -> None:
    """Demo expenses, chat, checklist and a proposal on Arjun's Kerala trip. Safe to run every start."""
    from app import money
    from app.models import ChecklistItem, Expense, ExpenseShare, Message, Proposal, Vote
    from app.routers.proposals import change_summary

    arjun = db.query(User).filter(User.email == "arjun@safar.app").first()
    priya = db.query(User).filter(User.email == "priya@safar.app").first()
    if not arjun or not priya:
        return
    kerala = db.query(Trip).filter(Trip.owner_id == arjun.id, Trip.title == "Kerala with the gang").first()
    if kerala is None or db.query(Message).filter(Message.trip_id == kerala.id).first():
        return
    ids = [arjun.id, priya.id]
    now = datetime.now(timezone.utc).replace(tzinfo=None)

    for i, (who, text) in enumerate([
        (None, "👋 Priya Sharma joined the trip"),
        (arjun, "Booked the houseboat for day 3 🚤"),
        (priya, "Amazing! Should we add a spice plantation visit in Munnar?"),
        (arjun, "Yes! I'll ask SAFAR to add it, vote on the proposal 🙌"),
    ]):
        db.add(Message(trip_id=kerala.id, user_id=who.id if who else None, text=text,
                       kind="text" if who else "system", created_at=now - timedelta(hours=6 - i)))

    for payer, title, amount, cat in [
        (arjun, "Houseboat advance", 6000, "stay"),
        (priya, "Train tickets to Kochi", 2400, "transport"),
        (arjun, "Kayees biryani dinner", 860, "food"),
    ]:
        e = Expense(trip_id=kerala.id, paid_by=payer.id, amount=amount, title=title, category=cat, created_by=payer.id)
        e.shares = [ExpenseShare(user_id=u, amount=a) for u, a in money.split_equal(amount, ids).items()]
        db.add(e)

    for text, cat, who, done in [
        ("Rain jacket / umbrella", "packing", priya.id, False),
        ("Mosquito repellent", "packing", None, True),
        ("Book Munnar homestay", "booking", arjun.id, False),
        ("Houseboat booking", "booking", arjun.id, True),
        ("Carry ID for the houseboat check-in", "todo", None, False),
        ("Withdraw cash for Alleppey", "todo", priya.id, False),
    ]:
        db.add(ChecklistItem(trip_id=kerala.id, text=text, category=cat, assignee_id=who, done=done,
                             done_by=arjun.id if done else None, created_by=arjun.id))

    if kerala.plan_json and kerala.plan_json.get("days"):
        import copy

        new_plan = copy.deepcopy(kerala.plan_json)
        day2 = new_plan["days"][min(1, len(new_plan["days"]) - 1)]
        day2["items"].insert(1, {
            "time": "10:30", "slot": "morning", "name": "Spice plantation tour", "type": "nature",
            "area": "Munnar", "description": "Walk through cardamom, pepper and coffee plants with a local guide.",
            "duration_min": 90, "est_cost": 300, "tip": "Buy spices at the farm, they're cheaper and fresher.",
            "lat": 10.0750, "lon": 77.0700, "geo_verified": False,
            "maps_url": "https://www.google.com/maps/search/?api=1&query=Spice+plantation+Munnar",
        })
        p = Proposal(trip_id=kerala.id, created_by=arjun.id, instruction="Add a spice plantation visit in Munnar",
                     change_summary=change_summary(kerala.plan_json, new_plan), proposed_plan=new_plan)
        p.votes = [Vote(user_id=arjun.id, yes=True)]
        db.add(p)
    db.commit()
