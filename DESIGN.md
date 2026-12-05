---
version: alpha
name: Ghost Glyph
description: "An airy, onboarding-first iOS style: a cool mist-white canvas with a faint blue radial bloom, centred headlines that alternate between a bold bookish serif and a tight grotesque, and a grid of saturated diagonal-gradient tiles. Each tile carries an oversized translucent glyph bleeding off its top-right corner, a heavy uppercase label pinned bottom-left, and a glow in its own hue. One blue glowing capsule is the only action."
colors:
  primary: "#0E1420"
  accent: "#3F86F0"
  light:
    canvas: "#F6F8FB"
    mist: "#E4ECFA"
    surface: "#FFFFFF"
    well: "#EDF1F6"
    hairline: "#DFE5EE"
    ink: "#0E1420"
    slate: "#6B7A90"
    fog: "#A3AFC0"
    signal: "#3F86F0"
    signal-deep: "#2A63D6"
    signal-soft: "#8DB8F7"
    tile-warm: "#FFB629"
    tile-warm-deep: "#B5351A"
    tile-deep: "#3A4658"
    tile-deep-deep: "#070B12"
    tile-lush: "#8CCB3A"
    tile-lush-deep: "#1F3A1C"
    tile-glassy: "#5BA2FF"
    tile-glassy-deep: "#12275E"
    tile-neon: "#E252F4"
    tile-neon-deep: "#4A1E9E"
    tile-airy: "#32D6EA"
    tile-airy-deep: "#0D4A5C"
  dark:
    canvas: "#0B0F17"
    mist: "#16223A"
    surface: "#151B26"
    well: "#1C2431"
    hairline: "#273142"
    ink: "#F2F5FA"
    slate: "#93A0B4"
    fog: "#5F6B7E"
    signal: "#5C9DF7"
    signal-deep: "#3F86F0"
    signal-soft: "#2C4F8C"
typography:
  display-serif: { fontFamily: New York, fontSize: 40px, fontWeight: 700, lineHeight: 1.1, letterSpacing: -0.8px }
  figure: { fontFamily: New York, fontSize: 54px, fontWeight: 700, lineHeight: 1.0, letterSpacing: -1.4px }
  title: { fontFamily: SF Pro, fontSize: 31px, fontWeight: 700, lineHeight: 1.1, letterSpacing: -0.6px }
  lede-serif: { fontFamily: New York, fontSize: 17px, fontWeight: 400, lineHeight: 1.4 }
  tile-label: { fontFamily: SF Pro, fontSize: 14px, fontWeight: 800, lineHeight: 1.0, letterSpacing: 1.3px }
  eyebrow: { fontFamily: SF Mono, fontSize: 11px, fontWeight: 600, lineHeight: 1.0, letterSpacing: 2.2px }
  button: { fontFamily: SF Pro, fontSize: 17px, fontWeight: 600, lineHeight: 1.0 }
  meta: { fontFamily: SF Pro, fontSize: 13px, fontWeight: 500, lineHeight: 1.3 }
  tab: { fontFamily: SF Pro, fontSize: 10.5px, fontWeight: 600, lineHeight: 1.0 }
rounded:
  tile: 20px
  tile-hero: 28px
  sleeve: 20px
  card: 24px
  icon-chip: 11px
  button: 9999px
  circle-button: 9999px
spacing:
  margin: 20px
  grid-gap: 10px
  card-padding: 18px
  card-gap: 12px
  section-gap: 26px
  button-height: 58px
  circle-button: 42px
  tab-height: 64px
---

# Design System: Ghost Glyph (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Reference device: iPhone 17 Pro, 402pt wide. Sample product: **Patchwell**, a fictional synth-patch matcher.

## 1. Visual Theme & Atmosphere

Ghost Glyph is a quiet room with a few lit windows. The canvas is a cool mist-white (`#F6F8FB`) with a barely-there blue radial bloom (`#E4ECFA` → clear, ~330pt radius) sitting just above centre, so the page feels backlit rather than flat.

The signature move is **the ghost tile**: a rounded rectangle filled with a saturated diagonal gradient (bright hue top-left, near-black shade of the same hue bottom-right). An **oversized SF Symbol at 22% white** sits in the top-right corner, rotated −10° and cropped by the tile edge, like a watermark. A **heavy uppercase label** with wide tracking is pinned bottom-left over a soft black fade. The tile throws a **glow in its own colour**, not a grey shadow. Six hues live side by side; the canvas stays neutral so they can.

Voice alternates by moment. Emotional moments (the cover line, big figures, the hero track name) use a **bold serif**. Functional moments (step titles, rows, buttons) use a **tight bold grotesque**. Tiny **monospaced eyebrows** in signal blue announce each section.

**Key Characteristics:**
- Mist canvas `#F6F8FB` + one blue radial bloom; no flat white pages
- Ghost tiles: diagonal gradient, 22%-white glyph cropped top-right, uppercase 800-weight label bottom-left
- Coloured glow under every tile: tile hue at 32%, radius 14, y 8
- One blue gradient capsule CTA with a blue glow, 58pt tall
- 42pt circular well buttons, white hairline data cards, dark locally drawn record sleeves

## 2. Color Palette & Roles

### Neutrals
- **Canvas** `#F6F8FB` — the only page background. **Mist** `#E4ECFA` — the radial bloom only.
- **Surface** `#FFFFFF` — data cards, tab capsule, knob caps.
- **Well** `#EDF1F6` — circular buttons, knob tracks, empty bars.
- **Hairline** `#DFE5EE` at 0.5pt — card borders, row dividers.
- **Ink** `#0E1420` — headlines, values. **Slate** `#6B7A90` — ledes, row details. **Fog** `#A3AFC0` — metadata, inactive tabs.

### Signal blue
- **Signal** `#3F86F0` / **Deep** `#2A63D6` / **Soft** `#8DB8F7`: eyebrows, CTA gradient (`#5C9DF7` → `#2A63D6`, top to bottom), the peak bar, knob value arcs, selected tab. Tint fills use Signal at 12%.

### Tile hues (content colour only)
| Mood | Top-left | Bottom-right | Glyph |
|---|---|---|---|
| Warm | `#FFB629` | `#B5351A` | sun.max.fill |
| Deep | `#3A4658` | `#070B12` | moon.stars.fill |
| Lush | `#8CCB3A` | `#1F3A1C` | leaf.fill |
| Glassy | `#5BA2FF` | `#12275E` | drop.fill |
| Neon | `#E252F4` | `#4A1E9E` | sparkles |
| Airy | `#32D6EA` | `#0D4A5C` | wind |

Tile hues never colour text on the canvas or buttons. They may reappear as 34pt icon chips, legend dots and segments of a mix bar. White labels always sit on the darkened lower half of a tile.

## 3. Typography & Hierarchy

| Role | Font | Size | Weight | Tracking | Use |
|---|---|---|---|---|---|
| Display Serif | New York | 40pt | 700 | −0.8 | Cover line, one sentence with a full stop |
| Figure | New York | 54pt | 700 | −1.4 | Hero stat; unit in serif 24 slate |
| Hero Name | New York | 32pt | 700 | −0.6 | Track name on the detail tile |
| Title | SF Pro | 31pt | 700 | −0.6 | Step and tab titles |
| Lede | New York 17 / SF Pro 16 | 400 | 0 | Slate line under a headline |
| Tile Label | SF Pro | 14–19pt | 800 | +1.3–1.6 | Uppercase, white, bottom-left |
| Eyebrow | SF Mono | 11pt | 600 | +2.2 | Uppercase, signal blue or slate |
| Button | SF Pro | 17pt | 600 | 0 | CTA label |
| Row / Meta / Tab | SF Pro | 15 / 13 / 10.5pt | 600 | 0 | Chain rows, counters, tabs |

Principles: headline stacks on onboarding screens are centred; data screens are left-aligned. Serif lede only follows a serif headline. Digits in rows use `.monospacedDigit()`.

## 4. Component & Surface Craft

- **Ghost tile**: 20pt continuous radius (28pt for hero). Layers bottom to top: gradient → glyph (size ≈ 55% of tile width, offset 20% right / 16% up, clipped) → black 0→28% fade from centre down → label with 12–18pt padding. 1pt white 14% inner stroke.
- **Selected tile**: 3pt white 95% stroke, glow raised to 55% / radius 20, and a 22pt white check disc top-left whose tick uses the tile's deep shade.
- **Glow capsule (CTA)**: 58pt tall, blue vertical gradient, 1pt white-45% top highlight stroke fading by mid-height, shadow Signal 42% / r18 / y10. One per screen, always at the bottom.
- **Data card**: white, 24pt radius, hairline, shadow `#1F3A6E` 7% / r18 / y8, 18pt padding.
- **Sleeve**: 150pt square, 20pt radius, near-black Canvas artwork, bottom black fade, title 14 bold + artist 12 at 70% white.
- **Knob**: 60pt; 270° arc track in Well (5pt, round caps), value arc Soft→Deep, white cap with hairline and soft shadow, 3×9pt Ink pointer.
- **Tab capsule**: floating white capsule, 6pt inner padding, 52pt items; selected item sits in a Signal-12% capsule with Deep glyph and label.

## 5. Layout, Spacing & Rhythm

- Screen margin 20pt (24pt for cover copy and CTA). Grid gap 10pt; card gap 12pt; section gap 26pt.
- Mood grid: 3 columns × 2 rows, tiles 132pt tall. Hero tile: full width, 226pt tall.
- Cover: three tiles fanned at −13° / 0° / +13°, centre tile 164×212 in front. Only the centre tile carries a label; the two side tiles are colour and glyph only, since the centre tile overlaps their label corner.

## 6. Data, Media & Interactive States

- **Bars**: 22pt capsules. Normal days Soft at 75→40%; the peak day gets the CTA gradient plus a blue glow; days not yet reached are Well. Day letters in mono 10pt, peak day in Ink.
- **Mix bar**: 14pt capsule segments, each filled with its tile gradient, 4pt gaps; legend below as dot + name + bold percentage.
- **Stat tiles**: 108pt ghost tiles with a serif figure and an uppercase label.
- **Media**: all artwork is drawn with Canvas and gradients; no bitmap or remote images.

## 7. Do's & Don'ts

**Do**
- Let the tiles be the only saturated objects on a screen; keep chrome neutral and blue.
- Crop the glyph by the tile's corner — it should never fit fully inside.
- Keep one CTA per screen and say exactly what it does ("Continue with Neon").

**Don't**
- Don't put tile gradients behind body text or use them as page backgrounds.
- Don't use grey drop shadows under tiles, or any shadow on circle buttons.
- Don't use system `List`, large nav bars, or flat pure-white pages without the bloom.
