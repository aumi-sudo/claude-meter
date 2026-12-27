"""Writes every Claude Meter icon design as an SVG next to this file. Run: python3 icons/designs.py"""
import math, os
A0, SW = 42, 276
def pt(r, a): return f"{50 + r*math.cos(math.radians(a)):.2f} {50 + r*math.sin(math.radians(a)):.2f}"
def arc(r, w, c, f, t, cap="butt"):
    a, b = A0 + SW*f, A0 + SW*t
    return f'<path d="M{pt(r,a)}A{r} {r} 0 {int(b-a > 180)} 1 {pt(r,b)}" fill="none" stroke="{c}" stroke-width="{w}" stroke-linecap="{cap}"/>'
def ring(r, w, c, start, length, cap="butt"):
    a, b = -90 + 360*start, -90 + 360*(start + min(length, .9999))
    return f'<path d="M{pt(r,a)}A{r} {r} 0 {int(b-a > 180)} 1 {pt(r,b)}" fill="none" stroke="{c}" stroke-width="{w}" stroke-linecap="{cap}"/>'
def needle(f, l, c, hub, hr=6.5, w=3.6):
    a = A0 + SW*f
    return f'<polygon points="{pt(l,a)} {pt(w,a+90)} {pt(9,a+180)} {pt(w,a-90)}" fill="{c}"/><circle cx="50" cy="50" r="{hr}" fill="{hub}"/>'
def line(r1, r2, a, c, w, cap="butt"):
    (x, y), (u, v) = pt(r1, a).split(), pt(r2, a).split()
    return f'<line x1="{x}" y1="{y}" x2="{u}" y2="{v}" stroke="{c}" stroke-width="{w}" stroke-linecap="{cap}"/>'
def rect(x, y, w, h, c, e=""): return f'<rect x="{x:.2f}" y="{y:.2f}" width="{w}" height="{h}" fill="{c}" {e}/>'
def bars(x, y, n, on, w, h, g, c, off): return "".join(rect(x+i*(w+g), y, w, h, c if i < on else off) for i in range(n))
K, C, D, G = "#d97757", "#faf9f5", "#1f1e1d", "#57524d"
B, Y, O, R = "#3b8cff", "#ffd60a", "#ff9f0a", "#ff453a"
dark, line_ = "#1e1e1e", "#48484a"
sprinkles = "".join(f'<rect x="{x-3.5}" y="{y-1.5}" width="7" height="3" rx="1.5" fill="{[Y,R,"#fff",O][i%4]}" transform="rotate({a} {x} {y})"/>'
    for i, (x, y, a) in enumerate([(50,25,20),(69,33,70),(75,52,-30),(65,69,40),(45,74,-60),(28,62,15),(26,42,80),(36,30,-40)]))
designs = {
 "ray-gauge": (D, "#4a4744", "".join(line(23, 37, A0+SW*i/12, K if i <= 8 else G, 6, "round") for i in range(13)) + needle(8/12, 21, C, C, 5.5, 3)),
 "cream-on-clay": (K, "#c4623f", arc(31,12,C,0,1,"round") + needle(.68,27,D,D)),
 "clay-on-cream": ("#f0eee6", "#d5d1c4", arc(31,12,K,0,1,"round") + needle(.68,27,D,D)),
 "clay-on-dark": (D, "#4a4744", arc(31,12,G,0,1,"round") + arc(31,12,K,0,.68,"round") + needle(.68,27,C,C)),
 "clean-c": (dark, line_, arc(31,12,"#f2f2f2",0,1,"round") + needle(.68,27,B,B)),
 "warning-c": (dark, line_, arc(32,12,B,0,.49)+arc(32,12,Y,.51,.79)+arc(32,12,O,.81,.89)+arc(32,12,R,.91,1)+needle(.66,28,"#f2f2f2","#f2f2f2")),
 "neon-c": ("#12171f", "#2b4a63", "".join(arc(32,12,"#1fb6ff" if i<8 else "#1b3a52",i/12+.008,(i+1)/12-.008) for i in range(12)) + needle(.66,28,"#e6f8ff","#5fd4ff")),
 "pressure-gauge": ("#2b3038", "#4b535f", '<circle cx="50" cy="50" r="42" fill="#b9975b"/><circle cx="50" cy="50" r="37.5" fill="#f4ecd8"/>' + arc(29,8,"#2a2622",0,.8)+arc(29,8,"#c8372d",.8,1)
    + "".join(line(20,24,A0+SW*i/10,"#2a2622",1.2 if i%2 else 2) for i in range(11)) + needle(.66,27,"#c8372d","#2a2622",5.5,2.8)),
 "usage-ring": (dark, line_, ring(27,13,"#3f4043",0,1)+ring(27,13,B,0,.35,"round")),
 "warning-ring": (dark, line_, ring(27,13,B,.015,.47)+ring(27,13,Y,.515,.27)+ring(27,13,O,.815,.07)+ring(27,13,R,.915,.07)+'<circle cx="50" cy="50" r="6" fill="#f2f2f2"/>'),
 "terminal-prompt": ("#151a17", "#3a5a46", '<path d="M24 28L40 42L24 56" fill="none" stroke="#62d98e" stroke-width="8"/>'+rect(48,50,24,8,"#62d98e")+bars(22,68,6,3,7.5,11,2.2,"#62d98e","#2f3d34")),
 "neon-lcd": ("#12171f", "#2b4a63", rect(26,24,14,14,"#1fb6ff")+rect(60,48,14,14,"#1fb6ff")+"".join(rect(62-i*8,22+i*8.6,9,9,"#5fd4ff") for i in range(5))+bars(20,72,7,4,7,11,1.8,"#1fb6ff","#1b3a52")),
 "classic-mac": ("#e5e5e7", "#a1a1a6", rect(18,20,64,60,"#fff",'stroke="#1e1e1e" stroke-width="4"')+rect(18,20,64,14,"#1e1e1e")+rect(24,25,5,5,"#fff")+rect(34,25,42,1.8,"#fff")+rect(34,29,42,1.8,"#fff")+rect(27,48,46,16,"#fff",'stroke="#1e1e1e" stroke-width="3.5"')+rect(27,48,22,16,"#1e1e1e")),
 "actual-donut": ("#263244", "#4a5a72", '<circle cx="50" cy="50" r="24" fill="none" stroke="#d99a55" stroke-width="22"/><circle cx="50" cy="50" r="24" fill="none" stroke="#7cc4ff" stroke-width="15"/>'+sprinkles),
}
here = os.path.dirname(os.path.abspath(__file__))
for name, (bg, border, art) in designs.items():
    # The wider viewBox leaves the empty margin macOS expects around an icon.
    open(f"{here}/{name}.svg", "w").write(f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="-9.65 -9.65 119.3 119.3"><rect x="2" y="2" width="96" height="96" rx="22" fill="{bg}" stroke="{border}" stroke-width="1.5"/>{art}</svg>\n')
print(len(designs), "designs")
