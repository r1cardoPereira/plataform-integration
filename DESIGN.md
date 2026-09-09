---
name: Dark Obsidian Platform Integration
colors:
  primary: "#2563eb"
  primary-hover: "#1d4ed8"
  secondary: "#10b981"
  neutral-bg: "#030712"
  surface: "#111827"
  surface-hover: "#1f2937"
  border: "#1f2937"
  text-main: "#f9fafb"
  text-muted: "#9ca3af"
typography:
  h1: { fontFamily: Inter, fontSize: 24px, fontWeight: 700, lineHeight: 1.2 }
  h2: { fontFamily: Inter, fontSize: 18px, fontWeight: 600, lineHeight: 1.3 }
  body-md: { fontFamily: Inter, fontSize: 14px, fontWeight: 400, lineHeight: 1.5 }
  label-sm: { fontFamily: Inter, fontSize: 12px, fontWeight: 500, lineHeight: 1.4 }
rounded:
  sm: 4px
  md: 8px
  lg: 12px
spacing:
  xs: 4px
  sm: 8px
  md: 16px
  lg: 24px
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.text-main}"
    rounded: "{rounded.md}"
    padding: "10px 18px"
  card:
    backgroundColor: "{colors.surface}"
    border: "1px solid {colors.border}"
    rounded: "{rounded.lg}"
    padding: "20px"
---

# Dark Obsidian Platform Integration Design System

## Overview
A high-performance, dark-mode first enterprise integration platform dashboard.
Presents dense integration configurations, real-time payload transformations, and mapping rules with maximum clarity and contrast.

## Colors
- **Primary Blue (#2563eb):** Core interactive elements, active tabs, CTA buttons.
- **Secondary Emerald (#10b981):** Success indicators, connection active states, primary save actions.
- **Dark Obsidian Background (#030712):** Slate/Gray deep dark container contrast.
- **Surface (#111827):** Elevated cards, dropdowns, and form containers.

## Do's and Don'ts
- Do use monospaced fonts for JSON keys, paths, and field mappings.
- Do provide visual indicators for auto-mapped vs manually mapped fields.
- Don't clutter mapping tables with redundant text inputs when dropdown selectors can present extracted JSON keys.
