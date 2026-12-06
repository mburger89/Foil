#!/usr/bin/env python3
"""Generate foil-shell-round1.sketch (Sketch file format v196)."""
import json, math, os, subprocess, uuid, zipfile, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "foil-shell-round1.sketch")
CACHE = os.path.join(HERE, "measure-cache.json")
TEXT_DY = 0.0  # calibration of glyph position inside the line box

_cache = json.load(open(CACHE)) if os.path.exists(CACHE) else {}
_pending = {}


def uid():
    return str(uuid.uuid4()).upper()


# ---------------------------------------------------------------- colours
def col(h, a=None):
    h = h.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    al = int(h[6:8], 16) / 255 if len(h) == 8 else 1.0
    if a is not None:
        al = a
    return {"_class": "color", "alpha": round(al, 4), "blue": round(b, 5), "green": round(g, 5), "red": round(r, 5)}


# ---------------------------------------------------------------- fonts
FONTS = {"regular": "HelveticaNeue", "medium": "HelveticaNeue-Medium", "bold": "HelveticaNeue-Bold",
         "italic": "HelveticaNeue-Italic"}


def font_for(weight, size):
    if weight == "semibold":
        return FONTS["medium"] if size >= 19 else FONTS["bold"]
    return FONTS[weight]


def measure(font, size, text, kern, width=0):
    key = json.dumps([font, size, text, kern, width])
    if key in _cache:
        return _cache[key]
    _pending[key] = {"font": font, "size": float(size), "text": text, "kern": float(kern), "width": float(width)}
    return {"w": size * len(text) * 0.5, "lines": 1}


def flush_measures():
    if not _pending:
        return False
    keys = list(_pending)
    res = subprocess.run([os.path.join(HERE, "measure")], input=json.dumps([_pending[k] for k in keys]),
                         capture_output=True, text=True, check=True)
    for k, v in zip(keys, json.loads(res.stdout)):
        _cache[k] = v
    json.dump(_cache, open(CACHE, "w"))
    _pending.clear()
    return True


# ---------------------------------------------------------------- layer plumbing
def base(cls, name, x, y, w, h, style=None, **extra):
    d = {
        "_class": cls, "do_objectID": uid(), "booleanOperation": -1, "isFixedToViewport": False,
        "isFlippedHorizontal": False, "isFlippedVertical": False, "isLocked": False, "isTemplate": False,
        "isVisible": True, "hasCustomPrototypeVisibility": False, "hasExplicitConstraints": False,
        "layerListExpandedType": 0, "name": name, "nameIsFixed": True, "resizingConstraint": 63,
        "resizingType": 0, "rotation": 0, "shouldBreakMaskChain": False,
        "exportOptions": {"_class": "exportOptions", "includedLayerIds": [], "layerOptions": 0,
                          "shouldTrim": False, "exportFormats": []},
        "frame": {"_class": "rect", "constrainProportions": False, "height": h, "width": w, "x": x, "y": y},
        "clippingMaskMode": 0, "hasClippingMask": False, "prototypeScrolling": 0,
        "style": style or mkstyle(),
    }
    d.update(extra)
    return d


def mkstyle(fill=None, border=None, bw=1, bpos=0, cap=0, join=0, opacity=1.0, shadow=None):
    fills = []
    if fill is not None:
        fills.append({"_class": "fill", "isEnabled": True, "fillType": 0, "color": fill,
                      "contextSettings": {"_class": "graphicsContextSettings", "blendMode": 0, "opacity": 1,
                                          "isProgressive": False},
                      "noiseIndex": 0, "noiseIntensity": 0, "patternFillType": 1, "patternTileScale": 1})
    borders = []
    if border is not None:
        borders.append({"_class": "border", "isEnabled": True, "color": border, "fillType": 0,
                        "position": bpos, "thickness": bw,
                        "contextSettings": {"_class": "graphicsContextSettings", "blendMode": 0, "opacity": 1,
                                            "isProgressive": False}})
    return {"_class": "style", "do_objectID": uid(), "endMarkerType": 0, "miterLimit": 10, "startMarkerType": 0,
            "windingRule": 1, "blurs": [], "borders": borders,
            "borderOptions": {"_class": "borderOptions", "isEnabled": True, "dashPattern": [], "centerDashes": True,
                              "lineCapStyle": cap, "lineJoinStyle": join},
            "colorControls": {"_class": "colorControls", "isEnabled": False, "brightness": 0, "contrast": 1,
                              "hue": 0, "saturation": 1},
            "contextSettings": {"_class": "graphicsContextSettings", "blendMode": 0, "opacity": opacity,
                                "isProgressive": False},
            "fills": fills, "shadows": [] if shadow is None else [{"_class": "shadow", "isEnabled": True, "blurRadius": shadow[1], "color": shadow[2], "contextSettings": {"_class": "graphicsContextSettings", "blendMode": 0, "opacity": 1, "isProgressive": False}, "offsetX": 0, "offsetY": shadow[0], "spread": 0}]}


def cpt(x, y, r=0):
    return {"_class": "curvePoint", "cornerRadius": r, "cornerStyle": 0, "curveFrom": "{%g, %g}" % (x, y),
            "curveMode": 1, "curveTo": "{%g, %g}" % (x, y), "hasCurveFrom": False, "hasCurveTo": False,
            "point": "{%g, %g}" % (x, y)}


def rect(name, x, y, w, h, fill=None, border=None, bw=1, bpos=0, radius=0, radii=None, shadow=None):
    r = radii or [radius] * 4
    pts = [cpt(0, 0, r[0]), cpt(1, 0, r[1]), cpt(1, 1, r[2]), cpt(0, 1, r[3])]
    return base("rectangle", name, x, y, w, h, mkstyle(fill, border, bw, bpos, shadow=shadow), edited=False, isClosed=True,
                pointRadiusBehaviour=1, points=pts, fixedRadius=max(r), needsConvertionToNewRoundCorners=False,
                hasConvertedToNewRoundCorners=True)


def oval(name, x, y, w, h, fill=None, border=None, bw=1):
    k = 0.5522847498 / 2
    def p(px, py, ti, to):
        return {"_class": "curvePoint", "cornerRadius": 0, "cornerStyle": 0,
                "curveFrom": "{%g, %g}" % to, "curveMode": 2, "curveTo": "{%g, %g}" % ti,
                "hasCurveFrom": True, "hasCurveTo": True, "point": "{%g, %g}" % (px, py)}
    pts = [p(.5, 0, (.5 - k, 0), (.5 + k, 0)), p(1, .5, (1, .5 - k), (1, .5 + k)),
           p(.5, 1, (.5 + k, 1), (.5 - k, 1)), p(0, .5, (0, .5 + k), (0, .5 - k))]
    return base("oval", name, x, y, w, h, mkstyle(fill, border, bw), edited=False, isClosed=True,
                pointRadiusBehaviour=1, points=pts)


def path(name, pts, closed=False, fill=None, border=None, bw=1.2):
    xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
    x0, y0 = min(xs), min(ys)
    w = max(max(xs) - x0, 0.01); h = max(max(ys) - y0, 0.01)
    cps = [cpt((px - x0) / w, (py - y0) / h) for px, py in pts]
    return base("shapePath", name, x0, y0, w, h,
                mkstyle(fill, border, bw, 0, cap=1, join=1), edited=True, isClosed=closed,
                pointRadiusBehaviour=1, points=cps)


def group(name, children, expanded=True):
    xs0 = min(c["frame"]["x"] for c in children); ys0 = min(c["frame"]["y"] for c in children)
    xs1 = max(c["frame"]["x"] + c["frame"]["width"] for c in children)
    ys1 = max(c["frame"]["y"] + c["frame"]["height"] for c in children)
    for c in children:
        c["frame"]["x"] = round(c["frame"]["x"] - xs0, 4)
        c["frame"]["y"] = round(c["frame"]["y"] - ys0, 4)
    g = base("group", name, xs0, ys0, xs1 - xs0, ys1 - ys0, layers=children, hasClickThrough=False,
             groupLayout={"_class": "MSImmutableFreeformGroupLayout"}, layerListExpandedType=1 if expanded else 2)
    return g


def text(name, runs, x, y, size, weight, color, lh=None, width=None, kern=0, align=0, strike=False):
    """runs: str or list of (str, colorDict). y = top of line box. Returns layer."""
    if isinstance(runs, str):
        runs = [(runs, color)]
    s = "".join(r[0] for r in runs)
    lh = lh or round(size * 1.3)
    fname = font_for(weight, size)
    if width:
        m = measure(fname, size, s, kern, width)
        w = width; h = lh * m["lines"]; behaviour = 1
    else:
        tw = sum(measure(font_for(r[2] if len(r) > 2 else weight, size), size, r[0], kern)["w"] for r in runs)
        w = math.ceil(tw + 0.5); h = lh; behaviour = 0
    attrs_list = []; loc = 0
    for run in runs:
        rs, rc = run[0], run[1]
        rf = font_for(run[2], size) if len(run) > 2 else fname
        a = {"MSAttributedStringFontAttribute": {"_class": "fontDescriptor",
                                                  "attributes": {"name": rf, "size": size}},
             "paragraphStyle": {"_class": "paragraphStyle", "alignment": align, "maximumLineHeight": lh,
                                "minimumLineHeight": lh},
             "MSAttributedStringColorAttribute": rc}
        if kern:
            a["kerning"] = kern
        if strike:
            a["strikethroughStyle"] = 1
        attrs_list.append({"_class": "stringAttribute", "location": loc, "length": len(rs), "attributes": a})
        loc += len(rs)
    first = attrs_list[0]["attributes"]
    if len(runs) > 1 and len(runs[0]) > 2:
        first = dict(first)
    ts = {"_class": "textStyle", "encodedAttributes": first, "verticalAlignment": 0, "skipColors": False,
          "skipAlignment": False}
    st = mkstyle(); st["textStyle"] = ts
    return base("text", name, x, y + TEXT_DY, w, h, st, attributedString={"_class": "attributedString",
                "string": s, "attributes": attrs_list}, automaticallyDrawOnUnderlyingPath=False,
                dontSynchroniseWithSymbol=False, lineSpacingBehaviour=2, textBehaviour=behaviour,
                glyphBounds="{{0, 0}, {%g, %g}}" % (w, h))


# ---------------------------------------------------------------- glyph helpers (all return layer lists)
def chevron_lr(name, cx, cy, h, color, direction, bw=1.5):
    """open chevron: direction -1 = ‹, +1 = ›. h = height."""
    hw = h * 0.45
    if direction < 0:
        pts = [(cx + hw / 2, cy - h / 2), (cx - hw / 2, cy), (cx + hw / 2, cy + h / 2)]
    else:
        pts = [(cx - hw / 2, cy - h / 2), (cx + hw / 2, cy), (cx - hw / 2, cy + h / 2)]
    return path(name, pts, False, None, color, bw)


def tri(name, cx, cy, expanded, color):
    if expanded:  # ▾
        pts = [(cx - 4, cy - 2.2), (cx + 4, cy - 2.2), (cx, cy + 2.8)]
    else:  # ▸
        pts = [(cx - 2.2, cy - 4), (cx - 2.2, cy + 4), (cx + 2.8, cy)]
    return path(name, pts, True, color, color, 0.5)


def magnifier(name, x, y, s, color):
    """s = overall size."""
    d = s * 0.66
    ring = oval(name + " / lens", x + 0.75, y + 0.75, d, d, None, color, 1.5)
    handle = path(name + " / handle", [(x + 0.75 + d * 0.86, y + 0.75 + d * 0.86), (x + s - 0.75, y + s - 0.75)],
                  False, None, color, 1.5)
    return group(name, [ring, handle], False)


def star(name, cx, cy, R, color, filled):
    pts = []
    for i in range(10):
        r = R if i % 2 == 0 else R * 0.42
        a = -math.pi / 2 + i * math.pi / 5
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a) * 1.0 + 0.5))
    return path(name, pts, True, color if filled else None, color, 1.3)


def bolt(name, x, y, h, color):
    pts = [(x + 6.5, y), (x + 1, y + h * 0.58), (x + 5.5, y + h * 0.58), (x + 4.5, y + h), (x + 11, y + h * 0.4),
           (x + 6.5, y + h * 0.4)]
    return path(name, pts, True, None, color, 1.2)


def plus(name, cx, cy, s, color):
    a = rect(name + " / h", cx - s / 2, cy - 0.75, s, 1.5, color, radius=0.75)
    b = rect(name + " / v", cx - 0.75, cy - s / 2, 1.5, s, color, radius=0.75)
    return group(name, [a, b], False)


def page_glyph(name, x, y, color):
    # 14pt box, 10 wide page with folded corner
    pts = [(x + 2.5, y + 0.5), (x + 8, y + 0.5), (x + 11.5, y + 4), (x + 11.5, y + 13.5), (x + 2.5, y + 13.5)]
    outline = path(name + " / outline", pts, True, None, color, 1.1)
    fold = path(name + " / fold", [(x + 8, y + 0.5), (x + 8, y + 4), (x + 11.5, y + 4)], False, None, color, 1.1)
    return group(name, [outline, fold], False)


def folder_glyph(name, x, y, color):
    pts = [(x + 0.5, y + 2.5), (x + 5, y + 2.5), (x + 6.5, y + 4), (x + 13.5, y + 4), (x + 13.5, y + 12),
           (x + 0.5, y + 12)]
    return path(name, pts, True, None, color, 1.1)


def check(name, x, y, color, bw=2):
    return path(name, [(x + 4, y + 8.3), (x + 6.8, y + 11), (x + 12, y + 5)], False, None, color, bw)


# ---------------------------------------------------------------- content definitions
FAV = ["Launch plan", "Reading list"]
REC = ["Launch plan", "Weekly review", "Groceries"]
# (kind, label, level, expanded or None, selected)
PAGES = [("page", "Inbox", 0, None), ("folder", "Projects", 0, True), ("page", "Foil", 1, True),
         ("page", "Launch plan", 2, None, True), ("page", "Design notes", 2, None), ("page", "Garden", 1, None),
         ("page", "Recipes", 0, True), ("page", "Sourdough", 1, None), ("page", "Weeknight pasta", 1, None),
         ("page", "Work", 0, False), ("page", "Reading list", 0, None), ("folder", "Archive", 0, False)]

THEMES = {
    "A": {
        "light": dict(win="#FFFFFF", side="#FAFAF9", sepline="#0000000F", text="#1F1F1F", sec="#8A8A8A",
                      accent="#2F6FEB", border="#00000026"),
        "dark": dict(win="#1A1A1A", side="#202020", sepline="#FFFFFF0F", text="#E8E8E8", sec="#8C8C8C",
                     accent="#5B8CFF", border="#FFFFFF26"),
    },
    "B": {
        "light": dict(win="#FFFFFF", side="#ECEAE7", text="#1D1D1F", sec="#86868B", accent="#D99A00",
                      line="#0000001A", field="#0000000D", border="#00000026"),
        "dark": dict(win="#1E1E1E", side="#2A2928", text="#F2F2F2", sec="#98989D", accent="#FFB938",
                     line="#FFFFFF1A", field="#FFFFFF14", border="#FFFFFF26"),
    },
    "C": {
        "light": dict(win="#FFFFFF", side="#F7F6F3", text="#37352F", sec="#91918E", accent="#2383E2", hl="#FFD86A66",
                      selfill="#00000008", border="#00000026"),
        "dark": dict(win="#191919", side="#202020", text="#E6E6E5", sec="#9B9B9B", accent="#529CCA", hl="#8A6D1A99",
                     selfill="#FFFFFF0E", border="#FFFFFF26"),
    },
}

DIRS = {
    "A": dict(title="A Paper", desc="Dropbox Paper's calm page: a quiet sidebar, a wide-margined centred column, almost no chrome.",
              side_w=248, row_h=28, row_size=13, pad=12, hdr_size=11, hdr_weight="regular", hdr_upper=False),
    "B": dict(title="B Notes", desc="A native Mac notes app: a full-height sidebar with sections, a toolbar with search, the page aligned left.",
              side_w=268, row_h=30, row_size=13, pad=14, hdr_size=11, hdr_weight="semibold", hdr_upper=True),
    "C": dict(title="C Workspace", desc="Notion's workspace: a vault switcher and quick actions in the sidebar, a top bar with the breadcrumb, a centred page.",
              side_w=252, row_h=28, row_size=14, pad=10, hdr_size=12, hdr_weight="semibold", hdr_upper=False),
}


def sidebar_rows(d, T, th, y):
    """Returns (layers, endY). th: theme colours."""
    L = []
    W = d["side_w"]; rh = d["row_h"]; sz = d["row_size"]; pad = d["pad"]
    text_c = col(th["text"]); sec_c = col(th["sec"])

    def header(label, y):
        lab = label.upper() if d["hdr_upper"] else label
        kern = 0.5 if d["hdr_upper"] else 0
        hh = 24
        L.append(text("Section / " + label, lab, pad + 8, y + 3, d["hdr_size"], d["hdr_weight"], sec_c, lh=16, kern=kern))
        return y + hh

    def row(kind, label, level, expanded, selected, y, section):
        nm = "Tree / %s%s" % (label, " (selected)" if selected else "")
        if section != "Pages":
            nm = "%s / %s" % (section, label)
        parts = []
        sx = 8
        if selected:
            if T == "A":
                parts.append(rect("Selection", sx, y, W - 2 * sx, rh, col(th["accent"], 0.12), radius=6))
            elif T == "B":
                parts.append(rect("Selection", sx, y, W - 2 * sx, rh, col(th["accent"], 0.85), radius=6))
            else:
                parts.append(rect("Selection", sx, y, W - 2 * sx, rh, col(th["selfill"]), radius=4))
        if T == "A":
            fg = col(th["accent"]) if selected else text_c
            ic = col(th["accent"]) if selected else sec_c
        elif T == "B":
            fg = col("#FFFFFF") if selected else text_c
            ic = col("#FFFFFF") if selected else sec_c
        else:
            fg = text_c; ic = sec_c
        x0 = pad + 6 + level * 16
        cy = y + rh / 2
        if expanded is not None:
            parts.append(tri("Chevron", x0 + 7, cy, expanded, ic))
        gx = x0 + 16
        parts.append((folder_glyph if kind == "folder" else page_glyph)("Icon / " + kind, gx, cy - 7, ic))
        wt = "semibold" if (selected and T == "C") else "regular"
        parts.append(text("Label", label, gx + 14 + 7, cy - round(sz * 1.3) / 2, sz, wt, fg, lh=round(sz * 1.3)))
        return group(nm, parts, False), y + rh

    y = header("Favourites", y)
    for p in FAV:
        g, y = row("page", p, 0, None, False, y, "Favourites"); L.append(g)
    y += 8
    y = header("Recents", y)
    for p in REC:
        g, y = row("page", p, 0, None, False, y, "Recents"); L.append(g)
    y += 8
    y = header("Pages", y)
    for it in PAGES:
        sel = len(it) > 4 and it[4]
        g, y = row(it[0], it[1], it[2], it[3], sel, y, "Pages"); L.append(g)
    return L, y


def page_blocks(d, T, th, x, y, w, cfg):
    """cfg: title, h2, body, lh, gap, edited(bool)"""
    L = []
    tc = col(th["text"]); sc = col(th["sec"]); ac = col(th["accent"])
    gap = cfg["gap"]; body = cfg["body"]; lh = cfg["lh"]
    tl = round(cfg["title"] * 1.2)
    L.append(text("Title", "Launch plan", x, y, cfg["title"], "bold", tc, lh=tl)); y += tl
    if cfg.get("edited"):
        y += 4
        L.append(text("Edited line", "Edited 2 minutes ago", x, y, 12, "regular", sc, lh=16)); y += 16
    y += gap
    ptxt = cfg.get("para", "Ship the vault and the shell by the end of the month, then start on the block editor.")
    p = text("Paragraph", ptxt, x, y, body, "regular", tc, lh=lh, width=w)
    L.append(p); y += p["frame"]["height"] + gap
    h2l = round(cfg["h2"] * 1.3)
    L.append(text("Heading / This week", "This week", x, y, cfg["h2"], "semibold", tc, lh=h2l)); y += h2l + gap
    todos = [("Vendor SQLite with full-text search", True), ("Page names and the page tree", True),
             ("Autosave and conflict handling", False), ("Quick open (⌘P)", False)]
    li = 2
    for i, (t, done) in enumerate(todos):
        by = y + (lh - 16) / 2
        if done:
            parts = [rect("Box", x, by, 16, 16, ac, radius=4), check("Check", x, by, col("#FFFFFF"))]
        else:
            parts = [rect("Box", x + 0.75, by + 0.75, 14.5, 14.5, None, sc, 1.5, 0, radius=3.5)]
        if cfg.get("hl") and i == 2:
            pre = "Autosave and "
            fn = font_for("regular", body)
            px = measure(fn, body, pre, 0)["w"]; mw = measure(fn, body, "conflict", 0)["w"]
            parts.append(rect("Match highlight", x + 26 + px - 1, y + 2, mw + 2, lh - 4, col(th["hl"]), radius=3))
        parts.append(text("Text", t, x + 26, y, body, "regular", sc if done else tc, lh=lh, strike=done))
        L.append(group("To-do %d%s" % (i + 1, " (done)" if done else ""), parts, False))
        y += lh + li
    y += gap - li
    L.append(text("Heading / Notes", "Notes", x, y, cfg["h2"], "semibold", tc, lh=h2l)); y += h2l + gap
    bullets = ["Pages are plain .md files, so any Markdown app can open them.",
               "The search index lives outside the vault and can be rebuilt at any time."]
    for i, t in enumerate(bullets):
        parts = [oval("Dot", x + 8 - 2.5, y + lh / 2 - 2.5, 5, 5, tc),
                 text("Text", t, x + 26, y, body, "regular", tc, lh=lh, width=w - 26)]
        L.append(group("Bullet %d" % (i + 1), parts, False))
        y += parts[1]["frame"]["height"] + li
    y += gap - li
    q = text("Quote text", "Nothing is ever overwritten silently.", x + 16, y, body, "regular", tc, lh=lh, width=w - 16)
    bar = rect("Quote bar", x, y, 3, q["frame"]["height"], col(th["accent"], 0.6), radius=1.5)
    L.append(group("Quote", [bar, q], False))
    return L


def traffic(T):
    cs = ["#FF5F57", "#FEBC2E", "#28C840"]; nm = ["Close", "Minimise", "Zoom"]
    return group("Traffic lights", [oval(nm[i], 20 + 20 * i, 20, 12, 12, col(cs[i])) for i in range(3)], False)


def window(T, mode, variant="main"):
    d = DIRS[T]; th = THEMES[T][mode]; W = d["side_w"]
    tc = col(th["text"]); sc = col(th["sec"])
    layers = []
    layers.append(rect("Window background", 0, 0, 1280, 800, col(th["win"]), radius=10))
    sec_c = sc
    # ---- sidebar
    sb = [rect("Sidebar background", 0, 0, W, 800, col(th["side"]), radii=[10, 0, 0, 10])]
    if T == "A":
        sb.append(rect("Sidebar separator", W - 1, 0, 1, 800, col(th["sepline"])))
        sb.append(chevron_lr("Back", 168, 26, 12, sec_c, -1))
        sb.append(chevron_lr("Forward", 192, 26, 12, sec_c, 1))
        sb.append(magnifier("Search", 212, 18, 16, sec_c))
        sb.append(text("Vault name", "Notes", 20, 49, 13, "semibold", tc, lh=18))
        rows, _ = sidebar_rows(d, T, th, 78)
    elif T == "B":
        rows, _ = sidebar_rows(d, T, th, 52)
    else:
        sw = rect("Vault icon", 14, 46, 22, 22, col(th["accent"]), radius=5)
        n = text("Vault icon letter", "N", 14, 46, 13, "semibold", col("#FFFFFF"), lh=22, width=22, align=2)
        sb.append(group("Vault switcher", [sw, n,
                          text("Vault name", "Notes", 44, 48, 14, "semibold", tc, lh=18),
                          tri("Switcher chevron", 100, 57, True, sec_c)], False))
        qa = []
        yy = 80
        for nm, kind in () if variant == "search" else (("Search", "mag"), ("Quick open", "bolt"), ("New page", "plus")):
            parts = []
            if kind == "mag":
                parts.append(magnifier("Icon", 18, yy + 7, 14, sec_c))
            elif kind == "bolt":
                parts.append(bolt("Icon", 19, yy + 7, 14, sec_c))
            else:
                parts.append(plus("Icon", 25, yy + 14, 12, sec_c))
            parts.append(text("Label", nm, 42, yy + 5, 14, "regular", tc, lh=18))
            if nm == "Quick open":
                kt = text("Shortcut", "⌘P", 0, yy + 5, 13, "regular", sc, lh=18)
                kt["frame"]["x"] = W - 14 - kt["frame"]["width"]
                parts.append(kt)
            qa.append(group("Quick action / " + nm, parts, False)); yy += 28
        if variant == "search":
            rows = [search_pane(th, 84)]
        else:
            sb.append(group("Quick actions", qa))
            rows, _ = sidebar_rows(d, T, th, yy + 14)
    sb += rows
    sidebar = group("Sidebar", sb)
    # ---- toolbar / page
    page = []
    toolbar = None
    crumb_sz = {"A": 12, "B": 13, "C": 14}[T]
    segs = [("Projects", sec_c), (" / ", sec_c), ("Foil", sec_c), (" / ", sec_c),
            ("Launch plan", sec_c if T == "A" else tc)]
    if T == "A":
        page += page_blocks(d, T, th, W + (1280 - W - 660) / 2, 120, 660,
                            dict(title=40, h2=22, body=16, lh=26, gap=14))
        page.append(text("Breadcrumb", segs, W + 24, 16, 12, "regular", sec_c, lh=16))
    elif T == "B":
        tb = [rect("Toolbar background", W, 0, 1280 - W, 52, col(th["win"]),
                   radii=[0, 10, 0, 0]),
              rect("Toolbar hairline", W, 51.5, 1280 - W, 1, col(th["line"])),
              chevron_lr("Back", W + 26, 26, 14, sec_c, -1, 1.8),
              chevron_lr("Forward", W + 58, 26, 14, sec_c, 1, 1.8),
              text("Breadcrumb", segs, W + 84, 26 - 9, 13, "regular", sc, lh=18)]
        fx = 1280 - 16 - 220
        tb.append(group("Search field", [rect("Field", fx, 12, 220, 28, col(th["field"]), radius=7),
                                         magnifier("Magnifier", fx + 9, 19, 14, sec_c),
                                         text("Placeholder", "Search", fx + 30, 17, 13, "regular", sc, lh=18)], False))
        toolbar = group("Toolbar", tb)
        page += page_blocks(d, T, th, W + 56, 52 + 36, 720,
                            dict(title=28, h2=19, body=15, lh=22, gap=10, edited=True))
    else:
        tb = [chevron_lr("Back", W + 24, 22, 14, sec_c, -1, 1.8),
              chevron_lr("Forward", W + 52, 22, 14, sec_c, 1, 1.8),
              text("Breadcrumb", segs, W + 76, 22 - 9, 14, "regular", sc, lh=18)]
        st = star("Favourite star", 1280 - 28, 22, 8, col(th["accent"]), True)
        et = text("Edited", "Edited 2m ago", 0, 22 - 9, 13, "regular", sc, lh=18)
        et["frame"]["x"] = 1280 - 28 - 8 - 14 - et["frame"]["width"]
        tb += [et, st]
        toolbar = group("Top bar", tb)
        cfg = dict(title=40, h2=24, body=16, lh=24, gap=6)
        off = 0
        if variant == "search":
            cfg["hl"] = True
        if variant == "conflict":
            notice, nh = conflict_notice(th, W)
            off = nh + 12
            cfg["para"] = "Ship the vault and the shell by the end of the month, then start on the block editor and the board view."
        page += page_blocks(d, T, th, W + (1280 - W - 708) / 2, 96 + off, 708, cfg)
    layers.append(group("Page", page))
    if toolbar:
        layers.append(toolbar)
    if variant == "conflict":
        layers.append(notice)
    layers.append(sidebar)
    layers.append(traffic(T))
    layers.append(rect("Window border", 0, 0, 1280, 800, None, col(th["border"]), 1, 1, radius=10))
    return layers


# ---------------------------------------------------------------- round 2 pieces
def rw(font, size, s, kern=0):
    return measure(font, size, s, kern)["w"]


def search_pane(th, y0):
    tc = col(th["text"]); sc = col(th["sec"]); ac = col(th["accent"]); hl = col(th["hl"])
    W = 252; L = []
    fld = [rect("Field", 12, y0, 228, 32, col(th["selfill"]), ac, 2, 1, radius=6),
           magnifier("Magnifier", 22, y0 + 9, 14, sc),
           text("Query", "conflict", 44, y0 + 7, 14, "regular", tc, lh=18)]
    cx = 240 - 10 - 8; cy = y0 + 16
    fld.append(group("Clear button", [oval("Circle", cx - 8, cy - 8, 16, 16, col(th["sec"], 0.55)),
                                      path("Cross 1", [(cx - 3, cy - 3), (cx + 3, cy + 3)], False, None, col("#FFFFFF"), 1.4),
                                      path("Cross 2", [(cx + 3, cy - 3), (cx - 3, cy + 3)], False, None, col("#FFFFFF"), 1.4)], False))
    L.append(group("Search field", fld, False))
    L.append(text("Result count", "4 results", 14, y0 + 32 + 12, 12, "regular", sc, lh=16))
    y = y0 + 32 + 12 + 16 + 6
    results = [("Launch plan", "Autosave and ", "conflict", " handling", True),
               ("Design notes", "Two edits at once make a ", "conflict", " copy beside the page.", False),
               ("Weekly review", "Sorted out the calendar ", "conflict", " with Sam.", False),
               ("Inbox", "Check the ", "conflict", " copy from Tuesday.", False)]
    f13 = font_for("regular", 13); f13b = font_for("semibold", 13)
    maxw = W - 2 * 8 - 2 * 12
    for title, pre, m, post, sel in results:
        # greedy wrap into lines of (text, kind) tokens
        toks = [(w_, "n") for w_ in pre.split()] + [(m, "m")] + [(w_, "n") for w_ in post.split()]
        lines = [[]]
        def lw(tk):
            return sum(rw(f13b if k == "m" else f13, 13, w_) for w_, k in tk) + rw(f13, 13, " ") * max(len(tk) - 1, 0)
        for t in toks:
            if lines[-1] and lw(lines[-1] + [t]) > maxw:
                lines.append([])
            lines[-1].append(t)
        lh2 = 18
        rh = 8 + 20 + 2 + lh2 * len(lines) + 8
        parts = []
        if sel:
            parts.append(rect("Selection", 8, y, W - 16, rh, col(th["selfill"]), radius=4))
        parts.append(text("Title", title, 20, y + 8, 14, "semibold", tc, lh=20))
        ly = y + 8 + 20 + 2
        for ln in lines:
            runs = []; x = 20; hlr = None
            for i, (w_, k) in enumerate(ln):
                sp = " " if i < len(ln) - 1 else ""
                if k == "m":
                    wd = rw(f13b, 13, w_)
                    hlr = rect("Match highlight", x - 1, ly + 1, wd + 2, lh2 - 2, hl, radius=3)
                    runs.append((w_, tc, "semibold"))
                    if sp: runs.append((sp, sc, "regular"))
                else:
                    runs.append((w_ + sp, sc, "regular"))
                x += rw(f13b if k == "m" else f13, 13, w_) + (rw(f13, 13, " ") if sp else 0)
            # highlight x: width of runs before the match
            if hlr is not None:
                pre_w = 0
                for r in runs:
                    if r[0] == m and len(r) > 2 and r[2] == "semibold":
                        break
                    pre_w += rw(font_for(r[2], 13), 13, r[0])
                hlr["frame"]["x"] = 20 + pre_w - 1
                parts.append(hlr)
            parts.append(text("Matching line", runs, 20, ly, 13, "regular", sc, lh=lh2))
            ly += lh2
        L.append(group("Result / " + title + (" (selected)" if sel else ""), parts, False))
        y += rh + 2
    return group("Search pane", L)


def conflict_notice(th, W):
    tc = col(th["text"]); amber = col("#D99A00" if th is THEMES["C"]["light"] else "#F2C94C")
    light = th is THEMES["C"]["light"]
    nx = W + 24; nw = 1280 - W - 48; ny = 44 + 12
    msg = "This page changed on disk while you were editing. Your version was saved as \u201cLaunch plan (conflict 2026-12-05 1430)\u201d."
    f14 = font_for("regular", 14); f13 = font_for("regular", 13)
    bw = rw(f13, 13, "Open your version") + 24
    dw = rw(f13, 13, "Dismiss")
    right = 16 + dw + 12 + bw
    tx = 14 + 16 + 10
    avail = nw - tx - right - 16
    one = rw(f14, 14, msg) <= avail
    nh = 44 if one else 60
    parts = [rect("Notice background", 0, 0, nw, nh, col("#FFF6E0" if light else "#3A3015"),
                  col("#F2C94C80" if light else "#F2C94C55"), 1, 1, radius=8)]
    iy = nh / 2 - 8
    tri_ = path("Warning triangle", [(14 + 8, iy + 1), (14 + 15.5, iy + 15), (14 + 0.5, iy + 15)], True, amber, amber, 1.2)
    bg = col("#FFF6E0" if light else "#3A3015")
    parts += [tri_, rect("Warning mark", 14 + 7.2, iy + 6, 1.6, 4.6, bg, radius=0.8), oval("Warning dot", 14 + 7.2, iy + 11.6, 1.6, 1.6, bg)]
    if one:
        parts.append(text("Notice text", msg, tx, nh / 2 - 9, 14, "regular", tc, lh=18))
    else:
        parts.append(text("Notice text", msg, tx, 10, 14, "regular", tc, lh=20, width=avail))
    bx = nw - 16 - dw - 12 - bw
    btn = [rect("Button", 0, 0, bw, 28, None, col(th["text"], 0.2), 1, 1, radius=6),
           text("Label", "Open your version", 12, 5, 13, "regular", tc, lh=18)]
    g = group("Open your version button", btn, False); g["frame"]["x"] = bx; g["frame"]["y"] = nh / 2 - 14
    parts.append(g)
    parts.append(text("Dismiss", "Dismiss", nw - 16 - dw, nh / 2 - 9, 13, "regular", col(th["sec"]), lh=18))
    g2 = group("Conflict notice", parts)
    g2["frame"]["x"] = nx; g2["frame"]["y"] = ny
    return g2, nh


def quick_open(mode):
    th = THEMES["C"][mode]; light = mode == "light"
    tc = col(th["text"]); sc = col(th["sec"]); ac = col(th["accent"])
    L = window("C", mode)
    L.append(rect("Dim layer", 0, 0, 1280, 800, col("#0000004D" if light else "#00000080"), radius=10))
    px, py, pw = 340, 96, 600
    hair = col("#0000000F" if light else "#FFFFFF14")
    P = [rect("Panel", px, py, pw, 246, col("#FFFFFF" if light else "#252525"), col("#0000000F" if light else "#FFFFFF14"), 1, 1,
              radius=10, shadow=(12, 40, col("#0000002E" if light else "#00000080")))]
    P.append(magnifier("Magnifier", px + 16, py + 18, 16, sc))
    typed = text("Typed text", "lau", px + 44, py + 15, 17, "regular", tc, lh=22)
    P.append(typed)
    P.append(rect("Caret", px + 44 + typed["frame"]["width"] + 1, py + 16, 2, 20, ac))
    P.append(rect("Field hairline", px, py + 52, pw, 1, hair))
    rows = [([("Lau", "b"), ("nch plan", "r")], "Projects / Foil", True),
            ([("Lau", "b"), ("ndry routine", "r")], "Home", False),
            ([("Lau", "b"), ("ren 1:1", "r")], "Work", False),
            ([("Pasta \u00e0 ", "r"), ("la", "b"), (" p", "r"), ("u", "b"), ("ttanesca", "r")], "Recipes", False)]
    y = py + 52 + 8
    for i, (title, path_, sel) in enumerate(rows):
        parts = []
        if sel:
            parts.append(rect("Selection", px + 6, y, pw - 12, 36, col(th["accent"], 0.14), radius=6))
        parts.append(page_glyph("Icon / page", px + 18, y + 11, sc))
        runs = [(t, tc, "semibold" if k == "b" else "regular") for t, k in title]
        parts.append(text("Title", runs, px + 42, y + 9, 14, "regular", tc, lh=18))
        pt = text("Path", path_, 0, y + 9, 13, "regular", sc, lh=18)
        pt["frame"]["x"] = px + pw - 18 - pt["frame"]["width"]
        parts.append(pt)
        P.append(group("Result %d%s" % (i + 1, " (selected)" if sel else ""), parts, False))
        y += 36
    y += 8
    P.append(rect("Footer hairline", px, y, pw, 1, hair))
    P.append(text("Footer hints", "\u2191\u2193 to move   \u21b5 to open   esc to close", px, y + 9, 12, "regular", sc, lh=16, width=pw, align=2))
    L.append(group("Quick open panel", P))
    return L


def welcome(mode):
    th = THEMES["C"][mode]
    tc = col(th["text"]); sc = col(th["sec"]); ac = col(th["accent"])
    W, H = 760, 480
    L = [rect("Window background", 0, 0, W, H, col(th["win"]), radius=10)]
    left = []
    ytop = 106
    left.append(group("App mark", [rect("Mark", 56, ytop, 64, 64, ac, radius=14),
                                   text("F", "F", 56, ytop + 12, 36, "bold", col("#FFFFFF"), lh=40, width=64, align=2)], False))
    y = ytop + 64 + 16
    left.append(text("Product name", "Foil", 56, y, 32, "bold", tc, lh=40)); y += 40 + 6
    tg = text("Tagline", "Notes you own, as plain Markdown files.", 56, y, 15, "regular", sc, lh=20, width=304)
    left.append(tg); y += tg["frame"]["height"] + 16
    bt = text("Label", "Open Vault\u2026", 0, y + 8, 14, "semibold", col("#FFFFFF"), lh=20)
    bw = bt["frame"]["width"] + 32
    bt["frame"]["x"] = 56 + 16
    left.append(group("Primary button", [rect("Button", 56, y, bw, 36, ac, radius=8), bt], False)); y += 36 + 12
    left.append(text("Helper", "Pick any folder of Markdown files, or an empty folder to start fresh.", 56, y, 12, "regular", sc, lh=16, width=300))
    L.append(group("Left column", left))
    cx, cw = 400, 324
    rows = [("Notes", "~/Library/Mobile Documents/com~apple~CloudDocs/Notes", True),
            ("Work", "~/Documents/Work notes", False), ("Recipes", "~/Dropbox/Recipes", False)]
    ch = 16 + 16 + 8 + 48 * 3 + 16
    cy0 = (H - ch) / 2
    R = [rect("Column background", cx, cy0, cw, ch, col(th["side"]), radius=10),
         text("Header", "Recent vaults", cx + 16, cy0 + 16, 12, "semibold", sc, lh=16)]
    y = cy0 + 16 + 16 + 8
    f12 = font_for("regular", 12)
    avail = cw - 16 - 40 - 8
    for nm, pth, sel in rows:
        parts = []
        if sel:
            parts.append(rect("Selection", cx + 8, y, cw - 16, 48, col(th["selfill"]), radius=4))
        parts.append(folder_glyph("Icon / folder", cx + 16, y + 17, sc))
        parts.append(text("Name", nm, cx + 40, y + 7, 14, "regular", tc, lh=18))
        shown = pth
        if rw(f12, 12, pth) > avail:
            for n in range(len(pth), 0, -1):
                if rw(f12, 12, pth[:n].rstrip() + "\u2026") <= avail:
                    shown = pth[:n].rstrip() + "\u2026"; break
        parts.append(text("Path", shown, cx + 40, y + 25, 12, "regular", sc, lh=16))
        R.append(group("Vault / " + nm + (" (selected)" if sel else ""), parts, False))
        y += 48
    L.append(group("Recent vaults", R))
    L.append(group("Traffic lights", [oval(n, 20 + 20 * i, 20, 12, 12, col(c)) for i, (n, c) in
                                      enumerate(zip(["Close", "Minimise", "Zoom"], ["#FF5F57", "#FEBC2E", "#28C840"]))], False))
    L.append(rect("Window border", 0, 0, W, H, None, col(th["border"]), 1, 1, radius=10))
    return L


def build_round2():
    ink = col("#1D1D1F"); grey = col("#6E6E73"); out = []
    out.append(text("Canvas title", "Foil: Workspace screens", 0, 0, 32, "bold", ink, lh=40))
    out.append(text("Canvas subtitle", "Quick open, search, a conflict, and the welcome window. Light on the left, dark on the right.", 0, 50, 15, "regular", grey, lh=20))
    screens = [("Quick open", "Quick open (\u2318P): a panel over a dimmed window, matched letters in bold.", lambda m: quick_open(m), 1280, 800),
               ("Search pane", "Search (\u2318\u21e7F): the sidebar becomes a search pane, matches highlighted.", lambda m: window("C", m, "search"), 1280, 800),
               ("Conflict", "A conflict: a notice under the top bar, the disk version on the page.", lambda m: window("C", m, "conflict"), 1280, 800),
               ("Welcome window", "Welcome window: no sidebar, recent vaults on the right.", lambda m: welcome(m), 760, 480)]
    for i, (nm, desc, fn, w, h) in enumerate(screens):
        ay = 220 + i * 1000
        out.append(text("Screen name / " + nm, nm, 0, ay - 84, 24, "bold", ink, lh=30))
        out.append(text("Screen description / " + nm, desc, 0, ay - 46, 14, "regular", grey, lh=18))
        for j, mode in enumerate(("light", "dark")):
            out.append(artboard("%s: %s" % (nm, mode), j * (w + 160) if w != 1280 else j * 1440, ay, fn(mode), w, h))
    return out


# ---------------------------------------------------------------- document
def artboard(name, x, y, layers, w=1280, h=800):
    a = base("group", name, x, y, w, h, layers=layers, hasClickThrough=False, groupBehavior=1,
             groupLayout={"_class": "MSImmutableFreeformGroupLayout"}, includeInCloudUpload=True,
             includeBackgroundColorInExport=False, hasBackgroundColor=False, isFlowHome=False,
             resizesContent=False, presetDictionary={}, backgroundColor=col("#FFFFFF"),
             horizontalRulerData={"_class": "rulerData", "base": 0, "guides": []},
             verticalRulerData={"_class": "rulerData", "base": 0, "guides": []},
             layerListExpandedType=0, shouldBreakMaskChain=True)
    return a


def build():
    page_layers = []
    ink = col("#1D1D1F"); grey = col("#6E6E73")
    page_layers.append(text("Canvas title", "Foil: pick a direction", 0, 0, 32, "bold", ink, lh=40))
    page_layers.append(text("Canvas subtitle", "Each window shows the same vault and page. Light on the left, dark on the right.",
                            0, 50, 15, "regular", grey, lh=20))
    y0 = 220
    for i, T in enumerate("ABC"):
        d = DIRS[T]; ay = y0 + i * 1000
        page_layers.append(text("Direction name / " + d["title"], d["title"], 0, ay - 84, 24, "bold", ink, lh=30))
        page_layers.append(text("Direction description / " + d["title"], d["desc"], 0, ay - 46, 14, "regular", grey, lh=18))
        for j, mode in enumerate(("light", "dark")):
            page_layers.append(artboard("%s: %s" % (d["title"], mode), j * 1440, ay, window(T, mode)))
    return page_layers


def mkpage(name, layers):
    pid = uid()
    page = base("page", name, 0, 0, 0, 0, layers=layers, hasClickThrough=True,
                groupLayout={"_class": "MSImmutableFreeformGroupLayout"}, includeInCloudUpload=True,
                horizontalRulerData={"_class": "rulerData", "base": 0, "guides": []},
                verticalRulerData={"_class": "rulerData", "base": 0, "guides": []},
                horizontalSizing=3, verticalSizing=3, leftPadding=0, topPadding=0, rightPadding=0, bottomPadding=0,
                paddingSelection=1, overlayBackgroundInteraction=0, presentationStyle=0, clippingBehavior=0,
                isFlowHome=False, includeBackgroundColorInExport=True, groupBehavior=0, variantProperties=[])
    page["do_objectID"] = pid
    return pid, page


def write(out, pages):
    built = [mkpage(n, l) for n, l in pages]
    doc = {"_class": "document", "do_objectID": uid(), "colorSpace": 1, "currentPageIndex": 0,
           "assets": {"_class": "assetCollection", "do_objectID": uid(), "images": [], "colorAssets": [],
                      "gradientAssets": [], "colors": [], "gradients": [], "exportPresets": []},
           "fontReferences": [], "foreignLayerStyles": [], "foreignSwatches": [], "foreignSymbols": [],
           "foreignTextStyles": [], "foreignVariantSets": [], "layerStyles": {"_class": "sharedStyleContainer",
           "do_objectID": uid(), "objects": []}, "layerTextStyles": {"_class": "sharedTextStyleContainer",
           "do_objectID": uid(), "objects": []}, "pages": [{"_class": "MSJSONFileReference",
           "_ref_class": "MSImmutablePage", "_ref": "pages/" + pid} for pid, _ in built], "perDocumentLibraries": [],
           "sharedSwatches": {"_class": "swatchContainer", "do_objectID": uid(), "objects": []}}
    pa = {pid: {"name": p["name"], "artboards": {a["do_objectID"]: {"name": a["name"]} for a in p["layers"]
                                                  if a["_class"] == "group"}} for pid, p in built}
    meta = {"commit": "", "pagesAndArtboards": pa,
            "version": 196, "compatibilityVersion": 99, "app": "com.bohemiancoding.sketch3", "autosaved": 0,
            "variant": "NONAPPSTORE", "coeditCompatibilityVersion": 196,
            "created": {"commit": "", "appVersion": "2026.4.1", "build": 234013, "app": "com.bohemiancoding.sketch3",
                        "coeditCompatibilityVersion": 196, "compatibilityVersion": 99, "version": 196,
                        "variant": "NONAPPSTORE"},
            "saveHistory": ["NONAPPSTORE.234013"], "appVersion": "2026.4.1", "build": 234013}
    user = {"document": {"pageListHeight": 120, "pageListCollapsed": 0}}
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("document.json", json.dumps(doc))
        z.writestr("meta.json", json.dumps(meta))
        z.writestr("user.json", json.dumps(user))
        for pid, p in built:
            z.writestr("pages/%s.json" % pid, json.dumps(p))


if __name__ == "__main__":
    for _ in range(8):
        _pending.clear()
        build(); build_round2()
        if not flush_measures():
            break
    r1 = build()
    write(OUT, [("Round 1: directions", r1)])
    write(os.path.join(HERE, "foil-shell.sketch"),
          [("Round 1: directions", build()), ("Round 2: Workspace screens", build_round2())])
    print("wrote", OUT)
