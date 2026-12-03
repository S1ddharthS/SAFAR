"""SAFAR India-Centric Demo Seed Dataset.

Seeds an authentic Indian travel experience for the SAFAR platform:
- Primary Demo Persona: Arjun Mehta (arjun@safar.demo / safar-demo-123)
- Travel Companions: Priya Sharma, Rohan Verma, Ananya Iyer, Kabir Sen
- Primary Group Journey: Rajasthan Royal Heritage & Forts (Jaipur & Udaipur)
- Integrated Solo Journey: Kerala Backwaters & Solitude (with Solo Safety Centre)
- Completed Historical Journey: Varanasi Dawn on the Ganges (for PDF Travel Book / Replay)
- Curated destinations, stepwells, forts, bazaars, tea hills, backwaters, INR (₹) expenses.
"""

from datetime import date, datetime, timedelta
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.security import hash_password
from app.models.models import (
    Activity,
    ActivityFeedback,
    ConsentRecord,
    Destination,
    EmergencyContact,
    Expense,
    ExpenseParticipant,
    GroundRequest,
    GroundResponse,
    Itinerary,
    ItineraryItem,
    ItineraryProposal,
    JourneyCapsule,
    JourneyDNA,
    JourneyPact,
    MemoryPermission,
    Place,
    PlaceReport,
    PlannerTask,
    Profile,
    SoloSafetySettings,
    Trip,
    TripCheckIn,
    TripMember,
    TripMemory,
    TripPulse,
    User,
    Vote,
)
from app.services.common import default_dna, utcnow
from app.seed import (
    DEMO_PASSWORD,
    WEEKLY_HOURS,
    _add_expense,
    _add_item,
    _add_member,
    _add_place_report,
    _add_pulse,
    _ago,
    _mk_activity,
    _mk_place,
    _persist_recommendation_batch,
    _seed_user,
)
from app.services.common import (
    audit,
    default_dna,
    record_itinerary_version,
    utcnow,
)
from app.services.discovery import ensure_seed_circles


INDIAN_USER_BLUEPRINTS = [
    {
        "email": "arjun@safar.demo",
        "name": "Arjun Mehta",
        "admin": True,
        "timezone": "Asia/Kolkata",
        "home_city": "Bengaluru",
        "headline": "Heritage architecture explorer, street food seeker.",
        "bio": "Weekends are for ancient stepwells, coffee trails, and vibrant bazaars across India.",
        "travel_pace": "balanced",
        "budget_level": "comfort",
        "budget_limit": 5000.0,
        "interests": ["history", "culture", "food", "photography", "local", "nature"],
        "dietary": ["vegetarian"],
        "languages": ["English", "Hindi", "Kannada"],
        "dna": {
            "photography": 9,
            "culture": 9,
            "food": 9,
            "history": 9,
            "nature": 8,
            "relaxation": 6,
            "adventure": 7,
            "shopping": 6,
            "luxury": 6,
            "budget": 6,
            "outdoor": 8,
            "local": 9,
        },
    },
    {
        "email": "priya@safar.demo",
        "name": "Priya Sharma",
        "admin": False,
        "timezone": "Asia/Kolkata",
        "home_city": "Mumbai",
        "headline": "Design curator & coastal wanderer.",
        "bio": "Drawn to textiles, historic lanes, and quiet sunset vantage points.",
        "travel_pace": "slow",
        "budget_level": "comfort",
        "budget_limit": 4500.0,
        "interests": ["culture", "photography", "food", "local", "relaxation"],
        "dietary": ["vegetarian"],
        "languages": ["English", "Hindi", "Marathi"],
        "dna": {
            "photography": 8,
            "culture": 9,
            "food": 8,
            "history": 8,
            "nature": 7,
            "relaxation": 8,
            "adventure": 4,
            "shopping": 8,
            "luxury": 7,
            "budget": 5,
            "outdoor": 6,
            "local": 8,
        },
    },
    {
        "email": "rohan@safar.demo",
        "name": "Rohan Verma",
        "admin": False,
        "timezone": "Asia/Kolkata",
        "home_city": "New Delhi",
        "headline": "Outdoor trail runner & street food connoisseur.",
        "bio": "Chasing morning ridge lines, ancient fort ramparts, and hot kulhad chai.",
        "travel_pace": "active",
        "budget_level": "moderate",
        "budget_limit": 3500.0,
        "interests": ["adventure", "outdoor", "nature", "history", "food"],
        "dietary": [],
        "languages": ["English", "Hindi", "Punjabi"],
        "dna": {
            "photography": 7,
            "culture": 7,
            "food": 9,
            "history": 8,
            "nature": 9,
            "relaxation": 4,
            "adventure": 9,
            "shopping": 4,
            "luxury": 4,
            "budget": 7,
            "outdoor": 9,
            "local": 8,
        },
    },
    {
        "email": "ananya@safar.demo",
        "name": "Ananya Iyer",
        "admin": False,
        "timezone": "Asia/Kolkata",
        "home_city": "Chennai",
        "headline": "Folk music archivist & temple architecture enthusiast.",
        "bio": "Passionate about classical acoustics, spice routes, and artisan workshops.",
        "travel_pace": "slow",
        "budget_level": "moderate",
        "budget_limit": 3000.0,
        "interests": ["culture", "history", "relaxation", "local"],
        "dietary": ["vegetarian"],
        "languages": ["English", "Tamil", "Hindi"],
        "dna": {
            "photography": 6,
            "culture": 9,
            "food": 7,
            "history": 9,
            "nature": 6,
            "relaxation": 8,
            "adventure": 3,
            "shopping": 6,
            "luxury": 5,
            "budget": 7,
            "outdoor": 5,
            "local": 9,
        },
    },
    {
        "email": "kabir@safar.demo",
        "name": "Kabir Sen",
        "admin": False,
        "timezone": "Asia/Kolkata",
        "home_city": "Jaipur",
        "headline": "Jaipur local · stepwell researcher · craft patron.",
        "bio": "I know which royal stepwells catch sunrise with zero crowds and where the oldest chai stall sits.",
        "travel_pace": "balanced",
        "budget_level": "moderate",
        "budget_limit": None,
        "interests": ["local", "history", "architecture", "food"],
        "dietary": [],
        "languages": ["English", "Hindi", "Rajasthani"],
        "dna": {
            "photography": 8,
            "culture": 9,
            "food": 8,
            "history": 10,
            "nature": 6,
            "relaxation": 6,
            "adventure": 6,
            "shopping": 6,
            "luxury": 5,
            "budget": 6,
            "outdoor": 7,
            "local": 10,
        },
        "public": True,
    },
]


def _rajasthan_catalog(db: Session, destination: Destination) -> dict[str, Activity]:
    specs = [
        {
            "name": "Amer Fort",
            "category": "fort",
            "description": "Majestic hilltop Rajput fortress with marble pavilions, mirror halls (Sheesh Mahal), and sweeping views of Maota Lake.",
            "lat": 26.9855,
            "lon": 75.8513,
            "address": "Devisinghpura, Amer, Jaipur, Rajasthan",
            "fragile": True,
            "respect_note": "This is a UNESCO World Heritage site. Stick to marked trails and avoid touching delicate mirror inlay work.",
            "verified_days_ago": 15,
            "activity": {
                "name": "Amer Fort & Amber Palace Heritage Walk",
                "description": "A morning walking exploration through Ganesh Pol, royal zenana gardens, Sheesh Mahal, and ancient ramparts.",
                "tags": ["fort", "history", "architecture", "photography", "culture"],
                "price": 500.0,
                "currency": "INR",
                "duration": 120,
                "effort": 3,
                "indoor": False,
                "wheelchair": False,
                "iconic": True,
                "popularity": 0.95,
                "opening_hours": WEEKLY_HOURS,
                "access_chain": {
                    "transport_stop": {"status": "verified", "detail": "Amer vehicle drop-off at palace base."},
                    "path": {"status": "barrier", "detail": "Steep stone incline to the main courtyard."},
                    "entrance": {"status": "verified", "detail": "Suraj Pol step-free entrance to Jaleb Chowk."},
                    "experience_area": {"status": "limited", "detail": "Upper palace rooms have narrow stone stairs."},
                    "facilities": {"status": "verified", "detail": "Clean accessible facilities near the ticketing pavilion."},
                },
                "verified_days_ago": 15,
                "fragile": True,
            },
        },
        {
            "name": "Panna Meena Ka Kund",
            "category": "stepwell",
            "description": "Intricate 16th-century geometric stepwell engineered with symmetrical criss-cross stone stairs.",
            "lat": 26.9868,
            "lon": 75.8576,
            "address": "Near Anokhi Museum, Amer, Jaipur, Rajasthan",
            "fragile": True,
            "respect_note": "Historical water architecture; walking onto lower steps is regulated for conservation.",
            "verified_days_ago": 8,
            "activity": {
                "name": "Panna Meena Ka Kund Stepwell Sunrise",
                "description": "Watch dawn light create dramatic diagonal geometric shadows against golden sandstone with zero crowds.",
                "tags": ["stepwell", "architecture", "photography", "history", "local"],
                "price": 0.0,
                "currency": "INR",
                "duration": 60,
                "effort": 1,
                "indoor": False,
                "wheelchair": True,
                "iconic": True,
                "popularity": 0.88,
                "opening_hours": WEEKLY_HOURS,
                "access_chain": {
                    "transport_stop": {"status": "verified", "detail": "Auto drop-off right outside stepwell perimeter."},
                    "path": {"status": "verified", "detail": "Flat paved street approach."},
                    "entrance": {"status": "verified", "detail": "Paved viewing platform at ground level."},
                    "experience_area": {"status": "verified", "detail": "Full view of stepwell geometry from perimeter."},
                    "facilities": {"status": "reported", "detail": "Local tea stalls nearby."},
                },
                "verified_days_ago": 8,
                "fragile": True,
            },
        },
        {
            "name": "Hawa Mahal",
            "category": "palace",
            "description": "The iconic Palace of Winds with 953 honeycomb pink-and-red sandstone casements.",
            "lat": 26.9239,
            "lon": 75.8267,
            "address": "Hawa Mahal Rd, Badi Choupad, Jaipur, Rajasthan",
            "verified_days_ago": 20,
            "activity": {
                "name": "Hawa Mahal Wind Palace Courtyard",
                "description": "Explore the cool interior wind corridors and quiet fountain courtyards behind the famous facade.",
                "tags": ["palace", "history", "photography", "culture"],
                "price": 200.0,
                "currency": "INR",
                "duration": 75,
                "effort": 2,
                "indoor": True,
                "wheelchair": False,
                "iconic": True,
                "popularity": 0.92,
                "opening_hours": WEEKLY_HOURS,
                "verified_days_ago": 20,
            },
        },
        {
            "name": "Johari Bazaar",
            "category": "market",
            "description": "Centuries-old walled Pink City marketplace known for precious gems, block prints, and classic street delicacies.",
            "lat": 26.9200,
            "lon": 75.8250,
            "address": "Johari Bazar Rd, Pink City, Jaipur, Rajasthan",
            "verified_days_ago": 5,
            "activity": {
                "name": "Johari Bazaar Heritage & Food Walk",
                "description": "A sensory walk through gemstone lanes, artisan textile shops, and famous street food stops including hot pyaaz kachori.",
                "tags": ["market", "food", "local", "shopping", "culture"],
                "price": 0.0,
                "currency": "INR",
                "duration": 90,
                "effort": 1,
                "indoor": False,
                "wheelchair": True,
                "iconic": True,
                "popularity": 0.86,
                "opening_hours": {"mon": "10:30-20:30", "tue": "10:30-20:30", "wed": "10:30-20:30", "thu": "10:30-20:30", "fri": "10:30-20:30", "sat": "10:30-20:30", "sun": "closed"},
                "verified_days_ago": 5,
            },
        },
        {
            "name": "Nahargarh Fort",
            "category": "fort",
            "description": "Aravalli mountain fortress standing guard over Jaipur with historic artillery ramparts and royal suites.",
            "lat": 26.9374,
            "lon": 75.8156,
            "address": "Krishna Nagar, Brahampuri, Jaipur, Rajasthan",
            "verified_days_ago": 12,
            "activity": {
                "name": "Nahargarh Fort Golden Hour Ramparts",
                "description": "Golden hour sunset viewing across the entirety of the Pink City and surrounding desert hills.",
                "tags": ["fort", "sunset", "viewpoint", "photography", "outdoor"],
                "price": 200.0,
                "currency": "INR",
                "duration": 90,
                "effort": 2,
                "indoor": False,
                "wheelchair": False,
                "iconic": True,
                "popularity": 0.91,
                "opening_hours": {"mon": "10:00-22:00", "tue": "10:00-22:00", "wed": "10:00-22:00", "thu": "10:00-22:00", "fri": "10:00-22:00", "sat": "10:00-22:00", "sun": "10:00-22:00"},
                "verified_days_ago": 12,
            },
        },
        {
            "name": "City Palace Jaipur",
            "category": "palace",
            "description": "Grand royal complex comprising Chandra Mahal, Mubarak Mahal, and courtyards fusing Rajput and Mughal architecture.",
            "lat": 26.9258,
            "lon": 75.8236,
            "address": "Tulsi Marg, Gangori Bazaar, Jaipur, Rajasthan",
            "verified_days_ago": 18,
            "activity": {
                "name": "City Palace & Royal Courtyards",
                "description": "Walk through the four exquisite seasonal courtyards including the Peacock Gate and royal textile archives.",
                "tags": ["palace", "history", "art", "architecture"],
                "price": 700.0,
                "currency": "INR",
                "duration": 100,
                "effort": 2,
                "indoor": True,
                "wheelchair": True,
                "iconic": True,
                "popularity": 0.93,
                "opening_hours": WEEKLY_HOURS,
                "verified_days_ago": 18,
            },
        },
        {
            "name": "Lake Pichola",
            "category": "lake",
            "description": "Historic freshwater lake in Udaipur framed by the Aravalli mountains, Taj Lake Palace, and Jag Mandir.",
            "lat": 24.5764,
            "lon": 73.6800,
            "address": "Rameshwar Ghat, City Palace Complex, Udaipur, Rajasthan",
            "fragile": True,
            "verified_days_ago": 10,
            "activity": {
                "name": "Lake Pichola Sunset Cruise",
                "description": "Private eco-boat cruise at dusk past royal island palaces bathed in golden twilight reflections.",
                "tags": ["lake", "sunset", "relaxation", "photography", "iconic"],
                "price": 900.0,
                "currency": "INR",
                "duration": 75,
                "effort": 1,
                "indoor": False,
                "wheelchair": True,
                "iconic": True,
                "popularity": 0.96,
                "opening_hours": WEEKLY_HOURS,
                "verified_days_ago": 10,
                "fragile": True,
            },
        },
        {
            "name": "Bagore Ki Haveli",
            "category": "museum",
            "description": "18th-century royal haveli on the waterfront of Lake Pichola with over a hundred historic rooms.",
            "lat": 24.5796,
            "lon": 73.6826,
            "address": "Gangaur Ghat Marg, Hotel Gangaur Palace, Udaipur, Rajasthan",
            "verified_days_ago": 14,
            "activity": {
                "name": "Bagore Ki Haveli Rajasthani Folk Evening",
                "description": "Evening Dharohar cultural performance featuring Rajasthani folk musicians, Chari fire dance, and puppetry.",
                "tags": ["culture", "music", "dance", "performance", "local"],
                "price": 150.0,
                "currency": "INR",
                "duration": 60,
                "effort": 1,
                "indoor": True,
                "wheelchair": True,
                "iconic": True,
                "popularity": 0.89,
                "opening_hours": {"mon": "19:00-20:00", "tue": "19:00-20:00", "wed": "19:00-20:00", "thu": "19:00-20:00", "fri": "19:00-20:00", "sat": "19:00-20:00", "sun": "19:00-20:00"},
                "verified_days_ago": 14,
            },
        },
    ]
    activities: dict[str, Activity] = {}
    for spec in specs:
        activity_spec = spec.pop("activity")
        place = _mk_place(db, destination, **spec)
        activity = _mk_activity(db, destination, place, **activity_spec)
        activities[activity.name] = activity
    return activities


def _kerala_catalog(db: Session, destination: Destination) -> dict[str, Activity]:
    specs = [
        {
            "name": "Alleppey Backwaters",
            "category": "backwaters",
            "description": "Labyrinth of palm-fringed lagoons, emerald canals, and rural village waterways.",
            "lat": 9.4981,
            "lon": 76.3388,
            "address": "Punnamada, Alappuzha, Kerala",
            "fragile": True,
            "verified_days_ago": 18,
            "activity": {
                "name": "Alleppey Backwaters Traditional Canoe Cruise",
                "description": "Glide silently in an eco-friendly wooden canoe through tranquil backwater canals, meeting coir artisans.",
                "tags": ["backwaters", "nature", "relaxation", "local", "photography"],
                "price": 800.0,
                "currency": "INR",
                "duration": 150,
                "effort": 1,
                "indoor": False,
                "wheelchair": False,
                "iconic": True,
                "popularity": 0.94,
                "opening_hours": WEEKLY_HOURS,
                "verified_days_ago": 18,
                "fragile": True,
            },
        },
        {
            "name": "Kolukkumalai Tea Estate",
            "category": "nature",
            "description": "The world's highest organic orthodox tea plantation perched at 7,900 feet above sea level.",
            "lat": 10.0889,
            "lon": 77.0595,
            "address": "Kottakudi, Munnar, Kerala",
            "verified_days_ago": 22,
            "activity": {
                "name": "Munnar Tea Estate & Kolukkumalai Cloud Walk",
                "description": "Sunrise walking trail above the morning cloud blanket followed by artisan orthodox tea factory tasting.",
                "tags": ["nature", "tea", "hiking", "photography", "outdoor"],
                "price": 500.0,
                "currency": "INR",
                "duration": 120,
                "effort": 3,
                "indoor": False,
                "wheelchair": False,
                "iconic": True,
                "popularity": 0.90,
                "opening_hours": WEEKLY_HOURS,
                "verified_days_ago": 22,
            },
        },
        {
            "name": "Fort Kochi Heritage Beach",
            "category": "heritage",
            "description": "Historic coastal settlement with centuries-old Chinese fishing nets, spice warehouses, and Dutch colonial lanes.",
            "lat": 9.9656,
            "lon": 76.2422,
            "address": "River Rd, Fort Kochi, Kochi, Kerala",
            "verified_days_ago": 7,
            "activity": {
                "name": "Fort Kochi Heritage & Chinese Fishing Nets Walk",
                "description": "A walking route through old spice markets, Dutch cemetery, and cantilevered fishing nets operated at sunset.",
                "tags": ["heritage", "history", "culture", "photography", "local"],
                "price": 0.0,
                "currency": "INR",
                "duration": 90,
                "effort": 2,
                "indoor": False,
                "wheelchair": True,
                "iconic": True,
                "popularity": 0.88,
                "opening_hours": WEEKLY_HOURS,
                "verified_days_ago": 7,
            },
        },
    ]
    activities: dict[str, Activity] = {}
    for spec in specs:
        activity_spec = spec.pop("activity")
        place = _mk_place(db, destination, **spec)
        activity = _mk_activity(db, destination, place, **activity_spec)
        activities[activity.name] = activity
    return activities


def _varanasi_catalog(db: Session, destination: Destination) -> dict[str, Activity]:
    specs = [
        {
            "name": "Dashashwamedh Ghat",
            "category": "ghat",
            "description": "The main and oldest ghat on the sacred Ganges river, famed for morning prayers and evening Ganga Aarti.",
            "lat": 25.3068,
            "lon": 83.0104,
            "address": "Dashashwamedh Ghat Rd, Varanasi, Uttar Pradesh",
            "fragile": True,
            "respect_note": "Sacred place of worship. Remove footwear where indicated and respect personal rituals.",
            "verified_days_ago": 10,
            "activity": {
                "name": "Ganges Sunrise Boat Prayers",
                "description": "Dawn wooden rowboat ride drifting past the historic stone ghats while morning ragas and bells ring out.",
                "tags": ["ghat", "spirituality", "sunrise", "photography", "culture"],
                "price": 400.0,
                "currency": "INR",
                "duration": 90,
                "effort": 1,
                "indoor": False,
                "wheelchair": False,
                "iconic": True,
                "popularity": 0.98,
                "opening_hours": WEEKLY_HOURS,
                "verified_days_ago": 10,
                "fragile": True,
            },
        },
        {
            "name": "Sarnath Deer Park",
            "category": "heritage",
            "description": "Ancient archaeological site where Gautama Buddha taught his first sermon, featuring the Dhamek Stupa.",
            "lat": 25.3811,
            "lon": 83.0227,
            "address": "Sarnath, Varanasi, Uttar Pradesh",
            "verified_days_ago": 30,
            "activity": {
                "name": "Dhamek Stupa & Sarnath Peace Walk",
                "description": "Quiet contemplative walk around the cylindrical 5th-century stupa and Ashoka pillar ruins.",
                "tags": ["history", "buddhism", "peace", "architecture"],
                "price": 300.0,
                "currency": "INR",
                "duration": 100,
                "effort": 1,
                "indoor": False,
                "wheelchair": True,
                "iconic": True,
                "popularity": 0.85,
                "opening_hours": WEEKLY_HOURS,
                "verified_days_ago": 30,
            },
        },
    ]
    activities: dict[str, Activity] = {}
    for spec in specs:
        activity_spec = spec.pop("activity")
        place = _mk_place(db, destination, **spec)
        activity = _mk_activity(db, destination, place, **activity_spec)
        activities[activity.name] = activity
    return activities


def seed_indian_demo(db: Session, force: bool = False) -> dict:
    """Idempotently seed Indian demo users, destinations, and trips."""
    today = date.today()

    arjun_user = db.query(User).filter(User.email == "arjun@safar.demo").first()
    if arjun_user and not force:
        return {"seeded": False, "reason": "Arjun demo user already exists"}

    users: dict[str, User] = {}
    for spec in INDIAN_USER_BLUEPRINTS:
        existing = db.query(User).filter(User.email == spec["email"]).first()
        if not existing:
            users[spec["email"].split("@")[0]] = _seed_user(db, spec)
        else:
            users[spec["email"].split("@")[0]] = existing

    arjun = users["arjun"]
    priya = users["priya"]
    rohan = users["rohan"]
    ananya = users["ananya"]
    kabir = users["kabir"]

    # --- Destinations ---
    rajasthan = db.query(Destination).filter(Destination.slug == "rajasthan").first()
    if not rajasthan:
        rajasthan = Destination(
            slug="rajasthan",
            name="Rajasthan",
            country="India",
            region="North India",
            description="Royal hill forts, desert palaces, intricate stepwells, and vibrant artisan bazaars.",
            lat=26.9124,
            lon=75.7873,
            tags=["culture", "history", "food", "photography", "local", "architecture"],
            best_months=[10, 11, 12, 1, 2, 3],
            source_type="seed_catalog",
            source_name="SAFAR curated catalog",
        )
        db.add(rajasthan)
        db.flush()

    kerala = db.query(Destination).filter(Destination.slug == "kerala").first()
    if not kerala:
        kerala = Destination(
            slug="kerala",
            name="Kerala",
            country="India",
            region="South India",
            description="Emerald tea hills, serene backwater canals, spice plantations, and Arabian Sea coastal heritage.",
            lat=9.9312,
            lon=76.2673,
            tags=["nature", "relaxation", "food", "photography", "local", "wellness"],
            best_months=[9, 10, 11, 12, 1, 2, 3],
            source_type="seed_catalog",
            source_name="SAFAR curated catalog",
        )
        db.add(kerala)
        db.flush()

    varanasi = db.query(Destination).filter(Destination.slug == "varanasi").first()
    if not varanasi:
        varanasi = Destination(
            slug="varanasi",
            name="Varanasi",
            country="India",
            region="Uttar Pradesh",
            description="Ancient spiritual ghats on the Ganges, dawn boat prayers, silk weavers, and classical music traditions.",
            lat=25.3176,
            lon=82.9739,
            tags=["culture", "history", "spirituality", "photography", "local"],
            best_months=[10, 11, 12, 1, 2, 3],
            source_type="seed_catalog",
            source_name="SAFAR curated catalog",
        )
        db.add(varanasi)
        db.flush()

    rajasthan_activities = _rajasthan_catalog(db, rajasthan)
    kerala_activities = _kerala_catalog(db, kerala)
    varanasi_activities = _varanasi_catalog(db, varanasi)

    # --- 1. Primary Active Group Trip: Rajasthan Royal Heritage & Forts ---
    existing_rajasthan_trip = (
        db.query(Trip).filter(Trip.created_by == arjun.id, Trip.destination_name.like("%Rajasthan%")).first()
    )
    if not existing_rajasthan_trip:
        rajasthan_trip = Trip(
            name="Rajasthan Royal Heritage & Forts",
            description=(
                "Seven days of hill forts, geometric stepwells, and desert twilight across Jaipur and Udaipur. "
                "The group negotiates every stop; nothing changes without approval."
            ),
            destination_id=rajasthan.id,
            destination_name="Jaipur & Udaipur, Rajasthan, India",
            start_date=today - timedelta(days=2),
            end_date=today + timedelta(days=5),
            group_size=4,
            budget_total=120000.0,
            currency="INR",
            base_lat=26.9124,
            base_lon=75.7873,
            status="active",
            privacy="private",
            trip_type="group",
            created_by=arjun.id,
        )
        db.add(rajasthan_trip)
        db.flush()

        _add_member(db, rajasthan_trip, arjun, role="owner", budget_limit=5000.0)
        _add_member(db, rajasthan_trip, priya, role="admin", budget_limit=4500.0)
        _add_member(db, rajasthan_trip, rohan, role="member", budget_limit=3500.0)
        _add_member(
            db,
            rajasthan_trip,
            ananya,
            role="member",
            budget_limit=3000.0,
            accessibility=["step-free access"],
        )

        # Pulses for today
        _add_pulse(
            db,
            rajasthan_trip,
            arjun,
            pulse_date=today,
            energy=4,
            interests=["history", "culture", "photography"],
            available_minutes=480,
            budget_comfort=4,
            radius_km=25,
            activity_prefs=["early morning starts"],
            note="Capturing golden hour light at Amer Fort and Panna Meena stepwell.",
        )
        _add_pulse(
            db,
            rajasthan_trip,
            priya,
            pulse_date=today,
            energy=3,
            interests=["culture", "food", "photography"],
            available_minutes=360,
            budget_comfort=3,
            radius_km=15,
            activity_prefs=["handicraft workshops"],
            note="Looking for authentic block-print artisans and pure vegetarian thali.",
        )
        _add_pulse(
            db,
            rajasthan_trip,
            rohan,
            pulse_date=today,
            energy=5,
            interests=["adventure", "outdoor", "history"],
            available_minutes=420,
            budget_comfort=3,
            radius_km=30,
            activity_prefs=["fort hikes"],
            note="Hiking up Nahargarh ramparts for the panoramic Pink City sunset.",
        )
        _add_pulse(
            db,
            rajasthan_trip,
            ananya,
            pulse_date=today,
            energy=2,
            interests=["culture", "relaxation"],
            available_minutes=240,
            budget_comfort=2,
            radius_km=10,
            activity_prefs=["seated musical performances"],
            note="Low energy today — excited for the evening haveli folk concert.",
        )

        # Itinerary
        itinerary = Itinerary(trip_id=rajasthan_trip.id, confirmed_version=0)
        db.add(itinerary)
        db.flush()

        day_minus_2 = today - timedelta(days=2)
        day_minus_1 = today - timedelta(days=1)
        day_plus_1 = today + timedelta(days=1)
        day_plus_2 = today + timedelta(days=2)

        panna_meena = rajasthan_activities["Panna Meena Ka Kund Stepwell Sunrise"]
        amer_fort = rajasthan_activities["Amer Fort & Amber Palace Heritage Walk"]
        hawa_mahal = rajasthan_activities["Hawa Mahal Wind Palace Courtyard"]
        johari_bazaar = rajasthan_activities["Johari Bazaar Heritage & Food Walk"]
        nahargarh = rajasthan_activities["Nahargarh Fort Golden Hour Ramparts"]
        city_palace = rajasthan_activities["City Palace & Royal Courtyards"]
        lake_pichola = rajasthan_activities["Lake Pichola Sunset Cruise"]
        bagore_haveli = rajasthan_activities["Bagore Ki Haveli Rajasthani Folk Evening"]

        _add_item(
            db, itinerary, rajasthan_trip, user_id=arjun.id, day=day_minus_2,
            start_time="07:00", title="Panna Meena Ka Kund Stepwell Sunrise", activity=panna_meena,
            duration_minutes=60, cost=0.0, sort_order=1,
            notes="First light on the symmetrical stairs; virtually no other visitors.",
        )
        _add_item(
            db, itinerary, rajasthan_trip, user_id=arjun.id, day=day_minus_2,
            start_time="09:00", title="Amer Fort & Amber Palace Heritage Walk", activity=amer_fort,
            duration_minutes=120, cost=500.0, sort_order=2, protected=True,
            notes="UNESCO heritage anchor; pre-booked certified archaeological guide.",
        )
        _add_item(
            db, itinerary, rajasthan_trip, user_id=priya.id, day=day_minus_1,
            start_time="10:00", title="City Palace & Royal Courtyards", activity=city_palace,
            duration_minutes=100, cost=700.0, sort_order=1,
        )
        _add_item(
            db, itinerary, rajasthan_trip, user_id=ananya.id, day=day_minus_1,
            start_time="14:00", title="Hawa Mahal Wind Palace Courtyard", activity=hawa_mahal,
            duration_minutes=75, cost=200.0, sort_order=2,
            notes="Step-free courtyard seating arranged for Ananya.",
        )
        _add_item(
            db, itinerary, rajasthan_trip, user_id=rohan.id, day=today,
            start_time="11:00", title="Johari Bazaar Heritage & Food Walk", activity=johari_bazaar,
            duration_minutes=90, cost=0.0, sort_order=1,
            notes="Vegetarian pyaaz kachoris and lassi stops marked in shared notes.",
        )
        _add_item(
            db, itinerary, rajasthan_trip, user_id=rohan.id, day=today,
            start_time="17:00", title="Nahargarh Fort Golden Hour Ramparts", activity=nahargarh,
            duration_minutes=90, cost=200.0, sort_order=2,
            notes="Sunset vantage point looking out across the entire Pink City.",
        )
        _add_item(
            db, itinerary, rajasthan_trip, user_id=priya.id, day=day_plus_1,
            start_time="17:00", title="Lake Pichola Sunset Cruise", activity=lake_pichola,
            duration_minutes=75, cost=900.0, sort_order=1, protected=True,
            notes="Private solar-powered boat past Taj Lake Palace and Jag Mandir.",
        )
        _add_item(
            db, itinerary, rajasthan_trip, user_id=ananya.id, day=day_plus_2,
            start_time="19:00", title="Bagore Ki Haveli Rajasthani Folk Evening", activity=bagore_haveli,
            duration_minutes=60, cost=150.0, sort_order=1,
            notes="Dharohar folk dance, Chari fire dance, and live Sarangi music.",
        )

        record_itinerary_version(
            db, itinerary, user_id=arjun.id, note="Baseline approved via group consensus"
        )
        db.flush()

        pact = JourneyPact(
            trip_id=rajasthan_trip.id,
            must_do=["Panna Meena Ka Kund Stepwell Sunrise", "Amer Fort & Amber Palace Heritage Walk", "Lake Pichola Sunset Cruise"],
            flexible=["Johari Bazaar Heritage & Food Walk", "Nahargarh Fort Golden Hour Ramparts"],
            individual_limits={
                arjun.id: {"budget_limit": 5000.0, "note": "private"},
                priya.id: {"budget_limit": 4500.0, "note": "private"},
                rohan.id: {"budget_limit": 3500.0, "note": "private"},
                ananya.id: {"budget_limit": 3000.0, "note": "private"},
            },
            confirmed_times={
                "Panna Meena Ka Kund Stepwell Sunrise": "07:00",
                "Amer Fort & Amber Palace Heritage Walk": "09:00",
                "Lake Pichola Sunset Cruise": "17:00",
            },
            exceptions=[],
            created_by=arjun.id,
        )
        db.add(pact)

        proposal = ItineraryProposal(
            trip_id=rajasthan_trip.id,
            kind="add_activity",
            title="Add Nahargarh Sunset Ramparts Hike",
            summary="A scenic climb along the Aravalli ridges for golden hour over the Pink City.",
            payload={
                "activity_id": nahargarh.id,
                "day": today.isoformat(),
                "start_time": "17:00",
                "notes": "Group agreed to catch the 6:15pm sunset.",
            },
            status="accepted",
            target_day=today,
            created_by=rohan.id,
        )
        db.add(proposal)
        db.flush()

        db.add_all(
            [
                Vote(proposal_id=proposal.id, user_id=arjun.id, value="yes", comment="Unbeatable panoramic golden hour of Jaipur."),
                Vote(proposal_id=proposal.id, user_id=priya.id, value="yes", comment="Fabulous light for photography."),
                Vote(proposal_id=proposal.id, user_id=rohan.id, value="yes", comment="I proposed it — easy trail."),
                Vote(proposal_id=proposal.id, user_id=ananya.id, value="yes", comment="Can drive to the top ramparts."),
            ]
        )

        db.add(
            JourneyCapsule(
                trip_id=rajasthan_trip.id,
                snapshot={
                    "plan_version": itinerary.confirmed_version,
                    "destination": rajasthan_trip.destination_name,
                    "members": [u.display_name for u in (arjun, priya, rohan, ananya)],
                    "must_do": ["Panna Meena Ka Kund Stepwell Sunrise", "Amer Fort & Amber Palace Heritage Walk", "Lake Pichola Sunset Cruise"],
                    "currency": rajasthan_trip.currency,
                    "budget_total": rajasthan_trip.budget_total,
                },
                stale_after=utcnow() + timedelta(days=3),
                created_by=arjun.id,
            )
        )

        db.add_all(
            [
                PlannerTask(
                    trip_id=rajasthan_trip.id,
                    title="Confirm Amer Fort archaeological guide",
                    description="Government certified historian booked for 9am entry.",
                    assignee_id=arjun.id,
                    status="done",
                    created_by=arjun.id,
                ),
                PlannerTask(
                    trip_id=rajasthan_trip.id,
                    title="Book Lake Pichola private sunset charter",
                    description="Private boat for 4 people confirmed at Rameshwar Ghat.",
                    assignee_id=priya.id,
                    status="done",
                    created_by=priya.id,
                ),
                PlannerTask(
                    trip_id=rajasthan_trip.id,
                    title="Reserve traditional Rajasthani thali dinner",
                    description="Table booked at 1130 AD near Amer; vegetarian menu confirmed.",
                    assignee_id=rohan.id,
                    status="open",
                    created_by=arjun.id,
                ),
            ]
        )

        # Memories
        memory_one = TripMemory(
            trip_id=rajasthan_trip.id,
            user_id=arjun.id,
            kind="text",
            text_content="First light at Panna Meena Kund: the criss-cross geometric stairs in golden stone are poetry in architecture. Not another soul around.",
            captured_at=datetime.combine(day_minus_2, datetime.min.time()) + timedelta(hours=7, minutes=45),
            visibility="trip",
        )
        memory_two = TripMemory(
            trip_id=rajasthan_trip.id,
            user_id=priya.id,
            kind="text",
            text_content="Crispy pyaaz kachoris and saffron kulhad chai outside Johari Bazaar — authentic Jaipur on a plate.",
            captured_at=datetime.combine(day_minus_2, datetime.min.time()) + timedelta(hours=11, minutes=30),
            visibility="trip",
        )
        memory_three = TripMemory(
            trip_id=rajasthan_trip.id,
            user_id=rohan.id,
            kind="text",
            text_content="Watching the sunset from Nahargarh ramparts looking over the Pink City as the dusk temple bells rang out.",
            captured_at=datetime.combine(day_minus_1, datetime.min.time()) + timedelta(hours=18, minutes=15),
            visibility="trip",
        )
        memory_private = TripMemory(
            trip_id=rajasthan_trip.id,
            user_id=arjun.id,
            kind="text",
            text_content="Private: Planning a surprise rooftop candlelight dinner overlooking Lake Pichola for the group's final evening.",
            captured_at=datetime.combine(day_minus_1, datetime.min.time()) + timedelta(hours=21),
            visibility="private",
        )
        db.add_all([memory_one, memory_two, memory_three, memory_private])
        db.flush()
        db.add(MemoryPermission(memory_id=memory_private.id, user_id=priya.id, can_view=True))

        # Place Reports & Intelligence
        _add_place_report(
            db,
            activity=panna_meena,
            trip=rajasthan_trip,
            reporter=arjun,
            category="crowd",
            value={"score": 0.15, "level": "low"},
            note="Zero crowd at 7:15 AM. Ideal window for clear architectural photography.",
            observed_at=datetime.combine(day_minus_2, datetime.min.time()) + timedelta(hours=7, minutes=30),
            confidence=0.9,
            verified=True,
        )
        _add_place_report(
            db,
            activity=amer_fort,
            trip=rajasthan_trip,
            reporter=priya,
            category="hours",
            value={"open": "08:00", "close": "17:30"},
            note="Verified at the official ticketing counter.",
            observed_at=_ago(2),
            source_type="official",
            confidence=0.95,
            verified=True,
        )

        # Ground Request & Community
        ground_request = GroundRequest(
            trip_id=rajasthan_trip.id,
            place_id=amer_fort.place_id,
            activity_id=amer_fort.id,
            question="Is the golf cart transfer operating to the upper palace courtyard today?",
            requested_by=ananya.id,
            status="answered",
        )
        db.add(ground_request)
        db.flush()
        db.add(
            GroundResponse(
                request_id=ground_request.id,
                contributor_id=kabir.id,
                observation="Yes, electric shuttle carts are operating every 10 minutes from the lower lot to Suraj Pol.",
                observed_at=_ago(1, hours=4),
                confidence=0.9,
                verified=True,
            )
        )

        # Expenses (in INR ₹)
        _add_expense(
            db, rajasthan_trip, [arjun, priya, rohan, ananya],
            payer=arjun, title="Amer Fort heritage guide & entry tickets", category="activity",
            amount=5200.0, incurred_on=day_minus_2,
            notes="Government certified guide; tickets for 4 persons.",
        )
        _add_expense(
            db, rajasthan_trip, [arjun, priya, rohan, ananya],
            payer=priya, title="Traditional Rajasthani thali dinner at 1130 AD", category="food",
            amount=4800.0, incurred_on=day_minus_2,
            notes="Courtyard dinner with live folk sarangi.",
        )
        _add_expense(
            db, rajasthan_trip, [arjun, priya, rohan, ananya],
            payer=rohan, title="Lake Pichola private boat charter", category="transport",
            amount=3600.0, incurred_on=day_minus_1,
            notes="Sunset slot chartered at Rameshwar Ghat.",
        )
        _add_expense(
            db, rajasthan_trip, [arjun, priya, rohan, ananya],
            payer=ananya, title="Johari Bazaar street food & saffron lassi", category="food",
            amount=1800.0, incurred_on=today,
        )
        _add_expense(
            db, rajasthan_trip, [arjun, priya, rohan, ananya],
            payer=arjun, title="Jaipur to Udaipur AC Tempo Traveller highway transfer", category="transport",
            amount=12000.0, incurred_on=today,
            notes="Private van with luggage rack and experienced highway driver.",
        )

        rajasthan_members = [
            m for m in db.query(TripMember).filter(TripMember.trip_id == rajasthan_trip.id).all()
        ]
        _persist_recommendation_batch(
            db, rajasthan_trip, rajasthan_members, arjun, mode="everyone_wins", for_date=today
        )

    # Ensure travel circles for Arjun
    ensure_seed_circles(db, arjun.id)

    # --- 2. Integrated Solo Trip: Kerala Backwaters & Solitude ---
    existing_kerala_trip = (
        db.query(Trip).filter(Trip.created_by == arjun.id, Trip.destination_name.like("%Kerala%")).first()
    )
    if not existing_kerala_trip:
        kerala_trip = Trip(
            name="Kerala Backwaters & Solitude",
            description=(
                "A mindful solo retreat through emerald village backwaters, mist-clad Munnar tea ridges, "
                "and coastal Kochi. Integrated with the SAFAR Solo Safety Centre."
            ),
            destination_id=kerala.id,
            destination_name="Munnar & Alleppey, Kerala, India",
            start_date=today + timedelta(days=12),
            end_date=today + timedelta(days=18),
            group_size=1,
            budget_total=35000.0,
            currency="INR",
            base_lat=9.9312,
            base_lon=76.2673,
            status="active",
            privacy="private",
            trip_type="solo",
            created_by=arjun.id,
        )
        db.add(kerala_trip)
        db.flush()

        _add_member(db, kerala_trip, arjun, role="owner", budget_limit=5000.0)

        kerala_itinerary = Itinerary(trip_id=kerala_trip.id, confirmed_version=0)
        db.add(kerala_itinerary)
        db.flush()

        fort_kochi = kerala_activities["Fort Kochi Heritage & Chinese Fishing Nets Walk"]
        alleppey_canoe = kerala_activities["Alleppey Backwaters Traditional Canoe Cruise"]
        munnar_tea = kerala_activities["Munnar Tea Estate & Kolukkumalai Cloud Walk"]

        _add_item(
            db, kerala_itinerary, kerala_trip, user_id=arjun.id,
            day=kerala_trip.start_date, start_time="16:00",
            title="Fort Kochi Heritage & Chinese Fishing Nets Walk", activity=fort_kochi,
            duration_minutes=90, cost=0.0, sort_order=1,
        )
        _add_item(
            db, kerala_itinerary, kerala_trip, user_id=arjun.id,
            day=kerala_trip.start_date + timedelta(days=1), start_time="08:30",
            title="Alleppey Backwaters Traditional Canoe Cruise", activity=alleppey_canoe,
            duration_minutes=150, cost=800.0, sort_order=1,
        )
        _add_item(
            db, kerala_itinerary, kerala_trip, user_id=arjun.id,
            day=kerala_trip.start_date + timedelta(days=3), start_time="06:00",
            title="Munnar Tea Estate & Kolukkumalai Cloud Walk", activity=munnar_tea,
            duration_minutes=120, cost=500.0, sort_order=1,
        )
        record_itinerary_version(db, kerala_itinerary, user_id=arjun.id, note="Solo travel anchor points")

        # Solo Safety Centre Configuration
        contact_1 = EmergencyContact(
            trip_id=kerala_trip.id,
            user_id=arjun.id,
            name="Priya Sharma (Sister)",
            relationship="Sister / Next of Kin",
            phone="+91 98765 43210",
            email="priya@safar.demo",
            is_primary=True,
            notes="Lives in Mumbai; has copy of travel documents.",
        )
        contact_2 = EmergencyContact(
            trip_id=kerala_trip.id,
            user_id=arjun.id,
            name="Dr. Rajesh Mehta (Father)",
            relationship="Father",
            phone="+91 98220 54321",
            is_primary=False,
            notes="Bengaluru residence.",
        )
        db.add_all([contact_1, contact_2])

        checkin_1 = TripCheckIn(
            trip_id=kerala_trip.id,
            user_id=arjun.id,
            status="safe",
            location_name="Fort Kochi Heritage Homestay",
            lat=9.9656,
            lon=76.2422,
            message="Checked in at homestay. Heading out to see Chinese fishing nets. Battery 88%, all peaceful.",
        )
        checkin_2 = TripCheckIn(
            trip_id=kerala_trip.id,
            user_id=arjun.id,
            status="safe",
            location_name="Alleppey Backwater Jetty",
            lat=9.4981,
            lon=76.3388,
            message="Boarded village eco-canoe with certified oarsman. Beautiful quiet waters.",
        )
        db.add_all([checkin_1, checkin_2])

        safety_settings = SoloSafetySettings(
            trip_id=kerala_trip.id,
            check_in_frequency_hours=6,
            last_check_in_at=utcnow() - timedelta(hours=2),
            next_check_in_due=utcnow() + timedelta(hours=4),
            location_sharing_enabled=True,
            share_token="safar-solo-arjun-kerala",
        )
        db.add(safety_settings)

        # Solo Trip Memories & Expenses
        db.add(
            TripMemory(
                trip_id=kerala_trip.id,
                user_id=arjun.id,
                kind="text",
                text_content="Morning mist rising off the backwaters. A kingfisher hovered right over the canoe bow.",
                captured_at=_ago(1),
                visibility="trip",
            )
        )
        _add_expense(
            db, kerala_trip, [arjun],
            payer=arjun, title="Fort Kochi heritage homestay (Night 1)", category="stay",
            amount=2800.0, incurred_on=today,
        )
        _add_expense(
            db, kerala_trip, [arjun],
            payer=arjun, title="Village backwater canoe excursion", category="activity",
            amount=1600.0, incurred_on=today,
        )

    # --- 3. Completed Historical Journey: Varanasi Dawn on the Ganges ---
    existing_varanasi_trip = (
        db.query(Trip).filter(Trip.created_by == arjun.id, Trip.destination_name.like("%Varanasi%")).first()
    )
    if not existing_varanasi_trip:
        varanasi_trip = Trip(
            name="Varanasi Dawn on the Ganges",
            description="A completed spiritual journey through the oldest living city, captured for memory replay.",
            destination_id=varanasi.id,
            destination_name="Varanasi, Uttar Pradesh, India",
            start_date=today - timedelta(days=120),
            end_date=today - timedelta(days=115),
            group_size=2,
            budget_total=40000.0,
            currency="INR",
            base_lat=25.3176,
            base_lon=82.9739,
            status="completed",
            privacy="private",
            trip_type="group",
            created_by=arjun.id,
        )
        db.add(varanasi_trip)
        db.flush()

        _add_member(db, varanasi_trip, arjun, role="owner", budget_limit=4000.0)
        _add_member(db, varanasi_trip, priya, role="member", budget_limit=3500.0)

        ganges_boat = varanasi_activities["Ganges Sunrise Boat Prayers"]
        sarnath = varanasi_activities["Dhamek Stupa & Sarnath Peace Walk"]

        db.add_all(
            [
                ActivityFeedback(
                    user_id=arjun.id,
                    trip_id=varanasi_trip.id,
                    activity_id=ganges_boat.id,
                    sentiment="loved",
                    consented=True,
                ),
                ActivityFeedback(
                    user_id=priya.id,
                    trip_id=varanasi_trip.id,
                    activity_id=sarnath.id,
                    sentiment="loved",
                    consented=True,
                ),
                TripMemory(
                    trip_id=varanasi_trip.id,
                    user_id=arjun.id,
                    kind="text",
                    text_content="5:30 AM on the wooden rowboat. The temple bells echoed across the mist and golden water.",
                    captured_at=utcnow() - timedelta(days=118),
                    visibility="trip",
                ),
                TripMemory(
                    trip_id=varanasi_trip.id,
                    user_id=priya.id,
                    kind="text",
                    text_content="Watching master Banarasi silk weavers at work on vintage wooden handlooms in the old alleyways.",
                    captured_at=utcnow() - timedelta(days=117),
                    visibility="trip",
                ),
            ]
        )
        _add_expense(
            db, varanasi_trip, [arjun, priya],
            payer=arjun, title="Sunrise wooden rowboat across 24 ghats", category="activity",
            amount=1800.0, incurred_on=today - timedelta(days=119),
        )
        _add_expense(
            db, varanasi_trip, [arjun, priya],
            payer=priya, title="Brijrama Palace rooftop breakfast overlooking Ganges", category="food",
            amount=3200.0, incurred_on=today - timedelta(days=118),
        )

    audit(
        db,
        action="seed.indian_demo_completed",
        entity_type="system",
        detail={"primary_user": "arjun@safar.demo", "trips": 3},
    )

    db.commit()
    return {
        "seeded": True,
        "primary_user": "arjun@safar.demo",
        "demo_password": DEMO_PASSWORD,
        "trips": [
            "Rajasthan Royal Heritage & Forts (Group)",
            "Kerala Backwaters & Solitude (Solo)",
            "Varanasi Dawn on the Ganges (Completed)",
        ],
    }


def main() -> None:
    from app.db.context import system_context
    from app.db.session import SessionLocal

    db = SessionLocal()
    try:
        with system_context(db):
            result = seed_indian_demo(db, force=True)
            print(result)
    finally:
        db.close()


if __name__ == "__main__":
    main()
