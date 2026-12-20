#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v7.2 // SPATIAL LUXURY SYSTEM APPS OVERHAUL (Qt6/KDE + GTK3/4 + Icons)
#
# Transforms Dolphin, Kate, Gwenview, KCalc, Discover, VLC, Pavucontrol, Swappy,
# and all GTK/Qt/Flatpak system apps from harsh white stock themes into a sleek,
# unified Spatial Luxury dark obsidian + ice-cyan look:
#   1. Installs official Arch `extra` packages: kvantum, kvantum-qt5,
#      plasma-integration, adw-gtk-theme, breeze-icons, papirus-icon-theme
#   2. Switches Qt platform integration from stock `qt6ct` -> native KDE
#      `QT_QPA_PLATFORMTHEME=kde` + `QT_STYLE_OVERRIDE=kvantum` (fixes Dolphin
#      ignoring dark themes on Sway with zero fragile AUR packages!)
#   3. Builds custom `JarvisSpatial` Kvantum SVG theme & KDE `.colors` scheme
#   4. Builds custom `Jarvis-Spatial` Obsidian + Ice-Cyan icon theme (replaces
#      bright-blue folders & white-paper script icons in Dolphin!)
#   5. Applies Inter UI font (no more monospace filenames in Dolphin!) and
#      Spatial Luxury dark styling to GTK3, GTK4/Libadwaita, Dolphin, Kate,
#      Gwenview, KCalc, Flatpak apps, and Sway window chrome — live, no reboot!
# ==============================================================================
set -euo pipefail

JARVIS_CFG="$HOME/.config/jarvis"
COLORS_DIR="$HOME/.local/share/color-schemes"
ICON_CACHE="$HOME/.cache/icon-cache.kcache"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v7.2  //  SPATIAL LUXURY SYSTEM APPS     "
echo "=============================================================="
echo ""

mkdir -p "$COLORS_DIR" "$HOME/.config/Kvantum" "$HOME/.config/gtk-3.0" \
         "$HOME/.config/gtk-4.0" "$HOME/.config/qt6ct/colors" \
         "$HOME/.config/qt5ct/colors" "$HOME/.config/environment.d" "$JARVIS_CFG"

echo "[1/8] Installing official Qt/KDE & GTK theming engines (kvantum, plasma-integration, adw-gtk-theme)..."
sudo pacman -S --noconfirm --needed \
  kvantum kvantum-qt5 plasma-integration \
  adw-gtk-theme breeze-icons papirus-icon-theme inter-font glib2

echo "[2/8] Generating custom 'Jarvis-Spatial' Obsidian + Ice-Cyan folder & file icons..."
python3 - <<'ICON_GEN_EOF'
import os

BASE = os.path.expanduser("~/.local/share/icons/Jarvis-Spatial")
PLACES_DIR = os.path.join(BASE, "scalable", "places")
MIMES_DIR  = os.path.join(BASE, "scalable", "mimetypes")
os.makedirs(PLACES_DIR, exist_ok=True)
os.makedirs(MIMES_DIR, exist_ok=True)

INDEX_THEME = """[Icon Theme]
Name=Jarvis-Spatial
Comment=JARVIS OS v7 Spatial Luxury Obsidian & Ice-Cyan Icon Theme
Inherits=Papirus-Dark,breeze-dark,Adwaita,hicolor
Example=folder

Directories=scalable/places,scalable/mimetypes

[scalable/places]
Size=64
MinSize=16
MaxSize=256
Context=Places
Type=Scalable

[scalable/mimetypes]
Size=64
MinSize=16
MaxSize=256
Context=MimeTypes
Type=Scalable
"""

with open(os.path.join(BASE, "index.theme"), "w", encoding="utf-8") as f:
    f.write(INDEX_THEME)


def make_folder_svg(emblem_svg="", accent="#38E8FF", accent2="#0EA5E9"):
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
  <defs>
    <linearGradient id="fBack" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#172438"/>
      <stop offset="100%" stop-color="#0B121F"/>
    </linearGradient>
    <linearGradient id="fFront" x1="0%" y1="0%" x2="0%" y2="100%">
      <stop offset="0%" stop-color="#131E30"/>
      <stop offset="100%" stop-color="#0A101B"/>
    </linearGradient>
    <linearGradient id="fAccent" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" stop-color="{accent}"/>
      <stop offset="100%" stop-color="{accent2}"/>
    </linearGradient>
  </defs>
  <path d="M 8 16 C 8 13.2 10.2 11 13 11 H 25.5 L 30.5 16 H 51 C 53.8 16 56 18.2 56 21 V 26 H 8 Z"
        fill="url(#fBack)" stroke="#263B57" stroke-width="1.2"/>
  <rect x="10" y="19" width="44" height="2.4" rx="1.2" fill="url(#fAccent)" fill-opacity="0.88"/>
  <rect x="6" y="21" width="52" height="33" rx="6.5"
        fill="url(#fFront)" stroke="#29405E" stroke-width="1.3"/>
  <rect x="7.5" y="22.5" width="49" height="30" rx="5.2"
        fill="none" stroke="#FFFFFF" stroke-opacity="0.06" stroke-width="1"/>
  <g fill="none" stroke="{accent}" stroke-opacity="0.22" stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round">
    {emblem_svg}
  </g>
  <g fill="none" stroke="{accent}" stroke-opacity="0.95" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">
    {emblem_svg}
  </g>
</svg>
"""


def make_file_svg(badge_text="", glyph_svg="", accent="#38E8FF", badge_bg="#12283D"):
    badge_block = ""
    if badge_text:
        badge_block = (
            f'<rect x="16" y="38" width="32" height="13" rx="6.5" fill="{badge_bg}" stroke="{accent}" stroke-opacity="0.55" stroke-width="1"/>'
            f'<text x="32" y="47.5" text-anchor="middle" font-family="Inter, sans-serif" font-size="8.5" font-weight="700" fill="{accent}">{badge_text}</text>'
        )
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
  <defs>
    <linearGradient id="docBg" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#141F32"/>
      <stop offset="100%" stop-color="#0A101B"/>
    </linearGradient>
  </defs>
  <path d="M 15 8 H 39 L 51 20 V 52 C 51 54.8 48.8 57 46 57 H 15 C 12.2 57 10 54.8 10 52 V 13 C 10 10.2 12.2 8 15 8 Z"
        fill="url(#docBg)" stroke="#2A405E" stroke-width="1.4"/>
  <path d="M 39 8 V 17 C 39 18.7 40.3 20 42 20 H 51 Z"
        fill="{accent}" fill-opacity="0.22" stroke="{accent}" stroke-opacity="0.65" stroke-width="1.1"/>
  <g fill="none" stroke="{accent}" stroke-opacity="0.22" stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round">
    {glyph_svg}
  </g>
  <g fill="none" stroke="{accent}" stroke-opacity="0.95" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">
    {glyph_svg}
  </g>
  {badge_block}
</svg>
"""


def make_sidebar_place_svg(glyph_svg, accent="#38E8FF"):
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
  <rect x="6" y="6" width="52" height="52" rx="14" fill="#101A2B" stroke="#263B57" stroke-width="1.5"/>
  <g fill="none" stroke="{accent}" stroke-opacity="0.24" stroke-width="4.8" stroke-linecap="round" stroke-linejoin="round">
    {glyph_svg}
  </g>
  <g fill="none" stroke="{accent}" stroke-opacity="0.96" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
    {glyph_svg}
  </g>
</svg>
"""


FOLDER_DEFS = {
    "folder":           ("", "#38E8FF", "#0EA5E9"),
    "inode-directory":  ("", "#38E8FF", "#0EA5E9"),
    "folder-blue":      ("", "#38E8FF", "#0EA5E9"),
    "folder-cyan":      ("", "#38E8FF", "#0EA5E9"),
    "folder-open":      ('<line x1="22" y1="38" x2="42" y2="38"/>', "#38E8FF", "#0EA5E9"),
    "user-home":        ('<polyline points="22,38 32,29 42,38"/><path d="M 25 36 V 45 H 39 V 36"/>', "#38E8FF", "#0EA5E9"),
    "folder-home":      ('<polyline points="22,38 32,29 42,38"/><path d="M 25 36 V 45 H 39 V 36"/>', "#38E8FF", "#0EA5E9"),
    "user-desktop":     ('<rect x="21" y="30" width="22" height="14" rx="2"/><line x1="27" y1="47" x2="37" y2="47"/>', "#38E8FF", "#0EA5E9"),
    "folder-documents": ('<rect x="24" y="29" width="16" height="17" rx="2"/><line x1="28" y1="35" x2="36" y2="35"/><line x1="28" y1="40" x2="34" y2="40"/>', "#38E8FF", "#0EA5E9"),
    "folder-downloads": ('<line x1="32" y1="29" x2="32" y2="43"/><polyline points="26,38 32,44 38,38"/>', "#34D399", "#059669"),
    "folder-music":     ('<path d="M 28 43 V 31 L 39 29 V 41"/><circle cx="25.5" cy="43" r="2.5"/><circle cx="36.5" cy="41" r="2.5"/>', "#A78BFA", "#7C3AED"),
    "folder-pictures":  ('<rect x="21" y="30" width="22" height="15" rx="2"/><polyline points="23,43 29,36 34,41 37,38 41,43"/>', "#A78BFA", "#7C3AED"),
    "folder-videos":    ('<polygon points="27,31 39,37.5 27,44"/>', "#F5B942", "#D97706"),
    "folder-locked":    ('<rect x="25" y="36" width="14" height="10" rx="2"/><path d="M 28 36 V 33 A 4 4 0 0 1 36 33 V 36"/>', "#34D399", "#059669"),
}
for name, (emb, c1, c2) in FOLDER_DEFS.items():
    with open(os.path.join(PLACES_DIR, f"{name}.svg"), "w", encoding="utf-8") as f:
        f.write(make_folder_svg(emb, c1, c2))

SIDEBAR_PLACES = {
    "user-trash":      ('<polyline points="18,22 46,22"/><path d="M 22 22 L 24 46 H 40 L 42 22"/><path d="M 27 22 V 17 H 37 V 22"/>', "#94A3B8"),
    "user-trash-full": ('<polyline points="18,22 46,22"/><path d="M 22 22 L 24 46 H 40 L 42 22"/><path d="M 27 22 V 17 H 37 V 22"/><line x1="29" y1="29" x2="29" y2="40"/><line x1="35" y1="29" x2="35" y2="40"/>', "#F43F5E"),
    "network-workgroup": ('<circle cx="32" cy="32" r="15"/><ellipse cx="32" cy="32" rx="7" ry="15"/><line x1="17" y1="32" x2="47" y2="32"/>', "#38E8FF"),
    "folder-network":    ('<circle cx="32" cy="32" r="15"/><ellipse cx="32" cy="32" rx="7" ry="15"/><line x1="17" y1="32" x2="47" y2="32"/>', "#38E8FF"),
    "drive-harddisk":    ('<rect x="16" y="21" width="32" height="22" rx="5"/><line x1="22" y1="36" x2="34" y2="36"/><circle cx="42" cy="36" r="1.8"/>', "#38E8FF"),
    "drive-removable-media": ('<rect x="20" y="18" width="24" height="28" rx="4"/><line x1="26" y1="26" x2="38" y2="26"/><circle cx="32" cy="38" r="2.2"/>', "#F5B942"),
}
for name, (gl, acc) in SIDEBAR_PLACES.items():
    with open(os.path.join(PLACES_DIR, f"{name}.svg"), "w", encoding="utf-8") as f:
        f.write(make_sidebar_place_svg(gl, acc))

MIME_DEFS = {
    "application-x-shellscript": ("SH",   '<polyline points="20,21 27,27 20,33"/><line x1="30" y1="33" x2="40" y2="33"/>', "#38E8FF", "#0E2438"),
    "text-x-script":             ("SH",   '<polyline points="20,21 27,27 20,33"/><line x1="30" y1="33" x2="40" y2="33"/>', "#38E8FF", "#0E2438"),
    "text-x-python":             ("PY",   '<polyline points="23,21 17,27 23,33"/><polyline points="37,21 43,27 37,33"/><line x1="32" y1="19" x2="28" y2="35"/>', "#F5B942", "#2B210E"),
    "text-x-python3":            ("PY",   '<polyline points="23,21 17,27 23,33"/><polyline points="37,21 43,27 37,33"/><line x1="32" y1="19" x2="28" y2="35"/>', "#F5B942", "#2B210E"),
    "application-json":          ("JSON", '<path d="M 24 20 C 20 20 21 25 18 27 C 21 29 20 34 24 34"/><path d="M 36 20 C 40 20 39 25 42 27 C 39 29 40 34 36 34"/>', "#34D399", "#0D2922"),
    "text-plain":                ("TXT",  '<line x1="18" y1="22" x2="38" y2="22"/><line x1="18" y1="28" x2="42" y2="28"/><line x1="18" y1="34" x2="32" y2="34"/>', "#94B8D7", "#142030"),
    "text-x-generic":            ("TXT",  '<line x1="18" y1="22" x2="38" y2="22"/><line x1="18" y1="28" x2="42" y2="28"/><line x1="18" y1="34" x2="32" y2="34"/>', "#94B8D7", "#142030"),
    "application-pdf":           ("PDF",  '<rect x="19" y="19" width="22" height="15" rx="2"/><line x1="23" y1="25" x2="37" y2="25"/><line x1="23" y1="30" x2="32" y2="30"/>', "#F43F5E", "#2D1119"),
    "image-x-generic":           ("IMG",  '<rect x="18" y="19" width="24" height="16" rx="2"/><polyline points="20,33 27,26 32,31 36,27 40,33"/>', "#A78BFA", "#221836"),
    "video-x-generic":           ("VID",  '<polygon points="26,20 38,27 26,34"/>', "#F5B942", "#2B210E"),
    "audio-x-generic":           ("AUD",  '<path d="M 26 33 V 21 L 37 19 V 31"/><circle cx="24" cy="33" r="2.2"/><circle cx="35" cy="31" r="2.2"/>', "#34D399", "#0D2922"),
    "application-zip":           ("ZIP",  '<rect x="20" y="19" width="20" height="15" rx="2"/><line x1="30" y1="19" x2="30" y2="34"/>', "#38E8FF", "#0E2438"),
    "application-x-archive":     ("ARC",  '<rect x="20" y="19" width="20" height="15" rx="2"/><line x1="30" y1="19" x2="30" y2="34"/>', "#38E8FF", "#0E2438"),
    "unknown":                   ("FILE", '<circle cx="30" cy="27" r="7"/>', "#7E97AE", "#142030"),
}
for name, (badge, gl, acc, bbg) in MIME_DEFS.items():
    with open(os.path.join(MIMES_DIR, f"{name}.svg"), "w", encoding="utf-8") as f:
        f.write(make_file_svg(badge, gl, acc, bbg))

print(f"      Generated Jarvis-Spatial icon theme ({len(FOLDER_DEFS)+len(SIDEBAR_PLACES)} places + {len(MIME_DEFS)} file types).")
ICON_GEN_EOF

gtk-update-icon-cache -f -t "$HOME/.local/share/icons/Jarvis-Spatial" 2>/dev/null || true
rm -f "$ICON_CACHE" "$HOME/.cache"/ksycoca6* 2>/dev/null || true

echo "[3/8] Building custom 'JarvisSpatial' Kvantum SVG theme..."
python3 - <<'KV_BUILD_EOF'
import os, re, shutil

DST = os.path.expanduser("~/.config/Kvantum/JarvisSpatial")
os.makedirs(DST, exist_ok=True)

# Pick best built-in dark SVG base shipped by Arch `kvantum` package
CANDIDATES = ["KvArcDark", "KvGnomeDark", "KvAdaptaDark", "KvFlat"]
base_name = None
base_dir = None
for cand in CANDIDATES:
    p = os.path.join("/usr/share/Kvantum", cand)
    if os.path.isfile(os.path.join(p, f"{cand}.svg")) and os.path.isfile(os.path.join(p, f"{cand}.kvconfig")):
        base_name = cand
        base_dir = p
        break

if not base_dir:
    print("      Warning: No base Kvantum theme found in /usr/share/Kvantum — using Kvantum default.")
else:
    svg_txt = open(os.path.join(base_dir, f"{base_name}.svg"), "r", encoding="utf-8", errors="ignore").read()
    kv_txt  = open(os.path.join(base_dir, f"{base_name}.kvconfig"), "r", encoding="utf-8", errors="ignore").read()

    # Map built-in dark theme greys & stock blues -> Spatial Luxury Obsidian & Ice-Cyan
    svg_map = {
        # KvArcDark / KvAdaptaDark / KvGnomeDark base blues -> Ice Cyan (#38e8ff) & Deep Azure (#0ea5e9)
        "#5294e2": "#0ea5e9", "#4a85cb": "#38e8ff", "#4080fb": "#0ea5e9", "#3584e4": "#0ea5e9",
        "#00bcd4": "#38e8ff", "#26c6da": "#38e8ff", "#1c71d8": "#0ea5e9", "#62a0ea": "#38e8ff",
        "#4285f4": "#0ea5e9", "#3daee9": "#38e8ff", "#2196f3": "#0ea5e9",
        # Dark grey surfaces -> Deep Obsidian Glass tones
        "#383c4a": "#080d16", "#2f343f": "#070b13", "#404552": "#0b111c", "#444a58": "#101929",
        "#4b5162": "#131e30", "#353945": "#090f19", "#2b2e39": "#060a11", "#262934": "#050810",
        "#2b2b2b": "#080d16", "#303030": "#0b111c", "#242424": "#060a11", "#1e1e1e": "#050810",
        "#3c3c3c": "#111a29", "#454545": "#162235", "#263238": "#080d16", "#222d32": "#070b13",
        "#29353b": "#0b111c", "#37474f": "#131e30", "#1b2224": "#050810",
    }
    for old_hex, new_hex in svg_map.items():
        svg_txt = re.sub(re.escape(old_hex), new_hex, svg_txt, flags=re.IGNORECASE)

    with open(os.path.join(DST, "JarvisSpatial.svg"), "w", encoding="utf-8") as f:
        f.write(svg_txt)

    # Override [GeneralColors] & modern Spatial polish knobs in JarvisSpatial.kvconfig
    color_overrides = {
        "window.color": "#080d16",
        "base.color": "#0b111c",
        "alt.base.color": "#0e1624",
        "button.color": "#121c2e",
        "light.color": "#1a2840",
        "mid.light.color": "#131e30",
        "dark.color": "#050810",
        "mid.color": "#0d1523",
        "highlight.color": "#0ea5e9",
        "inactive.highlight.color": "#14263d",
        "tooltip.base.color": "#0b111c",
        "text.color": "#f1f7ff",
        "window.text.color": "#f1f7ff",
        "button.text.color": "#f1f7ff",
        "disabled.text.color": "#52697d",
        "tooltip.text.color": "#f1f7ff",
        "highlight.text.color": "#040a12",
        "link.color": "#38e8ff",
        "link.visited.color": "#a78bfa",
        "progress.indicator.text.color": "#040a12",
        "text.normal.color": "#f1f7ff",
        "text.focus.color": "#ffffff",
        "text.press.color": "#ffffff",
        "text.toggle.color": "#38e8ff",
    }
    general_overrides = {
        "author": "JARVIS OS v7",
        "comment": "Spatial Luxury Obsidian Glass + Ice Cyan",
        "translucent_windows": "false",
        "blurring": "false",
        "popup_blurring": "false",
        "transient_scrollbar": "true",
        "animate_states": "true",
        "scroll_width": "10",
        "scroll_min_extent": "36",
        "layout_spacing": "4",
        "layout_margin": "6",
        "respect_DE": "false",
        "reduce_window_opacity": "0",
        "reduce_menu_opacity": "0",
    }

    lines = kv_txt.splitlines()
    out_lines = []
    sec = ""
    seen_keys = {"General": set(), "GeneralColors": set()}
    for ln in lines:
        s = ln.strip()
        if s.startswith("[") and s.endswith("]"):
            # Flush missing overrides for previous section
            if sec == "General":
                for k, v in general_overrides.items():
                    if k not in seen_keys["General"]:
                        out_lines.append(f"{k}={v}")
            elif sec == "GeneralColors":
                for k, v in color_overrides.items():
                    if k not in seen_keys["GeneralColors"]:
                        out_lines.append(f"{k}={v}")
            sec = s[1:-1]
            out_lines.append(ln)
            continue
        if "=" in ln and not s.startswith("#") and sec in ("General", "GeneralColors"):
            k = ln.split("=", 1)[0].strip()
            ovr = general_overrides if sec == "General" else color_overrides
            if k in ovr:
                out_lines.append(f"{k}={ovr[k]}")
                seen_keys[sec].add(k)
                continue
        out_lines.append(ln)
    if sec == "General":
        for k, v in general_overrides.items():
            if k not in seen_keys["General"]:
                out_lines.append(f"{k}={v}")
    elif sec == "GeneralColors":
        for k, v in color_overrides.items():
            if k not in seen_keys["GeneralColors"]:
                out_lines.append(f"{k}={v}")

    with open(os.path.join(DST, "JarvisSpatial.kvconfig"), "w", encoding="utf-8") as f:
        f.write("\n".join(out_lines) + "\n")

    with open(os.path.expanduser("~/.config/Kvantum/kvantum.kvconfig"), "w", encoding="utf-8") as f:
        f.write("[General]\ntheme=JarvisSpatial\n")
    print(f"      Built custom Kvantum theme 'JarvisSpatial' (from {base_name}).")
KV_BUILD_EOF

echo "[4/8] Installing 'JarvisSpatial' KDE Color Scheme & unified kdeglobals (Inter UI font)..."
cat <<'COLORS_EOF' > "$COLORS_DIR/JarvisSpatial.colors"
[ColorEffects:Disabled]
Color=14,22,36
ColorAmount=0
ColorEffect=0
ContrastAmount=0.55
ContrastEffect=1
IntensityAmount=0.1
IntensityEffect=2

[ColorEffects:Inactive]
ChangeSelectionColor=true
Color=8,13,22
ColorAmount=0.025
ColorEffect=2
ContrastAmount=0.1
ContrastEffect=2
Enable=false
IntensityAmount=0
IntensityEffect=0

[Colors:Button]
BackgroundAlternate=22,34,54
BackgroundNormal=18,28,46
DecorationFocus=56,232,255
DecorationHover=14,165,233
ForegroundActive=56,232,255
ForegroundInactive=126,151,174
ForegroundLink=56,232,255
ForegroundNegative=244,63,94
ForegroundNeutral=245,185,66
ForegroundNormal=241,247,255
ForegroundPositive=52,211,153
ForegroundVisited=167,139,250

[Colors:Complementary]
BackgroundAlternate=11,17,28
BackgroundNormal=7,11,19
DecorationFocus=56,232,255
DecorationHover=14,165,233
ForegroundActive=56,232,255
ForegroundInactive=126,151,174
ForegroundLink=56,232,255
ForegroundNegative=244,63,94
ForegroundNeutral=245,185,66
ForegroundNormal=241,247,255
ForegroundPositive=52,211,153
ForegroundVisited=167,139,250

[Colors:Header]
BackgroundAlternate=11,17,28
BackgroundNormal=7,11,19
DecorationFocus=56,232,255
DecorationHover=14,165,233
ForegroundActive=56,232,255
ForegroundInactive=126,151,174
ForegroundLink=56,232,255
ForegroundNegative=244,63,94
ForegroundNeutral=245,185,66
ForegroundNormal=241,247,255
ForegroundPositive=52,211,153
ForegroundVisited=167,139,250

[Colors:Header][Inactive]
BackgroundAlternate=9,14,24
BackgroundNormal=7,11,19
DecorationFocus=56,232,255
DecorationHover=14,165,233
ForegroundActive=56,232,255
ForegroundInactive=100,122,144
ForegroundLink=56,232,255
ForegroundNegative=244,63,94
ForegroundNeutral=245,185,66
ForegroundNormal=172,192,212
ForegroundPositive=52,211,153
ForegroundVisited=167,139,250

[Colors:Selection]
BackgroundAlternate=14,165,233
BackgroundNormal=18,62,92
DecorationFocus=56,232,255
DecorationHover=56,232,255
ForegroundActive=255,255,255
ForegroundInactive=205,225,245
ForegroundLink=56,232,255
ForegroundNegative=244,63,94
ForegroundNeutral=245,185,66
ForegroundNormal=244,248,255
ForegroundPositive=52,211,153
ForegroundVisited=167,139,250

[Colors:Tooltip]
BackgroundAlternate=14,22,36
BackgroundNormal=11,17,28
DecorationFocus=56,232,255
DecorationHover=14,165,233
ForegroundActive=56,232,255
ForegroundInactive=126,151,174
ForegroundLink=56,232,255
ForegroundNegative=244,63,94
ForegroundNeutral=245,185,66
ForegroundNormal=241,247,255
ForegroundPositive=52,211,153
ForegroundVisited=167,139,250

[Colors:View]
BackgroundAlternate=14,22,36
BackgroundNormal=11,17,28
DecorationFocus=56,232,255
DecorationHover=14,165,233
ForegroundActive=56,232,255
ForegroundInactive=126,151,174
ForegroundLink=56,232,255
ForegroundNegative=244,63,94
ForegroundNeutral=245,185,66
ForegroundNormal=241,247,255
ForegroundPositive=52,211,153
ForegroundVisited=167,139,250

[Colors:Window]
BackgroundAlternate=11,17,28
BackgroundNormal=8,13,22
DecorationFocus=56,232,255
DecorationHover=14,165,233
ForegroundActive=56,232,255
ForegroundInactive=126,151,174
ForegroundLink=56,232,255
ForegroundNegative=244,63,94
ForegroundNeutral=245,185,66
ForegroundNormal=241,247,255
ForegroundPositive=52,211,153
ForegroundVisited=167,139,250

[General]
ColorScheme=JarvisSpatial
Name=JarvisSpatial
shadeSortColumn=true

[WM]
activeBackground=7,11,19
activeBlend=56,232,255
activeForeground=241,247,255
inactiveBackground=6,10,17
inactiveBlend=30,45,66
inactiveForeground=126,151,174
COLORS_EOF

# Build ~/.config/kdeglobals from JarvisSpatial.colors + KDE widgetStyle=kvantum + Inter fonts
cat "$COLORS_DIR/JarvisSpatial.colors" > "$HOME/.config/kdeglobals"
cat <<'KDE_EXTRA_EOF' >> "$HOME/.config/kdeglobals"

[General]
ColorScheme=JarvisSpatial
Name=JarvisSpatial
font=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
fixed=JetBrainsMono Nerd Font,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
menuFont=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
smallestReadableFont=Inter,8.5,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
toolBarFont=Inter,9.5,-1,5,500,0,0,0,0,0,0,0,0,0,0,1

[Icons]
Theme=Jarvis-Spatial

[KDE]
LookAndFeelPackage=org.kde.breezedark.desktop
SingleClick=false
widgetStyle=kvantum
KDE_EXTRA_EOF

# Also keep qt6ct / qt5ct synced cleanly as fallbacks
cat <<'QTCT_COL_EOF' > "$HOME/.config/qt6ct/colors/jarvis.conf"
[ColorScheme]
active_colors=#fff1f7ff, #ff121c2e, #ff1b2a42, #ff142034, #ff050810, #ff0d1523, #fff1f7ff, #ffffffff, #fff1f7ff, #ff0b111c, #ff080d16, #ff04070d, #ff123e5c, #fff4f8ff, #ff38e8ff, #ffa78bfa, #ff0e1624, #ff000000, #ff0b111c, #fff1f7ff, #807e97ae, #ff38e8ff
disabled_colors=#ff52697d, #ff121c2e, #ff1b2a42, #ff142034, #ff050810, #ff0d1523, #ff52697d, #ffffffff, #ff52697d, #ff0b111c, #ff080d16, #ff04070d, #ff102235, #ff52697d, #ff1f7f96, #ff6c5ba6, #ff0e1624, #ff000000, #ff0b111c, #fff1f7ff, #8052697d, #ff1f7f96
inactive_colors=#fff1f7ff, #ff121c2e, #ff1b2a42, #ff142034, #ff050810, #ff0d1523, #fff1f7ff, #ffffffff, #fff1f7ff, #ff0b111c, #ff080d16, #ff04070d, #ff14263d, #ffdbe9f8, #ff38e8ff, #ffa78bfa, #ff0e1624, #ff000000, #ff0b111c, #fff1f7ff, #807e97ae, #ff0ea5e9
QTCT_COL_EOF
cp "$HOME/.config/qt6ct/colors/jarvis.conf" "$HOME/.config/qt5ct/colors/jarvis.conf"

cat <<EOF > "$HOME/.config/qt6ct/qt6ct.conf"
[Appearance]
color_scheme_path=$HOME/.config/qt6ct/colors/jarvis.conf
custom_palette=true
icon_theme=Jarvis-Spatial
style=kvantum

[Fonts]
fixed="JetBrainsMono Nerd Font,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
general="Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
EOF
cp "$HOME/.config/qt6ct/qt6ct.conf" "$HOME/.config/qt5ct/qt5ct.conf"

echo "[5/8] Polishing Dolphin, Kate, Gwenview & KCalc configs (clearing stale light schemes)..."
python3 - <<'APP_RC_EOF'
import configparser, os

def patch_ini(path, updates):
    cp = configparser.ConfigParser(interpolation=None)
    cp.optionxform = str
    if os.path.isfile(path):
        try:
            cp.read(path, encoding="utf-8")
        except Exception:
            pass
    for sec, kv in updates.items():
        if not cp.has_section(sec):
            cp.add_section(sec)
        for k, v in kv.items():
            cp.set(sec, k, str(v))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        cp.write(f, space_around_delimiters=False)

# Dolphin: force JarvisSpatial color scheme, clean spacious icons, sleek modern layout
patch_ini(os.path.expanduser("~/.config/dolphinrc"), {
    "UiSettings": {"ColorScheme": "JarvisSpatial"},
    "General": {
        "GlobalViewProps": "true",
        "ShowFullPath": "false",
        "RememberOpenedTabs": "true",
    },
    "IconsMode": {
        "IconSize": "64",
        "PreviewSize": "64",
    },
    "MainWindow": {
        "MenuBar": "Disabled",
    },
})

# Kate: force JarvisSpatial UI + dark syntax editor + JetBrainsMono code font
patch_ini(os.path.expanduser("~/.config/katerc"), {
    "UiSettings": {"ColorScheme": "JarvisSpatial"},
    "KTextEditor Renderer": {
        "Auto Color Theme Selection": "false",
        "Color Theme": "Breeze Dark",
        "Text Font": "JetBrainsMono Nerd Font,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1",
        "Line Height Multiplier": "1.15",
    },
})

# Gwenview: deep obsidian photo viewport + JarvisSpatial chrome
patch_ini(os.path.expanduser("~/.config/gwenviewrc"), {
    "UiSettings": {"ColorScheme": "JarvisSpatial"},
    "General": {
        "BackgroundColorMode": "BackgroundColorMode_Dark",
        "BlackBackground": "true",
    },
})

# KCalc: JarvisSpatial chrome
patch_ini(os.path.expanduser("~/.config/kcalcrc"), {
    "UiSettings": {"ColorScheme": "JarvisSpatial"},
})

print("      Updated dolphinrc, katerc, gwenviewrc & kcalcrc.")
APP_RC_EOF

echo "[6/8] Applying Spatial Luxury dark-glass styling to GTK3, GTK4 & Libadwaita apps..."
cat <<'GTK_SET_EOF' > "$HOME/.config/gtk-3.0/settings.ini"
[Settings]
gtk-application-prefer-dark-theme=1
gtk-theme-name=adw-gtk3-dark
gtk-icon-theme-name=Jarvis-Spatial
gtk-font-name=Inter 10
gtk-cursor-theme-name=Adwaita
gtk-cursor-theme-size=24
gtk-decoration-layout=:
GTK_SET_EOF
cp "$HOME/.config/gtk-3.0/settings.ini" "$HOME/.config/gtk-4.0/settings.ini"

cat <<'GTK_CSS_EOF' > "$HOME/.config/gtk-3.0/gtk.css"
/* J.A.R.V.I.S OS v7 // Spatial Luxury Obsidian Glass GTK Theme */
@define-color accent_color #38e8ff;
@define-color accent_bg_color #0ea5e9;
@define-color accent_fg_color #040a12;
@define-color window_bg_color #080d16;
@define-color window_fg_color #f1f7ff;
@define-color view_bg_color #0b111c;
@define-color view_fg_color #f1f7ff;
@define-color headerbar_bg_color #070b13;
@define-color headerbar_fg_color #f1f7ff;
@define-color headerbar_border_color rgba(255, 255, 255, 0.08);
@define-color headerbar_backdrop_color #060a11;
@define-color card_bg_color #101929;
@define-color card_fg_color #f1f7ff;
@define-color dialog_bg_color #0b111c;
@define-color dialog_fg_color #f1f7ff;
@define-color popover_bg_color #0e1624;
@define-color popover_fg_color #f1f7ff;
@define-color sidebar_bg_color #070b13;
@define-color sidebar_fg_color #d8e6f5;
@define-color sidebar_backdrop_color #060a11;
@define-color secondary_sidebar_bg_color #080d16;
@define-color theme_bg_color #080d16;
@define-color theme_fg_color #f1f7ff;
@define-color theme_base_color #0b111c;
@define-color theme_text_color #f1f7ff;
@define-color theme_selected_bg_color #123e5c;
@define-color theme_selected_fg_color #f4f8ff;
@define-color borders rgba(255, 255, 255, 0.09);

button {
  border-radius: 10px;
}

entry, spinbutton, combobox > box > button {
  border-radius: 10px;
  background-color: #0e1624;
  border: 1px solid rgba(255, 255, 255, 0.11);
}

entry:focus {
  border-color: #38e8ff;
  box-shadow: 0 0 0 1px rgba(56, 232, 255, 0.35);
}

scrollbar slider {
  min-width: 6px;
  min-height: 6px;
  border-radius: 6px;
  background-color: rgba(140, 163, 184, 0.32);
}

scrollbar slider:hover {
  background-color: rgba(56, 232, 255, 0.65);
}
GTK_CSS_EOF
cp "$HOME/.config/gtk-3.0/gtk.css" "$HOME/.config/gtk-4.0/gtk.css"

if command -v gsettings >/dev/null 2>&1; then
  gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
  gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark' 2>/dev/null || true
  gsettings set org.gnome.desktop.interface icon-theme 'Jarvis-Spatial' 2>/dev/null || true
  gsettings set org.gnome.desktop.interface font-name 'Inter 10' 2>/dev/null || true
fi

# Sync Flatpak apps (Discover/Flathub) so they inherit our Spatial Luxury dark theme & icons
if command -v flatpak >/dev/null 2>&1; then
  flatpak override --user \
    --filesystem=xdg-config/gtk-3.0:ro \
    --filesystem=xdg-config/gtk-4.0:ro \
    --filesystem=xdg-config/Kvantum:ro \
    --filesystem=xdg-config/kdeglobals:ro \
    --filesystem=xdg-data/color-schemes:ro \
    --filesystem=xdg-data/icons:ro \
    --env=QT_QPA_PLATFORMTHEME=kde \
    --env=QT_STYLE_OVERRIDE=kvantum \
    --env=GTK_THEME=adw-gtk3-dark 2>/dev/null || true
fi

echo "[7/8] Updating session environment (QT_QPA_PLATFORMTHEME=kde + QT_STYLE_OVERRIDE=kvantum)..."
cat <<'ENVD_EOF' > "$HOME/.config/environment.d/99-jarvis-theme.conf"
QT_QPA_PLATFORM=wayland;xcb
QT_QPA_PLATFORMTHEME=kde
QT_STYLE_OVERRIDE=kvantum
GTK_THEME=adw-gtk3-dark
ENVD_EOF

cat <<'SESSION_EOF' | sudo tee /usr/local/bin/jarvis-os-session >/dev/null
#!/usr/bin/env bash
export XDG_CURRENT_DESKTOP=sway
export XDG_SESSION_TYPE=wayland
export MOZ_ENABLE_WAYLAND=1
export QT_QPA_PLATFORM="wayland;xcb"
export QT_QPA_PLATFORMTHEME=kde
export QT_STYLE_OVERRIDE=kvantum
export GTK_THEME=adw-gtk3-dark
export XDG_DATA_DIRS="$HOME/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

# Auto-detect VM vs real bare-metal GPU
VIRT_TYPE="$(systemd-detect-virt 2>/dev/null || echo none)"
if [[ "$VIRT_TYPE" != "none" && -n "$VIRT_TYPE" ]]; then
  export WLR_RENDERER=pixman
  export WLR_RENDERER_ALLOW_SOFTWARE=1
  export WLR_NO_HARDWARE_CURSORS=1
  export WLR_DRM_NO_ATOMIC=1
  export LIBGL_ALWAYS_SOFTWARE=1
fi

exec sway -d > /tmp/jarvis-sway.log 2>&1
SESSION_EOF
sudo chmod +x /usr/local/bin/jarvis-os-session

echo "[8/8] Polishing Sway titlebars & pushing live theme env into running session..."
if [[ -f "$HOME/.config/sway/config" ]]; then
  # Match Sway titlebar seamlessly to Dolphin/GTK headerbar (#070b13) with subtle 1px border
  sed -i 's|^font pango:.*|font pango:Inter Medium 9|' "$HOME/.config/sway/config"
  sed -i 's|^default_border .*|default_border normal 1|' "$HOME/.config/sway/config"
  sed -i 's|^default_floating_border .*|default_floating_border normal 1|' "$HOME/.config/sway/config"
  sed -i 's|^client\.focused .*|client.focused          #243b55   #070b13   #f1f7ff   #38e8ff   #243b55|' "$HOME/.config/sway/config"
  sed -i 's|^client\.focused_inactive .*|client.focused_inactive #142030   #060a11   #7e97ae   #142030   #142030|' "$HOME/.config/sway/config"
  sed -i 's|^client\.unfocused .*|client.unfocused        #101926   #050810   #52697d   #101926   #101926|' "$HOME/.config/sway/config"

  # Ensure Quickshell launches child apps with the new Qt/KDE/Kvantum/GTK env IMMEDIATELY (no reboot!)
  sed -i 's|quickshell -c jarvis|QT_QPA_PLATFORM="wayland;xcb" QT_QPA_PLATFORMTHEME=kde QT_STYLE_OVERRIDE=kvantum GTK_THEME=adw-gtk3-dark quickshell -c jarvis|g' "$HOME/.config/sway/config"
  # Avoid duplicate env prefix if re-run
  sed -i 's|\(QT_QPA_PLATFORM="wayland;xcb" QT_QPA_PLATFORMTHEME=kde QT_STYLE_OVERRIDE=kvantum GTK_THEME=adw-gtk3-dark \)\+|QT_QPA_PLATFORM="wayland;xcb" QT_QPA_PLATFORMTHEME=kde QT_STYLE_OVERRIDE=kvantum GTK_THEME=adw-gtk3-dark |g' "$HOME/.config/sway/config"
fi

# Push live environment to systemd/dbus & restart single-instance KDE apps cleanly
export QT_QPA_PLATFORM="wayland;xcb"
export QT_QPA_PLATFORMTHEME=kde
export QT_STYLE_OVERRIDE=kvantum
export GTK_THEME=adw-gtk3-dark
systemctl --user import-environment QT_QPA_PLATFORM QT_QPA_PLATFORMTHEME QT_STYLE_OVERRIDE GTK_THEME 2>/dev/null || true
dbus-update-activation-environment --systemd QT_QPA_PLATFORM QT_QPA_PLATFORMTHEME QT_STYLE_OVERRIDE GTK_THEME 2>/dev/null || true

# Close running Dolphin/Kate/Gwenview/Pavucontrol so reopening loads the new Kvantum + JarvisSpatial theme
pkill -x dolphin 2>/dev/null || true
pkill -x kate 2>/dev/null || true
pkill -x gwenview 2>/dev/null || true
pkill -x pavucontrol 2>/dev/null || true

if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -x quickshell 2>/dev/null || true
  sleep 0.2
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v7.2 // SPATIAL LUXURY SYSTEM APPS COMPLETE!"
echo "  * Reopen Files (Dolphin), Notes (Kate), Photos (Gwenview),"
echo "    Store (Discover), or Sound (Pavucontrol) right now!"
echo "  * Every app now uses deep obsidian glass (#070b13/#0b111c),"
echo "    Inter UI typography, Kvantum rounded widgets & custom"
echo "    obsidian-cyan folder/file icons (no reboot required!)."
echo "=============================================================="
