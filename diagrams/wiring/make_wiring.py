#!/usr/bin/env python3
"""Generate 03_wiring.svg: two ESP32-DevKitC (V4 pinout) linked over UART2.
Edit the CONFIG block (colors, labels) and re-run:  python3 make_wiring.py
PNG: render with any SVG renderer (render_png.js uses Playwright/Chromium)."""

# ---------------- CONFIG ----------------
WIRE = {  # name: (color, label)
    "AB":  ("#f59e0b", "Yellow"),   # A TX2 (GPIO17) -> B RX2 (GPIO16)
    "BA":  ("#16a34a", "Green"),    # B TX2 (GPIO17) -> A RX2 (GPIO16)
    "GND": ("#111827", "Black"),    # GND - GND
}
USB_LABEL = "Micro-USB (data cable)"
BAUD = "115200 baud · 8N1"
FONT = "Inter, 'Helvetica Neue', Arial, sans-serif"
MONO = "'JetBrains Mono', 'DejaVu Sans Mono', monospace"
# ----------------------------------------
import sys
LA = "--la" in sys.argv   # variant with the logic analyzer tapped in

# ESP32-DevKitC V4, viewed from the component side, antenna up, USB down.
LEFT  = ["3V3","EN","VP","VN","34","35","32","33","25","26","27","14","12","GND","13","D2","D3","CMD","5V"]
RIGHT = ["GND","23","22","TX","RX","21","GND","19","18","5","17","16","4","0","2","15","D1","D0","CLK"]

W, H = 280, 545            # board size in px (~10 px/mm)
P0, PITCH = 50, 25.4       # first pin y, 2.54 mm pitch
LX, RX = 18, 262           # pin x on the board
CW, CH = 1600, 1215

out = []
def a(s): out.append(s)

def board(x0, y0, rot, name, used):
    """Draw a board. rot=True draws it turned 180 degrees. used: {(side,idx): color}."""
    def m(lx, ly):
        return (x0 + W - lx, y0 + H - ly) if rot else (x0 + lx, y0 + ly)
    def rect(lx, ly, w, h, **kw):
        (x1, y1), (x2, y2) = m(lx, ly), m(lx + w, ly + h)
        attrs = " ".join(f'{k.replace("_","-")}="{v}"' for k, v in kw.items())
        a(f'<rect x="{min(x1,x2):.1f}" y="{min(y1,y2):.1f}" width="{w}" height="{h}" {attrs}/>')
    # PCB
    rect(0, 0, W, H, rx=10, fill="#1e293b", stroke="#0f172a", stroke_width=2)
    # antenna strip + module
    rect(70, 8, 140, 34, rx=3, fill="#334155", stroke="#64748b")
    rect(64, 42, 152, 210, rx=4, fill="#cbd5e1", stroke="#94a3b8", stroke_width=1.5)
    cx, cy = m(140, 150)
    a(f'<text x="{cx}" y="{cy-10}" font-family="{FONT}" font-size="15" font-weight="700" fill="#334155" text-anchor="middle">ESP32</text>')
    a(f'<text x="{cx}" y="{cy+10}" font-family="{FONT}" font-size="12" fill="#475569" text-anchor="middle">WROOM-32D</text>')
    ax, ay = m(140, 25)
    a(f'<text x="{ax}" y="{ay+4}" font-family="{FONT}" font-size="10" fill="#cbd5e1" text-anchor="middle">antenna</text>')
    # board name on the PCB
    nx, ny = m(140, 330)
    a(f'<text x="{nx}" y="{ny}" font-family="{FONT}" font-size="26" font-weight="800" fill="#f8fafc" text-anchor="middle">{name}</text>')
    a(f'<text x="{nx}" y="{ny+20}" font-family="{FONT}" font-size="11" fill="#94a3b8" text-anchor="middle">ESP32-DevKitC</text>')
    # CP2102 + buttons + USB
    rect(118, 420, 44, 44, rx=3, fill="#0f172a", stroke="#475569")
    tx, ty = m(140, 442)
    a(f'<text x="{tx}" y="{ty+3}" font-family="{FONT}" font-size="8" fill="#94a3b8" text-anchor="middle">CP2102</text>')
    for bx, lab in ((70, "EN"), (190, "BOOT")):
        rect(bx - 12, 488, 24, 20, rx=3, fill="#e2e8f0", stroke="#64748b")
        lx_, ly_ = m(bx, 518 if not rot else 480)
        a(f'<text x="{lx_}" y="{ly_+4}" font-family="{FONT}" font-size="9" fill="#cbd5e1" text-anchor="middle">{lab}</text>')
    rect(118, 518, 44, 36, rx=4, fill="#9ca3af", stroke="#4b5563", stroke_width=1.5)
    # pins
    for side, names, px in (("L", LEFT, LX), ("R", RIGHT, RX)):
        for i, nm in enumerate(names):
            ly = P0 + i * PITCH
            gx, gy = m(px, ly)
            col = used.get((side, i))
            a(f'<rect x="{gx-7}" y="{gy-7}" width="14" height="14" rx="2" fill="#d4a017" stroke="#7c5c06"/>')
            a(f'<circle cx="{gx}" cy="{gy}" r="3" fill="#1f2937"/>')
            # label inward
            inward = 1 if (gx < x0 + W / 2) else -1
            lxp = gx + inward * 16
            anchor = "start" if inward > 0 else "end"
            if col:
                tw = 9 * len(nm) + 14
                bx = lxp - 4 if inward > 0 else lxp - tw + 4
                a(f'<rect x="{bx:.1f}" y="{gy-10}" width="{tw}" height="20" rx="4" fill="{col}"/>')
                fg = "#ffffff" if col != WIRE["AB"][0] else "#111827"
                a(f'<text x="{lxp + inward*3:.1f}" y="{gy+5}" font-family="{MONO}" font-size="14" font-weight="700" fill="{fg}" text-anchor="{anchor}">{nm}</text>')
            else:
                a(f'<text x="{lxp:.1f}" y="{gy+4}" font-family="{MONO}" font-size="11" fill="#cbd5e1" text-anchor="{anchor}">{nm}</text>')
    def pin(side, idx):
        return m(LX if side == "L" else RX, P0 + idx * PITCH)
    usb = m(140, 554)
    return pin, usb

def laptop(cx, top, title, sub):
    a(f'<rect x="{cx-120}" y="{top}" width="240" height="140" rx="10" fill="#e5e7eb" stroke="#374151" stroke-width="3"/>')
    a(f'<rect x="{cx-106}" y="{top+12}" width="212" height="116" rx="4" fill="#0f172a"/>')
    a(f'<text x="{cx-96}" y="{top+34}" font-family="{MONO}" font-size="11" fill="#4ade80">$ pio device monitor</text>')
    a(f'<text x="{cx-96}" y="{top+52}" font-family="{MONO}" font-size="11" fill="#94a3b8">&gt; hello</text>')
    a(f'<path d="M{cx-140},{top+140} h280 l18,20 h-316 z" fill="#d1d5db" stroke="#374151" stroke-width="3" stroke-linejoin="round"/>')
    a(f'<text x="{cx}" y="{top+98}" font-family="{FONT}" font-size="22" font-weight="800" fill="#f8fafc" text-anchor="middle">{title}</text>')
    a(f'<text x="{cx}" y="{top+118}" font-family="{FONT}" font-size="11" fill="#94a3b8" text-anchor="middle">{sub}</text>')

a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{CW}" height="{CH}" viewBox="0 0 {CW} {CH}">')
a(f'<rect width="{CW}" height="{CH}" fill="#ffffff"/>')
a('<defs><marker id="arr" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="5" markerHeight="5" orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="#ffffff"/></marker></defs>')

# title
a(f'<text x="60" y="70" font-family="{FONT}" font-size="34" font-weight="800" fill="#0f172a">{"Wiring + logic analyzer" if LA else "Wiring"}: ESP32 A ↔ ESP32 B over UART2</text>')
a(f'<text x="60" y="104" font-family="{FONT}" font-size="18" fill="#475569">{BAUD} · 3 DuPont wires (female–female) · TX crossed to RX · common GND</text>')

XA, YA = 330, 330
XB = XA + W + 380
YB = YA + (2 * P0 + 21 * PITCH - H)   # aligns A GPIO17 with B GPIO16 (straight wires)

used_A = {("R", 10): WIRE["AB"][0], ("R", 11): WIRE["BA"][0], ("R", 6): "#475569"}
used_B = {("R", 10): WIRE["BA"][0], ("R", 11): WIRE["AB"][0], ("R", 6): "#475569"}

# wires are drawn after boards so they sit on top; compute pins first
pinA, usbA = board(XA, YA, False, "A", used_A)
pinB, usbB = board(XB, YB, True, "B", used_B)

def wire(pts, color, arrows=()):
    d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in pts)
    a(f'<path d="{d}" fill="none" stroke="#ffffff" stroke-width="13" stroke-linejoin="round" stroke-linecap="round"/>')
    a(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="8" stroke-linejoin="round" stroke-linecap="round"/>')
    for (x, y, dx) in arrows:
        a(f'<path d="M{x-6*dx},{y-5} L{x+6*dx},{y} L{x-6*dx},{y+5}" fill="none" stroke="#ffffff" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>')
    for (x, y) in (pts[0], pts[-1]):   # DuPont housings
        a(f'<rect x="{x-9}" y="{y-9}" width="18" height="18" rx="2" fill="#111827" stroke="{color}" stroke-width="2"/>')

gA, gB = pinA("R", 6), pinB("R", 6)
gx = XA + W + 40
wire([gA, (gx, gA[1]), (gx, gB[1]), gB], WIRE["GND"][0])
a1, b1 = pinA("R", 10), pinB("R", 11)
a2, b2 = pinA("R", 11), pinB("R", 10)
midx = XA + W + 250
wire([a1, b1], WIRE["AB"][0], arrows=[(midx, a1[1], 1), (midx - 70, a1[1], 1)])
wire([b2, a2], WIRE["BA"][0], arrows=[(midx, a2[1], -1), (midx - 70, a2[1], -1)])

# wire labels in the gap
def tag(x, y, text, color, fg="#ffffff"):
    w = 7.6 * len(text) + 18
    a(f'<rect x="{x - w/2:.1f}" y="{y-13}" width="{w:.1f}" height="24" rx="12" fill="{color}"/>')
    a(f'<text x="{x}" y="{y+4}" font-family="{FONT}" font-size="13" font-weight="700" fill="{fg}" text-anchor="middle">{text}</text>')
gapc = (XA + W + XB) / 2 - (50 if LA else 0)
tag(gapc + 40, a1[1] - 34, "A TX2 (GPIO17) → B RX2 (GPIO16)", WIRE["AB"][0], "#111827")
tag(gapc + 40, a2[1] + 36, "B TX2 (GPIO17) → A RX2 (GPIO16)", WIRE["BA"][0])
tag((gx + XB) / 2, gB[1] + 30, "GND ─ GND", WIRE["GND"][0])

# USB cables + one computer with two USB ports
def pc(cx, top, w=340, h=150):
    a(f'<rect x="{cx-w/2}" y="{top}" width="{w}" height="{h}" rx="10" fill="#e5e7eb" stroke="#374151" stroke-width="3"/>')
    a(f'<rect x="{cx-w/2+12}" y="{top+12}" width="{w-24}" height="{h-24}" rx="4" fill="#0f172a"/>')
    for i, (port, brd) in enumerate((("port 1", "A"), ("port 2", "B"))):
        x = cx - w/2 + 22 + i * (w/2 - 10)
        a(f'<text x="{x}" y="{top+36}" font-family="{MONO}" font-size="11" fill="#4ade80">$ pio device monitor</text>')
        a(f'<text x="{x}" y="{top+52}" font-family="{MONO}" font-size="11" fill="#94a3b8">  -p &lt;{port}&gt;  # {brd}</text>')
    a(f'<line x1="{cx}" y1="{top+22}" x2="{cx}" y2="{top+62}" stroke="#334155"/>')
    a(f'<path d="M{cx-w/2-20},{top+h} h{w+40} l18,20 h-{w+76} z" fill="#d1d5db" stroke="#374151" stroke-width="3" stroke-linejoin="round"/>')
    a(f'<text x="{cx}" y="{top+100}" font-family="{FONT}" font-size="22" font-weight="800" fill="#f8fafc" text-anchor="middle">PC (one computer)</text>')
    a(f'<text x="{cx}" y="{top+120}" font-family="{FONT}" font-size="11" fill="#94a3b8" text-anchor="middle">{"3 USB ports · 2 boards + logic analyzer (PulseView)" if LA else "2 USB ports · one serial port per board"}</text>')
    # USB ports on the sides
    for sx in (cx - w/2 - 6, cx + w/2 - 6):
        a(f'<rect x="{sx}" y="{top+h/2-8}" width="12" height="16" rx="2" fill="#6b7280" stroke="#374151"/>')
    return (cx - w/2 - 6, top + h/2), (cx + w/2 + 6, top + h/2)

pc_cx, pc_top = (usbA[0] + usbB[0]) / 2, max(YA, YB) + H + 45
portL, portR = pc(pc_cx, pc_top)
cab = 'fill="none" stroke="#6b7280" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"'
a(f'<path d="M{usbA[0]},{usbA[1]} L{usbA[0]},{portL[1]-20} Q{usbA[0]},{portL[1]} {usbA[0]+20},{portL[1]} L{portL[0]},{portL[1]}" {cab}/>')
rx_ = XB + W + 50; top_y = usbB[1] - 40
a(f'<path d="M{usbB[0]},{usbB[1]} L{usbB[0]},{top_y+20} Q{usbB[0]},{top_y} {usbB[0]+20},{top_y} L{rx_-20},{top_y} Q{rx_},{top_y} {rx_},{top_y+20} L{rx_},{portR[1]-20} Q{rx_},{portR[1]} {rx_-20},{portR[1]} L{portR[0]},{portR[1]}" {cab}/>')
a(f'<text x="{usbA[0]-14}" y="{usbA[1]+38}" font-family="{FONT}" font-size="13" fill="#4b5563" text-anchor="end">{USB_LABEL} → port 1</text>')
a(f'<text x="{usbB[0]+30}" y="{top_y-12}" font-family="{FONT}" font-size="13" fill="#4b5563">{USB_LABEL} → port 2</text>')

# logic analyzer (variant)
if LA:
    bx0, by0, bx1, by1 = XA + W + 62, 845, XB - 10, 940
    taps = [("GND", (XA + W + 90, gB[1]), WIRE["GND"][0]),
            ("CH1", (XB - 62, a2[1]), WIRE["BA"][0]),
            ("CH0", (XB - 34, a1[1]), WIRE["AB"][0])]
    for lab, (tx_, ty_), col in taps:
        d = f"M{tx_},{ty_} L{tx_},{by0}"
        a(f'<path d="{d}" stroke="#ffffff" stroke-width="8" fill="none"/>')
        a(f'<path d="{d}" stroke="{col}" stroke-width="4" fill="none" stroke-dasharray="10 5"/>')
        a(f'<circle cx="{tx_}" cy="{ty_}" r="7" fill="#ffffff" stroke="#111827" stroke-width="3"/>')
    a(f'<rect x="{bx0}" y="{by0}" width="{bx1-bx0}" height="{by1-by0}" rx="8" fill="#1d4ed8" stroke="#1e3a8a" stroke-width="2"/>')
    for lab, (tx_, ty_), col in taps:
        a(f'<rect x="{tx_-7}" y="{by0-4}" width="14" height="12" rx="2" fill="#111827"/>')
        a(f'<text x="{tx_}" y="{by0+24}" font-family="{MONO}" font-size="12" font-weight="700" fill="#ffffff" text-anchor="middle">{lab}</text>')
    mx = (bx0 + bx1) / 2 - 10
    a(f'<text x="{mx}" y="{by0+52}" font-family="{FONT}" font-size="17" font-weight="800" fill="#ffffff" text-anchor="middle">Logic Analyzer</text>')
    a(f'<text x="{mx}" y="{by0+72}" font-family="{FONT}" font-size="12" fill="#bfdbfe" text-anchor="middle">24 MHz · 8 CH (fx2lafw)</text>')
    ux, uy = pc_cx - 60, pc_top
    a(f'<path d="M{ux},{by1} L{ux},{uy}" {cab}/>')
    a(f'<rect x="{ux-8}" y="{uy-6}" width="16" height="12" rx="2" fill="#6b7280" stroke="#374151"/>')
    a(f'<text x="{ux+14}" y="{by1+28}" font-family="{FONT}" font-size="13" fill="#4b5563">USB → port 3</text>')

# notes (top-left of B area is free on the left side)
nx, ny = 60, 165
notes = [
    ("Board B is turned 180° so the wires stay short and straight.", "#334155"),
    ("Both boards plug into the same computer; each shows up as its own serial port.", "#334155"),
    ("Do NOT connect 3V3 or 5V between boards; each board is powered by its own USB.", "#b91c1c"),
    ("UART0 (TX/RX near the top of the header) stays on USB for the console.", "#334155"),
]
if LA:
    notes.insert(2, ("Logic analyzer only listens: CH0 on A→B, CH1 on B→A, GND to GND (tap via breadboard row).", "#1d4ed8"))
for i, (t, c) in enumerate(notes):
    a(f'<circle cx="{nx+6}" cy="{ny + i*28 - 5}" r="4" fill="{c}"/>')
    a(f'<text x="{nx+20}" y="{ny + i*28}" font-family="{FONT}" font-size="15" fill="{c}">{t}</text>')

# connection table (bottom right)
tx, ty = XB - 60, 165
rows = [("#", "Wire", "Board A pin", "Board B pin", "Signal"),
        ("1", WIRE["AB"], "GPIO17 (TX2)", "GPIO16 (RX2)", "A → B data"),
        ("2", WIRE["BA"], "GPIO16 (RX2)", "GPIO17 (TX2)", "B → A data"),
        ("3", WIRE["GND"], "GND", "GND", "common reference")]
cols = [0, 34, 140, 280, 420]
a(f'<rect x="{tx-12}" y="{ty-26}" width="590" height="{len(rows)*30+12}" rx="8" fill="#f8fafc" stroke="#cbd5e1"/>')
for r, row in enumerate(rows):
    y = ty + r * 30
    for c, val in enumerate(row):
        x = tx + cols[c]
        if r and c == 1:
            col, name = val
            a(f'<rect x="{x}" y="{y-12}" width="28" height="14" rx="3" fill="{col}"/>')
            a(f'<text x="{x+36}" y="{y}" font-family="{FONT}" font-size="14" fill="#0f172a">{name}</text>')
        else:
            a(f'<text x="{x}" y="{y}" font-family="{FONT}" font-size="14" font-weight="{700 if r == 0 else 400}" fill="#0f172a">{val}</text>')
    if r == 0:
        a(f'<line x1="{tx-4}" y1="{y+9}" x2="{tx+566}" y2="{y+9}" stroke="#cbd5e1"/>')

a('</svg>')
import pathlib
p = pathlib.Path(__file__).with_name("04_wiring_logic.svg" if LA else "03_wiring.svg")
p.write_text("\n".join(out), encoding="utf-8")
print("wrote", p)
