"""Builds docs/Iris_IG_Architecture_and_Roadmap.pdf.

    python docs/src/make_roadmap_pdf.py        (needs reportlab; tools/gen_pdfs.sh runs it)

The text lives here so the document can be updated and rebuilt with the code.
"""
import sys
from pathlib import Path

from reportlab.graphics.shapes import Drawing, Line, Polygon, Rect, String
from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase.pdfmetrics import stringWidth
from reportlab.platypus import (CondPageBreak, Image, KeepTogether, PageBreak, Paragraph,
                                SimpleDocTemplate, Spacer, Table, TableStyle)

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "docs" / "Iris_IG_Architecture_and_Roadmap.pdf"
SCREENSHOT = ROOT / "docs" / "images" / "huelva_city.jpg"

# Colours and fonts: https://github.com/Sanmopre/talos-style
sys.path.insert(0, str(ROOT / "submodules" / "talos-style" / "pdf"))
import talos_pdf  # noqa: E402

talos_pdf.register_fonts()


def colour(name, on="back"):
    return colors.HexColor(talos_pdf.colour(name, on))


BACK = colour("back")
PANEL = colour("list")
INK = colour("ink")
MUTED = colour("soft")
ACCENT = colour("cyan")
RULE = colour("line")
FILL = colour("well")
STRIPE = colors.HexColor("#0d1013")
DONE = colour("hud.green")
PARTIAL = colour("hud.amber")
MISSING = colour("hud.alarm")
DONE_TEXT = f"<font color='{talos_pdf.colour('hud.green')}'>[done]</font>"
PARTIAL_TEXT = f"<font color='{talos_pdf.colour('hud.amber')}'>[partial]</font>"
ITALIC = f"<font color='{talos_pdf.colour('cyan')}'>"

S = {
    "title": ParagraphStyle("title", fontName="Talos-Bold", fontSize=28, leading=34, textColor=INK),
    "subtitle": ParagraphStyle("subtitle", fontName="Talos", fontSize=13, leading=18, textColor=MUTED),
    "h1": ParagraphStyle("h1", fontName="Talos-Bold", fontSize=19, leading=24, textColor=INK,
                         spaceBefore=6, spaceAfter=8, keepWithNext=1),
    "h2": ParagraphStyle("h2", fontName="Talos-Bold", fontSize=12.5, leading=16, textColor=INK,
                         spaceBefore=10, spaceAfter=4, keepWithNext=1),
    "body": ParagraphStyle("body", fontName="Talos", fontSize=9.6, leading=13.6, textColor=INK,
                           spaceAfter=5, alignment=TA_LEFT),
    "bullet": ParagraphStyle("bullet", fontName="Talos", fontSize=9.6, leading=13.4, textColor=INK,
                             leftIndent=12, bulletIndent=2, spaceAfter=2),
    "cell": ParagraphStyle("cell", fontName="Talos", fontSize=8.4, leading=11, textColor=INK),
    "cellb": ParagraphStyle("cellb", fontName="Talos-Bold", fontSize=8.4, leading=11, textColor=INK),
    "head": ParagraphStyle("head", fontName="Talos-Bold", fontSize=8.4, leading=11, textColor=ACCENT),
    "caption": ParagraphStyle("caption", fontName="Talos", fontSize=8.4, leading=11, textColor=MUTED,
                              spaceBefore=4, spaceAfter=8),
    "code": ParagraphStyle("code", fontName="TalosMono", fontSize=8, leading=10.5, textColor=INK,
                           backColor=FILL, borderPadding=5, leftIndent=5, rightIndent=5,
                           spaceBefore=3, spaceAfter=8),
}

WIDTH = A4[0] - 36 * mm


def markup(text):
    """Manrope has no italics: what <i> sets apart is cyan. It has no ↔ either."""
    return text.replace("<i>", ITALIC).replace("</i>", "</font>").replace("↔", "<font name='TalosMono'>↔</font>")


def p(text, style="body"):
    return Paragraph(markup(text), S[style])


def bullets(items):
    return [Paragraph(markup(t), S["bullet"], bulletText="•") for t in items]


def code(text):
    return Paragraph(text.replace("\n", "<br/>").replace(" ", "&nbsp;"), S["code"])


def status(word):
    colour = {"Done": DONE, "Partial": PARTIAL, "Missing": MISSING}[word]
    return Paragraph(f'<font color="{colour.hexval()}"><b>{word}</b></font>', S["cell"])


def table(rows, widths, status_col=None, zebra=True):
    data = []
    for r, row in enumerate(rows):
        out = []
        for c, cell in enumerate(row):
            if r == 0:
                out.append(Paragraph(cell, S["head"]))
            elif c == status_col:
                out.append(status(cell))
            elif isinstance(cell, str):
                out.append(Paragraph(markup(cell), S["cellb"] if c == 0 else S["cell"]))
            else:
                out.append(cell)
        data.append(out)
    t = Table(data, colWidths=[w * WIDTH for w in widths], repeatRows=1)
    style = [
        ("LINEBELOW", (0, 0), (-1, 0), 0.9, ACCENT),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("LINEBELOW", (0, 1), (-1, -1), 0.4, RULE),
        ("TOPPADDING", (0, 0), (-1, -1), 3.5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 3.5),
        ("LEFTPADDING", (0, 0), (-1, -1), 4),
        ("RIGHTPADDING", (0, 0), (-1, -1), 4),
    ]
    if zebra:
        for r in range(2, len(rows), 2):
            style.append(("BACKGROUND", (0, r), (-1, r), STRIPE))
    t.setStyle(TableStyle(style))
    return t


# ---------------------------------------------------------------- diagrams

def _box(d, x, y, w, h, title, lines=(), fill=PANEL, stroke=ACCENT, title_colour=INK):
    d.add(Rect(x, y, w, h, rx=4, ry=4, fillColor=fill, strokeColor=stroke, strokeWidth=0.9))
    d.add(String(x + 6, y + h - 12, title, fontName="Talos-Bold", fontSize=8.6, fillColor=title_colour))
    # as large as the longest line allows
    size = min([7.2] + [7.2 * (w - 10) / stringWidth(line, "Talos", 7.2) for line in lines])
    for i, line in enumerate(lines):
        d.add(String(x + 6, y + h - 24 - i * 10, line, fontName="Talos", fontSize=size, fillColor=MUTED))


def _arrow(d, x1, y1, x2, y2, label=None, colour=INK, label_dx=4, label_dy=3):
    d.add(Line(x1, y1, x2, y2, strokeColor=colour, strokeWidth=1))
    import math
    a = math.atan2(y2 - y1, x2 - x1)
    s = 5
    d.add(Polygon([x2, y2, x2 - s * math.cos(a - 0.4), y2 - s * math.sin(a - 0.4),
                   x2 - s * math.cos(a + 0.4), y2 - s * math.sin(a + 0.4)],
                  fillColor=colour, strokeColor=colour, strokeWidth=0.5))
    if label:
        d.add(String((x1 + x2) / 2 + label_dx, (y1 + y2) / 2 + label_dy, label, fontName="Talos",
                     fontSize=7, fillColor=MUTED))


def architecture_diagram():
    W, H = WIDTH, 345
    d = Drawing(W, H)
    pale = colors.HexColor("#101b24")
    green = colors.HexColor("#10231a")
    sand = colors.HexColor("#262013")

    # Sen side
    _box(d, 0, 268, 150, 70, "Simulation hosts (Sen)",
         ["Flight / vehicle models, CGF,", "instructor station, recorder", "and replayer, METOC service"],
         fill=sand, stroke=PARTIAL)
    _arrow(d, 150, 303, 196, 303, "ether")

    # Iris process
    d.add(Rect(196, 8, W - 196, 330, rx=6, ry=6, fillColor=colors.HexColor("#080d12"),
               strokeColor=RULE, strokeWidth=1.1))
    d.add(String(204, 326, "Iris process (Godot 4.7, Forward+)", fontName="Talos-Bold", fontSize=9,
                 fillColor=INK))

    bx = 206
    bw = W - 216
    _box(d, bx, 262, bw, 56, "sen-gdscript  (addon godot_sen, GDExtension)",
         ["Embedded Sen kernel + bridge on Sen threads, queues to the main thread",
          "Sen autoload (SenClient) · SenSubscription · SenObject · SenCall · typed proxies"],
         fill=pale)
    _arrow(d, bx + bw / 2, 262, bx + bw / 2, 246, None)

    _box(d, bx, 186, bw, 58, "Iris application layer  (project/scripts)",
         ["BaseEntityManager: ig.result → SenEntity per RPR BaseEntity, DR, models, effects",
          "IgViewManager (iris views, gimbals, sensors) · IgRequestManager (HAT/HOT, LOS)",
          "IrisSenControl (control, display, status) · EO · thermal IR · streaming · debug mode (F3)"],
         fill=green, stroke=DONE)
    _arrow(d, bx + bw / 2, 186, bx + bw / 2, 172, None)

    # Digital twin addon
    d.add(Rect(bx, 16, bw, 154, rx=4, ry=4, fillColor=pale, strokeColor=ACCENT, strokeWidth=0.9))
    d.add(String(bx + 6, 158, "godot_twin  (addon cesium_godot)",
                 fontName="Talos-Bold", fontSize=8.6, fillColor=INK))
    cw = (bw - 24) / 3
    cells = [
        ("Georeference", ["Floating origin at", "the camera, ECEF"]),
        ("Cesium3DTileset", ["cesium-native, local", "tiles, LOD, instancing"]),
        ("Cameras", ["GeoCamera (fly),", "GeoViewCamera,", "off-axis channels"]),
        ("Atmosphere", ["Hillaire sky, haze,", "auto exposure"]),
        ("Sun, moon, stars", ["CelestialClock and", "CelestialLights"]),
        ("Weather and sea", ["Volumetric clouds, rain,", "hail, snow; FFT ocean"]),
    ]
    for i, (t, lines) in enumerate(cells):
        cx = bx + 6 + (i % 3) * (cw + 6)
        cy = 86 if i < 3 else 22
        _box(d, cx, cy, cw, 60, t, lines, fill=PANEL)

    # tileset pipeline
    _box(d, 0, 120, 150, 98, "spain_tileset_generator",
         ["fetch-core + spain-fetch (Python):", "IGN MDT05, PNOA, OSM, SIOSE,", "WorldCover, geoid → workspace",
          "tiler (C++): terrain,", "buildings, trees, water, roads,", "furniture → 3D Tiles 1.1"],
         fill=sand, stroke=PARTIAL)
    _arrow(d, 75, 120, 75, 72, None)
    _box(d, 0, 22, 150, 50, "tiles/world/tileset.json",
         ["Offline, on disk. Huelva 50 km,", "Madrid + Barajas, backgrounds"], fill=PANEL, stroke=MUTED)
    _arrow(d, 150, 47, bx, 47, "loaded", label_dx=-10, label_dy=4)
    return d


def frame_diagram():
    W, H = WIDTH, 80
    d = Drawing(W, H)
    steps = [
        ("Sen bridge", "drain queues →", "signals"),
        ("GeoCamera", "moves the origin,", "camera at (0,0,0)"),
        ("GeoViews", "tile selection for", "every camera"),
        ("Entities", "priority 60: DR,", "ECEF → engine"),
        ("Atmosphere", "LUTs, exposure,", "haze, clouds"),
        ("Render", "every viewport,", "shared World3D"),
    ]
    w = (W - 5 * 12) / 6
    for i, (t, a, b) in enumerate(steps):
        x = i * (w + 12)
        _box(d, x, 18, w, 52, t, [a, b], fill=PANEL)
        if i < 5:
            _arrow(d, x + w, 44, x + w + 12, 44)
    d.add(String(0, 4, "One frame, in order. Positions stay double-precision ECEF until the last step "
                       "into the engine frame.", fontName="Talos", fontSize=7.4, fillColor=MUTED))
    return d


PHASES = [
    # name, start week, length (weeks), colour
    ("P0  Foundations: IG control over Sen", 0, 6, ACCENT),
    ("P1  Core IG: eyepoints, models, environment", 4, 12, ACCENT),
    ("P2  Terrain queries: HAT/HOT, LOS, collision", 8, 6, ACCENT),
    ("P3  Effects and lighting", 14, 10, ACCENT),
    ("P4  Multi-channel and display system", 16, 10, ACCENT),
    ("P5  Sensors: NVG, IR, EO", 26, 10, ACCENT),
    ("P6  Hardening, validation, delivery", 30, 10, ACCENT),
    ("DB  Database track (tileset generator)", 0, 40, PARTIAL),
]


# done fraction per phase (after release 0.0.8, 17 December 2026)
PROGRESS = [0.6, 0.6, 0.75, 0.55, 0.15, 0.7, 0.3, 0.4]


def gantt():
    W = WIDTH
    row = 17
    label_w = 205
    H = row * len(PHASES) + 30
    d = Drawing(W, H)
    weeks = 40
    scale = (W - label_w - 4) / weeks
    top = H - 14
    for wk in range(0, weeks + 1, 4):
        x = label_w + wk * scale
        d.add(Line(x, 6, x, top, strokeColor=RULE, strokeWidth=0.5))
        d.add(String(x - 4, top + 3, f"{wk}", fontName="Talos", fontSize=7, fillColor=MUTED))
    d.add(String(label_w - 40, top + 3, "week", fontName="Talos", fontSize=7, fillColor=MUTED))
    for i, (name, start, length, colour) in enumerate(PHASES):
        y = top - (i + 1) * row
        d.add(String(0, y + 4, name, fontName="Talos", fontSize=8, fillColor=INK))
        d.add(Rect(label_w + start * scale, y + 1, length * scale, row - 6, rx=2, ry=2,
                   fillColor=colour, strokeColor=None))
        if PROGRESS[i] > 0:
            d.add(Rect(label_w + start * scale, y + 1, length * scale * PROGRESS[i], row - 6, rx=2, ry=2,
                       fillColor=DONE, strokeColor=None))
    return d


# ---------------------------------------------------------------- page furniture

def on_page(canvas, doc):
    canvas.saveState()
    canvas.setFillColor(BACK)
    canvas.rect(0, 0, *A4, stroke=0, fill=1)
    # a little light behind the page, as on the documentation site
    canvas.radialGradient(A4[0] - 3 * mm, A4[1] - 10 * mm, 95 * mm, (colors.HexColor("#0f212b"), BACK), extend=False)
    canvas.radialGradient(5 * mm, 20 * mm, 90 * mm, (colors.HexColor("#09141c"), BACK), extend=False)
    if doc.page == 1:
        canvas.setStrokeColor(colour("amber"))
        canvas.setLineWidth(2.4)
        canvas.setLineCap(1)
        canvas.line(18 * mm + 7, A4[1] - 62 * mm, 42 * mm, A4[1] - 62 * mm)
        canvas.restoreState()
        return
    canvas.setFont("Talos", 7.5)
    canvas.setFillColor(MUTED)
    canvas.drawString(18 * mm, 10 * mm, "Iris – Image Generator: architecture and roadmap")
    canvas.drawRightString(A4[0] - 18 * mm, 10 * mm, f"{doc.page}")
    canvas.setStrokeColor(RULE)
    canvas.line(18 * mm, 13.5 * mm, A4[0] - 18 * mm, 13.5 * mm)
    canvas.restoreState()


# ---------------------------------------------------------------- content

def build():
    story = []

    # --- cover
    story += [Spacer(1, 50 * mm), p("Iris", "title"), Spacer(1, 4),
              p("An Image Generator on Godot, driven over Sen", "subtitle"), Spacer(1, 2),
              p("Project overview, architecture, current state and roadmap to a complete IG", "subtitle"),
              Spacer(1, 14 * mm)]
    if SCREENSHOT.exists():
        img = Image(str(SCREENSHOT), width=WIDTH, height=WIDTH * 555 / 1280)
        img.hAlign = "LEFT"
        story += [img, p("Huelva, 10 × 10 km, generated by spain_tileset_generator and rendered in Godot "
                         "with godot_twin.", "caption")]
    story += [Spacer(1, 10 * mm),
              p("Updated 17 December 2026 · State of the repositories: Iris <b>main</b> after release <b>0.0.8</b>, "
                "godot_twin <b>6b31780</b>, sen-gdscript <b>b8622ff</b>, godot_streaming <b>716455a</b>, "
                "spain_tileset_generator <b>9713771</b>.",
                "caption"),
              PageBreak()]

    # --- 1 summary
    story += [p("1. Summary", "h1"),
              p("Iris is an <b>Image Generator (IG)</b>: the program that draws the out-the-window and sensor "
                "views of a simulator. A host (flight or vehicle model, computer-generated forces, instructor "
                "station) owns the simulation; the IG owns the picture. Iris is built on Godot 4.7 and uses "
                "<b>Sen</b> as its only communication layer. There is no CIGI: everything a CIGI host would "
                "send (entity control, view definition, environment, IG mode) and everything a CIGI IG would "
                "answer (height-above-terrain, line-of-sight, start-of-frame) is carried as Sen objects, "
                "properties, events and methods."),
              p("Iris itself is thin. It assembles four projects:"),
              *bullets([
                  "<b>sen-gdscript</b> (submodule <i>submodules/sen_gdscript</i>, addon <i>godot_sen</i>): a Sen kernel "
                  "running inside the Godot process, exposed to GDScript, plus a generator of typed GDScript "
                  "from STL and HLA FOM files.",
                  "<b>godot_twin</b> (submodule <i>submodules/godot_twin</i>, addon <i>cesium_godot</i>): the visual database and "
                  "the world around it: georeferenced 3D Tiles streaming with a floating origin, physically "
                  "based atmosphere, sun, moon and stars, volumetric clouds, precipitation, and multi-view "
                  "cameras with off-axis frustums.",
                  "<b>godot_streaming</b> (submodule <i>submodules/godot_streaming</i>, optional): live video of "
                  "the window, the free camera and every view (H.264 / HEVC / AV1 over SRT, UDP, RTSP, WHIP), "
                  "with hardware encoders and per-frame metadata.",
                  "<b>spain_tileset_generator</b> (separate repository, offline): turns open Spanish data "
                  "(IGN elevation and orthophoto, OSM, SIOSE land cover) into 3D Tiles 1.1 tilesets that "
                  "godot_twin loads.",
              ]),
              p("<b>Where it stands.</b> The visual foundation is strong for a project of this age: a geo-accurate "
                "streamed database of 50 × 50 km of Huelva on low-resolution backgrounds, a physically "
                "based sky for any date and time, clouds and precipitation, and multi-channel camera support. "
                "On the simulation side Iris already receives every RPR <i>BaseEntity</i> from a Sen bus and "
                "places it on the globe with RPR dead reckoning and smoothing ported from Sen."),
              p("<b>Since the first edition</b> (eight releases, 0.0.1 to 0.0.8) Iris gained its own Sen "
                "interface, the <i>iris</i> package (control, display layout, status, entity mappings, host views "
                "with gimbals, EO and IR sensors, view feedback, video streams), and answers the shared "
                "<i>ig_interface</i> <i>RequestManager</i>: HAT/HOT and line of sight, one-off and persistent. "
                "It loads external glTF models with articulated parts, shows effects (afterburners, contrails, "
                "smoke, fire, explosions from detonations), simulates an EO camera and a physical thermal IR "
                "camera from the tileset's materials and streams video. "
                "Operator UI appears only in debug mode (section 9)."),
              p("<b>Builds</b>: GitHub Actions builds Windows x64 and Linux x86_64 on every push and publishes a "
                "release for every tag (0.0.1 to 0.0.8), with a smoke test of the exported game and headless "
                "tests. The Sen type sources (RPR/NETN FOM, ig_interface and iris STL) live in the project "
                "(<i>project/types</i>). User documentation: www.santiagomoliner.com/Iris."),
              p("<b>What is missing</b>: IG control and status (mode, database, time of day from Sen), the "
                "producer's commit time for dead reckoning, logs to file, a model starter set, entity state "
                "beyond effects (damage, lights, attached parts), METOC weather with visibility, weapon fire "
                "effects, terrain queries independent of the views, and distributed channels. Section 6 keeps "
                "the phase plan; section 9 lists what is done and the next steps in order."),
              ]

    story += [p("Status at a glance", "h2"),
              table([
                  ["Area", "Status", "Notes"],
                  ["Visual database streaming", "Done", "3D Tiles 1.1 from disk, LOD, worker threads, "
                   "MultiMesh instancing, water material, metadata"],
                  ["Geo-referencing and precision", "Done", "Floating origin at the camera; ECEF doubles end to end"],
                  ["Sky, sun, moon, stars, exposure", "Done", "Hillaire 2020 atmosphere, real ephemeris, auto exposure"],
                  ["Clouds and precipitation", "Partial", "Three volumetric layers and cirrus, cloud shadows; "
                   "visibility and fog; rain/hail/snow particles; effects composited with the clouds. No surface "
                   "wetness or snow cover"],
                  ["Sen connectivity", "Done", "Subscribe, read, events, call methods, set properties, "
                   "publish own objects (typed, from YAML). Commit time not exposed yet"],
                  ["Entities", "Partial", "All RPR BaseEntities, dead reckoning and smoothing; glTF models with "
                   "articulated parts; effects from RPR attributes and detonations. No damage models, lights, "
                   "attached parts, LODs"],
                  ["Views and channels", "Partial", "iris views (free, attach, gimbal) laid out by the display "
                   "configuration, with feedback; orbit camera. Single machine"],
                  ["IG control (mode, time, database)", "Partial", "IrisControl (queries, entity mappings, debug "
                   "mode), IrisStatus. No IG modes, no time of day or database from Sen"],
                  ["Terrain queries (HAT/HOT, LOS)", "Done", "HAT/HOT and line of sight on Sen, one-off and "
                   "persistent, drawn in debug mode. Answers depend on the tiles the views loaded"],
                  ["Effects, lighting, sensors", "Partial", "Engine and weapon effects, airport lights, FFT ocean; "
                   "EO camera simulation, physical thermal IR from the tileset's materials, gimbals"],
                  ["Video streaming", "Done", "Window, free camera and every view; hardware encoders; no KLV"],
              ], [0.30, 0.11, 0.59], status_col=1),
              CondPageBreak(110 * mm)]

    # --- 2 projects
    story += [p("2. The projects", "h1"),
              p("2.1 sen-gdscript — the communication layer", "h2"),
              p("A GDExtension (C++) embeds a full Sen 0.7.2 kernel in the Godot process, so Iris is an "
                "ordinary participant on the Sen bus through the <i>ether</i> transport. A bridge component "
                "runs on Sen's threads and exchanges messages with the main thread through queues; "
                "<i>SenClient</i> (the <i>Sen</i> autoload) turns them into Godot signals. Values travel "
                "through Sen's runtime type information, so the extension never has to be rebuilt when the "
                "types change."),
              table([
                  ["Piece", "What it does"],
                  ["SenClient (autoload Sen)", "Starts the kernel (config YAML, network, frequency, imports); "
                   "open(query) returns a subscription"],
                  ["SenSubscription", "Result of a Sen query such as <i>SELECT * FROM ig.result</i>; "
                   "object_added / object_removed, find_by_name / find_by_class"],
                  ["SenObject", "Remote object: properties, property_changed, event_received, "
                   "call_method (async SenCall), set_property, class lineage"],
                  ["Code generator", "STL or HLA FOM (+ Sen mapping XML) → one typed GDScript per package, "
                   "with structs, enums, variants and proxies with typed signals. Editor dock and headless tool"],
                  ["Generated in Iris", "From the sources in <i>project/types</i> (<i>tools/gen_types.sh</i>): "
                   "<i>project/sen_types/fom</i>: HLA, RPR 2.0, NETN (METOC, ORG, ETR, …), "
                   "Link 16 and <i>SenFomTypeRegistry</i>; <i>project/sen_types/ig</i>: ig_interface "
                   "(RequestManager, terrain and line-of-sight requests, celestial sphere); "
                   "<i>project/sen_types/iris</i>: Iris' own package (control, display, status, views, gimbals, "
                   "sensors, feedback, streams)"],
              ], [0.27, 0.73]),
              Spacer(1, 4),
              p("<b>Publishing:</b> GDScript can implement and publish Sen objects (generated <i>&lt;Class&gt;Base</i> "
                "classes: properties, methods returning a value or <i>fail()</i>, statics; filled from YAML). "
                "Iris uses it for every object it publishes: control, display, status, the RequestManager and "
                "its responses, view feedback, video streams. "
                "<b>Remaining limits:</b> the producer's commit "
                "time is not exposed, so dead reckoning starts from the reception time; <i>load_yaml</i> rejects "
                "variants written by type name (worked around with <i>read_yaml</i> + <i>set_property</i>). Windows x64 and Linux "
                "x86_64 (GCC 12, the compiler of the Sen release); on Windows the MSVC toolset must match Sen's."),

              p("2.2 godot_twin — visual database and environment", "h2"),
              p("A fork of Cesium for Godot (cesium-native), reduced to local tilesets and extended with "
                "everything around the terrain. The C++ side streams tiles; the GDScript side does the "
                "environment and the cameras."),
              table([
                  ["Component", "What it does"],
                  ["CesiumGeoreference + Cesium3DTileset", "Local tileset.json, LOD selection from screen-space "
                   "error, worker-thread glTF loading, vertex colours, EXT_mesh_features / structural metadata, "
                   "EXT_mesh_gpu_instancing as MultiMesh cells, water surfaces get a water material, optional "
                   "collision shapes, ray_to_surface, ECEF ↔ LLA conversions"],
                  ["GeoCamera", "Fly camera holding lat / lon / height in doubles; moves the origin, not "
                   "the camera; wheel zoom; speed follows the height above the terrain, never below it"],
                  ["GeoViewCamera + GeoViews", "Any number of extra viewports; geodetic or anchored to any Node3D "
                   "(e.g. an entity) with offsets; symmetric or asymmetric (display-channel) frustums; tiles "
                   "selected once per frame for all views"],
                  ["Atmosphere", "Hillaire 2020 sky and LUTs on compute shaders, aerial perspective (haze) "
                   "per camera, sunsets, twilight, moonlit nights, automatic exposure"],
                  ["CelestialClock / CelestialLights", "Simulated UTC with time scale; sun and moon positions, "
                   "moon phase, ~9000 stars; drives the two directional lights"],
                  ["VolumetricClouds", "Up to three layers (cumulus, stratocumulus, stratus; FEW to OVC) and a "
                   "cirrus sheet, Earth-fixed noise, temporal accumulation per viewport, cloud shadow map"],
                  ["NightLights", "Street lamps of the furniture layer (glow, sprites, real lights near the "
                   "camera), lit windows by local time, city glow on fog and clouds"],
                  ["Precipitation", "Rain, hail and snow particles around every camera, intensity and wind; "
                   "visual only"],
                  ["Ocean", "FFT waves and shore waves on the sea tiles"],
                  ["Lights and queries", "Light materials (KHR_materials_emissive_strength) with a runtime "
                   "light_emission_scale and minimum-size sprites; raycast against ray data built on the load "
                   "workers (no physics), used by HAT/HOT and line of sight"],
              ], [0.30, 0.70]),

              p("2.3 spain_tileset_generator — the database pipeline", "h2"),
              p("Two offline command-line apps separated by a <i>workspace</i> contract. A fetcher "
                "(Python: <b>fetch-core</b> plus one package per country, <b>spain-fetch</b> today) downloads, "
                "validates and normalises the sources for an area of interest and resumes where it stopped. "
                "<b>tiler</b> (C++23, country-independent: the workspace states its CRS and regional facts) writes one 3D Tiles 1.1 folder per "
                "layer (terrain with baked PNOA and land-cover class map; textured buildings with pitched "
                "roofs; instanced trees with billboards; water; draped roads with markings and bridges; "
                "street furniture) and a root tileset. Heights are ellipsoidal (EGM08-REDNAP geoid applied). "
                "Airports get graded pavement, ICAO markings, lights and signs (Barajas). "
                "Generated so far: Manzanares el Real (5 km), Huelva (10 km and 50 km), Madrid with Barajas, "
                "low-resolution backgrounds of Huelva and Madrid (100 km), joined by a <i>world</i> root tileset, which is "
                "what Iris loads. The output passes 3d-tiles-validator with no errors.")]

    # --- 3 architecture
    story += [CondPageBreak(150 * mm), p("3. Architecture", "h1"),
              architecture_diagram(),
              p("Figure 1. Runtime (right) and offline database pipeline (left). Sen is the only interface "
                "between the hosts and Iris.", "caption"),
              p("3.1 Layers", "h2"),
              *bullets([
                  "<b>Communication</b> (sen-gdscript). The only door in and out. It knows nothing about IGs; "
                  "it maps Sen to Godot values and signals.",
                  "<b>Application</b> (Iris, <i>project/scripts</i>). The IG logic: which Sen classes mean "
                  "what, which model an entity gets, where the eyepoint is, how METOC maps to the sky. This is "
                  "where almost all of the roadmap lands.",
                  "<b>World</b> (godot_twin). Reusable, IG-agnostic rendering of a real place at a real "
                  "time. It never depends on Sen.",
                  "<b>Database</b> (spain_tileset_generator). Offline; its only contract with runtime is the "
                  "3D Tiles format plus the metadata conventions (layer groups, <i>extras.water</i>, land-cover "
                  "classes).",
              ]),
              p("Keeping these boundaries is the main architectural rule for the roadmap: IG concepts go into "
                "Iris; generic rendering features go into godot_twin; Sen plumbing goes into "
                "sen-gdscript."),
              p("3.2 One frame", "h2"),
              frame_diagram(),
              p("3.3 Coordinates", "h2"),
              p("Every position is held as ECEF in 64-bit floats (Sen and RPR use ECEF; GDScript floats are "
                "doubles). The georeference origin follows the camera, which stays at the engine origin with "
                "+Y up, so engine coordinates near the camera are small and single precision is enough for "
                "rendering. Entities are converted to the engine frame in the last step of the frame, after "
                "the origin has moved. Entity orientation uses the RPR / DIS Euler angles (psi, theta, phi "
                "relative to ECEF); the body frame maps to Godot as −Z forward, +X right, +Y up. Heights are "
                "above the WGS84 ellipsoid everywhere, matching the tileset."),
              p("3.4 Entity path today", "h2"),
              p("<i>BaseEntityManager</i> opens <i>SELECT * FROM ig.result</i>. For each object that "
                "<i>SenFomTypeRegistry</i> wraps as an RPR <i>BaseEntity</i> it creates a <i>SenEntity</i> "
                "with a visual chosen by its DIS type (an external glTF model with a YAML descriptor, or a "
                "coloured cube) and a label from the RPR marking (shown in debug mode). Each <i>spatial</i> update feeds a <i>SenDeadReckoner</i>, a "
                "GDScript port of <i>sen::util::DeadReckoner</i> (static, FPW, RPW, RVW, FVW, FPB, RPB, RVB, "
                "FVB, with Sen's smoothing); each frame the entity is extrapolated and placed. "
                "Articulated parts follow <i>articulatedParametersArray</i>; effects (afterburner, contrails, "
                "smoke, fire, flares) follow RPR attributes, and detonation events become explosions. "
                "GeoViews place the entities after the origin moves and before the cameras, so cameras "
                "attached to entities do not jitter. Local launchers in <i>tests/</i> replay recordings (A400M "
                "with flares, the F-18 formation over Madrid); <i>test_dead_reckoner</i>, <i>test_models</i>, "
                "<i>test_effects</i>, <i>test_formation</i> and <i>test_flares</i> cover it."),
              p("3.5 Views and sensors", "h2"),
              p("<i>IgViewManager</i> makes one <i>IgView</i> per host view (<i>iris.FreeView</i>, "
                "<i>AttachView</i>, <i>GimbalView</i>): a SubViewport with a GeoViewCamera, free at a geodetic "
                "position, attached to an entity, or on a gimbal (angles, look at a point or the ground, track an "
                "entity, lock, rates, scan, stow). Field of view, clip planes, pixel replication and mirroring "
                "come from the host; the display configuration places each view in the window. A view's "
                "<i>sensorObject</i> names a host <i>ElectroOpticSensor</i> (the EO camera module) or "
                "<i>InfraredSensor</i> (the thermal IR module: thermal twins of the tiles with the tileset's "
                "materials, a conduction model per material, LWIR / MWIR). Iris answers each view with "
                "<i>&lt;view&gt;_feedback</i>: status, camera and gimbal state."),
              PageBreak()]

    # --- 4 gap analysis
    story += [p("4. What a complete IG needs, and where Iris is", "h1"),
              p("The list follows the functional scope of a training-grade IG (the scope that CIGI 4 "
                "describes), restated for Sen. <b>Done</b> means usable now; <b>Partial</b> means the "
                "building blocks exist but the IG function does not."),
              table([
                  ["Function", "Status", "Today", "Still to do"],
                  ["IG control and mode", "Partial", "YAML configuration folder (buses, tileset, models, "
                   "display, quality); IrisControl and IrisStatus on Sen; debug mode (operator UI off by default)",
                   "Operate / standby / reset / shutdown; database load and switch; IG status per frame; "
                   "logs to file; configuration check"],
                  ["Frame timing", "Partial", "maxFPS / vsync; target rate, late-frame counter and longest frame "
                   "in the status", "Start-of-frame notice, latency measurement, host time-stamped updates "
                   "(commit time)"],
                  ["Eyepoint / ownship", "Done", "Host Views attach to entities (viewpoint / situation), orbit, "
                   "free; no jitter", "Head tracking hook; named viewpoints from the models"],
                  ["Views and channels", "Partial", "iris views (free, attach, gimbal) with fov, clip, "
                   "replication, mirror; layout from the display configuration; view feedback",
                   "Channel configuration per machine; several IG machines in sync; edge blending, geometric "
                   "warping, distortion correction"],
                  ["Entity models", "Partial", "External glTF + YAML descriptors chosen by DIS type (with "
                   "fallbacks), host entity mappings; cubes otherwise",
                   "A model starter set; LODs; skins; ground clamping and pitch/roll on terrain"],
                  ["Entity state", "Partial", "Articulated parts; smoke, flaming, afterburner, engine effects "
                   "from RPR attributes",
                   "Damage models, attached parts, markings/decals, entity lights"],
                  ["Dead reckoning", "Done", "All RPR algorithms + smoothing",
                   "Use the producer's commit time; move to C++ if entity counts grow into the thousands"],
                  ["Weapons and effects", "Partial", "Flares, chaff, explosions from detonations, smoke and "
                   "fire, contrails, dust, rocket motors",
                   "WeaponFire (muzzle flash, tracers, launch), craters, rotor wash, ship wakes"],
                  ["Time of day and sky", "Partial", "Full sky for any date/time; time from command line",
                   "Date/time and time scale from Sen"],
                  ["Weather", "Partial", "Cloud layers and shadows, visibility and fog, precipitation, wind; "
                   "debug panel (debug mode)",
                   "NETN-METOC mapping (already generated) to these controls; lightning; wet / snowy surfaces; "
                   "local weather volumes"],
                  ["Maritime", "Partial", "FFT ocean and shore waves on the sea tiles",
                   "Sea state from METOC, buoyant entities, wakes"],
                  ["Terrain queries", "Partial", "HAT/HOT (model points) and line of sight (segment, vector, "
                   "material mask, entity boxes) on Sen, one-off and persistent, drawn in debug mode",
                   "Answers where no view looks (guaranteed resolution); collision detection; land-cover "
                   "material; MSL heights"],
                  ["Database lighting", "Partial", "Airport and runway lights with sprites, runtime scale",
                   "Street lamps, lit windows, culture lights in the distance"],
                  ["Sensors", "Partial", "EO camera simulation (optics, glare, noise, AGC); physical thermal "
                   "IR from the tileset's materials (LWIR / MWIR); host gimbals and sensors",
                   "Model hot parts in IR, NVG halos and light points, radar"],
                  ["Symbology / overlays", "Missing", "Labels above entities (debug mode)",
                   "Optional 2D / 3D symbology layer per view (crosshair, HUD repeater), on/off from Sen"],
                  ["Database content", "Partial", "Huelva 50 km + backgrounds, Madrid + Barajas, Manzanares",
                   "More airports and areas, KTX2 / meshopt, implicit tiling, Catastro buildings, "
                   "tree species, material classification for sensors"],
                  ["Operations", "Partial", "CI builds and releases (Windows, Linux), smoke test of the export, headless "
                   "tests in CI, benchmark, documentation site with the Sen interface; video streaming",
                   "Installer, logs to file, health monitoring, image regression tests"],
              ], [0.17, 0.09, 0.27, 0.47], status_col=1),
              PageBreak()]

    # --- 5 IG interface on Sen
    story += [p("5. The IG interface on Sen", "h1"),
              p("<b>Update (0.0.8):</b> most of this section is built. Iris answers the shared "
                "<b>ig_interface</b> <i>RequestManager</i> (the same STL as the Unreal IG), published as "
                "<i>request_manager</i> on its publish bus (<i>iris.control</i>): HAT/HOT and line of sight, "
                "one-off and persistent (requests published by the host on <i>ig.env</i>, responses on "
                "<i>requestsResponsesBus</i>). Iris' own <b>iris</b> package carries control, display layout, "
                "status, entity mappings, views with gimbals, EO and IR sensors, view feedback and video streams; "
                "every quantity has its unit and range in the STL. What the table below calls IgControl and "
                "IgStatus (modes, database, time of day, frame status) is the part still to do."),
              p("Without CIGI, the IG contract must be written down as Sen types. The proposal is to "
                "<b>reuse the simulation FOMs for the world</b> (RPR for entities, weapon fire and "
                "detonations; NETN-METOC for weather) and add <b>one small Iris package, written in STL</b>, "
                "for what only an IG needs: control, views and queries. Iris generates GDScript from it with "
                "sen-gdscript, exactly as it does for the FOMs today."),
              table([
                  ["Concern", "Carried by", "Direction"],
                  ["Entities (position, type, appearance, articulations)", "RPR 2.0 BaseEntity and subclasses "
                   "(ig.result today)", "Host → Iris"],
                  ["Weapon fire, detonations", "RPR Warfare interactions (as Sen events)", "Host → Iris"],
                  ["Weather, sea state", "NETN-METOC Weather, TroposphereLayer, WaterSurface (mapping "
                   "weather.xml exists)", "Host → Iris"],
                  ["IG mode, database, date/time, time scale", "<i>IgControl</i> (to do; time of day could come "
                   "from ig_interface <i>CelestialSphere</i>)", "Host → Iris"],
                  ["Views: eyepoint attachment, offsets, frustum, gimbal, sensor", "<i>iris.FreeView</i>, "
                   "<i>AttachView</i>, <i>GimbalView</i>, <i>ElectroOpticSensor</i>, <i>InfraredSensor</i> (done)",
                   "Host → Iris"],
                  ["View state", "<i>iris.ViewFeedback</i> (done)", "Iris → Host"],
                  ["IG status, frame counter, frame time, errors", "<i>iris.IrisStatus</i> (machine and render "
                   "times, done); IG mode and frame status to do", "Iris → Host"],
                  ["HAT / HOT / LOS", "ig_interface <i>RequestManager</i> methods and persistent request "
                   "objects (done)", "Host ↔ Iris"],
                  ["Collision", "RPR / base <i>CollisionEventSource</i> (to do)", "Iris → Host"],
              ], [0.38, 0.44, 0.18]),
              Spacer(1, 6),
              p("A sketch of the remaining part (names and fields to be agreed with the hosts, and whether it "
                "goes into the shared ig_interface or the iris package is an open decision):"),
              code("enum IgMode : u8 { standby, operate, reset, shutdown }\n\n"
                   "class IgControl {\n"
                   "  var mode : IgMode [writable];\n"
                   "  var database : string [writable];      // tileset root\n"
                   "  var utc : TimeStamp [writable];\n"
                   "  var timeScale : f64 [writable];\n"
                   "}\n\n"
                   "class IgStatus { var mode : IgMode; var frame : u64; var frameTime : Duration; }"),
              p("<b>Publishing from Godot</b>, the prerequisite of every answer, is done: GDScript implements "
                "and publishes typed Sen objects (properties, methods answered or failed, YAML fill)."),
              p("<b>Conventions:</b> entities on <i>ig.result</i>, host requests, views and sensors on "
                "<i>ig.env</i>, Iris' own objects on its publish bus (<i>iris.control</i>); entity identity by "
                "Sen object name; positions in ECEF or geodetic WGS84 with ellipsoidal heights; every quantity "
                "with its unit and range in the STL (Sen quantities); time stamps in simulation time."),
              PageBreak()]

    # --- 6 roadmap
    story += [p("6. Roadmap", "h1"),
              p("Seven phases and one parallel track. Each phase ends with a demonstrable result driven "
                "entirely over Sen (a recording or a test host), and with an automated test. Durations are "
                "indicative, for one full-time developer, and overlap where the work is independent."),
              gantt(),
              p("Figure 2. Indicative schedule (weeks); green: the part done so far, roughly. The database track "
                "runs alongside the runtime work.",
                "caption")]

    phases = [
        ("Phase 0 — Foundations: IG control over Sen", "≈ 6 weeks", [
            f"{DONE_TEXT} <b>sen-gdscript: publish objects from GDScript</b> (local objects with properties, events and "
            "methods implemented by a GDScript callable). Live test against a Sen consumer.",
            "<b>sen-gdscript: expose the commit time</b> of updates, so dead reckoning starts from the "
            "producer's time (Sen's <i>useCommitTimeAsOrigin</i>).",
            f"{PARTIAL_TEXT} <b>Iris STL package</b> "
            "(<i>project/types/stl/iris</i>, GDScript in <i>project/sen_types/iris</i>): control, display, "
            "status, views, sensors, feedback done; IgControl and IgStatus still to agree with the hosts.",
            "<b>IgController</b> node: modes (standby / operate / reset / shutdown), database selection, "
            "date/time and time scale from Sen into CelestialClock, IgStatus with frame counter and frame "
            "time published every frame.",
            f"{DONE_TEXT} <b>Configuration</b>: a YAML configuration folder (buses, "
            "tileset, models, display layout, quality, streaming, debug mode) read at start, next to the "
            "executable in builds. A configuration check is still to do.",
            f"{DONE_TEXT} <b>Exported build</b> that runs without the editor, built and smoke-tested in CI for "
            "Windows and Linux, released on tags; operator UI off by default (debug mode). Logs to file still "
            "to do.",
        ], "A test host switches Iris to operate, sets the time and reads IgStatus."),
        ("Phase 1 — Core IG: eyepoints, models, environment", "≈ 12 weeks", [
            f"{DONE_TEXT} <b>Host-driven eyepoint</b>: View objects attach the main camera to an entity (ownship) with "
            "an offset and relative angles, using the dead-reckoned entity so the view is smooth; geodetic "
            "views for the instructor. GeoCamera fly mode stays as a debug mode.",
            f"{PARTIAL_TEXT} <b>Model library</b>: a data file mapping RPR EntityType (kind / domain / country / category / "
            "subcategory / specific, with wildcards) to scenes, with fallbacks to the current class cubes. "
            "First set of models: A400M, fighter, helicopter, trucks, ships, human, munitions. Done: glTF "
            "+ YAML descriptors loaded at run time, chosen by DIS type; the starter set is still to do.",
            f"{PARTIAL_TEXT} <b>Entity state</b>: appearance bits (damage states, smoke, flaming, lights, afterburner, "
            "landing gear), articulated parts (RPR ArticulatedParameters → named nodes in the model), "
            "attached parts, markings. Done: articulated parts, smoke, flames, afterburner.",
            "<b>Ground clamping</b> of ground vehicles and humans (height and slope from the terrain), "
            "optional per class.",
            "<b>Weather from NETN-METOC</b>: Weather / TroposphereLayer → cloud layers, coverage, wind, "
            "precipitation; METOC haze and visibility → the <b>visibility / fog</b> controls of godot_twin's "
            "Atmosphere (done, consistent with the aerial perspective).",
            "<b>Performance budget</b>: measure the A400 recording plus Huelva at 1920 × 1080 / 60 Hz; "
            "triangle and water profiling scripts already in <i>project/tests</i> become regression checks.",
        ], "The A400 recording flown from the cockpit view with a real model, the weather set from a METOC "
           "object, at a steady 60 Hz."),
        ("Phase 2 — Terrain queries", "≈ 6 weeks", [
            f"{DONE_TEXT} <b>HAT / HOT</b> by lat/lon: height, surface normal and material (land-cover class from the "
            "terrain metadata) answered through TerrainQuery.",
            f"{DONE_TEXT} <b>Line of sight</b> (segment and vector, one-off and "
            "persistent): terrain and buildings, water by the material mask, entities by their model's box. "
            "Vegetation is not hit.",
            "<b>Resolution guarantee</b>: queries must not depend on what the view happens to have loaded. "
            "Options: load the highest-LOD tile under the query on demand, or a dedicated height service "
            "over the workspace DEM. Decide by measuring accuracy vs. latency.",
            "<b>Collision detection</b> for entities against terrain and buildings, reported as Sen events.",
            f"{PARTIAL_TEXT} Batch requests (done: up to 10 model points per entity "
            "request) and a latency target (persistent requests are answered every frame).",
        ], "The host's flight model lands on the runway using Iris HOT; LOS results match a reference."),
        ("Phase 3 — Effects and lighting", "≈ 10 weeks", [
            f"{PARTIAL_TEXT} <b>Weapon effects</b> from RPR WeaponFire / MunitionDetonation (detonations done): muzzle flash, explosions by "
            "warhead and size, debris, smoke columns, craters/scorch decals, tracers.",
            f"{DONE_TEXT} <b>Entity effects</b>: smoke and fire from appearance, engine exhaust, afterburner, contrails "
            "by altitude and temperature, rotor down-wash dust, ship wakes, chaff and flares.",
            "<b>Entity lights</b>: navigation, strobe, landing and search lights.",
            f"{DONE_TEXT} <b>Database night lighting</b>: street lamps of the furniture layer (glow, "
            "sprites, real lights near the camera), lit windows by local time, city glow on fog and clouds, "
            "airport lights. Later: distant culture lights where the tileset has no buildings.",
            "<b>Surface weather</b>: wet surfaces and puddles under rain, snow cover.",
            f"{PARTIAL_TEXT} <b>Sea state</b> from METOC WaterSurface: wave height and direction, shoreline foam.",
        ], "A night sortie over Huelva with lit streets, a detonation and a ship wake."),
        ("Phase 4 — Multi-channel and display system", "≈ 10 weeks", [
            "<b>Distributed IG</b>: one Iris per projector or monitor on separate machines, each a Sen "
            "participant reading the same buses, each rendering the View objects assigned to its channel.",
            "<b>Frame synchronisation</b> between machines (common simulation time and frame number; "
            "swap-lock where the hardware allows), and identical extrapolation in every channel.",
            "<b>Display correction</b>: geometric warping and edge blending meshes per channel for curved "
            "screens; distortion correction for collimated or HMD optics.",
            f"{PARTIAL_TEXT} <b>Quality presets</b> (global settings from the configuration) per channel (cloud resolution, haze steps, shadow distance, "
            "precipitation density).",
        ], "Three channels on three PCs, seamless across the seams in a moving view."),
        ("Phase 5 — Sensors", "≈ 10 weeks", [
            f"{PARTIAL_TEXT} <b>NVG</b>: intensified green image from the visible scene and light points, gain, noise, "
            "halos and blooming.",
            f"{DONE_TEXT} <b>IR / FLIR</b> (except per-model hot spots): temperature per material class (land-cover classes, building and road "
            "materials, water), per entity (engine and exhaust hot spots), and by time of day; white-hot / "
            "black-hot, gain and level, sensor noise.",
            f"{DONE_TEXT} <b>EO</b>: a physically based EO camera (zoom lens, haze, "
            "turbulence, glare, noise, AGC), with the tile LOD following the zoom.",
            f"{DONE_TEXT} Sensors per view from Sen, on host-driven gimbals (track, "
            "scan, stow).",
        ], "An IR view of the A400 and a vehicle over Huelva, switched from the host."),
        ("Phase 6 — Hardening, validation and delivery", "≈ 10 weeks", [
            "<b>Image regression tests</b>: fixed scenes and times rendered and compared to references.",
            "<b>Latency and timing</b>: end-to-end transport delay (host update → photon) measured and "
            "reported; long-run soak tests (memory, tile cache, entity churn).",
            "<b>Failure handling</b>: host loss, bus loss, bad data; IG keeps rendering and reports it.",
            f"{PARTIAL_TEXT} <b>Delivery</b> (documentation site done): installer or package, operator manual, Sen interface control document "
            "(the STL package plus conventions), licences and data attributions (ODbL, CC BY).",
        ], "A release that a site can install and integrate against the interface document alone."),
        ("Database track — in parallel", "throughout", [
            f"{DONE_TEXT} <b>Airports</b>: runways, taxiways, markings and lights from OSM aeroway data, then Huelva and "
            "the airfields the training needs.",
            "<b>Scale</b>: the generator's open milestone M7 (implicit tiling, KTX2 textures, meshopt, "
            "resumable tiler) to reach province scale; a coarse global background beyond Spain.",
            "<b>Fidelity</b>: Catastro buildings, tree species, LiDAR tree positions, building materials for "
            "sensors; water LOD at a distance.",
            "<b>Runtime fit</b>: keep metadata conventions (land-cover classes, layer groups, water flags) "
            "documented, since terrain queries and sensors depend on them.",
        ], None),
    ]
    for title, size, items, exit_ in phases:
        block = [p(f"{title}   <font color='{MUTED.hexval()}' size='9'>{size}</font>", "h2"), *bullets(items)]
        if exit_:
            block.append(p(f"<i>Exit criterion:</i> {exit_}"))
        story += [CondPageBreak(60 * mm), *block]

    # --- 7 risks
    story += [CondPageBreak(120 * mm), p("7. Risks and decisions", "h1"),
              table([
                  ["Risk / decision", "Why it matters", "Mitigation"],
                  ["Publishing from sen-gdscript", "Every IG answer (status, HOT, LOS) depends on it",
                   "Solved: GDScript publishes typed objects (used by the RequestManager)"],
                  ["Infrared fidelity", "Terrain temperatures come from the tileset's materials; entities "
                   "only from their class", "Hot parts from the model descriptors (engine, exhaust, skin "
                   "heating)"],
                  ["GDScript cost per entity", "Dead reckoning and placement run per entity per frame",
                   "Measure with large recordings; move SenDeadReckoner and the placement loop to C++ "
                   "(in sen-gdscript or a small Iris extension) if needed"],
                  ["Render cost of extra views", "Each viewport is a full render (shadows, haze, clouds)",
                   "Distribute channels across machines; per-channel quality presets"],
                  ["Query accuracy vs. view LOD", "The view only loads the LOD it needs to draw",
                   "Dedicated query path at the highest LOD or from the DEM (Phase 2 decision)"],
                  ["Toolchain coupling", "Sen 0.7.2 needs a matching MSVC toolset; Godot pinned to 4.7.2; "
                   "cesium-native fork", "Pin versions in the README, build binaries in CI, upgrade deliberately"],
                  ["Platform", "Windows x64 and Linux x86_64 built in CI", "Linux only smoke-tested headless "
                   "so far: try it on a desktop with Vulkan"],
                  ["Machine-specific paths", "The tileset and models live outside the project",
                   "Solved: types in project/types; tileset and models folder from the YAML configuration "
                   "next to the executable; local launchers never committed"],
                  ["Data licences", "OSM (ODbL) and IGN / ESA (CC BY) require attribution; 3D models need "
                   "clear licences", "Keep ATTRIBUTION.txt with every database; licence list for the model "
                   "library"],
              ], [0.22, 0.36, 0.42]),

              p("8. Repository map", "h1"),
              table([
                  ["Path", "Contents"],
                  ["Iris/project/main.tscn", "Main scene: environment, sun, moon, clock, georeference + world "
                   "tileset, atmosphere, clouds, ocean, GeoCamera, BaseEntityManager, IgViewManager, "
                   "IgRequestManager, Infrared, Ocean, DebugPanel, QuitDialog, LoadingScreen"],
                  ["Iris/project/scripts/entities", "base_entity_manager.gd, sen_entity.gd, sen_dead_reckoner.gd, "
                   "effects/ (flares, smoke, afterburner, exhaust, explosions)"],
                  ["Iris/project/scripts/models", "Model registry, descriptors, articulation driver"],
                  ["Iris/project/scripts/ig", "ig_view_manager.gd, ig_view.gd (host views)"],
                  ["Iris/project/scripts/iris", "Iris' Sen objects: control, status, global settings, view "
                   "feedback, EO, IR, gimbal and streaming glue, effects demo"],
                  ["Iris/project/scripts/requests", "ig_request_manager.gd, hat_hot_service.gd, "
                   "line_of_sight_service.gd, hat_hot_debug_draw.gd"],
                  ["Iris/project/scripts/sensors", "infrared.gd, thermal_effect.gd (fallback IR)"],
                  ["Iris/project/scripts/ui", "debug_panel.gd, quit_dialog.gd, entity_views.gd, "
                   "entity_orbit_camera.gd, loading_screen.gd"],
                  ["Iris/project/addons", "iris_eo (EO camera), iris_ir (thermal IR), iris_gimbal (gimbals); "
                   "linked: cesium_godot, godot_sen, godot_streaming"],
                  ["Iris/project/types", "Sen type sources: fom/ (HLA FOMs: RPR, NETN, Link 16 + mapping XML), "
                   "stl/ (ig_interface and iris STL + codegen settings)"],
                  ["Iris/project/sen_types", "Generated from project/types (tools/gen_types.sh): fom/, ig/, iris/"],
                  ["Iris/project/tests", "Headless in CI: dead reckoner, quit dialog, debug panel, HAT/HOT, line "
                   "of sight, Iris interface, models, effects, EO, streaming. With a window: "
                   "ig_interface, infrared, IR, gimbal, formation, flares, ocean, airport lights. Demos, "
                   "probes, bench"],
                  ["Iris/tests", "Local Windows launchers (replays, demos); never committed"],
                  ["Iris/docs", "The documentation site (MkDocs), this document, its generator (src/) and images"],
                  ["Iris/tools", "link_addons.py (links the addons), gen_types.sh (Sen types from project/types), "
                   "ci/ (scripts of the GitHub Actions build)"],
                  ["Iris/.github/workflows/build.yml", "CI: Windows and Linux builds, tests, smoke test, "
                   "releases on tags (README.md)"],
                  ["Iris/submodules/godot_twin", "Submodule: cesium_godot C++ (cesium_godot/), addon "
                   "(godot_digital_twin/addons/cesium_godot), test_project"],
                  ["Iris/submodules/sen_gdscript", "Submodule: C++ extension (src/), addon (project/addons/godot_sen), "
                   "tests and tools"],
                  ["Iris/submodules/godot_streaming", "Submodule: video streaming GDExtension (FFmpeg)"],
                  ["spain_tileset_generator", "fetch-core/, spain-fetch/, tiler/, regions/, assets/, contract/, tiles/ "
                   "(output), journal.md (decisions)"],
              ], [0.32, 0.68]),
              PageBreak(), p("9. Progress since the first edition, and next steps", "h1"),
              table([
                  ["Done", "What"],
                  ["Publishing from GDScript", "sen-gdscript publishes typed local objects (properties, methods, "
                   "YAML fill, bundled types of other folders)"],
                  ["iris package (0.0.5, 0.0.8)", "IrisControl, DisplayConfiguration, IrisStatus, entity "
                   "mappings and extensions; views (free, attach, gimbal), EO and IR sensors, view feedback; "
                   "every quantity with its unit and range"],
                  ["Host views and gimbals", "Views laid out by the display configuration; gimbals with angles, "
                   "look-at, tracking (0.003° RMS on a wingman at 1.7 km), lock, rates, scan, stow; orbit "
                   "camera; F2 free-fly"],
                  ["RequestManager", "HAT/HOT (model points) and line of sight (segment, vector, material mask, "
                   "entity boxes), one-off and persistent (host request objects, responses on "
                   "requestsResponsesBus), drawn in debug mode"],
                  ["Models and effects (0.0.6, 0.0.7)", "glTF + YAML models by DIS type with articulated parts; "
                   "afterburners, rocket motors, contrails, dust, smoke and fire, explosions from detonations"],
                  ["Sensors (0.0.7, 0.0.8)", "EO camera simulation (optics, glare, noise, AGC, four profiles); "
                   "physical thermal IR from the tileset's materials and land-cover classes (LWIR / MWIR, "
                   "conduction model, day and night); the fallback IR and NVG effect remain"],
                  ["Streaming (0.0.7)", "Window, free camera and every view over SRT / UDP / RTSP / WHIP, "
                   "hardware encoders, per-frame metadata"],
                  ["World", "FFT ocean and shore waves; airports with ICAO markings and lights (Barajas); "
                   "effects composited with the clouds; ~85 fps at 1080p"],
                  ["Builds and releases", "GitHub Actions: Windows x64 and Linux x86_64 exports on every push, "
                   "headless tests, a smoke test, a release per tag (0.0.1 to 0.0.8); documentation site"],
                  ["Operator UI", "Debug mode (configuration, host or F3), off by default: labels, debug panel, "
                   "hints, quit dialog and query drawing only when on"],
              ], [0.25, 0.75]),
              Spacer(1, 6),
              Image(str(ROOT / "docs/images/ig_host_views.jpg"), width=WIDTH * 0.49, height=WIDTH * 0.49 * 0.5625),
              p("Host views over Madrid: chase (main), NVG cockpit, free, orbit.", "caption"),
              Table([[Image(str(ROOT / "docs/images/ir_day.jpg"), width=WIDTH * 0.48, height=WIDTH * 0.27),
                      Image(str(ROOT / "docs/images/ir_night.jpg"), width=WIDTH * 0.48, height=WIDTH * 0.27)]],
                    colWidths=[WIDTH * 0.5, WIDTH * 0.5]),
              p("The fallback infrared, white hot, by day and at night: cold sky, warmer clouds, hot engines "
                "and plumes (the physical IR module replaces it when enabled).", "caption"),
              p("Next steps, in order", "h2"),
              *bullets([
                  "<b>Release 0.1.0, a site can run it</b>: logs to file, warnings for ignored configuration "
                  "values, a configuration check, licences and attributions, a run on a clean Windows PC and "
                  "a Linux desktop.",
                  "<b>IG control over Sen</b>: IG modes and status, commit-time dead reckoning (the producer's "
                  "commit time from sen-gdscript), time of day from ig_interface CelestialSphere, MSL heights "
                  "in requests.",
                  "<b>Scale</b>: an entity-count benchmark, dead reckoning in C++, compressed textures on the "
                  "GPU, a performance budget per release.",
                  "<b>What the trainee sees</b>: a model starter set, entity state (damage, lights, attached "
                  "parts), ground clamping, METOC weather onto the visibility, fog and cloud layer controls, "
                  "weapon fire effects.",
                  "<b>Sensors and data</b>: model hot parts in IR, KLV video metadata, terrain queries "
                  "independent of the views.",
                  "<b>Multi-channel</b>: frame-locked channels on several PCs, warping and blending.",
              ]),
              p("This document is generated by <i>docs/src/make_roadmap_pdf.py</i>; edit the text there and "
                "rebuild it as the roadmap moves.", "caption")]

    doc = SimpleDocTemplate(str(OUT), pagesize=A4, leftMargin=18 * mm, rightMargin=18 * mm,
                            topMargin=18 * mm, bottomMargin=20 * mm,
                            title="Iris – Image Generator: architecture and roadmap",
                            author="Iris project", subject="Iris IG architecture and roadmap")
    doc.build(story, onFirstPage=on_page, onLaterPages=on_page)
    print(OUT)


if __name__ == "__main__":
    build()
