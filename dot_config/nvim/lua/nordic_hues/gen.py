"""Generate nordic hue-variant palettes (dark + light) as Lua data and JSON.

Usage (from this folder): python gen.py palettes.lua palettes.json
The JSON is only for previews; palettes.lua is what nvim reads.
"""
import json, math, sys

# ---------- OKLCH <-> sRGB ----------
def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def lin_to_srgb(c):
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055

def hex_to_oklch(h):
    r, g, b = (srgb_to_lin(int(h[i:i + 2], 16) / 255) for i in (1, 3, 5))
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l, m, s = (x ** (1 / 3) for x in (l, m, s))
    L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    return L, math.hypot(A, B), math.degrees(math.atan2(B, A)) % 360

def oklch_to_lin(L, C, h):
    A, B = C * math.cos(math.radians(h)), C * math.sin(math.radians(h))
    l = (L + 0.3963377774 * A + 0.2158037573 * B) ** 3
    m = (L - 0.1055613458 * A - 0.0638541728 * B) ** 3
    s = (L - 0.0894841775 * A - 1.2914855480 * B) ** 3
    return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)

def oklch(L, C, h):
    """OKLCH -> hex, reducing chroma until it fits in sRGB."""
    lo, hi = 0.0, C
    rgb = oklch_to_lin(L, C, h)
    if not all(-1e-4 <= x <= 1 + 1e-4 for x in rgb):
        for _ in range(30):
            mid = (lo + hi) / 2
            if all(-1e-4 <= x <= 1 + 1e-4 for x in oklch_to_lin(L, mid, h)):
                lo = mid
            else:
                hi = mid
        rgb = oklch_to_lin(L, lo, h)
    return '#' + ''.join(f'{round(min(1, max(0, lin_to_srgb(max(0, x)))) * 255):02X}' for x in rgb)

# ---------- Base nord / nordic palette (what the user runs today) ----------
NORD = {
    'black0': '#191D24', 'black1': '#1E222A', 'black2': '#222630',
    'gray1': '#3B4252', 'gray2': '#434C5E', 'gray3': '#4C566A', 'gray4': '#5C6880',
    'white0_normal': '#BBC3D4', 'white0_reduce_blue': '#C0C8D8',
    'white1': '#D8DEE9', 'white2': '#E5E9F0', 'white3': '#ECEFF4',
    'gray5': '#60728A',
    'blue0': '#5E81AC', 'blue1': '#81A1C1', 'blue2': '#88C0D0',
    'cyan': {'base': '#8FBCBB', 'bright': '#9FC6C5', 'dim': '#80B3B2'},
    'red': {'base': '#BF616A', 'bright': '#C5727A', 'dim': '#B74E58'},
    'orange': {'base': '#D08770', 'bright': '#D79784', 'dim': '#CB775D'},
    'yellow': {'base': '#EBCB8B', 'bright': '#EFD49F', 'dim': '#E7C173'},
    'green': {'base': '#A3BE8C', 'bright': '#B1C89D', 'dim': '#97B67C'},
    'magenta': {'base': '#B48EAD', 'bright': '#BE9DB8', 'dim': '#A97EA1'},
}
AURORA = ['red', 'orange', 'yellow', 'green', 'magenta']

# Light-mode neutrals: Nord "Snow Storm" as paper, "Polar Night" as ink.
# Same blue-gray family as the dark background, just inverted.
LIGHT_NEUTRALS = {
    'black0': '#D3D9E3',  # statusline / darkest panel
    'black1': '#E5E9F0',  # bg  (gray0 is set from this, like the dark config)
    'black2': '#DCE1E9',  # inline code / slightly sunk
    'gray1': '#D8DEE9', 'gray2': '#CBD2DD', 'gray3': '#BCC4D1', 'gray4': '#A3ADBD',
    'white0_normal': '#2E3440', 'white0_reduce_blue': '#343A45',
    'white1': '#242933', 'white2': '#1E222A', 'white3': '#191D24',
}

# ---------- Hero ("frost") families ----------
# Nord's frost spans a hue *range*: blue0 deep, blue1 mid, blue2 lighter and
# shifted toward cyan, cyan a neighbouring hue. Each hero copies that shape.
#            (L,    C,    h) for blue0, blue1, blue2, cyan
HEROES = {
    'red':    [(0.58, 0.100, 22), (0.68, 0.088, 18), (0.78, 0.068, 8), (0.76, 0.065, 352)],
    'orange': [(0.62, 0.100, 45), (0.72, 0.092, 52), (0.79, 0.085, 60), (0.75, 0.072, 35)],
    # Yellow sits higher and more saturated than the rest: at Nord's chroma it
    # reads as khaki. Neighbour leans amber, not lime, so it stays yellow.
    'yellow': [(0.74, 0.125, 90), (0.83, 0.135, 97), (0.91, 0.115, 102), (0.80, 0.115, 78)],
    'green':  [(0.60, 0.082, 150), (0.70, 0.078, 145), (0.80, 0.072, 155), (0.78, 0.062, 178)],
    'blue':   [(0.58, 0.130, 262), (0.68, 0.115, 255), (0.78, 0.090, 240), (0.77, 0.075, 222)],
    'purple': [(0.58, 0.105, 298), (0.68, 0.092, 302), (0.78, 0.078, 315), (0.76, 0.072, 335)],
}
HERO_HUE = {k: v[1][2] for k, v in HEROES.items()}

# The aurora slot the hero would collide with. Its syntax role is handed the
# displaced nord frost blue, so the scheme still has one cool counterpoint.
# Hot heroes take a cool keyword color, the hue opposite them, so the most
# frequent token carries the temperature contrast (the inverse of Nord's cool
# hero + warm orange keywords). 'frost' means Nord's own frost blue.
# Cold heroes keep Nord's orange keywords.
KEYWORD = {'red': (0.76, 0.075, 195),     # teal
           'orange': 'frost',
           'yellow': (0.72, 0.085, 275)}  # periwinkle

COLLIDES = {'red': 'red', 'orange': 'orange', 'yellow': 'yellow',
            'green': 'green', 'blue': None, 'purple': 'magenta'}
# Search / completion-match "pop": a hue opposite the hero.
POP = {'red': ('frost', 'base'), 'orange': ('frost', 'base'), 'yellow': ('frost', 'base'),
       'green': ('orange', 'base'), 'blue': ('orange', 'base'), 'purple': ('yellow', 'base')}

def darken_for_light(hexv, dL=0.20, cmul=1.30, minL=0.50, maxL=0.60):
    L, C, h = hex_to_oklch(hexv)
    return oklch(min(maxL, max(minL, L - dL)), C * cmul, h)

def tinted(hexv, hue, cmax):
    L, C, _ = hex_to_oklch(hexv)
    return oklch(L, min(C, cmax) if C else 0, hue) if cmax else hexv

def build(name, mode):
    hero = HEROES[name]
    hue = HERO_HUE[name]
    p = {}
    fam = lambda L, C, h: {'base': oklch(L, C, h), 'bright': oklch(L + 0.04, C * 0.9, h),
                           'dim': oklch(L - 0.04, C * 1.05, h)}

    if mode == 'dark':
        p.update({k: NORD[k] for k in ('black0', 'black1', 'black2', 'gray1', 'gray2', 'gray3', 'gray4', 'white2', 'white3')})
        # Foregrounds keep Nord's faint tint, re-pointed at the hero hue.
        p['white0_normal'] = oklch(0.82, 0.016, hue)
        p['white0_reduce_blue'] = oklch(0.835, 0.010, hue)
        p['white1'] = oklch(0.90, 0.010, hue)
        p['gray5'] = oklch(0.56, 0.040, hue)
        p['blue0'], p['blue1'], p['blue2'] = (oklch(*t) for t in hero[:3])
        p['cyan'] = fam(*hero[3])
        for a in AURORA:
            p[a] = dict(NORD[a])
        frost = {'base': NORD['blue2'], 'bright': '#9DCCDA', 'dim': NORD['blue1']}
        p['darkblack'] = '#101520'
        p['float_bg'] = '#242933'
        p['ink'] = '#191D24'   # text on bright badges
    else:
        p.update(LIGHT_NEUTRALS)
        p['white0_normal'] = oklch(0.33, 0.025, hue)
        p['white0_reduce_blue'] = oklch(0.36, 0.015, hue)
        p['gray5'] = oklch(0.55, 0.045, hue)
        # Accents: same hue, pulled down to ~0.45-0.58 L so they read on snow.
        # Yellow/green need a touch more lightness to not go muddy.
        lift = {'yellow': 0.10, 'green': 0.04}.get(name, 0.0)
        # Dark yellows past ~95 degrees turn olive; pull them toward gold.
        dh = -12 if name == 'yellow' else 0
        p['blue0'] = oklch(0.47 + lift, hero[0][1] * 1.25, hero[0][2] + dh)
        p['blue1'] = oklch(0.53 + lift, hero[1][1] * 1.30, hero[1][2] + dh)
        p['blue2'] = oklch(0.56 + lift, hero[2][1] * 1.45, hero[2][2] + dh)
        p['cyan'] = fam(0.56 + lift, hero[3][1] * 1.40, hero[3][2])
        for a in AURORA:
            p[a] = {k: darken_for_light(v) for k, v in NORD[a].items()}
        frost = {'base': darken_for_light(NORD['blue2']), 'bright': darken_for_light('#9DCCDA'),
                 'dim': darken_for_light(NORD['blue1'])}
        p['darkblack'] = '#DAE0E8'  # cursorline
        p['float_bg'] = '#DDE2EA'
        p['ink'] = '#191D24'

    p['frost'] = frost
    kw = KEYWORD.get(name)
    if kw == 'frost':
        p['keyword'] = dict(frost)
    elif kw:
        L, C, h = kw
        k = {'base': oklch(L, C, h), 'bright': oklch(L + 0.04, C * 0.9, h), 'dim': oklch(L - 0.04, C * 1.05, h)}
        p['keyword'] = k if mode == 'dark' else {n: darken_for_light(v) for n, v in k.items()}
    col = COLLIDES[name]
    p['collides'] = col
    pf, pk = POP[name]
    p['pop'] = frost[pk] if pf == 'frost' else p[pf][pk]
    return p

def main(out_lua, out_json):
    data = {n: {m: build(n, m) for m in ('dark', 'light')} for n in HEROES}

    def lua(v, ind=''):
        if isinstance(v, dict):
            inner = ind + '    '
            items = ',\n'.join(f'{inner}{k} = {lua(v[k], inner)}' for k in v)
            return '{\n' + items + ',\n' + ind + '}'
        if v is None:
            return 'nil'
        return f"'{v}'"

    with open(out_lua, 'w', newline='\n') as f:
        f.write('-- GENERATED palette data for the nordic hue variants (see init.lua).\n')
        f.write('-- Colors were built in OKLCH: each hero copies the shape of Nord\'s frost\n')
        f.write('-- (deep / mid / light / neighbour hue); light mode inverts the neutrals to\n')
        f.write('-- Nord Snow Storm and pulls every accent down to ~0.45-0.6 lightness.\n')
        f.write('return ' + lua(data) + '\n')
    with open(out_json, 'w') as f:
        json.dump(data, f, indent=1)

    for n, v in HEROES.items():
        print(n, [oklch(*t) for t in v])
    print('nord frost', [tuple(round(x, 3) for x in hex_to_oklch(NORD[k])) for k in ('blue0', 'blue1', 'blue2')],
          tuple(round(x, 3) for x in hex_to_oklch(NORD['cyan']['base'])))

if __name__ == '__main__':
    main(*sys.argv[1:3])
