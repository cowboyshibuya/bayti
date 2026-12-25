"""Writes every SVG in this folder. Run: python3 make.py"""
import os
HERE = os.path.dirname(os.path.abspath(__file__))
ROOF = "M262 424 L512 218 L762 424"
BOWL = "M262 548 C262 650 352 684 512 684 C672 684 762 650 762 548"
LINE = "M640 672 C742 654 772 604 772 520 V462 Q772 428 746 406 L546 236 Q512 208 478 236 L278 406 Q252 428 252 462 V520 C252 634 330 676 512 676"
ARCH = "M242 822 V482 A270 270 0 0 1 782 482 V822 Q782 850 754 850 H270 Q242 850 242 822 Z"
HILL1 = "M200 640 C320 480 430 500 540 610 C640 540 740 540 860 640 V900 H200 Z"
HILL2 = "M200 740 C340 650 470 680 580 730 C690 690 780 700 860 740 V900 H200 Z"
# A continuous-looking corner for previews. App stores round the square icons themselves.
MASK = '<clipPath id="tile"><rect width="1024" height="1024" rx="230"/></clipPath>'

def stroke(d, colour, width=88):
    return f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"/>'
def dot(colour, r=54, y=814): return f'<circle cx="512" cy="{y}" r="{r}" fill="{colour}"/>'
def mark_a(ink, d): return stroke(ROOF, ink) + stroke(BOWL, ink) + dot(d)
def mark_c(ink): return stroke(LINE, ink) + dot(ink, y=822)
def mark_b(sky="#FFD9A6", sun="#F4814F", far="#9A83CF", near="#5B4A94"):
    return (f'<clipPath id="arch"><path d="{ARCH}"/></clipPath><g clip-path="url(#arch)"><rect x="200" y="180" width="640" height="700" fill="{sky}"/>'
            f'<circle cx="592" cy="452" r="82" fill="{sun}"/><path d="{HILL1}" fill="{far}"/><path d="{HILL2}" fill="{near}"/></g>')
def mark_b_flat(ink):
    # One colour: the window is the shape, the sun and the gap between the hills are cut out of it.
    return (f'<mask id="cut"><path d="{ARCH}" fill="#fff"/><circle cx="592" cy="452" r="82" fill="#000"/>'
            f'<path d="{HILL1.split(" V900")[0]}" fill="none" stroke="#000" stroke-width="28"/><path d="{HILL2.split(" V900")[0]}" fill="none" stroke="#000" stroke-width="28"/></mask>'
            f'<rect x="200" y="180" width="640" height="700" fill="{ink}" mask="url(#cut)"/>')
def linear(*stops):
    return '<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">' + "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops) + '</linearGradient>'
def glow(base, inner, a, mid, b):
    # Fades to the base colour through transparency, so no grey creeps in.
    return (f'<radialGradient id="bg" gradientUnits="userSpaceOnUse" cx="512" cy="1000" r="900"><stop offset="0" stop-color="{inner}" stop-opacity="{a}"/>'
            f'<stop offset=".45" stop-color="{mid}" stop-opacity="{b}"/><stop offset="1" stop-color="{base}" stop-opacity="0"/></radialGradient>')
FULL = '<rect width="1024" height="1024" fill="url(#bg)"/>'
def solid(c): return f'<rect width="1024" height="1024" fill="{c}"/>'

ICONS = {
    "a-purple/icon": (linear((0, "#4F3F82"), (1, "#2C2350")), FULL + mark_a("#FFF4E8", "#FFB066")),
    "a-purple/icon-dark": (linear((0, "#2B2247"), (1, "#141022")), FULL + mark_a("#E9DDFB", "#FFB066")),
    "a-purple/icon-tinted": ("", solid("#000000") + mark_a("#FFFFFF", "#B0B0B0")),
    "a-warm/icon": (glow("#FFF7EE", "#F47230", .75, "#FFB36B", .4), solid("#FFF7EE") + FULL + mark_a("#211E19", "#FFFFFF")),
    "a-warm/icon-dark": (glow("#161512", "#E76624", .85, "#B4481A", .34), solid("#161512") + FULL + mark_a("#FFF4E8", "#FFD9A8")),
    "b-window/icon": (linear((0, "#3E3169"), (1, "#2A2149")), FULL + mark_b()),
    "c-line/icon": (linear((0, "#8E7CC3"), (.55, "#E79AA0"), (1, "#FBC58A")), FULL + mark_c("#FFFFFF")),
}
MARKS = {
    "a-purple/mark": mark_a("#4A3B78", "#E8854A"), "a-purple/mark-on-dark": mark_a("#FFF4E8", "#FFB066"),
    "a-purple/mark-black": mark_a("#000000", "#000000"), "a-purple/mark-white": mark_a("#FFFFFF", "#FFFFFF"),
    "a-warm/mark": mark_a("#211E19", "#F47230"), "a-warm/mark-on-dark": mark_a("#FFF4E8", "#F47230"),
    "b-window/mark": mark_b(), "b-window/mark-black": mark_b_flat("#000000"), "b-window/mark-white": mark_b_flat("#FFFFFF"),
    "c-line/mark": mark_c("#8E7CC3"), "c-line/mark-black": mark_c("#000000"), "c-line/mark-white": mark_c("#FFFFFF"),
}
def svg(body, defs="", box="0 0 1024 1024", size=(1024, 1024)):
    d = f"<defs>{defs}</defs>" if defs else ""
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{size[0]}" height="{size[1]}" viewBox="{box}">{d}{body}</svg>\n'
def write(name, text):
    path = os.path.join(HERE, name + ".svg"); os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f: f.write(text)

for name, (defs, body) in ICONS.items():
    write(name, svg(body, defs))
    if name.endswith("/icon"): write(name + "-rounded", svg(f'<g clip-path="url(#tile)">{body}</g>', defs + MASK))
for name, body in MARKS.items(): write(name, svg(body, box="172 128 680 780", size=(680, 780)))
# The name beside the mark, drawn as outlines by wordmark.swift so no font is needed.
word = os.path.join(HERE, "wordmark.txt")
if os.path.exists(word):
    path, width, height = open(word).read().split("|")
    w = 780 + float(width)
    for name, mark, ink in [("a-purple/logo", mark_a("#4A3B78", "#E8854A"), "#4A3B78"), ("a-purple/logo-on-dark", mark_a("#FFF4E8", "#FFB066"), "#FFF4E8"),
                            ("a-warm/logo", mark_a("#211E19", "#F47230"), "#211E19"), ("a-warm/logo-on-dark", mark_a("#FFF4E8", "#F47230"), "#FFF4E8"),
                            ("b-window/logo", mark_b(), "#3E3169"), ("b-window/logo-on-dark", mark_b(), "#FFFFFF"),
                            ("c-line/logo", mark_c("#8E7CC3"), "#8E7CC3"), ("c-line/logo-on-dark", mark_c("#FFFFFF"), "#FFFFFF")]:
        write(name, svg(f'{mark}<path transform="translate(940 700)" d="{path}" fill="{ink}"/>', box=f"172 128 {w:.0f} 780", size=(round(w), 780)))
