# Font settings (optional feature)

A settings screen in the finished app where people change its typography: **global** (the whole app) and **individual** (one kind of text, such as page titles or table text). It is built only when the user says yes. The design brief (`ui-quality.md` §1) still picks the starting fonts; this feature lets people change them later.

## 1. Questions (the orchestrator, once per new project)

Ask for every new app with a UI, in the design round, even when the design interview is skipped. Skip only when the user already answered, `client=none`, or the project already exists (then add it only on request). If the user said to just build it without questions, record `none` and mention in the final report that it can be added.

1. **Do you want font settings in the app?** Global and individual (whole app, plus overrides per kind of text) · Global only · Individual only · No.
2. **Who can change them?** (only after a yes) Each user, for themselves · Admins, for everyone · Both (admins set the app default, users can override it). With no accounts in the app, skip this and use `device`.
3. **Which settings?** (multi-select) Font family · Font size · Font color · Weight and spacing (weight, line height, letter spacing). "Other" adds more, e.g. italic or text alignment.

Record the answer as one line in `plan.md`; the delegate scripts read it:

```
Font settings: scope=global+individual edit=user controls=family,size,color,weight,spacing
Font settings: none
```

`scope`: `global`, `individual` or `global+individual`. `edit`: `user`, `admin`, `both` or `device` (stored on the device only). Name this file in the brief of every task that builds the feature.

## 2. Plan

- The **design-system task** (first UI task) builds the text roles and variables of §3, so every later screen responds to the settings without rework.
- A **font settings task** after the sample screen is approved: migration, API, settings screen, tests. Risk `high` (migration and user-owned data); `low` when `edit=device`.

## 3. Model

**Text roles** (the "individual" targets): `pageTitle`, `sectionTitle`, `body`, `label`, `button`, `input`, `table`, `nav`, `caption`. Add a role only for text the app really has. Shared components use roles, so people pick "Table text", never a CSS selector.

**Values.** Every field is optional; a missing field inherits.

| Control | Allowed values |
|---|---|
| family | an id from the app's list of 4 to 8 bundled fonts plus "System"; never a free-text name or URL |
| size | global: 14 to 20 px base, and roles scale with it; role: 12 to 40 px (`input` 16 px minimum on phones) |
| color | `#rrggbb`, stored separately for light and dark when the app has both themes |
| weight | 400, 500, 600 or 700, limited to weights the family ships |
| spacing | line height 1.2 to 2; letter spacing -0.02 to 0.1 em |

**Precedence**, resolved per field: user role → user global → app role → app global → built-in token. Drop the levels the chosen `scope` and `edit` do not have.

**Applying it (web).** Settings set CSS variables on `<html>`; components never read the settings.
- Each role is one utility in `index.css` that reads its variables and falls back to the theme token. Generate the full set for the chosen controls:
  ```css
  @utility type-table {
    font-family: var(--type-table-family, var(--font-sans));
    font-size: var(--type-table-size, calc(0.875rem * var(--type-scale, 1)));
    color: var(--type-table-color, var(--color-fg));
  }
  ```
- Global family sets `--font-sans`; global size sets `--type-scale` (size / 16). Do not change the root font size: Tailwind spacing is in `rem` and the layout would scale too. Write sizes in `rem` so browser zoom and text-size preferences keep working.
- Global color changes the normal text color only. Muted, status, link and on-accent text keep their tokens unless a role overrides them.
- Set variables with `document.documentElement.style.setProperty`, which works under the strict CSP. For Next.js, render them in a nonced `<style>`.
- Bundle fonts with the app (`font-src 'self'`, no font CDN), use `font-display: swap`, and load only the families in use.
- Cache the last resolved settings on the device and apply them before first render, so text does not jump. Clear that cache on sign-out. The sign-in screen uses the built-in fonts.

**Native clients.** Put the same roles in the theme (Flutter `TextTheme`, Compose `Typography`, SwiftUI font styles, React Native theme constants). Sizes multiply with the system text size; they never replace it.

## 4. Storage and API

- `app_font_settings`: one row (`edit=admin|both`). `user_font_settings`: `user_id` primary key (`edit=user|both`). Store validated JSON plus `updated_at`. Follow the chosen database's profile.
- `GET/PUT/DELETE /api/me/font-settings`: the owner comes from the session, never the request; DELETE resets to the defaults. GET also returns the app default.
- `PUT/DELETE /api/admin/font-settings`: `requireRole('admin')` and an audit log entry.
- Validate on the server with a strict schema: unknown roles or keys, families outside the list and out-of-range numbers return 400. Values reach CSS, so no free-form strings are accepted.
- `backend=none`: Supabase with RLS, or on-device storage. `edit=device`: local storage only, validated when read.

## 5. Settings screen

- **Global** first, then **Individual** as a list of roles; picking a role opens its controls. Each field shows "Inherited" or its own value, with a reset per field and a "Reset all fonts" action that asks for confirmation.
- A live preview uses the app's real components (a heading, a paragraph, a form field, a few table rows). Nothing else changes until "Save fonts". Leaving with unsaved changes asks first.
- Family options are shown in their own font. Size has a number field as well as a slider. Color offers theme swatches plus a custom value.
- Check contrast live against the surfaces the role appears on, in each theme. Below 4.5:1 (3:1 for large text), say so next to the field, suggest the nearest passing color and block saving. The server applies the same check.
- With `edit=both`, users see which values come from the app default.
- The screen is a normal UI task: phone first, theme tokens, `ui-gate.sh`.

## 6. Acceptance criteria to copy into the brief

- [ ] A global change shows on every screen; an individual override wins over it; reset returns to the inherited value
- [ ] Settings survive reload and a new sign-in, and one user's settings never appear for another (cross-user test)
- [ ] Non-admins cannot change the app default (`edit=admin|both`)
- [ ] Unknown family, role or key, out-of-range size and low-contrast color are rejected by the server
- [ ] No horizontal scroll or cut text at 360 px with the largest global size and the widest family
- [ ] `ui-gate.sh` passes on the settings screen and on the key screen, with default and with largest settings
