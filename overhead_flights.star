"""
Applet: Overhead Flights
Summary: Closest planes, own tar1090
Description: Shows the aircraft nearest your ADS-B receiver: origin and destination with a progress arrow, callsign, an altitude history line, and a scrolling line with airline, aircraft type, altitude and ground speed. Shows a clock when nothing is in range.
Author: Aaron
"""

load("cache.star", "cache")
load("encoding/json.star", "json")
load("http.star", "http")
load("math.star", "math")
load("render.star", "render")
load("schema.star", "schema")
load("time.star", "time")

EXAMPLE_TAR1090 = "http://raspberrypi.local/tar1090"
TRACK_GAP_SECONDS = 120  # a gap in the history longer than this starts a new track
DEFAULT_TRAIL_MINUTES = "30"  # the line shows the whole track, but at most this many minutes of it
MAX_TRIES = 8  # how many planes to look up before giving up on finding airport codes
DEFAULT_MAX_NM = "50"
DEFAULT_ROUTE_SOURCE = "adsbim"  # "adsbim", "flightaware" or "tfms"
DEFAULT_TFMS = "http://tfms-host:8099"  # the tfms-r14 lookup service (FAA TFMS filed flight plans), LAN only
TFMS_TTL = 30  # seconds; the lookup is local and free, and the best flight can change as tracks arrive
AEROAPI_TTL = 6 * 3600  # a flight's route does not change; each lookup costs money, so reuse it
DEFAULT_TIMEZONE = "America/New_York"

ADSBDB = "https://api.adsbdb.com/v0"
USER_AGENT = "tronbyt-overhead-flights"
AEROAPI = "https://aeroapi.flightaware.com/aeroapi"
ROUTESET = "http://adsb.im/api/0/routeset"  # tar1090's own route source; it asks for http and a contact in the User-Agent

FONT_CODES = "terminus-14"
FONT_CALLSIGN = "CG-pixel-4x5-mono"
FONT_SCROLL = "6x10"
SCROLL_ADVANCE = 6  # pixels per character in FONT_SCROLL
CODE_ADVANCE = 8  # pixels from one letter to the next: 7 wide glyph plus a 1 px gap
CODES_W = 3 * CODE_ADVANCE - 1  # visible width of a three-letter code
ARROW_X = CODES_W + 1
ARROW_W = 64 - 2 * ARROW_X
ARROW_Y = 3  # the arrow area is 9 rows (3 to 11); the letters of FONT_CODES span rows 2 to 11, so the head sits on their bottom row
GRAPH_H = 5  # height of the middle row, same as the callsign font
GRAPH_MIN_SPAN_FT = 2000  # altitude range that fills the whole graph height at least; level flight stays on the middle row
TOP_H = 14
COLOR_CODES = "#ee0"
COLOR_ARROW = "#8f0"
COLOR_TRACK = "#f80"
COLOR_CALLSIGN = "#84f"
COLOR_SCROLL = "#e3e"
COLOR_CLOCK = "#ee0"

EARTH_KM = 6371.0

# tar1090's altitude colours (ColorByAlt in your tar1090's defaults.js; config.js leaves it at the
# default): hue by altitude in feet, linearly interpolated, saturation 88, lightness by hue.
ALT_HUE = [(0, 20), (2000, 32.5), (4000, 43), (6000, 54), (8000, 72), (9000, 85), (11000, 140), (40000, 300), (51000, 360)]
HUE_LIGHT = [(0, 53), (20, 50), (32, 54), (40, 52), (46, 51), (50, 46), (60, 43), (80, 41), (100, 41), (120, 41), (140, 41), (160, 40), (180, 40), (190, 44), (198, 50), (200, 58), (220, 58), (240, 58), (255, 55), (266, 55), (270, 58), (280, 58), (290, 47), (300, 43), (310, 48), (320, 48), (340, 52), (360, 53)]
ALT_SATURATION = 88

# Light-weight letters for airport codes: 10 rows separated by /, # = lit pixel.
LIGHT_GLYPHS = {
    "A": ".####./#....#/#....#/#....#/#....#/######/#....#/#....#/#....#/#....#",
    "B": "#####./#....#/#....#/#....#/#####./#....#/#....#/#....#/#....#/#####.",
    "C": ".####./#....#/#...../#...../#...../#...../#...../#...../#....#/.####.",
    "D": "####../#...#./#....#/#....#/#....#/#....#/#....#/#....#/#...#./####..",
    "E": "######/#...../#...../#...../#####./#...../#...../#...../#...../######",
    "F": "######/#...../#...../#...../#####./#...../#...../#...../#...../#.....",
    "G": ".####./#....#/#...../#...../#...../#..###/#....#/#....#/#....#/.####.",
    "H": "#....#/#....#/#....#/#....#/######/#....#/#....#/#....#/#....#/#....#",
    "I": ".####./..#.../..#.../..#.../..#.../..#.../..#.../..#.../..#.../.####.",
    "J": "..####/....#./....#./....#./....#./....#./....#./#...#./#...#./.###..",
    "K": "#....#/#...#./#..#../#.#.../##..../##..../#.#.../#..#../#...#./#....#",
    "L": "#...../#...../#...../#...../#...../#...../#...../#...../#...../######",
    "M": "#....#/##..##/#.##.#/#.##.#/#....#/#....#/#....#/#....#/#....#/#....#",
    "N": "#....#/##...#/##...#/#.#..#/#.#..#/#..#.#/#..#.#/#...##/#...##/#....#",
    "O": ".####./#....#/#....#/#....#/#....#/#....#/#....#/#....#/#....#/.####.",
    "P": "#####./#....#/#....#/#....#/#....#/#####./#...../#...../#...../#.....",
    "Q": ".####./#....#/#....#/#....#/#....#/#....#/#....#/#..#.#/#...#./.###.#",
    "R": "#####./#....#/#....#/#....#/#....#/#####./#..#../#...#./#....#/#....#",
    "S": ".####./#....#/#...../#...../.####./.....#/.....#/.....#/#....#/.####.",
    "T": "######/..#.../..#.../..#.../..#.../..#.../..#.../..#.../..#.../..#...",
    "U": "#....#/#....#/#....#/#....#/#....#/#....#/#....#/#....#/#....#/.####.",
    "V": "#....#/#....#/#....#/#....#/#....#/.#..#./.#..#./.#..#./..##../..##..",
    "W": "#....#/#....#/#....#/#....#/#....#/#....#/#.##.#/#.##.#/##..##/##..##",
    "X": "#....#/#....#/.#..#./.#..#./..##../..##../.#..#./.#..#./#....#/#....#",
    "Y": "#....#/#....#/.#..#./.#..#./..##../..##../..##../..##../..##../..##..",
    "Z": "######/.....#/.....#/....#./...#../..#.../.#..../#...../#...../######",
}

def interpolate(table, x):
    if x <= table[0][0]:
        return table[0][1]
    for i in range(1, len(table)):
        if x <= table[i][0]:
            x0, y0 = table[i - 1]
            x1, y1 = table[i]
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return table[len(table) - 1][1]

def hex_byte(v):
    digits = "0123456789abcdef"
    n = int(v + 0.5)
    n = max(0, min(255, n))
    return digits[n // 16] + digits[n % 16]

def altitude_color(alt_ft):
    hue = interpolate(ALT_HUE, alt_ft)
    sat = ALT_SATURATION / 100.0
    light = interpolate(HUE_LIGHT, hue) / 100.0
    a = sat * min(light, 1 - light)
    rgb = ""
    for n in [0, 8, 4]:
        k = n + hue / 30.0
        k = k - 12 * int(k / 12)
        rgb += hex_byte(255 * (light - a * max(-1, min(k - 3, 9 - k, 1))))
    return "#" + rgb

def haversine_km(lat1, lon1, lat2, lon2):
    rad = math.pi / 180.0
    dlat = (lat2 - lat1) * rad
    dlon = (lon2 - lon1) * rad
    a = math.sin(dlat / 2) * math.sin(dlat / 2) + math.cos(lat1 * rad) * math.cos(lat2 * rad) * math.sin(dlon / 2) * math.sin(dlon / 2)
    return 2 * EARTH_KM * math.asin(math.sqrt(a))

def with_commas(n):
    s = str(int(n))
    out = ""
    for i in range(len(s)):
        if i > 0 and (len(s) - i) % 3 == 0:
            out += ","
        out += s[i]
    return out

def get_json(url, ttl):
    resp = http.get(url, headers = {"User-Agent": USER_AGENT}, ttl_seconds = ttl)
    if resp.status_code != 200:
        return None
    return resp.json()

def fetch_history(base_url):
    # Recent snapshots from tar1090's history chunks (about an hour, 8 s apart), oldest first.
    # Each snapshot is {"now": seconds, "aircraft": [[hex, alt_baro, gs, track, lat, lon, seen_pos, type, flight, ...], ...]}.
    base = base_url.rstrip("/")
    files = []
    listing = get_json("%s/chunks/chunks.json" % base, 60)
    if listing == None:
        return files
    for name in listing.get("chunks", []):
        chunk = get_json("%s/chunks/%s" % (base, name), 86400 if name.startswith("chunk_") else 5)
        if chunk != None:
            files.extend(chunk.get("files", []))
    return files

def altitude_track(files, hexcode, now, current_alt):
    # [(seconds, altitude_ft)] for the plane's current unbroken track, oldest first, ending now.
    samples = []
    for f in files:
        for row in f["aircraft"]:
            if row[0] == hexcode and (type(row[1]) == "int" or type(row[1]) == "float"):
                samples.append((f["now"], row[1]))
                break
    track = []
    for t, alt in samples:
        if len(track) > 0 and t - track[len(track) - 1][0] > TRACK_GAP_SECONDS:
            track = []  # a gap this long starts a new track
        track.append((t, alt))
    if len(track) > 0 and now - track[len(track) - 1][0] > TRACK_GAP_SECONDS:
        track = []
    track.append((now, current_alt))
    return track

def altitude_at(track, t):
    if t <= track[0][0]:
        return track[0][1]
    for i in range(1, len(track)):
        if t <= track[i][0]:
            t0, a0 = track[i - 1]
            t1, a1 = track[i]
            if t1 == t0:
                return a1
            return a0 + (a1 - a0) * (t - t0) / (t1 - t0)
    return track[len(track) - 1][1]

def altitude_gradient(track, width, max_window):
    # `width` columns, oldest on the left, newest on the right, GRAPH_H px high. The window is the
    # whole track, scaled to the full width, but at most the last `max_window` seconds. Nothing is padded
    # before the track began (at least 60 s, so a plane just seen does not divide by zero).
    # Colour is tar1090's altitude colour. Height is the altitude, scaled to the window's own range
    # (at least GRAPH_MIN_SPAN_FT, so level flight is a straight line) and centred on the middle row.
    now = track[len(track) - 1][0]
    window = max(min(now - track[0][0], max_window), 60)
    alts = []
    for i in range(width):
        t = now - window * (1 - i / float(max(width - 1, 1)))
        alts.append(altitude_at(track, t))
    lo = min(alts)
    hi = max(alts)
    mid = (lo + hi) / 2.0
    span = max(hi - lo, GRAPH_MIN_SPAN_FT)
    middle_row = (GRAPH_H - 1) / 2.0
    cols = []
    prev = None
    for alt in alts:
        y = int(middle_row - (alt - mid) / span * (GRAPH_H - 1) + 0.5)
        y = max(0, min(GRAPH_H - 1, y))
        if prev == None:
            prev = y
        top = min(y, prev)
        h = abs(y - prev) + 1  # joins this column to the previous one, so steep climbs stay connected
        cols.append(render.Padding(
            pad = (0, top, 0, GRAPH_H - top - h),
            child = render.Box(width = 1, height = h, color = altitude_color(alt)),
        ))
        prev = y
    return render.Row(children = cols)

def fetch_planes(base_url, max_nm):
    data = get_json("%s/data/aircraft.json" % base_url.rstrip("/"), 5)
    if data == None or "aircraft" not in data:
        return [], 0
    planes = []
    for a in data["aircraft"]:
        callsign = a.get("flight", "").strip()
        alt = a.get("alt_baro")
        dist = a.get("r_dst")
        if callsign == "" or "lat" not in a or "lon" not in a:
            continue
        if type(alt) != "int" and type(alt) != "float":
            continue  # "ground" or unknown
        if dist == None or dist > max_nm:
            continue
        if a.get("seen_pos", 0) > 60:
            continue
        planes.append(a)
    return sorted(planes, key = lambda p: p["r_dst"]), data["now"]

def fetch_route(callsign):
    data = get_json("%s/callsign/%s" % (ADSBDB, callsign), 3600)
    if data == None:
        return None
    r = data.get("response")
    if type(r) != "dict":
        return None
    return r.get("flightroute")

def pick_leg(airports, pos):
    # A route can have stops (IST-LGG-JFK). The display shows the leg the plane is on: the pair of
    # neighbouring airports whose distances to the plane add up to the least beyond the pair's own
    # distance. Without airport coordinates or a position, the last leg.
    n = len(airports)
    best = [airports[n - 2], airports[n - 1]]
    if pos == None or n < 3:
        return best
    best_cost = None
    for i in range(n - 1):
        a = airports[i]
        b = airports[i + 1]
        if a.get("lat") == None or b.get("lat") == None:
            return [airports[n - 2], airports[n - 1]]
        cost = haversine_km(a["lat"], a["lon"], pos[0], pos[1]) + haversine_km(b["lat"], b["lon"], pos[0], pos[1]) - haversine_km(a["lat"], a["lon"], b["lat"], b["lon"])
        if best_cost == None or cost < best_cost:
            best_cost = cost
            best = [a, b]
    return best

def fetch_routes(planes, contact):
    # Routes from the same service tar1090 uses. It is given each plane's position as well as its
    # callsign, which is how it picks the right leg when an airline reuses a callsign. One request
    # covers all the planes. Without a contact address nothing is sent and every route is unknown.
    routes = {}
    if contact == "" or len(planes) == 0:
        return routes
    positions = {}
    for p in planes:
        positions[p["flight"].strip()] = (p["lat"], p["lon"])
    body = {"planes": [{"callsign": p["flight"].strip(), "lat": p["lat"], "lng": p["lon"]} for p in planes]}
    resp = http.post(
        ROUTESET,
        headers = {"User-Agent": "%s (%s)" % (USER_AGENT, contact), "Content-Type": "application/json"},
        json_body = body,
        ttl_seconds = 30,
    )
    if resp.status_code != 200:
        return routes
    data = resp.json()
    if type(data) != "list":
        return routes
    for r in data:
        if type(r) != "dict" or r.get("plausible") == False:
            continue
        airports = r.get("_airports")
        if type(airports) != "list" or len(airports) < 2:
            continue
        pos = positions.get(r.get("callsign", ""))
        leg = pick_leg(airports, pos)
        ends = []
        for a in leg:
            ends.append({"iata_code": a.get("iata"), "latitude": a.get("lat"), "longitude": a.get("lon")})
        routes[r.get("callsign", "")] = {"origin": ends[0], "destination": ends[1]}
    return routes

def fetch_tfms(callsign, base):
    # Origin and destination (IATA) of the flight that is in the air now under this callsign, from
    # the local tfms-r14 service. 404 (no current flight) or any failure means unknown.
    resp = http.get(
        "%s/lookup" % base.rstrip("/"),
        params = {"acid": callsign},
        headers = {"User-Agent": USER_AGENT, "Accept": "application/json"},
        ttl_seconds = TFMS_TTL,
    )
    if resp.status_code != 200:
        return None
    data = resp.json()
    if type(data) != "dict":
        return None
    route = {
        "origin": {"iata_code": data.get("origin")},
        "destination": {"iata_code": data.get("destination")},
    }
    progress = data.get("progress_time_based")
    if progress != None:
        route["progress"] = min(1.0, max(0.0, progress))
    return route

def lookup_flightaware(callsign, key):
    # The flight that is in the air now under this callsign, from FlightAware's AeroAPI
    # (the flight list holds recent, current and scheduled flights). Costs a little per lookup,
    # hence the long cache. Without a key, or if the lookup fails, the route is unknown.
    if key == "":
        return None
    resp = http.get(
        "%s/flights/%s" % (AEROAPI, callsign),
        headers = {"x-apikey": key, "Accept": "application/json", "User-Agent": USER_AGENT},
        ttl_seconds = AEROAPI_TTL,
    )
    if resp.status_code != 200:
        return None
    data = resp.json()
    flights = data.get("flights") if type(data) == "dict" else None
    if type(flights) != "list":
        return None
    best = None
    for f in flights:
        if f.get("cancelled") == True or f.get("actual_off") == None or f.get("actual_on") != None:
            continue  # not airborne now
        if best == None or f["actual_off"] > best["actual_off"]:
            best = f
    if best == None or type(best.get("origin")) != "dict" or type(best.get("destination")) != "dict":
        return None
    progress = best.get("progress_percent")
    route = {
        "origin": {"iata_code": best["origin"].get("code_iata")},
        "destination": {"iata_code": best["destination"].get("code_iata")},
    }
    if progress != None:
        route["progress"] = min(1.0, max(0.0, progress / 100.0))
    return route

def aeroapi_allowed(cap, tz):
    # Counts one lookup against today's cap. False once the cap is used up. An empty cap means no
    # limit; anything that is not a whole number allows nothing, so a typo cannot cost money.
    # The count lives in the server's cache, so a server restart starts it again from zero.
    if cap == "":
        return True
    if not cap.isdigit():
        return False
    day = "aeroapi-count-%s" % time.now().in_location(tz).format("2006-01-02")
    used = int(cache.get(day) or "0")
    if used >= int(cap):
        return False
    cache.set(day, str(used + 1), ttl_seconds = 2 * 86400)
    return True

def fetch_flightaware(callsign, key, cap, tz):
    # Answers are kept here as well as in the HTTP cache, so a route already looked up (and paid
    # for) still shows after the daily cap is reached.
    if key == "":
        return None
    saved = cache.get("aeroapi-route-" + callsign)
    if saved != None:
        return json.decode(saved)
    if not aeroapi_allowed(cap, tz):
        return None
    route = lookup_flightaware(callsign, key)
    cache.set("aeroapi-route-" + callsign, json.encode(route), ttl_seconds = AEROAPI_TTL)
    return route

def fetch_type(hexcode):
    data = get_json("%s/aircraft/%s" % (ADSBDB, hexcode), 86400)
    if data == None:
        return None
    r = data.get("response")
    if type(r) != "dict":
        return None
    ac = r.get("aircraft")
    if ac == None:
        return None
    return ac.get("icao_type") or ac.get("type")

def progress(route, plane):
    # Share of the route flown, from the plane's distance to each end.
    if route == None:
        return None
    if route.get("progress") != None:
        return route["progress"]  # FlightAware gives the progress itself
    o = route.get("origin")
    d = route.get("destination")
    if o == None or d == None or o.get("latitude") == None or d.get("latitude") == None:
        return None
    to_o = haversine_km(o["latitude"], o["longitude"], plane["lat"], plane["lon"])
    to_d = haversine_km(d["latitude"], d["longitude"], plane["lat"], plane["lon"])
    if to_o + to_d == 0:
        return None
    return to_o / (to_o + to_d)

def arrow(width, frac):
    # 9 px area on rows 3 to 11 (with ARROW_Y): the head is 9 px tall and sits on the letters' bottom row (11);
    # the line is 1 px on the middle row (7). Green-yellow is the head and the part flown, orange the part ahead (after 1 blank column).
    height = 9
    track = render.Padding(pad = (0, 4, 0, 0), child = render.Box(width = width, height = 1, color = COLOR_TRACK))
    if frac == None:
        return render.Stack(children = [render.Box(width = width, height = height), track])

    # Flown line length, 2 px at the left-most position up to width - 5 at the right-most, where the
    # head's tip reaches the last column of the area. Rounded, so a plane close to either end sits at that end.
    most = width - 5
    shaft = 2 + int(frac * (most - 2) + 0.5)
    shaft = max(2, min(most, shaft))
    line = render.Padding(pad = (0, 4, 0, 0), child = render.Box(width = shaft, height = 1, color = COLOR_ARROW))
    head = render.Padding(
        pad = (shaft, 0, 0, 0),
        child = render.Row(
            cross_align = "center",
            children = [
                render.Box(width = 1, height = 9, color = COLOR_ARROW),
                render.Box(width = 1, height = 7, color = COLOR_ARROW),
                render.Box(width = 1, height = 5, color = COLOR_ARROW),
                render.Box(width = 1, height = 3, color = COLOR_ARROW),
                render.Box(width = 1, height = 1, color = COLOR_ARROW),
            ],
        ),
    )

    # The line ahead starts one blank column after the head's tip (head: shaft to shaft + 4).
    ahead_x = shaft + 6
    children = [render.Box(width = width, height = height), line, head]
    if ahead_x < width:
        children.append(render.Padding(pad = (ahead_x, 4, 0, 0), child = render.Box(width = width - ahead_x, height = 1, color = COLOR_TRACK)))
    return render.Stack(children = children)

def light_letter(ch):
    # The light weight: 6 px wide, 1 px strokes, same height as the bold letters (terminus-14).
    rows = LIGHT_GLYPHS.get(ch, "").split("/")
    boxes = []
    for y in range(len(rows)):
        row = rows[y]
        x = 0
        for _ in range(len(row)):
            if x >= len(row):
                break
            if row[x] != "#":
                x += 1
                continue
            e = x
            for _ in range(len(row)):
                if e < len(row) and row[e] == "#":
                    e += 1
            boxes.append(render.Padding(pad = (x, y + 2, 0, 0), child = render.Box(width = e - x, height = 1, color = COLOR_CODES)))
            x = e
    return render.Stack(children = boxes)

def code_text(text, bold):
    # Letters placed one at a time, so the gap can be 1 px (the font's own gap is 2 px).
    # Bold is the font's own letters; the light weight is drawn from LIGHT_GLYPHS.
    kids = []
    for i in range(len(text)):
        if bold or text[i] not in LIGHT_GLYPHS:
            letter = render.Text(text[i], font = FONT_CODES, color = COLOR_CODES)
        else:
            letter = light_letter(text[i])
        kids.append(render.Padding(pad = (CODE_ADVANCE * i, 0, 0, 0), child = letter))
    return render.Stack(children = kids)

def has_codes(route):
    if route == None:
        return False
    return code(route.get("origin")) != "---" and code(route.get("destination")) != "---"

def code(airport):
    if airport == None:
        return "---"
    return airport.get("iata_code") or "---"

def plane_view(plane, route, track, max_window, home):
    callsign = plane["flight"].strip()
    frac = progress(route, plane)

    origin = code(route.get("origin")) if route != None else "---"
    dest = code(route.get("destination")) if route != None else "---"

    airline = ""
    if route != None and route.get("airline") != None:
        airline = route["airline"].get("name", "")
    equipment = plane.get("t") or fetch_type(plane["hex"]) or ""

    parts = []
    for p in [airline, equipment]:
        if p != "":
            parts.append(p)
    parts.append("%s ft" % with_commas(plane["alt_baro"]))
    if "gs" in plane:
        parts.append("%d kt" % int(plane["gs"]))
    scroll = " - ".join(parts)

    top = render.Stack(
        children = [
            code_text(origin, home == "" or origin == home),
            render.Padding(pad = (ARROW_X, ARROW_Y, 0, 0), child = arrow(ARROW_W, frac)),
            render.Padding(pad = (64 - CODES_W, 0, 0, 0), child = code_text(dest, home == "" or dest == home)),
        ],
    )
    sep_x = 5 * len(callsign) + 3  # callsign (5 px per letter, 1 px gap) then a 3 px gap
    sep_w = max(2, 64 - sep_x)  # runs to the right edge
    middle = render.Row(
        expanded = True,
        main_align = "start",
        cross_align = "center",
        children = [
            render.Text(callsign, font = FONT_CALLSIGN, color = COLOR_CALLSIGN),
            render.Padding(pad = (3, 0, 0, 0), child = altitude_gradient(track, sep_w, max_window)),
        ],
    )

    # The text enters from the right and leaves on the left. Pixlet caps an animation at 15 s,
    # so the frame delay is chosen to fit the whole scroll (text width + 64 frames) in 14 s;
    # otherwise the animation is cut off mid-scroll and jumps back to the start.
    frames = SCROLL_ADVANCE * len(scroll) + 64
    delay = min(50, max(20, 14000 // frames))
    bottom = render.Marquee(width = 64, offset_start = 64, offset_end = 64, child = render.Text(scroll, font = FONT_SCROLL, color = COLOR_SCROLL))

    return render.Root(
        delay = delay,
        child = render.Column(
            expanded = True,
            main_align = "space_between",
            # The 2 px of bottom padding moves the middle row up 1 px, so the gaps above and below it are both 3 px.
            children = [top, render.Padding(pad = (0, 0, 0, 2), child = middle), bottom],
        ),
    )

def clock_view(tz):
    now = time.now().in_location(tz)
    return render.Root(
        child = render.Box(
            child = render.Text(now.format("15:04"), font = "10x20", color = COLOR_CLOCK),
        ),
    )

def sample_view():
    # Shown until a tar1090 address is set. A made-up flight, labelled as such, with no network requests.
    plane = {"flight": "SAMPLE1", "alt_baro": 24000, "gs": 430, "t": "B738", "lat": 0, "lon": 0}
    route = {
        "origin": {"iata_code": "JFK"},
        "destination": {"iata_code": "LAX"},
        "progress": 0.4,
        "airline": {"name": "Sample data: set your tar1090 address"},
    }
    track = [(0, 4000), (200, 12000), (400, 19000), (600, 24000), (900, 24000)]
    return plane_view(plane, route, track, 900, "JFK")

def main(config):
    base_url = (config.get("tar1090_url") or "").strip()
    if base_url == "":
        return sample_view()
    max_nm = float(config.get("max_nm") or DEFAULT_MAX_NM)
    tz = config.get("timezone") or DEFAULT_TIMEZONE
    home = (config.get("home_airport") or "").strip().upper()

    planes, now = fetch_planes(base_url, max_nm)
    if len(planes) == 0:
        return clock_view(tz)

    # The closest plane that has origin and destination airport codes. Planes without them
    # (no route known) are passed over, nearest first, up to MAX_TRIES of them. If none has
    # codes, show the closest plane anyway, without codes.
    files = fetch_history(base_url)
    max_window = int(float(config.get("trail_max_minutes") or DEFAULT_TRAIL_MINUTES) * 60)
    source = config.get("route_source") or DEFAULT_ROUTE_SOURCE
    routes = {}
    chosen = planes[0]
    if source == "flightaware":
        # Paid lookups: only the plane that gets displayed (the nearest one), cached for hours.
        # Planes further away are never looked up; without codes the nearest is shown without them.
        key = (config.get("aeroapi_key") or "").strip()
        name = planes[0]["flight"].strip()
        cap = (config.get("aeroapi_daily_cap") or "").strip()
        r = fetch_flightaware(name, key, cap, tz)
        if r != None:
            routes[name] = r
    elif source == "tfms":
        # Free and local: ask for the nearest planes in turn and stop at the first with both codes.
        base = (config.get("tfms_url") or DEFAULT_TFMS).strip()
        for i in range(min(len(planes), MAX_TRIES)):
            name = planes[i]["flight"].strip()
            r = fetch_tfms(name, base)
            if r != None:
                routes[name] = r
            if has_codes(r):
                chosen = planes[i]
                break
    else:
        contact = (config.get("route_contact") or "").strip()
        routes = fetch_routes(planes[:MAX_TRIES], contact)
        for i in range(min(len(planes), MAX_TRIES)):
            if has_codes(routes.get(planes[i]["flight"].strip())):
                chosen = planes[i]
                break
    callsign = chosen["flight"].strip()
    route = {"origin": None, "destination": None}
    if callsign in routes:
        route = routes[callsign]

    # The airline name still comes from adsbdb (its callsign data is fine for that; only its routes go stale).
    info = fetch_route(callsign)
    if info != None:
        route = dict(route)
        route["airline"] = info.get("airline")
    track = altitude_track(files, chosen["hex"], now, chosen["alt_baro"])
    return plane_view(chosen, route, track, max_window, home)

def get_schema():
    return schema.Schema(
        version = "1",
        fields = [
            schema.Text(
                id = "tar1090_url",
                name = "tar1090 address",
                desc = "Base address of your tar1090, without /data/aircraft.json, for example %s. Sample data is shown until set." % EXAMPLE_TAR1090,
                icon = "plane",
                default = "",
            ),
            schema.Text(
                id = "max_nm",
                name = "Range (nautical miles)",
                desc = "Only planes within this distance of the receiver are shown.",
                icon = "ruler",
                default = DEFAULT_MAX_NM,
            ),
            schema.Text(
                id = "trail_max_minutes",
                name = "Altitude line: longest history (minutes)",
                desc = "The line shows the plane's whole track, scaled to its width, but never more than the last this many minutes.",
                icon = "clock",
                default = DEFAULT_TRAIL_MINUTES,
            ),
            schema.Dropdown(
                id = "route_source",
                name = "Route source",
                desc = "Where origin and destination come from: your local TFMS lookup (FAA filed flight plans, free), FlightAware's AeroAPI (needs a key; costs per lookup) or adsb.im (the free service tar1090 uses; stored routes per callsign).",
                icon = "route",
                default = DEFAULT_ROUTE_SOURCE,
                options = [
                    schema.Option(display = "adsb.im (free, tar1090's source)", value = "adsbim"),
                    schema.Option(display = "FlightAware AeroAPI (key needed)", value = "flightaware"),
                    schema.Option(display = "TFMS lookup (FAA filed plans, local service)", value = "tfms"),
                ],
            ),
            schema.Text(
                id = "aeroapi_key",
                name = "FlightAware AeroAPI key",
                desc = "Used when the route source is FlightAware. Each new flight looked up costs a fraction of a cent against your AeroAPI allowance. Without a key, routes are unknown.",
                icon = "key",
                default = "",
                secret = True,
            ),
            schema.Text(
                id = "aeroapi_daily_cap",
                name = "AeroAPI daily lookup cap (optional)",
                desc = "Most AeroAPI lookups per day. Empty means no cap. Routes already looked up still show once it is reached. Restarting the server resets the count.",
                icon = "gauge",
                default = "",
            ),
            schema.Text(
                id = "tfms_url",
                name = "TFMS lookup address",
                desc = "Used when the route source is TFMS: base address of your tfms-r14 lookup service.",
                icon = "server",
                default = DEFAULT_TFMS,
            ),
            schema.Text(
                id = "route_contact",
                name = "adsb.im contact (email)",
                desc = "Used when the route source is adsb.im: sent to adsb.im in every request, as it requires. Without it, routes are unknown.",
                icon = "envelope",
                default = "",
            ),
            schema.Text(
                id = "home_airport",
                name = "Home airport (IATA code)",
                desc = "Your airport's code is drawn bold when a flight starts or ends there; other codes are light. Leave empty to draw every code bold.",
                icon = "plane",
                default = "",
            ),
            schema.Text(
                id = "timezone",
                name = "Time zone for the clock",
                desc = "Shown when no plane is in range, for example America/New_York.",
                icon = "globe",
                default = DEFAULT_TIMEZONE,
            ),
        ],
    )
