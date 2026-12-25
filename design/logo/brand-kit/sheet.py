"""Puts every logo on one page, bayti-brand-kit.svg. Run after make.py."""
import os, re
HERE = os.path.dirname(os.path.abspath(__file__))
count = 0
def place(name, x, y, h):
    """Nests a file at a size. Its ids are renamed, because they'd clash on a shared page."""
    global count; count += 1
    s = open(os.path.join(HERE, name + ".svg")).read().strip()
    vb = re.search(r'viewBox="([^"]+)"', s).group(1); w0, h0 = map(float, vb.split()[2:])
    w = h * w0 / h0
    body = re.sub(r'^<svg[^>]*>|</svg>$', '', s)
    body = re.sub(r'id="(\w+)"', rf'id="\1-{count}"', body); body = re.sub(r'url\(#(\w+)\)', rf'url(#\1-{count})', body)
    return f'<svg x="{x - w/2:.1f}" y="{y - h/2:.1f}" width="{w:.1f}" height="{h:.1f}" viewBox="{vb}">{body}</svg>'
ROWS = [("a-purple", ["mark", "mark-black"], ["mark-on-dark", "mark-white"], "#1B1629"), ("a-warm", ["mark"], ["mark-on-dark"], "#161512"),
        ("b-window", ["mark", "mark-black"], ["mark-white"], "#1B1629"), ("c-line", ["mark", "mark-black"], ["mark-white"], "#1B1629")]
out = []
for i, (k, light, dark, ink) in enumerate(ROWS):
    y = 60 + i * 230; mid = y + 105
    out.append(f'<g id="{k}">' + place(f"{k}/icon-rounded", 165, mid, 210))
    for x, bg, logo, marks in [(310, "#FFFFFF", "logo", light), (960, ink, "logo-on-dark", dark)]:
        out.append(f'<rect x="{x}" y="{y}" width="630" height="210" rx="36" fill="{bg}"/>' + place(f"{k}/{logo}", x + 190, mid, 116))
        out += [place(f"{k}/{m}", x + 430 + j * 120, mid, 96) for j, m in enumerate(marks)]
    out.append("</g>")
open(os.path.join(HERE, "bayti-brand-kit.svg"), "w").write(
    '<svg xmlns="http://www.w3.org/2000/svg" width="1650" height="1020" viewBox="0 0 1650 1020"><title>Bayti brand kit</title>'
    '<rect width="1650" height="1020" fill="#F6F4F1"/>' + "".join(out) + "</svg>\n")
