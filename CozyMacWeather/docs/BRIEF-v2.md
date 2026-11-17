# CozyMacWeather — Brief v2 (from Gemini, 2026-11-17)

> Continuation brief that follows the original `SPEC.md`. Where the two disagree (free tier, pricing,
> payment provider), the decision is pending with the product owner — see "Open decisions" at the end.

# ROLE & PROJECT OVERVIEW
You are a Senior macOS (Swift/Metal/SpriteKit) and Full-Stack (Next.js/Supabase) Architect. We are building a global commercial product called **CozyMacWeather** — a native macOS menu bar application featuring GPU-accelerated atmospheric effects, an interactive desktop physics sandbox, a multi-monitor Theme Studio, a native macOS screensaver, a web platform, and a Smart TV projection mode.

Your task is to design a clean, modular architecture, slice the provided sprite sheets, and build this entire ecosystem step-by-step across clearly defined phases. Always write the shortest, cleanest, and highest-performing code possible with minimal CPU/GPU overhead.

---

# 1. TECH STACK & ZERO-COST INFRASTRUCTURE (BOOTSTRAPPING)
The architecture must maintain **zero fixed costs** prior to initial sales:
1. **Native macOS App:** Swift, AppKit + SwiftUI (for Theme Studio and UI), Metal + SpriteKit (for particle effects, custom shaders, and 2D character physics), Accessibility API (`AXUIElement` & `CGWindowListCopyWindowInfo`) for real-time window and Dock icon detection, `ScreenSaver` framework for the native `.saver` module, and `AVAssetWriter` for 4K `.mp4` video loop export.
2. **Web & Backend API:** Next.js (App Router, Tailwind CSS) hosted on **Vercel (Free Tier)**.
3. **Database, Auth & Realtime:** **Supabase (Free Tier)** — PostgreSQL tables for users and subscriptions, passwordless authentication via a 6-digit email OTP code (stored securely in the **macOS Keychain**), and Supabase Realtime channels for pairing and syncing with the Smart TV mode (`/tv`).
4. **Global Payments:** **Lemon Squeezy** (Merchant of Record — handles global VAT/sales tax compliance, multi-currency, Apple Pay, Alipay, Google Pay), integrated with Supabase via secure webhooks.
5. **Emails, Bug Reports & Automation:** **Resend (Free Tier)** + **n8n** — sending 6-digit OTP login codes, routing in-app bug reports and user feedback directly to my personal email, and managing automated newsletters.

---

# 2. MONETIZATION, ONBOARDING FUNNEL & RETENTION
1. **Web Hero Section (`cozymacweather.com`):**
   - Zero mention of pricing, subscription plans, or payments on the landing page. Feature only a compelling visual showcase and a single clean **"Download for macOS"** button. The goal is a 100% friction-free download funnel.
2. **First App Launch (Free Tier = 10% of features):**
   - Immediately upon first launch (with zero registration required), it begins raining on the user's screen (**Basic Rain**).
   - Free tier users can test: rain intensity, wind strength, and **water droplet runoff flowing down open windows and desktop widgets**.
3. **Paywall & Theme Hub (Pro Tier = 90% of features):**
   - In the Theme Hub, users see the unlocked Rain theme, the flagship **Christmas / Winter Theme (Pro)**, and locked seasonal theme cards badged **Coming Soon** (*Autumn Wind & Leaves*, *Spring Sakura*, *Summer Thunderstorm*, *Northern Lights*) as future value teasers.
   - All advanced features (Christmas theme, snow physics, desktop toys and NPCs, multi-monitor controls, Cinema Mode, screensaver, TV projection) are visually visible and previewable inside Theme Studio with a lock icon.
   - Clicking any locked feature triggers the authentication flow (6-digit email OTP) and checkout: **$1 for the first month (trial promo), then $5/month**.
4. **Retention Flow (Cancellation Save Screen):**
   - When a user clicks "Cancel Subscription", intercept the action before final cancellation with a retention screen offering two 1-click rescue options:
     a) **Pause subscription for 1 month for free.**
     b) **Permanent 50% discount ($2.50/month)** if they stay subscribed.

---

# 3. ASSET PIPELINE (AUTOMATED SPRITE SHEET SLICING)
Inside `./assets/raw/`, there are 5 PNG files rendered on solid white backgrounds (`#FFFFFF`). First, create a Python script (`scripts/slice_assets.py` using `Pillow` / `rembg` or flood-fill white background removal with connected-component bounding-box separation) that strips the `#FFFFFF` background, converts the assets to transparent PNGs, and slices them into individual animation frames:
- `logo.png` -> App icon and menu bar icon.
- `sheet_npcs_props.png` ->
  - Row 1: Man in winter coat, beanie, and scarf (4 frames of shoveling snow).
  - Row 2: Woman in winter coat, beanie, and scarf (4 frames of shoveling snow).
  - Rows 3–5: Standalone shovels, 4 snowdrift sizes, flying snow particles, 2 snowmen, 2 snowy cottages with smoking chimneys, 2 pine trees, 2 lanterns.
- `sheet_santa.png` ->
  - Row 1: Santa carrying a gift sack (4 frames), placing the sack down, standalone gift sack.
  - Row 2: Santa walking, stepping onto chimney, crawling/climbing, preparing to jump.
  - Row 3: Upward jump and headfirst swan-dive with outstretched arms.
  - Row 4: Chimney with stuck Santa (5 frames of kicking legs/boots for an infinite loop).
- `sheet_reindeer.png` ->
  - Row 1: Dark silhouettes of the sleigh and reindeer team flying in the distance across the Moon.
  - Row 2: Full-color arrival of Santa and reindeer, descending and braking in the snow.
  - Row 3: Empty sleigh resting on a snowy roof.
  - Row 4: Waiting and bored reindeer (breathing steam clouds, looking back, pawing at the snow with hooves).
  - Row 5: Empty sleigh and reindeer taking off and ascending into the sky.
- `sheet_interactions_splats.png` ->
  - Row 1: 3 snowball sizes (small, medium, large), stacked snowballs, magical snowman birth animation, walking snowman.
  - Row 2: Angry man (shaking fist + angry speech bubble) and losing balance; angry woman (storm cloud bubble) and losing balance.
  - Row 3: Man falling in mid-air, splatted face-down in the snow with spinning stars; woman falling onto her stomach; Santa falling in mid-air and plunged headfirst into a deep snowbank.
  - Row 4: 5 frames of lateral snow explosions/bursts upon impact.
  - Row 5: 6 comical snow splatters (`Screen-Splats`) that stick to and drip down the user's monitor glass.

---

# 4. VISUAL EFFECTS & PHYSICS (CHRISTMAS THEME - PRO)
1. **Dual-Color Shaded Snow:**
   - Both falling snowflakes and accumulated snowdrifts use a pure white core with subtle ice-blue shading/outlines so the snow remains 100% visible even against bright white application windows (e.g., browser, Finder).
   - Snow physically accumulates along the top edges of open windows, on desktop widgets, and along the bottom screen edge.
2. **String Lights:**
   - Warm and multicolored festive bulbs rendered with a GPU *additive bloom* shader, attachable along the top edge of screens or individual windows.
3. **Frosted Corners:**
   - Delicate frost and ice crystals form in the corners of the display and **dynamically melt away under the heat of the mouse cursor** whenever the user hovers over them.
4. **Snowy Dock Icons:**
   - Use the macOS Accessibility API to detect the exact bounds of individual icons in the macOS Dock and accumulate little snow caps on top of them (when an icon bounces or is hovered over, the snow shakes off).
5. **Snow Plows & Cable Cars:**
   - The snow plow drives along the bottom screen edge (or window top), physically pushing accumulated snowdrifts ahead of its blade and tossing them aside. Cable cars travel across a suspended cable spanning the screen.

---

# 5. INTERACTIVE SANDBOX, CHARACTERS & EASTER EGGS
1. **Man & Woman with Snow Shovels (NPC Workers):**
   - Users can place them onto any open window edge or the bottom screen bar via Theme Studio.
   - Characters walk back and forth, scoop up accumulated snow with their shovels (physically depleting the snow layer at that coordinate), and toss it in an arc to the side. If they are working on top of an open window, the tossed snow falls over the window ledge and lands onto the bottom snowbank below (conservation of snow mass).
   - When sound effects are enabled, play a subtle, cozy snow-crunching/scraping sound on each shovel scoop.
2. **Custom Snowman Building via Mouse:**
   - **Left Mouse Button (LMB - hold & drag):** Clicking and dragging the cursor through accumulated snow rolls a snowball. Snow is removed from the surface in real time while the snowball smoothly grows in diameter (users can roll any size, or re-roll an existing snowball to make it larger).
   - **Right Mouse Button (RMB - pick up & stack):** Users grab a snowball and stack it onto another. **Strict Physics Rule:** A snowball can only be stacked on top of a larger snowball (if a user tries placing a larger ball onto a smaller one, it rolls off and falls down).
   - **Snowman Birth Animation:** Once 3 snowballs (large base, medium torso, small head) are stacked, trigger a magical birth animation — a carrot nose, coal eyes, smile, stick arms, buttons, and top hat pop onto the body. The snowman comes alive and begins walking autonomously along that window/bar (turning around at ledges so it never falls off).
3. **Annoying & Knocking Down Characters (LMB Clicks):**
   - **1x Left Click on an NPC:** The character stops shoveling, turns toward the user, shakes their fist, and displays an angry/storm bubble above their head.
   - **2x Rapid Left Click (Double-Click):** The character loses balance and falls off the window ledge downward (unless already at the very bottom of the screen).
   - **Impact Physics:** While falling, the character flails their arms/legs, splats into the snow below with spinning stars above their head, and triggers a lateral snow burst (the deeper the snowdrift they land in, the larger the snow explosion). After a few seconds, they shake it off and get back to work.
4. **Santa Easter Egg (1-in-5 / 20% Chance After 1 Minute):**
   - Whenever a snowy cottage with a chimney is placed (or loaded), start a 60-second timer with a 20% probability (1 in 5).
   - **Animation Sequence:** A dark silhouette of Santa's sleigh and reindeer flies across the distant sky (passing in front of the Moon) -> full-color Santa and reindeer fly in from the side and brake on the cottage's snowy roof, kicking up snow spray -> Santa climbs out carrying his gift sack, waddles to the chimney, sets the sack down, climbs onto the chimney rim, jumps into the air, stretches out his arms, and performs a **headfirst swan-dive into the chimney** -> play a muffled thud, emit a puff of soot and snow, and leave Santa wedged inside the chimney with only his legs and boots kicking in an infinite loop -> the reindeer wait on the roof (breathing steam clouds, looking back, boredly pawing the snow with their hooves) and after 10 seconds take off on their own with the empty sleigh and fly away.
   - **Knocking Down Santa & Screen-Splat:** If the user double-clicks Santa on the roof/chimney, knocking him down into a deep snowbank below, his heavy weight triggers a massive snow explosion that **splatters snow directly onto the inside of the user's monitor glass** (large `Screen-Splats` appear across the screen and slowly slide/melt downward).

---

# 6. MULTI-MONITOR STUDIO & CINEMA MODE (WINDOW CHRISTMAS FRAME)
1. **Live Monitor Map in Theme Studio:**
   - Visual layout representing all connected displays (e.g., Main Monitor + Secondary MacBook Display) and currently open windows.
   - Support for panoramic wallpapers spanning multiple monitors.
2. **Per-Object Monitor Selector:**
   - Every single object and toy (snow plow, cable car, Santa, cottages, pine trees, snowmen, man and woman with shovels) has its own independent display toggle:
     - `Main Monitor Only`
     - `Secondary Monitor Only`
     - `Both / All Monitors (Seamless)`
   - If a moving object (plow, cable car, NPCs) is restricted to a single monitor, it turns around at the screen bezel. If set to `Both / All Monitors`, it transitions seamlessly across screen boundaries along with the snow it is pushing.
3. **Cinema Mode (Christmas Frame Around a Selected Window / Movie):**
   - In Theme Studio's live window map, the user can click any open window (e.g., Safari, Chrome, VLC, IINA playing a Christmas movie) and toggle **"Christmas Frame (Cinema Mode)"**.
   - A festive pine garland with warm glowing string lights wraps around the perimeter of that specific window, two-tone snow accumulates along its top bar, icicles hang from its bottom edge, and subtle frost forms in its corners. The center of the window remains 100% unobstructed for watching the movie.
   - The frame tracks window movement and resizing in real time, expands to the screen edges when switched to Fullscreen, and strictly respects **window Z-order** (if another window is dragged over the movie window, the overlapping portion of the Christmas frame hides behind the front window).

---

# 7. SCREENSAVER (`.saver`) & TV PROJECTION (3 MODES)
1. **Native macOS Screensaver (`.saver`):**
   - Minimalist analog clock hands (displaying either local time or multiple world clocks side-by-side in the style of the Apple Clock app).
   - Falling snow physically accumulates directly on the moving clock hands and gradually slides/tumbles off as the hands rotate and change angles.
2. **Smart TV Web Mode (`cozymacweather.com/tv`) with Live Widgets:**
   - Dedicated fullscreen web application built for Smart TV browsers.
   - The TV displays a 4-digit pairing code. The user enters this code in the Mac app under *TV & Projection*.
   - Via Supabase Realtime, the TV renders the user's customized scene (snow, cottages, string lights, crackling fireplace audio) along with **real-time live widgets**: current outdoor weather & temperature, live analog clock, and a live countdown to Christmas. It runs independently in the TV browser even if the MacBook is closed or turned off.
3. **Live Mac Projection (HDMI Cable / AirPlay):**
   - When a TV is connected via HDMI or AirPlay, the Mac app detects it as an external display and projects the full Metal scene with live widgets or Cinema Mode directly onto the TV.
4. **USB Flash Drive Export (4K `.mp4` Loop):**
   - An **"Export 4K TV Loop (.mp4)"** button in Theme Studio renders the user's configured scene (including clock hands and fireplace audio) into a seamless 4K `.mp4` video file saved directly to a USB flash drive for older TVs without internet access.

---

# 8. PHASED EXECUTION PLAN
Do not dump everything into a single monolithic file at once. Execute the project strictly according to these phases and wait for my review and testing confirmation after completing each phase:

- **Phase 1: Project Scaffolding & Asset Slicer.** Create the directory structure (`mac-app/`, `web/`, `scripts/`) and write and execute `scripts/slice_assets.py` to remove the white background and slice all 5 sprite sheets from `./assets/raw/` into transparent organized sprites inside `./mac-app/Resources/Sprites/`.
- **Phase 2: Core macOS App & Free Tier (Rain).** Menu bar app skeleton, transparent click-through Metal/SpriteKit overlay window spanning all displays, real-time window bounds detection (`CGWindowListCopyWindowInfo`), and the complete Free Tier (rain, wind controls, water runoff down windows).
- **Phase 3: Christmas Theme & Snow Physics.** Dual-color shaded snow, snow accumulation on windows and Dock icons, string lights with additive bloom shader, cursor-melting frosted screen corners, snow plow, and cable car.
- **Phase 4: Interactive Sandbox, NPCs & Santa Easter Egg.** Man and woman shoveling snow, mouse-driven snowman building (LMB rolling, RMB stacking physics, birth animation), click interactions (1x click angry fist, 2x click fall + snow burst), and the 20% 60s Santa chimney Easter Egg including the monitor `Screen-Splat` effect.
- **Phase 5: Theme Studio UI, Multi-Monitor & Cinema Mode.** SwiftUI Theme Studio window featuring the live display/window map, per-object monitor toggles, and the Z-order-aware Christmas Frame for selected movie windows.
- **Phase 6: Native `.saver` Screensaver & 4K `.mp4` USB Export.**
- **Phase 7: Web (`cozymacweather.com`), Smart TV Mode (`/tv`), Supabase Auth (Keychain OTP), Lemon Squeezy Paywall ($1 -> $5) & Retention Screen.**

---

# Implementation notes (Claude)

- **Layout:** the existing SwiftPM app in `CozyMacWeather/` *is* the `mac-app/`; it was not renamed, to keep
  history and build scripts intact. `web/` is created in Phase 7 when there is something to put in it.
- **Assets:** sheets arrived as JPEGs, kept in `assets/raw/` under the names above.
  `scripts/slice_assets.py` → `Sources/Resources/Sprites/<sheet>/<name>.png` (+ `manifest.json` with each
  sprite's source rectangle for baseline alignment). `scripts/make_icons.py` → `Support/AppIcon.icns` and
  the menu bar template `Sprites/app/MenuBarIcon.png`.
- **Rendering:** sprites will be drawn by the existing Metal instanced renderer from a texture atlas rather
  than a SpriteKit scene — one draw call per display keeps CPU/GPU overhead minimal.

# Decisions (product owner, 2026-11-17)
- Free tier is the **Rain** theme only. Everything else is shown in Theme Studio with a lock.
- **Unlimited: $1 for the first month, then $5/month.** The checkout link is a placeholder for now.
- An upgrade prompt with artwork (the themes marching past, "Get the Unlimited version for only $1 a month",
  the $5/month terms in small print) opens at **every launch** on the free tier.
- Only **Rain** and **Christmas** themes exist; Theme Studio has **10 empty "Coming Soon" slots** (Theme 3–12)
  to be designed later.
- The whole app is in **English**.

# App structure (product owner, 2026-11-17)
- **Dashboard** (start screen): the themes as small windows. Picking one puts it on the desktop — its saved settings
  and its own **wallpaper** (the user's original wallpaper is remembered and can be restored in Settings) — then
  the dashboard closes and **Theme Studio** opens.
- **Theme Studio**: the user's own desktop with the theme on it (wallpaper, weather, menu bar/notch, Dock and the
  real positions of their desktop widgets). Changes are a draft until **Save** (button, ⌘S or ⌃S); then they reach
  the desktop exactly as set. "Dashboard" goes back (asks to save unsaved changes).
- Saved per theme in `~/Library/Application Support/CozyMacWeather/themes.json`; decorations placed in the studio
  are drawn on the real desktop under the weather.
- Wallpapers in `Sources/Resources/Wallpapers` are generated placeholders (`scripts/wallpapers/make_wallpapers.swift`)
  until hand-made ones in the sprites' style replace them.
- Foundation first; designing new themes comes later.
