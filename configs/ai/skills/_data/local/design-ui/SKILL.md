---
name: design-ui
description: Design, build, and review user interfaces in any frontend stack (plain CSS, Tailwind, UnoCSS, Vue, Svelte, Solid, React, Dioxus). Covers tokens, layout, color, type, surfaces, forms, modality, icons, states, microcopy, and motion, including hover, press, enter, and exit animations. Use when creating or restyling UI, adding interaction or animation, or polishing and reviewing existing UI.
---

# Design UI

Build in the project's own stack. Never add a second styling system, component kit, or animation library to apply these rules: everything here works in plain CSS plus a few lines of JS, and maps directly onto Tailwind, UnoCSS, or a framework's own transitions.

Which element or API builds a control and its browser fallbacks (`<dialog>`, `popover`, anchor positioning, `@starting-style`, view transitions, `interpolate-size`) belong to the `modern-web-guidance` skill; this skill decides how it looks and moves, and these tokens and timings apply to whatever primitive that skill picks.

## Start from what exists

- Editing an existing interface: match its visual language, tokens, components, and interaction conventions. These rules govern new decisions; they are not a license to restyle what is there or alter an existing identity just to look less AI-generated.
- Porting a design (an upstream library, a mockup, another app): copy its decisions as they are, including values that differ from this skill. Deviate only where the target can't execute them, and say where.
- A new interface with no direction: choose layout, density, type, and palette for the subject, audience, and task, and settle color, type, radius, spacing, and motion as tokens before building screens. Take the palette from the product and its brand; don't default to dark greys, indigo/purple gradients, or unprompted "editorial AI" presets (warm oatmeal `#FBF9F5` backgrounds, serif-plus-monospace pairings, terracotta/sage accents).

## Tokens first

Define color, spacing, radius, type, and motion once, in whatever the project already uses (CSS custom properties, Tailwind `@theme`, UnoCSS theme, SCSS variables), then use only tokens. No raw hex, one-off pixel values, or ad-hoc durations in components; a value you need becomes a token or a step on an existing scale. Motion tokens are in [references/motion.md](references/motion.md#tokens).

## Rubric

- Color: neutrals, one primary, at most one accent; 3–5 colors in total. The accent marks primary actions and focus, not decoration.
- Contrast: body text meets WCAG AA. Whenever you set a background, set the text color too, and check light and dark themes.
- Type: at most two families and three text sizes per view, fine print aside. Body line-height 1.4–1.6, headings tighter; reading text stays within 60–75ch.
- Spacing: one 4/8-based scale.
- Size: controls are 36px tall, 28px when compact, shared by buttons, inputs, selects, tabs, and rows. Hit areas stay at least 40px, 44px on touch ([details](references/details.md#hit-areas)).
- Layout: start with the actual task and content—use lists, tables, forms, or direct manipulation when they fit, and keep oversized headings or padding from pushing working controls out of view. Design the 390px width first; no horizontal overflow; avoid fixed-height scroll containers inside a scrolling page apart from canvases, code panes, and large tables; overlays respect `env(safe-area-inset-*)`.
- Surfaces: group related content with alignment, spacing, headings, and hairlines first. Add cards, borders, or panels only when they express a real boundary or independent interactive surface; never wrap every section in a rounded card or nest cards inside cards for structure.
- Controls and actions: one primary action per view, clearly distinguished from secondary and destructive actions. Keep common controls and task-local view options (sort, filter, density) in context, tuck rare parameters behind one level of disclosure, and save global settings for infrequent preferences. Disable temporarily inapplicable controls so toolbars stay put; hide only actions the user is never permitted to run. Label checkboxes and switches as states rather than ambiguous toggle commands, swap explicit opposite verbs on single action-toggle buttons ("Show preview" / "Hide preview"), and show an `indeterminate` mixed state when a multi-selection disagrees. Pair unfamiliar icons with text and keep `:focus-visible` visible; never rely on hover or color alone to convey meaning or expose an action.
- Forms and input: keep persistent labels (never placeholders alone), prefill sensible defaults to verify rather than type from scratch, and prefer pickers or segmented controls over free text for small fixed sets. Set matching `type`, `inputmode`, and `autocomplete` attributes, and disable `autocapitalize` and `autocorrect` on code, paths, and identifiers. Normalize forgiving format differences automatically instead of rejecting them; never show validation errors per keystroke while a value is still incomplete—validate on `blur` or submit, clear an active error as soon as input becomes valid, and don't block tab or pane switching with validation.
- Modality: stay modeless by default—keep tasks that inspect, search, filter, or adjust the current view inline, in a panel, or in a popover rather than covering needed context with a modal. Run reversible actions immediately with Undo and reserve confirmation dialogs for irreversible, high-cost actions. Every modal flow dismisses via `Cancel` and `Escape`, rolling back any previewed or partial changes; when the confirmed action loses data, separate the destructive button from safe ones and never bind `Enter` to it (focus `Cancel` or require an explicit click).
- States: loading, empty, populated, error, disabled, hover, pressed, focus-visible, and selected are designed, not left to defaults, and state changes never shift nearby layout (reserve space for spinners, icon swaps, and heavier selected labels; skeletons match the content they stand in for). Keep errors actionable, next to their cause, and non-destructive to user input; keep error text, IDs, addresses, and version strings user-selectable for copying; empty states explain the next useful step without marketing copy or dummy items.
- Behavior: visible controls perform the real action and show its actual result. Never substitute a toast for requested behavior, report success before the operation succeeds, or present invented metrics, testimonials, or integrations as real; label demo data explicitly in prototypes.

## Microcopy and help

- Let the layout explain itself: remove subtitles that repeat headings, captions that narrate obvious controls, and generic introductions above working interfaces.
- Add help only where users need it to decide or act: improve the control, label, or grouping first, and keep necessary guidance close to the action. Keep essential labels, units, constraints, consequences, and recovery instructions visible; never hide them in tooltips or strip them for visual minimalism.
- Use the user's domain vocabulary and specific action labels ("Save changes", "Download PDF") consistently across a flow. Label confirmation buttons with the exact outcome ("Delete project" / "Cancel", "Save" / "Don't save" / "Cancel"), never "Yes" / "No" or a bare "OK", and append a single ellipsis character (`…`, never `...`) only when an action requires further input or confirmation before running ("Export…"). Never leak implementation or prompt context into UI copy ("Processed locally in your browser", "Built with React hooks") or pad screens with startup hype ("Elevate", "Supercharge", "It's not just X — it's Y"); follow the `speak-plainly` skill.

## Avoid the generic look

- Don't turn tools into landing pages with oversized heroes, three-column feature grids, summary KPI tiles, or repeated calls to action.
- No gradient blobs, ambient glowing orbs, heavy glassmorphism wallpaper, or giant hero gradients standing in for content; gradients, blurs, glows, and shadows need a purpose in the design.
- No decorative monospace "eyebrows" or tactical furniture above headings (`01 // OVERVIEW`, `// SYSTEM STATUS: OPTIMAL`), excessive uppercase tracking, or randomly emphasized headline words. Reserve monospace for code, IDs, and terminal or tabular data, and numbered markers for genuinely ordered items.
- No pulsing dots or fake telemetry on static states, and no "Active" or "Verified" badges on default rest states; status pills and dots mark dynamic, critical, or non-default states only.
- No emoji as icons or prefixes on headings and bullets; use the project's icon set only where an icon aids scanning.
- No placeholder boxes or lorem ipsum in shipped UI.
- Charts that carry data come from a chart library, never hand-drawn SVG.

## Motion

Motion explains a state change; it is never decoration, never hijacks scrolling, and never animates every section or card into view so access to content is delayed. Three speeds, 80, 160, and 240ms, slower for bigger things, with exits one tier quicker (60, 120, 160ms); never a fourth speed.

Read [references/motion.md](references/motion.md) before adding or changing animations, and [references/fluid-hover.md](references/fluid-hover.md) for lists, menus, tabs, and grids with hover.

## Details

Typography, truncation, radii, shadows, state fills, icons, and hit areas are in [references/details.md](references/details.md). Read it before polishing or reviewing.

## Verify

Render the result and exercise its main interactions at 1280px and 390px wide, in light and dark if both exist, with realistic content (including long labels and dense data), zoom, and keyboard navigation; reading the code or checking a static screenshot is not verification. Fix clipping, overflow, hidden actions, and overlays that obscure content, and check motion as described in [references/motion.md](references/motion.md#checking-motion).

## Reviewing

Report each finding as its location (`file:line`), what a person using the product sees, and one fix, separating defects from optional refinements. Drop anything you can't point to in the code or the rendered page. "Nothing to change" is a valid result.

Adapted from Fluid Functionalism (MIT, Micka), make-interfaces-feel-better (MIT, Jakub Krehel), [so1ve's design-ui](https://github.com/so1ve/nix-config/tree/main/dotfiles/agents/skills/design-ui), [birep's LLM UI Smells](https://gist.github.com/birep/bb865b2799d3f86d55fde62d7911afbb), and [Apple Human Interface Guidelines](https://github.com/gingerbeardman/apple-human-interface-guidelines).
