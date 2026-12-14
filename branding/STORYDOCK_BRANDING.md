# StoryDock — Brand guidelines

**Tagline:** Connect. Sync. Listen.

**Positioning:** An unofficial, open-source alternative to the official FABA desktop application.

## Icon
Use `storydock-icon.svg` as the master vector asset. Preserve its square aspect ratio, transparent outer margin, indigo rounded square, white open book and mint docking line. Use the same icon in light and dark mode. Export platform-specific assets from this master as required.

## Palette

| Token | Name | Hex | Usage |
|---|---|---|---|
| primary | Story Indigo | #5146C9 | Primary actions, active navigation, brand |
| accent | Soft Mint | #A8F0D0 | Decorative accents and success backgrounds |
| text | Midnight | #22243A | Main light-mode text, dark-mode background |
| background | Cloud | #F4F5F9 | Light-mode background |
| muted | Slate | #65677D | Secondary light-mode text |
| surface | Pure White | #FFFFFF | Light-mode cards and text on indigo |

## CSS tokens

```css
:root {
  --brand-primary: #5146C9;
  --brand-accent: #A8F0D0;
  --color-bg: #F4F5F9;
  --color-surface: #FFFFFF;
  --color-text: #22243A;
  --color-muted: #65677D;
  --color-action: #5146C9;
  --color-on-action: #FFFFFF;
}
[data-theme="dark"] {
  --color-bg: #22243A;
  --color-surface: #30324A;
  --color-text: #F4F5F9;
  --color-muted: #B8B9CC;
  --color-action: #A8A0FF;
  --color-on-action: #22243A;
}
```

Use dark text on mint backgrounds. Never use mint as small text on white. Verify WCAG AA contrast, focus indicators and status labels in the actual UI. Do not rely on color alone for status.

## Typography and layout
Use Inter or the native system sans-serif font. Prefer clean cards, generous spacing, 12px card radii and 8px control radii. Keep the interface practical and adult-oriented rather than imitating a children's toy brand.
