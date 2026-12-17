"""Day maps for offline use and traffic-aware car journeys."""
import io
import math
import re
from datetime import datetime
from zoneinfo import ZoneInfo

import json
from urllib.parse import urlencode
from urllib.request import urlopen
from PIL import Image, ImageDraw, ImageFont

from app import nearby
from app.config import settings


def point(item):
    lat, lon = item.get("lat"), item.get("lon")
    if (isinstance(lat, (float, int)) and isinstance(lon, (float, int))
            and -85 <= lat <= 85 and -180 <= lon <= 180 and (lat or lon)):
        return lat, lon
    return None


def traffic(a, b):
    """Only stop coordinates are sent. Keep the secret query out of HTTP client logs."""
    path = f"{a[0]:.6f},{a[1]:.6f}:{b[0]:.6f},{b[1]:.6f}"
    params = urlencode({"key":settings.tomtom_api_key, "traffic":"true", "travelMode":"car",
                        "routeRepresentation":"summaryOnly"})
    try:
        with urlopen("https://api.tomtom.com/routing/1/calculateRoute/" + path + "/json?" + params, timeout=8) as res:
            summary = json.loads(res.read(512000))["routes"][0]["summary"]
        return (max(0, math.ceil(summary["trafficDelayInSeconds"] / 60)),
                math.ceil(summary["travelTimeInSeconds"] / 60))
    except (OSError, IndexError, KeyError, TypeError, ValueError, OverflowError):
        return None


def minute(text):
    if not re.fullmatch(r"([01]?\d|2[0-3]):[0-5]\d", str(text)):
        return None
    h, m = map(int, text.split(":"))
    return h * 60 + m


def shift(items, start, delay, protected):
    """Prepare a preview. The caller commits only conflict-free edits."""
    changes = []
    for i in range(start, len(items)):
        item = items[i]
        before = minute(item.get("time"))
        if before is None:
            return [], "Missing start time. Review the day manually."
        if i in protected or item.get("fixed"):
            if i == start:
                return [], "The next stop is locked or already visited."
            prev = items[i-1]
            if minute(prev["time"]) + delay + int(prev.get("duration_min") or 0) > before:
                return [], "Delay conflicts with a protected stop. Review the day manually."
            break
        after = before + delay
        if after + int(item.get("duration_min") or 0) > 1440:
            return [], "Delay crosses midnight. Review the day manually."
        changes.append({"index": i, "name": item["name"], "before": item["time"],
                        "time": f"{after//60:02}:{after%60:02}"})
    return changes, ""


def traffic_shift(items, index, delay, duration, protected):
    scheduled = minute(items[index].get("time"))
    if scheduled is None:
        return [], "No planned arrival time."
    now = datetime.now(ZoneInfo(settings.trip_tz))
    late = now.hour * 60 + now.minute + duration - scheduled
    amount = min(delay, late)
    if amount < 5:
        return [], "No traffic adjustment needed."
    if amount > 120:
        return [], "Major delay. Review the day manually."
    return shift(items, index, amount, protected)


def offline_map(items, day):
    stops = [(i+1, s, point(s)) for i, s in enumerate(items) if point(s)]
    if not stops or len(stops) > 24:
        return None
    # One bounded vector request per day. Do not prefetch public raster tiles.
    filters = "".join(f'way["highway"](around:550,{lat:.6f},{lon:.6f});' for _, _, (lat, lon) in stops)
    try:
        ways = nearby._query(f"[out:json][timeout:10];({filters});out body geom 1800;", timeout=12)
    except nearby.NearbyUnavailable:
        ways = []
    canvas = Image.new("RGB", (1320, 154 + 600 * ((len(stops)+1)//2)), "#f9f4eb")
    draw = ImageDraw.Draw(canvas)
    def font(size):
        for family in ("DejaVuSans.ttf", "arial.ttf"):
            try:
                return ImageFont.truetype(family, size)
            except OSError:
                pass
        return ImageFont.load_default(size=size)
    header, title, body, small = [font(n) for n in (36, 24, 18, 14)]
    draw.text((32, 18), f"SAFAR   /   DAY {day}    ·    LOCAL STREET MAPS", font=header, fill="#163f43")
    draw.text((32, 74), "North up   |   Each panel covers 1.2 km around a stop   |   © OpenStreetMap contributors   ·   openstreetmap.org/copyright", font=body, fill="#355455")
    covered = 0
    for j, (number, s, (lat, lon)) in enumerate(stops):
        x, y = 24+(j%2)*650, 120+(j//2)*600
        label = f"{number}. {s['name']}".replace("\n", " ")
        face = title if draw.textlength(label, font=title) <= 618 else body
        if draw.textlength(label, font=face) > 618:
            while draw.textlength(label+"…", font=face) > 618:
                label = label[:-1]
            label += "…"
        draw.text((x,y), label, font=face, fill="#173e40")
        draw.text((x,y+34), f"{lat:.5f}, {lon:.5f}", font=body, fill="#355455")
        panel = Image.new("RGB", (618, 515), "#e6ece2")
        pen = ImageDraw.Draw(panel)
        def xy(p):
            return (309+(p["lon"]-lon)*111320*math.cos(math.radians(lat))*.515,
                    257-(p["lat"]-lat)*111320*.515)
        labels = {}
        found = False
        for way in ways:
            pts = [xy(p) for p in way.get("geometry", []) if p and "lat" in p and "lon" in p]
            if len(pts)<2:
                continue
            visible = [p for p in pts if 0 <= p[0] < 618 and 0 <= p[1] < 515]
            if not visible:
                continue
            found = True
            tags = way.get("tags", {})
            major = tags.get("highway") in ("motorway","trunk","primary","secondary","tertiary")
            pen.line(pts, fill="#da9c50" if major else "#9aada9", width=6 if major else 3)
            name = tags.get("name:en") or tags.get("name")
            if name:
                px,py=visible[len(visible)//2]
                if 75<px<540 and 20<py<460:
                    labels.setdefault((int(px//165),int(py//55)), (px,py,name))
        used = set()
        occupied = [(284,232,334,282)]
        for px, py, name in labels.values():
            if name in used:
                continue
            label = name if len(name)<=23 else name[:22]+"…"
            x0,y0,x1,y1 = pen.textbbox((px,py),label,anchor="mm",font=small,stroke_width=3)
            if x0<4 or x1>614 or any(x0<r and x1>l and y0<b and y1>t for l,t,r,b in occupied):
                continue
            used.add(name)
            occupied.append((x0-3,y0-3,x1+3,y1+3))
            pen.text((px,py),label,anchor="mm",font=small,fill="#243838",stroke_width=2,stroke_fill="#ffffff")
        if found:
            covered += 1
        else:
            pen.text((309,170),"Street data unavailable · pin only",anchor="mm",font=body,fill="#354746")
        pen.ellipse((293,241,325,273),fill="#af410c",outline="white",width=3)
        pen.text((309,257),str(number),anchor="mm",font=body,fill="white")
        pen.line((20,485,123,485),fill="#173e40",width=5)
        pen.text((130,473),"200 m",font=body,fill="#173e40")
        canvas.paste(panel,(x,y+62))
    if len(stops)%2:
        # Use the last panel for a geographic overview when the day has an odd number of stops.
        x,y=674,120+(len(stops)//2)*600
        draw.text((x,y), "Day overview" if len(stops)>1 else "Stop details", font=title, fill="#173e40")
        draw.text((x,y+34), f"{covered} of {len(items)} stops have street coverage",font=body,fill="#355455")
        if len(stops)==1:
            import textwrap
            s=stops[0][1]
            lines=[s.get("area"),s.get("description"),s.get("tip")]
            draw.multiline_text((x,y+90),"\n\n".join(textwrap.fill(str(t),49) for t in lines if t)[:620],
                                font=body, spacing=7, fill="#355455")
        else:
            draw.text((x,y+65),"Lines show visit order, not driving directions",font=body,fill="#355455")
            ys=[a for _,_,(a,b) in stops]
            xs=[b*math.cos(math.radians(sum(ys)/len(ys))) for _,_,(a,b) in stops]
            scale=min(520/max(.00001,max(xs)-min(xs)),376/max(.00001,max(ys)-min(ys)))
            coords=[(x+302+(a-(min(xs)+max(xs))/2)*scale,y+310-(b-(min(ys)+max(ys))/2)*scale) for a,b in zip(xs,ys)]
            draw.line(coords, fill="#da9c50", width=4)
            for (px,py),(number,_,_) in zip(coords,stops):
                draw.ellipse((px-16,py-16,px+16,py+16),fill="#173e40")
                draw.text((px,py),str(number),anchor="mm",font=body,fill="white")
    out = io.BytesIO()
    canvas.save(out,"PNG")
    return out.getvalue(), covered, len(stops)
