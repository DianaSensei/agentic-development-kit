# Elevation & Surface: chip vs. badge

Source: a design spec comparing two small pill components that look alike and mean opposite things.

| | **Chip** (raised) | **Badge** (flat) |
|---|---|---|
| Job | Something you can press: filter, tag toggle, status picker | Something you read: a status label |
| Metaphor | A physical object sitting on the surface | Ink printed on the surface |
| Depth | Layered drop shadows + top highlight | None. Inset hairline only |
| Fill | Neutral `#F9F9F9` at 90% alpha | A light tint of the status color |
| Text / icon | Neutral, high contrast | The status color, darkened to pass contrast |

## The philosophy

1. **Elevation is an affordance, not decoration.** Depth says "this responds to you". A shadow on something
   that does nothing is a false promise; no shadow on something pressable hides the control. Raised means
   interactive, flat means informational, and you should never need a tooltip to learn which is which.
2. **One light source, from above.** Every layer agrees: shadows fall down, the highlight sits on the top
   edge. Mixed directions read as noise even when nobody can say why.
3. **Several faint shadows beat one heavy one.** Real objects cast a tight contact shadow where they touch
   and a soft ambient one further out. Stacking low-alpha layers (5%, 2%, 20%) looks like physics; a single
   `0 4px 10px rgba(0,0,0,.4)` looks like a sticker with a drop shadow.
4. **A negative spread keeps the lift under the object.** `0 4 10 -4` shrinks the shadow by the same amount
   as its blur, so it shows below the chip and does not halo out of the sides.
5. **Edges are defined by shadow, not by a border.** A `box-shadow` ring takes no layout space, so the
   component never changes size or shifts its neighbours when a state toggles. This is why the badge uses
   `inset 0 0 0 1px` instead of `border`.
6. **Translucent fill is a material.** 90% alpha lets a little of the backdrop through, so the chip belongs
   to the surface it sits on instead of looking pasted over it. A solid fill reads as a flat sticker.
7. **Color carries a category, shape carries the meaning.** In the status set the icon changes shape (empty
   circle, quarter, half, three-quarter, check), so Todo to Done is legible without color. The tint on a
   badge is reinforcement; it must never be the only signal (see the a11y rules in `SKILL.md`).
8. **Restraint.** Two component types, two depth states. Do not invent a third (a "slightly raised badge").

## Layers, and what each one is for

### Chip (raised, interactive)

| Layer | Value | Role |
|---|---|---|
| Drop | `0 1px 1.1px` black 5% | Contact shadow: grounds the edge on the surface |
| Drop | `0 0 0 1px` black 2% | Hairline edge: separates it from a similar-color background |
| Drop | `0 4px 10px -4px` black 20% | Soft lift: the sense of height |
| Inner | `inset 0 1px 4px` white 25% | Top highlight: light catching the upper edge |
| Fill | `#F9F9F9` at 90% | Translucent material |

### Badge (flat, informational)

| Layer | Value | Role |
|---|---|---|
| Inner | `inset 0 0 0 1px` black 8% | Border that adds no size |
| Fill | Status color, light tint | Category at a glance |
| Drop | none | It is not meant to be pressed |

## Reference CSS

Put the recipe in tokens so it is defined once and the dark theme can swap it.

```css
:root {
  --chip-fill: rgb(249 249 249 / 0.9);
  --chip-shadow:
    0 1px 1.1px rgb(0 0 0 / 0.05),     /* contact shadow */
    0 0 0 1px  rgb(0 0 0 / 0.02),      /* hairline edge  */
    0 4px 10px -4px rgb(0 0 0 / 0.20), /* soft lift      */
    inset 0 1px 4px rgb(255 255 255 / 0.25); /* top highlight */
  --chip-shadow-pressed:
    0 0 0 1px rgb(0 0 0 / 0.04),
    inset 0 1px 2px rgb(0 0 0 / 0.10);
  --badge-ring: inset 0 0 0 1px rgb(0 0 0 / 0.08);
}

.chip {
  background: var(--chip-fill);
  box-shadow: var(--chip-shadow);
  outline: 1px solid transparent;          /* survives forced-colors */
  transition: box-shadow 120ms, transform 120ms;
}
.chip:hover:not(:disabled)  { transform: translateY(-0.5px); }
.chip:active:not(:disabled) { box-shadow: var(--chip-shadow-pressed); transform: none; }
.chip:focus-visible         { outline: 2px solid var(--focus-ring); outline-offset: 2px; }

.badge {                                   /* no hover, no active, no cursor:pointer */
  background: color-mix(in srgb, var(--status) 14%, white);
  color: color-mix(in srgb, var(--status) 80%, black);
  box-shadow: var(--badge-ring);
  outline: 1px solid transparent;
}
```

If the project already has elevation tokens, map this recipe onto them instead of adding a parallel set.

## States and behavior

- **Pressed:** a raised thing goes back toward the surface. Drop the lift and highlight, add a faint inset
  shadow. Do not just darken the fill.
- **Hover:** at most a sub-pixel lift or a slightly stronger soft-lift layer. Keep it quiet.
- **Disabled chip:** remove the lift and highlight, lower the contrast of the content. A disabled chip
  that still looks raised invites clicks.
- **Focus:** a real outline, never the shadow stack. Shadows are too faint to be a focus indicator.
- **A badge that becomes interactive** (click to change status) is a different component. Render it as a
  chip, keep the status icon and color inside it, and do not stack a raised shadow on a tinted fill.
- **Motion:** animate `box-shadow` and `transform` only, 100-150ms, and honor `prefers-reduced-motion`.

## Constraints that win over the look

- **Contrast.** The tint text must reach 4.5:1 against its own tint, not against white. Pale oranges and
  yellows on cream fail first, so darken the text color, not the fill. Check each status, not one.
- **Forced colors / Windows High Contrast.** `box-shadow` is dropped in this mode, which erases the edge
  and the whole chip/badge distinction on Windows. The transparent `outline` above turns into a visible
  border there. Check it on the Tauri WebView2 build.
- **Dark theme.** Black shadows vanish on dark surfaces. Express elevation by lightening the fill as it
  rises (`#2A2A2A` to `#333`), keep the top highlight at a low alpha, and make the badge tint a low-alpha
  status color over the surface with a lightened text color. Never reuse the light values.
- **Size.** Because the ring is a shadow, the pill size comes from padding alone. Keep the click target of
  a chip at least 44px tall including its hit area, even if the visual pill is smaller.
- **Cost.** Four shadow layers on hundreds of rows is paint-heavy. Use the chip recipe on a few controls,
  and fall back to the badge-style single ring in long lists or tables.

## Review checklist

- Does depth match behavior (raised if and only if pressable)?
- All shadows fall downward, and the highlight is on the top edge?
- Is the edge a shadow ring rather than a `border`, so no layout shift between states?
- Does every status read without color (icon shape or text)?
- Text contrast checked per status, in light and dark?
- Visible edge in forced-colors mode, and a real focus outline?
