# UI quality (no generic AI look)

Generated UIs look "AI-made" for one reason: each task improvises its own colours, spacing, copy and layout, and falls back to the same defaults every model reaches for. The fix is one design decided up front (§1), a direction for the key screen taken from what people do there (`ui-directions.md`), one approved sample screen that every later task matches (§2), a small token system the code must use (§3), a short list of patterns that are not allowed (§4), and a browser gate that looks at every UI task at phone and desktop width before review (§8).

These rules apply to every client stack. Tailwind class names are the default-profile spelling; native clients use their own theme system (SwiftUI, Compose, Flutter `ThemeData`, React Native `StyleSheet` constants) with the same tokens.

## 1. Design interview (the orchestrator, once per app)

Ask right after the stack questions (SKILL.md §3 step 1), in one round with the host's question tool. Every question has a **"Decide for me"** option. Never ask open questions like "what style do you want?": the answers ("modern, clean") carry no information.

1. **Personality.** Calm work tool (Linear, Notion) · Data-dense dashboard (Stripe, Grafana) · Friendly consumer app · Premium / editorial. "Other" lets the user name apps they like; record them as references.
2. **Density.** Compact (power users, lots of data) · Comfortable (default) · Spacious (few items, occasional use).
3. **Brand.** "I have colours / logo / font" (ask for the files or values) · "Pick an accent" (offer four concrete swatches that fit the personality, e.g. deep green, ink blue, warm orange, graphite) · "Decide for me".
4. **Theme.** Light · Dark · Both, following the system setting.

In the same round, for every new project, ask whether the app should include **font settings** (global and individual). That question has its own skip rules: `font-settings.md` §1.

**Skip the interview** when:
- The project already has a design system (a Tailwind `@theme`, a components folder, a brand or tokens file, a Figma link in the docs). Read it and write `design.md` from it instead.
- The user said to just build it, or answered "Decide for me" throughout. Infer from what the app is for: an internal admin tool is a calm, compact work tool; a consumer habit app is friendly and comfortable.
- The task is API-only (`client=none`).

## 2. Design brief and the sample-screen gate

The orchestrator writes `.orchestrator/design.md` from the answers (template below), with the direction, look and generic-form check from `references/ui-directions.md`, and puts `Design: .orchestrator/design.md (approved: no)` in `plan.md`.

The **first UI task** (risk `low`, usually right after scaffolding) builds:
- the tokens (§3) in the theme file,
- the shared components (`shared/ui/`: Button, Input, Card, EmptyState, ErrorState, Skeleton, or the stack's equivalents),
- **one key screen** with real-looking data: the screen the user will see most (dashboard, main list), not the login page.

**Gate:** after that task is approved, the orchestrator starts the app, runs `scripts/ui-gate.sh --task <id>` (screenshots at 390×844 and 1440×900 in `.orchestrator/ui/<id>/`), shows the screenshots to the user and asks for approval or changes. Before showing them, compare the screen with the direction's test and fix what fails it. No other UI task starts until the user approves. Changes go back to the developer as a fix brief on the same task. When approved, run `ui-gate.sh --task <id> --approve` (copies the screenshots to `.orchestrator/ui/approved/`, the reference the reviewer compares every later UI task with) and set `(approved: yes)`. Every later UI brief says: *match `.orchestrator/design.md` and the approved screen `<path>`; reuse `shared/ui/`; do not add new colours, sizes or component variants.*

```markdown
# Design: <app>
Personality: <calm work tool | data-dense | friendly consumer | premium/editorial>
Look: <row of ui-directions.md §2, with any change>
Direction: <ui-directions.md §1 row> - idea: <one line> - test: <one line>
Key screen: <the screen people use most, e.g. invoice list>
References: <apps the user named, or "none">
Density: <compact | comfortable | spacious>  (base spacing step 4 px; row height 36 / 44 / 52 px)
Theme: <light | dark | both (system)>
Accent: <one OKLCH colour + its 50/500/600/700 steps>   Neutrals: <tinted toward the accent, 50-950>
Semantic: success, warning, danger, info (used only for status, never decoration)
Type: <one family, or two at most>; scale 12 / 14 / 16 / 20 / 24 / 32; weights 400, 500, 600 only
Radius: <one value, e.g. 6 px; full only for avatars and pills>
Elevation: borders by default; one shadow level for menus, popovers and dialogs only
Icons: <one set, e.g. Lucide>, one stroke width, 16 / 20 px
Voice: <e.g. plain, short, second person; sentence case everywhere>
Approved screen: <task id and .orchestrator/ui/approved/, or "pending">
Allow: <gate rule ids the brief deliberately permits, e.g. decor-gradient for a brand that uses one; or "none">
```

## 3. Tokens and the system

- **Every** colour, font size, spacing step, radius and shadow comes from the theme (`@theme` in `index.css` on the default profile). No hex/rgb values and no Tailwind arbitrary values (`bg-[#7c3aed]`, `text-[13px]`, `p-[18px]`) in components. `check.sh` flags them; a real exception carries `orch-allow: <reason>`.
- One accent colour. It marks the primary action and the current selection, nothing else. Everything else is neutral.
- Hierarchy comes from size, weight and spacing first, then colour. At most three text sizes on one screen besides headings.
- Spacing on the 4 px scale; related things closer together than unrelated things.
- Build screens from `shared/ui/` components. A new variant goes into the shared component, not a one-off class string in a page.

## 4. Not allowed (the generic AI look)

The reviewer treats each of these as a MAJOR `ui` finding unless the design brief asks for it:
- Purple/blue/pink gradients as backgrounds; gradient text (`bg-clip-text text-transparent`); glowing blobs, noise or glassmorphism used as decoration.
- A shadow, a border **and** a large radius on every element; `rounded-2xl`/`rounded-3xl` cards everywhere; cards inside cards.
- Grids of three or four identical "feature" cards with an icon in a coloured circle; emoji as icons or in headings; sparkle ✨ / rocket 🚀 decoration.
- Everything centred; a hero section inside an app screen; oversized headings on a data screen.
- Marketing filler in product UI: "Welcome back 👋", "Streamline your workflow", "Unlock the power of…", "Seamless", "Effortless", "Supercharge". Fake numbers ("10k+ users", "99.9 % uptime") and lorem ipsum.
- Title Case Buttons, ALL-CAPS labels as decoration, more than three font weights.
- Placeholder avatars, stock illustrations or random icons that carry no meaning.
- Spinners for content that has a known shape (use a skeleton); toasts for errors the user must act on (show them inline).

## 5. Every state is designed

For every data view and action:
- **Loading:** a skeleton shaped like the final layout (same rows, same heights); no layout shift when data arrives. A spinner only inside a button or for an action with no known shape.
- **Empty:** says what goes here and offers the next action ("No invoices yet" + "Create invoice"). Different from "no search results", which offers to clear the filter.
- **Error:** inline, in plain words, with what to do next and a Retry; field errors next to the field. Never a raw status code or stack.
- **Pending and disabled:** the button shows progress and stays the same size; double submits are blocked; destructive actions ask for confirmation and name the thing being deleted.
- **Success:** the result is visible in place (the new row appears) rather than only a toast.
- **Long and odd data:** long names truncate or wrap without breaking the layout; zero, one and many items all look intended; numbers are right-aligned and tabular in tables.

## 6. Copy

Interface copy is instructions, labels and results, not a pitch.
- Sentence case everywhere. Buttons are two to four words naming the action and its object ("Save changes", "Send invite", "Delete 3 invoices"), never "Submit", "OK" or "Click here". Read each button alone: it must still make sense, and it must do exactly what it says.
- Say the specific thing: "3 invoices overdue", not "You have some items that need attention". Keep limits and consequences next to the action ("Deleting removes 12 line items").
- Results say what changed ("Invoice sent to billing@harbor.example"); never claim success the app did not confirm. When the outcome is unknown, say so.
- Errors give the smallest fix ("Enter a date after Dec 1") and a retry that names what it retries. No blame, no "Oops!", no bare "Something went wrong".
- The same word for the same thing on every screen; labels stay next to their controls.
- Numbers are exact and add up: totals match their rows after filtering; a rate shows the counts behind it.

**Tells of generated copy** (the gate catches the ones marked *):
- *Filler and hype: "Welcome back 👋", "streamline", "unlock", "supercharge", "seamless", "effortless", "empower", "next-level", "all-in-one".
- *Placeholder data left in: lorem ipsum, John/Jane Doe, Acme, foo/bar. Sample data is realistic for the domain and labelled as sample where it could be mistaken for real.
- *Invented proof: "10k+ teams", "3x faster", "99.9 % uptime" that nobody measured.
- *Process talk: "Here you can…", "This page shows…", "Let's get started!".
- *Exclamation marks and "Oops"; *Title Case Buttons; *vague buttons.
- The same sentence shape everywhere (every card a title plus one line of equal length), two-fragment headings ("Fast. Secure."), a heading repeated as its own subtitle, and the same stock names in every sample (pick names that fit the domain and locale).

## 7. Accessibility

- Text contrast at least 4.5:1 (3:1 for large text and UI borders) in every theme.
- Visible focus on every interactive element (`focus-visible:` ring). Removing the outline without a replacement is flagged by `check.sh`.
- Full keyboard use: tab order follows the layout, dialogs trap and restore focus, Escape closes overlays.
- Labels on every input (not placeholder-only); icon-only buttons have an accessible name.
- Colour is never the only signal for status; pair it with text or an icon.
- Motion follows `architecture.md` §4.5 and respects reduced motion. Mobile rules are in §4.7.

## 8. Verify

- The developer checks each UI task against `design.md` and the approved screen, at 360×800, 768×1024 and desktop width, in every theme the brief names, and fills the `UI:` line of the DEV REPORT (states covered, themes checked).
- **Static rules** in `check.sh` (client JS/TS added lines): `arbitrary-value`, `raw-color`, `gradient-text`, `focus-removed`, `placeholder-copy`.
- **Browser gate** (`scripts/ui-gate.sh`): the orchestrator starts the app and runs it after every developer run of a UI task, whatever its risk or size. `plan.md` holds `UI URL:` (and optionally `UI login:`, an ES module that signs in a seeded dev user, and `UI theme: light|dark|both`); each UI brief holds `UI routes:`. FAIL findings go back to the developer in a fix brief before review; `delegate-review.sh` refuses a UI task whose latest gate failed or ran on an older tree, and gives the reviewer the screenshots, the approved screenshots and the gate report.

| Rule | Level | What it measures |
|---|---|---|
| `overflow` | FAIL | page scrolls sideways at 320, 390 or 1440 px |
| `contrast` | FAIL | text under 4.5:1 (3:1 large) against its computed background |
| `tap-size` | FAIL | controls under 44 px on a phone (inline links in prose excepted) |
| `input-zoom` | FAIL | inputs under 16 px on a phone |
| `focus-visible` | FAIL | a control reached by Tab shows no outline or ring |
| `console-error`, `broken-image`, `unreachable` | FAIL | console errors, failed requests, images that did not load, routes that did not open |
| `gradient-text`, `decor-gradient` | FAIL | text clipped to a gradient; a gradient over 15 % of the screen |
| `icon-badge-grid` | FAIL | three or more cards each led by an icon in a tinted circle |
| `emoji-ui` | FAIL | emoji in headings, buttons, labels, table headers or nav |
| `copy-filler`, `copy-placeholder` | FAIL | hype words and placeholder data in the rendered text |
| `type-sizes`, `type-weights`, `type-families` | WARN | more than 6 sizes, 3 weights or 2 families on one screen |
| `radius-variety`, `colour-variety` | WARN | more than 3 radii; more than 4 hue families |
| `card-in-card`, `shadow-everywhere`, `big-radius` | WARN | nested cards; shadows or 16 px+ radii on most cards |
| `eyebrow`, `centered` | WARN | small uppercase label over a heading; most text blocks centred on desktop |
| `cut-text`, `reduced-motion` | WARN | text clipped without an ellipsis; looping animation with reduced motion on |
| `copy-oops`, `copy-proof-figure`, `copy-process-talk`, `copy-exclaim`, `copy-vague-button`, `copy-title-case` | WARN | the copy tells in §6 |

A rule is waived for the app by `Allow: <rule>` in `design.md`, or for one element by `data-orch-allow="<rule>"` on it; the reviewer judges every waiver.
- **Visual review:** the reviewer opens the screenshots and answers: Is there one focal point, and is it the direction's main job? Do columns, baselines and gaps line up on one grid? Is the density right for the look? Does it look made by the same hand as the approved screen (type, radius, colour, spacing)? What reads cheaper than the approved screen, and what would fix it first?
