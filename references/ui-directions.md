# UI directions for app screens

Generic screens come from building the *category* ("a dashboard", "a settings page") instead of the *job* the person came to do. Before the sample screen (`ui-quality.md` §2), the orchestrator picks **one direction** for the app's key screen from §1, a **look** from §2, and checks the plan against the generic forms in §3. It writes them into `.orchestrator/design.md` (`Direction:`, `Look:` lines) and repeats the direction's idea and test in the sample-screen brief.

Pick by the words in the user's request and the app's main resource. When two fit, take the one closest to what the person does most often. Never mix more than two.

## 1. Directions (what the key screen is for)

Every direction starts **inside the task**: the first screen after login is the work, not a welcome, not a grid of stat cards.

| Direction | Cues in the request | The idea for the key screen | The test the screen must pass |
|---|---|---|---|
| **Triage** | inbox, tickets, requests, support, queue, incidents, approvals | A list ordered by what needs action now; act on the urgent item in place (assign, reply, resolve) without opening a page; the cost of waiting (age, SLA) visible on each row. | Resolve the last item of a filtered list: counts, focus and the next item update; undo is offered. |
| **Records** | customers, contacts, invoices, orders, inventory, assets, notes (CRUD) | A dense, scannable table (cards on phones) with the one or two columns people decide on given weight; search and the primary filter above it; create is one visible button; the row opens a side panel, not a new page, on desktop. | Find a record by a half-remembered name, edit one field, return to the same scroll position and filter. |
| **Investigate** | analytics, metrics, reports, usage, traffic, conversion, trends | Lead with one answer in a sentence or a single number *with its comparison* ("Signups 412, down 8 % vs last week"), then the chart that explains it, then the breakdown table. The period selector stays in view. | Change the period: every number, axis and total agrees; a rate shows both counts behind it; empty groups say so. |
| **Schedule** | bookings, appointments, shifts, calendar, rooms, availability | The time grid is the page; conflicts and the next free slot are visible before confirming; the selected day and resource survive on phones (agenda list instead of grid). | Book an overlapping slot: the conflict is shown before submit; adjacent slots and the end of day behave. |
| **Money** | payments, billing, expenses, ledger, payroll, budget | Balances and what changed since last time first; every amount right-aligned, tabular, with its currency and sign; pending vs settled clearly different; destructive or money-moving actions confirm with the amount. | Totals reconcile after a filter; a refund or reversal shows its effect before confirming. |
| **Compose** | editor, documents, posts, pages, templates, messages | The content is the page: a quiet frame, the toolbar only as big as the editing needs, save state always visible ("Saved 2 min ago"), preview a toggle not a separate flow. | Lose the network mid-edit: nothing is lost and the state says so. |
| **Monitor** | status, uptime, devices, jobs, pipelines, deployments, health | Everything normal reads as one calm line; only what is wrong gets colour and space; each problem shows since when and the next step. | Break one item: it rises to the top with its age; recovery moves it back without a reload. |
| **Setup** | onboarding, settings, admin, configuration, permissions | Grouped by what people want to change, not by data model; each section saves on its own with a clear result; dangerous settings are separated and explain their effect. | Change one setting and leave: it saved or it warned; nothing else changed. |
| **Habit** | tracker, streaks, goals, journal, fitness, learning (consumer) | Today's one action is the biggest thing on the screen and takes one tap; progress is shown as the person's own history, not badges and confetti. | Log today's entry in one tap from a cold start on a phone. |

The admin console, audit-log viewer and security screens the orchestrator always builds use **Records** (users, audit log) and **Setup** (MFA, sessions, password).

## 2. Looks (personality → concrete tokens)

The interview's personality answer picks one row. These are starting values for `design.md`, not a theme to copy; adjust the accent to the brand or the domain.

| Look | Neutrals | Accent (pick one, OKLCH) | Type | Radius | Density | Notes |
|---|---|---|---|---|---|---|
| **Calm work tool** | cool grey, very light surface tint | ink blue `0.45 0.12 255` or deep green `0.45 0.1 160` | system UI stack, 14 px body | 6 px | comfortable | Borders over shadows; one weight change for hierarchy; icons 16 px, 1.5 stroke. |
| **Data-dense** | neutral grey, white surface | graphite-blue `0.5 0.08 245` or teal `0.55 0.09 195` | system UI or a grotesque with tabular figures, 13–14 px body | 4 px | compact | Row height 36 px (44 px on phones), right-aligned numbers, zebra off, sticky headers. |
| **Friendly consumer** | warm grey, warm off-white surface | warm orange `0.68 0.16 50`, coral `0.65 0.15 30` or leaf green `0.62 0.14 145` | a rounded or humanist sans, 16 px body | 10 px | comfortable to spacious | Larger tap targets, one illustration style at most, never confetti for routine actions. |
| **Premium / editorial** | true neutrals or warm paper | near-black ink, one restrained accent (oxblood `0.42 0.12 25`, bottle green `0.38 0.07 160`) | a serif for headings only if the brand asks, sans for UI, 15–16 px body | 2–4 px | spacious | Generous margins, strong type scale contrast, photography over icons. |

Never as a default: violet/indigo-to-pink gradients, neon on black, glassmorphism, Inter-with-purple. They are the median AI output; pick them only when the brand already uses them.

## 3. Generic forms and what to do instead

The plan, the briefs and the reviewer check against this list. A generic form is allowed only when the design brief names a reason.

| Generic form | Why it reads as AI-made | Instead |
|---|---|---|
| A row of four KPI stat cards on top of every dashboard | Says nothing about what changed or what to do | One answer with its comparison (Investigate), or start with the actionable list (Triage) |
| A "Welcome back, Name 👋" banner or hero on an app screen | Takes the best space for no information | Start inside the task; put the name in the account menu |
| Feature grid: three or four cards, each an icon in a tinted circle, a title and a line | The single most common generated layout | A table, a list with real rows, or one worked example |
| Sidebar with a dozen icons and no grouping | Navigation by data model | Three to six destinations grouped by job; the rest in settings or search |
| Every action in a modal | Breaks context, bad on phones | Inline edit, a side panel on desktop, a full-screen sheet on phones |
| Toasts for errors | The user cannot act on what vanished | Inline error with the smallest fix and a retry |
| Primary action hidden in a ⋯ menu | Nothing on the screen invites the main job | One visible primary button; the ⋯ menu holds rare actions |
| Empty state with a large illustration and "Nothing here yet!" | Decoration instead of direction | What goes here, why it matters in one line, the action that creates the first one |
| Charts on every screen | Charts as decoration | A chart only where the shape of the data is the answer |
| Eyebrow label above every heading, numbered sections (01 / 02) | Marketing-page habit in an app | The heading alone |
| Gradient or glass cards, glow, blurred blobs | Decoration standing in for hierarchy | Flat surfaces, borders, spacing and one accent |
| Avatars everywhere, stock photos, fake testimonials, invented numbers | Fills space with claims nobody made | Real data or clearly labelled sample data |
