# Vampirism Forever — Comprehensive Game Design & Technical Architecture

> **Document Purpose:** Authoritative end-to-end engineering blueprint and game design specification for **Vampirism Forever** in **Godot 4 (GDScript)**. Written with explicit schemas, invariants, RPC contracts, math, and vertical-slice build steps so even a less sophisticated AI coding model can implement the entire game cleanly from scratch without architectural drift.

---

## 1. Executive Summary & Architectural Critique of Initial Draft

### 1.1 High-Level Concept (Updated Theme)
* **Title:** **Vampirism Forever**
* **Genre:** Asymmetric Multiplayer Base-Defense / Survival (RTS Base-Building + MOBA Hero Controls).
* **Core Inspiration:** *Warcraft 3: Vampirism Fire* macro loop and base-pocket defense, paired with *League of Legends* single-hero responsiveness, crisp `Q/W/E/R` abilities, and visual readability.
* **Factions & Core Fantasy:**
  * **Humans (Defenders / Builders):** Flee at match start, claim a cliff-walled base pocket, harvest indestructible trees, erect walls and towers, slowly ramp up Gold income, recruit a **Vampire Slayer**, and hunt down the coven.
  * **Vampires (Antagonists — Elder Vampires & Familiars):**
    * **Elder Vampires (Alpha Hunters):** High-mobility, high-scaling apex predators released after the Headstart countdown. Farm Gold and XP by sieging walls, destroying buildings, and killing Humans.
    * **Familiars (Converted Humans):** Killed Humans do **not** spectate—they immediately respawn at the **Blood Sanctum** as **Familiars** on the Vampire team. Familiars start slightly weaker than Elder Vampires, **but** level up, unlock and rank up their own full `Q/W/E/R` ability kit, buy Blood Sanctum upgrades, and scale into lethal late-game hunters.
* **Win Conditions:**
  * **Vampires Win:** `alive_humans == 0` (all Humans converted into Familiars).
  * **Humans Win:** All **Elder Vampires** AND all currently living **Familiars** are eliminated (see **Blood Pact Respawn Rule** in Section 3.1).

---

### 1.2 Technical & Design Audit of the Initial Draft
The initial draft (`vampirism_game_design_technical_architecture.md`) established a strong core loop and $0 budget stack, but contained several high-risk Godot 4 pitfalls, multiplayer race conditions, and Vampirism gameplay exploits. The table below documents every issue found and the superior architecture adopted in this document:

| Area | Initial Draft Proposal | Hidden Limitation / Failure Mode | Superior Approach Adopted Here |
| :--- | :--- | :--- | :--- |
| **Pathfinding** | Re-bake `NavigationRegion3D` whenever a building is placed or destroyed. | Async navmesh baking takes 50–300ms (causes stutter/clipping), suffers voxel-grid mismatch with `2m` walls, allows diagonal corner leaks, and fails when bases are fully walled off (Vampires walk to cliffs instead of attacking the wall). | **Dual-Weight `AStarGrid2D`** on the Server (`walk_grid` + `siege_grid`). `O(1)` instant cell updates (`<0.01ms`), `DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES` prevents corner leaks, and automatic **Siege Pathing** walks Vampires directly to the blocking wall and attacks it. |
| **Entity Sync** | `MultiplayerSynchronizer` on all units, buildings, and projectiles. | Spawning 200+ static buildings and dozens of projectiles with `MultiplayerSynchronizer` creates massive network/CPU overhead and synchronizer registration bugs. | **Hybrid Sync:** Only dynamic **Units** (~10–30 nodes) use `MultiplayerSynchronizer` (20Hz + client interpolation). **Buildings** sync via Reliable Event RPCs + Snapshot. **Projectiles** use server-timed hits + one-shot cosmetic VFX RPCs. |
| **Fog of War Visuals** | Screen-space shader or `Decal` node. | Screen-space depth reconstruction breaks across Godot 4 renderers (reversed-Z depth in 4.3+); `Decal` does not work in `GL Compatibility`; elevated fog planes cause parallax, and ground-only planes let 3D cliffs/trees/buildings poke through at full brightness. | **Global Shader Uniform (`global uniform sampler2D fog_tex`, `FORMAT_RG8`)** in a shared `WorldFog.gdshader` applied to ground, cliffs, trees, and buildings (darkening `ALBEDO` via `world_pos.xz / 192.0`). Zero depth-buffer math, zero parallax, shrouds 3D geometry cleanly across Forward+/Mobile/Compatibility, and directly drives the Minimap. |
| **Anti-Maphack Ghosts** | Toggle `MultiplayerSynchronizer` visibility on server. | Stopping sync leaves a frozen "ghost" enemy mesh on clients at its last known position until it re-enters vision. | Pair `synchronizer.set_visibility_for(peer_id, visible)` with a reliable `rpc_set_fog_visibility(visible)` toggle so clients immediately hide enemy units upon leaving vision (while explored enemy buildings retain last-known visibility). |
| **Scene Load Race** | Host starts match → all peers load map. | Host spawns units before slower clients finish loading `GameWorld.tscn`, causing missing nodes and RPC path errors. | Mandatory **Ready-Handshake Barrier**: peers load `GameWorld.tscn` and call `rpc_notify_scene_loaded.rpc_id(1)`; server waits until all peers report ready before spawning entities and starting Headstart. |
| **Human Counter-Play** | Static towers + Builder unit to "eventually hunt and kill Zombies." | High-mobility Vampires simply run away from static towers and heal at spawn, causing endless stalemates. | Add **Frost Brazier (Slow Tower)**, **Watchtower (Global Scan)**, and a late-game **Slayer's Guild** allowing each Human to recruit **1 Vampire Slayer** (revivable combat hero toggled via `1`/`2` hotkeys, with Root Net + Execute). |
| **Familiar Spectator Trap** | "Converted players don't spectate" + "Permanent death for all antagonists." | A newly converted Lv 1 Familiar dying early gets stuck spectating for the rest of the match. | **Blood Pact Rule:** Familiars respawn at the Blood Sanctum (`15s + 3s * level`) while at least 1 Elder Vampire lives. Once all Elder Vampires die, the Blood Pact shatters and Familiar respawning is disabled. |
| **Repair Gold Exploit** | Vampires earn Gold/XP from damaging walls. | Human endlessly repairs a Tier 1 wall → Vampire farms infinite Gold and hits max level in 2 minutes. | Per-building **`vampire_gold_cap`** (e.g., `1.5x` tier value) tracked on server; once hit, damaging that wall yields `0` until it is destroyed (granting destruction bounty). |
| **Data & `.tres` Fragility** | Unspecified data storage; risk of hardcoded stats or AI-written `.tres` UID bugs. | Weak AI models corrupt `.tres`/`.tscn` UIDs and desync UI tooltips from server gameplay logic. | Pure-GDScript **`GameDatabase` autoload** building typed `Resource` objects in code. Single source of truth for server validation and client UI. |
| **Online Networking (EOSG)** | Use EOSG directly for online lobbies. | EOSG requires Epic Developer Portal setup, platform GDExtension binaries, and macOS dylib signing—blocking early progress. | Abstract transport behind `NetworkManager`. Build and test Slices 0–8 entirely on built-in **`ENetMultiplayerPeer`** (localhost multi-instance, LAN, Tailscale/ZeroTier). Plug **EOSG** in at Slice 9 without touching gameplay code. |
| **Map Authoring** | "Single handcrafted map" with no layout spec. | AI models cannot reliably hand-place 3D cliffs in `.tscn` aligned to a `2m` pathfinding grid. | **Code-Driven `MapBlueprint`** (`96x96` grid array) that procedurally instantiates the exact handcrafted greybox geometry at runtime in Slices 1–8, guaranteeing 100% alignment between visuals, `GridManager`, and `AStarGrid2D`. |

---

## 2. Tech Stack, Pinning & AI-Builder Guardrails

### 2.1 Pinned Tech Stack ($0 Budget)
| Layer | Exact Choice | Notes |
| :--- | :--- | :--- |
| **Engine** | **Godot 4.3 or 4.4 Standard (GDScript)** | Do **not** use the .NET/C# build. Avoid 4.0–4.2 (older `AStarGrid2D` / synchronizer quirks). |
| **Renderer** | **Forward+** (Desktop) or **Mobile** | Avoid `Decal` and screen-space depth shaders so **GL Compatibility** works as a zero-change fallback for older laptops. |
| **Language** | **Strictly Typed GDScript** | Every variable, parameter, and return type MUST have explicit types (`var hp: float = 100.0`). |
| **Networking (Core)** | `ENetMultiplayerPeer` | Built-in, zero external dependencies. Used for Slices 0–8, LAN, and Tailscale/ZeroTier play. |
| **Networking (Online)** | **EOSG** (Epic Online Services Godot) | Optional Slice 9 plugin behind `NetworkManager` transport adapter for free lobby codes & NAT punchthrough. |
| **3D Assets (Slice 9)** | **Quaternius & KayKit (CC0)** | *Ultimate Fantasy RTS*, *Medieval Village MegaKit*, *Skeleton/Character Pack*, *Universal Animation Library*. Slices 0–8 use clean colored primitive meshes. |
| **Distribution** | **itch.io** (Free) | Export Windows `.zip` and macOS `.dmg`/`.zip` builds. |

### 2.2 Mandatory Guardrails for AI Implementation (DO NOT VIOLATE)
Every script written for this project MUST obey these rules:
1. **Godot 4 Syntax Only:**
   * Use `@export`, `@onready`, `@rpc(...)`, `super()`, `CharacterBody3D`, `StaticBody3D`, `MeshInstance3D`, `Camera3D`, `DirectionalLight3D`, `AStarGrid2D`.
   * NEVER use Godot 3 APIs (`KinematicBody`, `Spatial`, `yield`, `move_and_slide(vel)`, `rpc_config`, `get_tree().network_peer`, `Vector3.UP` passed to `move_and_slide`).
   * Emit signals via `my_signal.emit(arg)` and connect via `my_signal.connect(_handler)`.
2. **No Invented UIDs or Complex Hand-Written `.tscn` Files:**
   * When creating `.tscn` files as text, omit `uid="uid://..."` (Godot generates UIDs safely on open).
   * Keep `.tscn` files minimal (root node + script + core structural children). Instantiate dynamic visual meshes/colliders cleanly in GDScript `_ready()` for Slices 0–8 so scene corruption cannot happen.
3. **Server Authority Boilerplate:**
   * Every Client-to-Server intent RPC MUST use `@rpc("any_peer", "call_local", "reliable")` and MUST be invoked via `.rpc_id(1, ...)`.
   * The FIRST 4 lines of every intent RPC MUST be:
     ```gdscript
     if not multiplayer.is_server():
         return
     var sender_id: int = multiplayer.get_remote_sender_id()
     if sender_id == 0:
         sender_id = 1
     ```
   * NEVER trust client-provided `damage`, `cost`, `peer_id`, or `team`. Always derive player identity from `sender_id`.
4. **Input Hygiene:**
   * Handle world mouse clicks ONLY inside `_unhandled_input(event: InputEvent)`.
   * Full-screen HUD container `Control` nodes MUST set `mouse_filter = Control.MOUSE_FILTER_IGNORE`.
   * Clickable UI panels/buttons MUST set `mouse_filter = Control.MOUSE_FILTER_STOP`.
5. **Collision Layer Table (Configure in Project Settings → Layer Names → 3D Physics):**

| Bit | Layer Value | Name | Used By |
| :---: | :---: | :--- | :--- |
| 1 | `1` | `Ground` | Terrain raycast plane (`StaticBody3D`) |
| 2 | `2` | `Units_Human` | Human Builders & Vampire Slayers |
| 3 | `4` | `Units_Vampire` | Elder Vampires & Familiars |
| 4 | `8` | `Buildings` | All Human structures + Blood Sanctum Altar |
| 5 | `16` | `Trees` | Indestructible tree clusters (click-to-harvest) |
| 6 | `32` | `Obstacles` | Cliffs, map boundary walls, Sanctum Gate |

6. **Coordinate System Invariant:**
   * Map lives strictly in positive XZ coordinates: `X in [0.0, 192.0]`, `Z in [0.0, 192.0]`, ground plane at `Y = 0.0`.
   * Cell size `CELL_SIZE = 2.0`. Map dimensions `GRID_WIDTH = 96`, `GRID_HEIGHT = 96`.
   * Conversions (single source of truth in `GridManager`):
     * `world_to_cell(pos: Vector3) -> Vector2i`: `Vector2i(int(floor(pos.x / 2.0)), int(floor(pos.z / 2.0)))`
     * `cell_to_world(cell: Vector2i) -> Vector3`: `Vector3((cell.x + 0.5) * 2.0, 0.0, (cell.y + 0.5) * 2.0)`
     * `footprint_to_world_center(origin: Vector2i, footprint: Vector2i) -> Vector3`: `Vector3((origin.x + footprint.x * 0.5) * 2.0, 0.0, (origin.y + footprint.y * 0.5) * 2.0)` — **MUST** be used for all building placement, ghost previews, range checks, and projectile origins so `2x2` structures (e.g., `Slayer's Guild`) align cleanly to the grid.

---

## 3. Complete Game Design Specification

### 3.1 Factions, Roles & Win Conditions
There are two teams: `Team.HUMAN (0)` and `Team.VAMPIRE (1)`.

1. **Human Team (`Team.HUMAN`):**
   * **Human (Builder):** Each Human player's primary unit (Hotkey `1`). Fast, fragile builder/harvester with defensive escape and fortification abilities. **If a player's Human unit dies, that player is immediately converted into a Familiar on `Team.VAMPIRE`.**
   * **Vampire Slayer:** Optional late-game combat hero recruited from a player's **Slayer's Guild** (max `1` per Human player, Hotkey `2`). Capable of rooting and killing fleeing Vampires. If a Slayer dies, the Human does **not** convert; the Slayer can be re-recruited after a `30s` cooldown.
   * **Shared Vision:** All Humans, Slayers, and Human buildings share vision with every member of `Team.HUMAN`.

2. **Vampire Team (`Team.VAMPIRE`):**
   * **Elder Vampire (Alpha):** Players who start on the Vampire team. High base stats, melee siege predator, scales from Level `1` to `10` with `Q/W/E/R` abilities and Blood Sanctum Shop upgrades. **Permanent death** upon dying.
   * **Familiar (Converted Human):** Spawned at the Blood Sanctum whenever a Human is killed. Starts at ~75% of Elder Vampire base stats, has its own full Level `1–10` progression, `Q/W/E/R` abilities (ranged harass, siege shield, tracking, and Dark Ascension ultimate), and full access to the Blood Sanctum Shop.
   * **Blood Pact Respawn Rule:**
     * While `alive_elder_vampires > 0`, a slain Familiar automatically respawns at the Blood Sanctum after `15.0 + 3.0 * level` seconds (preserving their Level, XP, Gold, and Shop Upgrades).
     * The instant `alive_elder_vampires == 0`, the **Blood Pact Shatters** (server broadcasts dramatic banner + audio cue): Familiar respawning is permanently disabled, and any Familiars currently awaiting respawn are permanently eliminated.
   * **Shared Vision:** All Elder Vampires, Familiars, and Blood Wards share vision with every member of `Team.VAMPIRE`.

3. **Conversion Cleanup Rule (Anti-Exploit):**
   * When a Human dies and converts to a Familiar:
     1. Their Vampire Slayer (if alive) is immediately despawned.
     2. All buildings owned by that Human immediately collapse/despawn (spawning crumble VFX, granting **no** extra destruction gold to Vampires).
     3. The player's team switches to `Team.VAMPIRE`, resources reset to `0 Lumber / 25 Starter Gold`, and their **Familiar** spawns immediately at the Blood Sanctum (`2.0s` spawn invulnerability).
     4. Server re-evaluates win conditions (`alive_humans == 0`).

4. **Team Assignment Rules (Lobby → Match Start):**
   * Players choose preferred team: `HUMAN`, `VAMPIRE`, or `AUTO`.
   * When Host starts a match with `N` players (`N >= 2`):
     * Target Elder Vampire count: `1` for `2–5` players, `2` for `6–10` players.
     * If fewer players selected `VAMPIRE` than target, server promotes random `AUTO` players (or random `HUMAN` players if none picked `AUTO`).
     * **Solo Dev Mode (`N == 1`):** Host is allowed to start alone for testing; spawns as whichever team they chose, and debug hotkeys (`F5` spawn dummy Human, `F6` spawn dummy Vampire, `F7` add 500 Lumber/Gold, `F8` skip Headstart) are active when `OS.is_debug_build()`.

---

### 3.2 Match Lifecycle State Machine
Managed exclusively by `GameManager` on the Server and replicated to all clients via `rpc_match_state_changed`.

```text
[MAIN_MENU] -> [LOBBY] -> [LOADING] -> [HEADSTART] -> [HUNT] -> [MATCH_OVER]
                                                                     |
                                                               (Return to Lobby)
```

| State | Duration / Trigger | Server Behavior |
| :--- | :--- | :--- |
| `LOBBY` | Until Host clicks Start | Players join, select team/preferred color, Host configures `headstart_seconds` (`30 / 45 / 60`, default `45`). |
| `LOADING` | Until all peers call `rpc_notify_scene_loaded` (max `15s` timeout) | All peers load `GameWorld.tscn` and build the deterministic map from `MapBlueprint`. Inputs locked. |
| `HEADSTART` | Configurable (`45s` default) | Humans spawn on the Central Ring pads and scatter to claim pockets, chop trees, and build starter walls. Elder Vampires spawn inside the **Blood Sanctum** with **Sanctum Gates** locked (`AStarGrid2D` solid). Vampires can move inside the Sanctum and view shop/abilities. Countdown sting plays at `5..4..3..2..1`. |
| `HUNT` | Until win condition met | At `timer == 0`: Sanctum Gates despawn (cells opened in `GridManager`), global siren sounds, Vampire hunt begins. Economy ticks (`1.0s`), combat, conversions, and win checks run continuously. |
| `MATCH_OVER` | Until Host clicks Return to Lobby | Triggered immediately when `alive_humans == 0` (Vampire Victory) or `alive_elder_vampires == 0 and alive_familiars == 0` (Human Victory). Inputs locked, scoreboard displayed (Kills, Conversions, Buildings Destroyed, Gold Earned, Survival Time). |

---

### 3.3 Unit & Hero Specifications

#### Base Stat Table
| Unit | Team | Base HP | HP/Lvl | Armor | Move Speed | Attack Dmg | Dmg/Lvl | Range | Atk CD | Vision | Radius |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Human (Builder)** | Human | `150` | `0` | `0` | `6.2 m/s` | `10` | `0` | `2.0m` | `1.2s` | `14m` | `0.6m` |
| **Vampire Slayer** | Human | `420` | `0` | `3` | `6.8 m/s` | `38` | `0` | `9.0m` | `0.8s` | `16m` | `0.65m` |
| **Elder Vampire** | Vampire | `650` | `+90` | `3` | `7.0 m/s` | `35` | `+8` | `2.2m` | `1.0s` | `16m` | `0.75m` |
| **Familiar** | Vampire | `480` | `+75` | `2` | `6.7 m/s` | `26` | `+7` | `2.2m` | `0.95s` | `15m` | `0.65m` |

* **Damage Mitigation Formula (Unified for Units & Buildings):**
  $$\text{final\_damage} = \text{max}\left(1.0,\ \text{raw\_damage} \times \frac{100.0}{100.0 + 6.0 \times \text{armor}}\right)$$
* **Passive HP Regeneration:**
  * Human: `+1.0 HP/s` | Slayer: `+3.0 HP/s`
  * Elder Vampire: `+4.0 HP/s` (`+60.0 HP/s` inside Blood Sanctum radius `10m`)
  * Familiar: `+3.0 HP/s` (`+50.0 HP/s` inside Blood Sanctum radius `10m`)

#### Vampire & Familiar Leveling System (Levels 1–10)
* XP required to reach next level: `xp_required(level) = 100 * level` (Lv 1→2: `100`, Lv 2→3: `200`, ..., Lv 9→10: `900`).
* On level-up:
  * Increase `max_hp` by `hp_per_level` and heal by `hp_per_level`.
  * Increase `base_damage` by `damage_per_level`.
  * Grant `+1 skill_point`.
  * Auto-unlock Rank 1 of `Q` at Level 1. Players can spend skill points via `Ctrl+Q/W/E/R` or clicking the `+` icon on the HUD (`Q/W/E` max Rank 3; `R` unlocks at Level 4, max Rank 2 at Level 7).

---

### 3.4 Complete `Q/W/E/R` Ability Kits

#### A. Human (Builder) — All 4 Unlocked Immediately
| Slot | Name | Target | CD | Effect |
| :---: | :--- | :--- | :---: | :--- |
| **Q** | **Blink Step** | Point (`8m`) | `14s` | Teleports Human to the nearest walkable cell in `walk_grid` up to `8m` toward cursor. **Boundary Rule:** Grid ray-check **allows** crossing `BUILDING` cells (hopping your own wall) but **blocks** crossing `CLIFF` or locked `SANCTUM_GATE` cells (clamps before the cliff/gate). |
| **W** | **Emergency Repair** | Friendly Building (`8m`) | `18s` | Instantly restores `150 HP` to target friendly structure and doubles repair rate for `4.0s`. |
| **E** | **Silver Flare** | Point (`24m`) | `25s` | Launches a flare revealing a `12m` radius for `6.0s` (reveals Vampires in Mist Form). |
| **R** | **Sanctuary Ward** | Friendly Building (`10m`) | `60s` | Renders target friendly Wall or Tower **invulnerable** for `3.0s` (golden barrier VFX). |

#### B. Vampire Slayer (Recruitable Human Hero) — All 4 Unlocked Immediately
| Slot | Name | Target | CD | Effect |
| :---: | :--- | :--- | :---: | :--- |
| **Q** | **Silver Volley** | Direction (`12m`) | `6s` | Fires a fast piercing silver bolt dealing `95` damage (`+25` bonus vs Mist Form) to all Vampire-team units in a line. |
| **W** | **Silver Net** | Unit (`10m`) | `14s` | Launches a homing net that **roots** target Vampire/Familiar for `2.0s` (prevents movement and dashes; deals `40` damage). |
| **E** | **Hunter's Dash** | Direction (`6m`) | `10s` | Quick roll/dash + grants `+25%` move speed for `2.0s`. |
| **R** | **Stake of Dawn** | Unit (`8m`) | `35s` | Fires an execution bolt dealing `140` + `25%` of target's **missing HP** as damage. |

#### C. Elder Vampire (Scales Ranks 1–3; `R` Ranks 1–2)
| Slot | Name | Target | CD | Effect (Rank 1 / Rank 2 / Rank 3) |
| :---: | :--- | :--- | :---: | :--- |
| **Q** | **Shadow Strike** | Direction (`8m`) | `9s / 8s / 7s` | Dashes rapidly through units (stops at walls/cliffs), dealing `60 / 95 / 135` damage to the first enemy unit or building struck. |
| **W** | **Sanguine Cleave** | Instant (`4.5m` AoE) | `10s / 9s / 8s` | Blood shockwave dealing `55 / 90 / 130` damage (`1.5x` bonus vs Buildings) and healing self for `30%` of damage dealt. |
| **E** | **Mist Form** | Instant | `16s / 14s / 12s` | Becomes ethereal for `2.5s / 3.0s / 3.5s`: `+40%` move speed, `50%` damage reduction, ignores unit collision, cannot attack or cast. |
| **R** | **Blood Frenzy** *(Lv 4)* | Instant | `45s / 35s` | For `7.0s / 9.0s`: `+60% / +80%` attack speed, `+30% / +40%` lifesteal, `+25%` move speed, crimson aura VFX. |

#### D. Familiar (Converted Human — Scales Ranks 1–3; `R` Ranks 1–2)
| Slot | Name | Target | CD | Effect (Rank 1 / Rank 2 / Rank 3) |
| :---: | :--- | :--- | :---: | :--- |
| **Q** | **Dark Bolt** | Direction (`11m`) | `6s / 5.5s / 5s` | Fires a shadow projectile dealing `50 / 80 / 115` damage to first enemy unit/building hit and slowing units by `30%` for `2.0s`. |
| **W** | **Siphon Barrier** | Instant | `12s / 11s / 10s` | Grants a `100 / 160 / 230` HP shield for `4.0s`; next `3` melee attacks deal `+35 / +55 / +80` bonus damage to buildings and heal for `50%` of bonus damage. |
| **E** | **Blood Scent** | Instant | `18s / 15s / 12s` | Reveals a directional pulse on the minimap & world toward the nearest Human for `4.0s`, plus `+25% / +35% / +45%` move speed and `+6m` vision radius for `4.0s`. |
| **R** | **Dark Ascension** *(Lv 4)* | Instant | `50s / 40s` | Ascends into full vampiric form for `8.0s / 10.0s`: `+40% / +55%` attack damage, `+30%` temporary Max HP (healed), `+35%` attack speed, wings/crimson VFX. |

---

### 3.5 Economy, Buildings & Blood Sanctum Shop

#### A. Human Economy & Resources
* **Starting Resources:** `50 Lumber`, `0 Gold`.
* **Manual Tree Harvesting:** Right-clicking any `TREE` cell moves the Human adjacent to it and automatically awards `+5 Lumber` every `1.0s`. Trees are **indestructible**.
* **Automated Lumber:** Placing a **Woodcutter's Hut** within `3 cells` (`6.0m`) of any `TREE` cell passively generates Lumber every `1.0s` (no micro-management required; shows a looping animated worker/sawmill visual).
* **Slow Gold Ramp-Up:** Humans start with `0 Gold/s` and must upgrade their Economy chain (**Tent → Cottage → Manor → Treasury**) to unlock real Gold income, creating the signature Vampirism Fire risk/reward tension between greedy economy and defensive walls.
* **Repair:** Right-clicking a damaged friendly building moves the Human within `3.5m` and repairs `35 HP/s` at a cost of `1 Lumber` per `15 HP` repaired.
* **Salvage (Sell):** Players can sell their own buildings for a `50%` Lumber + Gold refund. **Anti-Deny & Mid-Upgrade Rules:** Selling is disabled for `5.0s` after the building takes damage AND disabled while a building is mid-upgrade (`3.0s`). If a building is destroyed mid-upgrade, the upgrade cancels with no refund.
* **Per-Player Build Limits (`limit_group`):** Enforced across all buildings sharing a `limit_group` so upgrading a building never bypasses the cap:
  * `econ_house` (`Tent → Cottage → Manor → Treasury`): **Max `2`** per Human (prevents Cottage spam and preserves the slow Gold ramp-up).
  * `lumber_mill` (`Woodcutter's Hut → Sawmill`): **Max `4`** per Human.
  * `watchtower` (`Watchtower`): **Max `2`** per Human (prevents global Sun Flare spam).
  * `slayer_guild` (`Slayer's Guild`): **Max `1`** per Human.
* **Human Kill Bounties:**
  * Slaying a **Familiar:** `+40 Gold` to killer + `+15 Gold` to all other Humans (`10s` per-target anti-feed cooldown).
  * Slaying an **Elder Vampire:** `+150 Gold` to killer + `+50 Gold` to all other Humans.

#### B. Complete Human Building Tech Tree (All `1x1` cell = `2m x 2m`, except `Slayer's Guild` = `2x2`)
| ID | Name | Cat | Hotkey | Cost (L / G) | HP | Arm | Vision | Special / Income / Combat | Upgrades To | Vamp Gold Cap / Kill |
| :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :--- | :--- | :---: |
| `wall_t1` | Wooden Palisade | Defense | `1` | `15 / 0` | `300` | `1` | `8m` | Blocker | `wall_t2` | `15 / 10` |
| `wall_t2` | Stone Wall | Defense | — | `60 / 5` | `850` | `3` | `8m` | Blocker | `wall_t3` | `40 / 25` |
| `wall_t3` | Silver Wall | Defense | — | `160 / 35` | `2200` | `6` | `10m` | Reflects `8` dmg to melee attackers | — | `80 / 50` |
| `tower_t1` | Arrow Tower | Defense | `2` | `35 / 0` | `200` | `1` | `14m` | `18 dmg`, `1.1s` CD, `12m` range | `tower_t2` | `25 / 15` |
| `tower_t2` | Crossbow Bastion | Defense | — | `100 / 15` | `450` | `3` | `16m` | `45 dmg`, `0.9s` CD, `14m` range | `tower_t3` | `55 / 35` |
| `tower_t3` | Silver Sun Spire | Defense | — | `220 / 65` | `800` | `5` | `18m` | `110 dmg`, `0.85s` CD, `16m` range, **True Sight** | — | `100 / 65` |
| `tower_frost` | Frost Brazier | Defense | `3` | `70 / 10` | `250` | `2` | `14m` | `12 dmg`, `1.2s` CD, `12m` range, **35% Slow (2.5s)** | — | `45 / 30` |
| `watchtower` | Watchtower | Utility | `4` | `50 / 5` | `200` | `1` | `22m` | Active **Sun Flare** (`45s` CD, `16m` global reveal for `6s`) | — | `35 / 20` |
| `lumber_t1` | Woodcutter's Hut | Economy | `5` | `40 / 0` | `180` | `0` | `10m` | Must be ≤3 cells from Tree. `+6 Lumber/s` | `lumber_t2` | `30 / 20` |
| `lumber_t2` | Sawmill | Economy | — | `120 / 10` | `380` | `2` | `12m` | `+16 Lumber/s` | — | `60 / 40` |
| `econ_t1` | Tent | Economy | `6` | `20 / 0` | `150` | `0` | `10m` | Starter house (`+2 Lumber/s`, `0 Gold/s`) | `econ_t2` | `20 / 10` |
| `econ_t2` | Cottage | Economy | — | `60 / 0` | `300` | `1` | `10m` | `+0.25 Gold/s` (`+1 Gold` every `4s`) | `econ_t3` | `40 / 25` |
| `econ_t3` | Manor | Economy | — | `150 / 15` | `550` | `2` | `12m` | `+0.75 Gold/s` (`+3 Gold` every `4s`) | `econ_t4` | `75 / 45` |
| `econ_t4` | Treasury | Economy | — | `300 / 60` | `900` | `4` | `14m` | `+2.5 Gold/s` | — | `120 / 80` |
| `slayer_guild` | Slayer's Guild (`2x2`) | Offense | `7` | `200 / 80` | `600` | `3` | `14m` | Limit 1/player. Recruits **Vampire Slayer** (`100 L / 75 G`, `30s` re-recruit CD) | — | `110 / 70` |

*Note on Upgrades:* Upgrades happen **in-place** over `3.0s` (cost deducted immediately; HP scales proportionally on completion; only 1 active upgrade per building at a time; Sell disabled during upgrade). Build construction is instant-start (`10%` starting HP rising to `100%` over `2.0s` automatically, or instant for `wall_t1` at `1.0s` so panic-walling feels crisp!).

#### B2. Slayer Armory (Late-Game Human Gold Sink & Slayer Scaling)
Inside the `Slayer's Guild` inspector panel, Humans can purchase permanent Gold upgrades (reusing `ShopUpgradeData`) that apply immediately to their living Vampire Slayer and **persist across re-recruits**, keeping the Slayer lethal against Level 10 upgraded Elder Vampires:

| ID | Name | Max Rank | Gold Cost per Rank | Effect per Rank |
| :--- | :--- | :---: | :--- | :--- |
| `slayer_bolts` | Silvered Bolts | `5` | `40, 70, 110, 160, 220` | `+16` Attack Damage |
| `slayer_plate` | Inquisitor Plate | `5` | `40, 70, 110, 160, 220` | `+140` Max HP & `+2` Armor |
| `slayer_boots` | Hunter Boots | `3` | `50, 100, 160` | `+0.6 m/s` Move Speed |

#### C. Vampire & Familiar Economy and Blood Sanctum Shop
* **Starting Gold:** Elder Vampires start with `0 Gold`; newly converted Familiars start with `25 Gold`.
* **Combat Income:**
  * Damaging Human buildings: `+1 Gold` and `+2 XP` per `30` damage dealt (capped at `building.vampire_gold_cap` to prevent repair-farming exploits).
  * Destroying a Human building: `building.vampire_kill_gold` + `1.5x` XP.
  * Killing a Human (Conversion): `+100 Gold` & `+200 XP` to killer (`+30 Gold` & `+75 XP` assist to Vampire teammates within `20m`).
  * Killing a Vampire Slayer: `+60 Gold` & `+120 XP`.
* **Blood Sanctum Shop** (Press `P` or click Sanctum Altar when within `14m` of map center `(96, 96)`):

| ID | Name | Type | Max Rank | Gold Cost per Rank | Effect per Rank |
| :--- | :--- | :--- | :---: | :--- | :--- |
| `claws` | Claws of Ruin | Permanent | `5` | `40, 70, 110, 160, 220` | `+12` Attack Damage |
| `carapace` | Sanguine Carapace | Permanent | `5` | `40, 70, 110, 160, 220` | `+120` Max HP & `+2` Armor |
| `boots` | Shadowstep Boots | Permanent | `3` | `50, 100, 160` | `+0.8 m/s` Move Speed |
| `siege_fangs` | Siege Fangs | Permanent | `5` | `45, 80, 120, 170, 230` | `+20%` Bonus Damage vs Buildings |
| `blood_vial` | Blood Vial | Consumable (`30s` CD) | — | `35` | Restores `40%` Max HP over `4.0s` |
| `blood_ward` | Blood Ward | Consumable (`45s` CD) | — | `25` | Places a `100 HP` ward at current pos revealing `14m` for `90s` |

---

### 3.6 Controls & Camera ("League of Legends" Feel)
* **Camera (`IsometricCamera.gd`):**
  * Fixed yaw (`0°`), pitch `-52°`, FOV `42°`, height clamped between `18.0m` (zoomed in) and `34.0m` (zoomed out).
  * **Pan:** Arrow Keys OR mouse cursor within `20px` of viewport edges (toggleable edge-pan option in settings, enabled by default).
  * **Center/Lock:** Hold `Spacebar` to follow currently selected hero; tap `Spacebar` to snap camera; press `Y` to toggle camera lock.
  * **Zoom:** Mouse Wheel Up/Down smoothly interpolates height.
  * **Clamping:** Camera target XZ is strictly clamped inside `[8.0, 184.0]`.
* **Unit & Base Controls:**
  * **Right-Click (Context-Sensitive):**
    * Ground → Move (spawns green chevron click VFX locally immediately).
    * Enemy Unit / Enemy Building → Attack (red target VFX; if walled off, Vampires auto-trigger Siege Pathing).
    * Tree (Human only) → Move adjacent & Harvest Lumber.
    * Damaged Friendly Building (Human only) → Move adjacent & Repair.
  * **Left-Click:** Select friendly unit or building (shows Info/Upgrade/Sell panel); confirm active Build Ghost placement or targeted Ability cast.
  * **`1` / `2`:** Select Human Builder (`1`) or Vampire Slayer (`2`). For Vampires, `1` selects their Elder Vampire / Familiar.
  * **`Q` / `W` / `E` / `R`:** Cast abilities (smart-cast on press toward cursor for Direction/Point abilities, or click-to-confirm toggle; **default: quick-cast toward mouse cursor** for maximum LoL responsiveness!).
  * **`Ctrl + Q/W/E/R`:** Level up ability (Vampires/Familiars).
  * **`B`:** Toggle Build Menu (Humans only); `1–7` selects starter building ghost while menu is open.
  * **`P`:** Toggle Blood Sanctum Shop (Vampires/Familiars only).
  * **`U`:** Upgrade selected building (if upgradeable).
  * **`Delete`:** Salvage/Sell selected building.
  * **`A` + Left-Click:** Attack-Move toward ground point.
  * **`S`:** Stop current action.
  * **`Esc` / Right-Click:** Cancel active Build Ghost or targeting mode.

---

## 4. Handcrafted Map Architecture (`MapBlueprint` & `GridManager`)

### 4.1 Deterministic `96 x 96` Grid Map (`192m x 192m`)
Rather than hand-sculpting a `.tscn` file where cliffs drift out of sync with pathfinding, the entire fixed map is defined in **`res://scripts/systems/MapBlueprint.gd`** as a deterministic layout builder that populates a `96x96` `PackedByteArray` of cell types and spawns matching 3D geometry (greybox blocks in Slices 1–8; Quaternius/KayKit models in Slice 9).

#### Cell Type Enum (`GridManager.CellType`)
```gdscript
enum CellType {
    GROUND = 0,          # Walkable, buildable
    CLIFF = 1,           # Unwalkable, unbuildable, blocks line of sight (future)
    TREE = 2,            # Unwalkable, unbuildable, indestructible, harvestable by Humans
    NO_BUILD = 3,        # Walkable, UNBUILDABLE (roads, central plaza, pocket thresholds)
    SANCTUM_FLOOR = 4,   # Walkable, unbuildable, heals Vampire team rapidly
    SANCTUM_GATE = 5,    # Unwalkable during HEADSTART; converts to NO_BUILD when HUNT begins
    BUILDING = 6,        # Occupied by a player-placed building
}
```

### 4.2 Spatial Layout Specification (Symmetric & Handcrafted)
Coordinates are in grid cells `(0..95, 0..95)`, center at `(48, 48)`:
1. **Outer Map Boundary:** `CLIFF` border `3` cells thick around all edges (`x < 3`, `x > 92`, `y < 3`, `y > 92`).
2. **Central Blood Sanctum (`x: 42..53, y: 42..53`):**
   * Enclosed by a `CLIFF` / stone ring (`1` cell thick) with **4 exits** (`2` cells wide each at N `(47..48, 42)`, S `(47..48, 53)`, E `(53, 47..48)`, W `(42, 47..48)`) filled with `SANCTUM_GATE`.
   * Interior filled with `SANCTUM_FLOOR`; Vampire Shop Altar prop at `(48, 48)`.
   * Surrounding `NO_BUILD` buffer zone (`x: 36..59, y: 36..59`) prevents Humans from walling off the Sanctum exits!
3. **Human Starting Spawn Pads (`8` pads on the Central Ring, radius `14` cells from center):**
   * Located at `(48, 34)`, `(48, 62)`, `(34, 48)`, `(62, 48)`, `(38, 38)`, `(58, 38)`, `(38, 58)`, `(58, 58)` — all `NO_BUILD` plaza tiles so Humans can immediately scatter in any direction.
4. **8 Handcrafted Base Pockets (1 per compass sector — N, NE, E, SE, S, SW, W, NW):**
   * Each pocket is defined by a structured dictionary in `MapBlueprint.gd` with `name`, `archetype`, `rect`, `chokes`, `trees`, `sample`, and `throat`.
   * **Tight defensive coves:** `NW Raven Cove` (2-cell south choke), `W Briar Pinch` (1-cell east choke), `SE Thorn Nest` (2-cell north choke). Compact interiors with trees tucked in the back corner.
   * **Gauntlet pockets:** `N Moonwell` (curved approach into a 2-cell choke), `NE Ashen L` and `SW Widow Bend` (L-shaped 2-cell corridors ideal for wall-and-tower crossfire).
   * **Eco pockets:** `E Twin Gate` (dual choke: 3-cell west + 2-cell south, large interior) and `S Harvest Basin` (wide 4-cell north choke). Abundant tree groves and room for farms plus a `2x2` `Slayer's Guild`.
   * Every pocket choke is `GROUND` so walls snap flush with the cliffs, with `NO_BUILD` road tiles directly outside on the canyon approach.
5. **Canyon Roads, Ambush Intersections & High-Risk Groves:**
   * Winding `NO_BUILD` cliff canyons connect the Sanctum plaza to every pocket, with widened ambush disks at mid-map junctions.
   * High-risk tree groves sit in small buildable clearings off the main roads, rewarding greedy lumber during `HEADSTART`.
   * Playable cells stay on the `Y = 0` plane. Visual height comes from terraced multi-tier cliffs, raised perimeter ridges, canyon overlooks, road/moss/stone ground tiles, and a Blood Sanctum basin/dais.

### 4.3 `GridManager` Responsibilities
* Maintains `cells: PackedByteArray` (`96 * 96`), `building_occupancy: Dictionary` (`Vector2i -> int` building_id), and `tree_positions: Array[Vector2i]`.
* Provides authoritative validation:
  ```gdscript
  func can_place_building(building_id: String, origin_cell: Vector2i, builder_pos: Vector3, units: Array) -> Dictionary:
      # Returns { "ok": bool, "reason": String }
      # Checks:
      # 1. All footprint cells in bounds and CellType.GROUND
      # 2. Not occupied in building_occupancy
      # 3. Distance from builder_pos to footprint center <= BUILD_RANGE (6.5m)
      # 4. No living unit currently overlapping any footprint cell
      # 5. If data.requires_tree_nearby: at least 1 TREE cell within Chebyshev distance <= 3
  ```
* Provides `open_sanctum_gates()` (flips all `SANCTUM_GATE` cells to `NO_BUILD`, updates `AStarGrid2D`, removes gate meshes/colliders).

---

## 5. Pathfinding & Movement Architecture (`AStarGrid2D` + Siege Pathing)

### 5.1 Why `AStarGrid2D` Beats `NavigationRegion3D` Here
* Zero async baking latency (`0.001ms` update on build/destroy).
* Exact 1:1 parity with `GridManager` cells.
* `DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES` completely eliminates diagonal wall-slipping exploits.
* Enables deterministic **Siege Pathing** for Vampires and Familiars.

### 5.2 Dual-Grid Siege Pathing Algorithm (`PathfindingManager.gd`)
Maintain two `AStarGrid2D` instances (`96x96`, `cell_size = Vector2(2.0, 2.0)`, `diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES`):
1. **`walk_grid`:**
   * Solid (`true`): `CLIFF`, `TREE`, `SANCTUM_GATE` (during Headstart), `BUILDING`.
   * Passable (`false`): `GROUND`, `NO_BUILD`, `SANCTUM_FLOOR`.
2. **`siege_grid`:**
   * Solid (`true`): `CLIFF`, `TREE`, `SANCTUM_GATE` (during Headstart).
   * Passable with **high weight (`40.0`)**: `BUILDING` (destructible Human walls/structures).
   * Passable with normal weight (`1.0`): `GROUND`, `NO_BUILD`, `SANCTUM_FLOOR`.

#### Path Request Logic (Server-Side)
```gdscript
func find_unit_path(start_pos: Vector3, target_pos: Vector3, allow_siege: bool) -> Dictionary:
    # Returns { "waypoints": PackedVector3Array, "blocking_building_id": int }
    var start_cell := grid_manager.world_to_cell(start_pos)
    var target_cell := grid_manager.world_to_cell(target_pos)
    # Clamp target_cell to nearest non-cliff/non-tree cell if player clicked a cliff
    target_cell = _find_nearest_open_cell(target_cell, allow_siege)

    # 1. Try normal unobstructed path first
    var id_path: Array[Vector2i] = walk_grid.get_id_path(start_cell, target_cell)
    if not id_path.is_empty():
        return {
            "waypoints": _smooth_path(id_path),
            "blocking_building_id": -1
        }

    # 2. If blocked and unit is Vampire/Familiar (allow_siege == true):
    if allow_siege:
        var siege_path: Array[Vector2i] = siege_grid.get_id_path(start_cell, target_cell)
        var approach_cells: Array[Vector2i] = []
        for cell in siege_path:
            if grid_manager.has_building_at(cell):
                return {
                    "waypoints": _smooth_path(approach_cells),
                    "blocking_building_id": grid_manager.get_building_id_at(cell)
                }
            approach_cells.append(cell)

    # 3. Fallback: walk to closest reachable cell on walk_grid (partial path)
    var partial := walk_grid.get_id_path(start_cell, target_cell, true) # allow_partial_path = true
    return {
        "waypoints": _smooth_path(partial),
        "blocking_building_id": -1
    }
```
* **Result:** When a Vampire right-clicks a Human hiding behind a walled pocket, the Vampire smoothly runs straight to the wall blocking the pocket and automatically begins attacking that wall!
* **Adjacent Siege Start Rule:** If a Vampire is already standing adjacent to the blocking wall, `approach_cells` will contain only `start_cell` (or be empty). `UnitController` MUST still enter `ATTACKING_BUILDING` targeting `blocking_building_id` whenever `blocking_building_id != -1`, regardless of waypoint length.
* **Line-of-Sight Path Smoothing (`_smooth_path`):** Simple greedy ray-walk (Bresenham supercover on `walk_grid`) skips intermediate colinear/diagonal staircase grid points so units move smoothly in straight lines like *League of Legends*.
* **Dynamic Repathing:** When a building is placed or destroyed, `GridManager` emits `grid_changed(cell)`. Active moving units whose remaining path intersects `cell` (or within 2 cells) automatically re-query `find_unit_path` on the next physics tick.
* **Unit Separation:** During `_physics_process` on the Server, each unit applies a soft repulsion vector from other nearby units (`distance < r1 + r2`, skipped if unit is in `Mist Form`) and clamps final XZ coordinates so it never penetrates a solid grid cell.

---

## 6. Multiplayer & Networking Architecture

### 6.1 Host-Authoritative Listen Server & Transport Abstraction
* **Peer ID `1`** is always the authoritative Server + local Host player.
* **`NetworkManager.gd` (Autoload)** wraps peer creation behind clean methods:
  * `host_enet(port: int = 7777, max_players: int = 8)`
  * `join_enet(ip: String, port: int = 7777)`
  * *(Slice 9)* `host_eos_lobby()` / `join_eos_lobby(code: String)`
  * `disconnect_session()`
* Gameplay systems (`GameManager`, `UnitController`, `BuildingManager`) **only** talk to Godot's `multiplayer` API (`multiplayer.is_server()`, `multiplayer.get_unique_id()`, `@rpc`), so swapping ENet for EOSG in Slice 9 requires **zero** gameplay changes.

### 6.2 Canonical `GameWorld.tscn` Scene Tree
Every peer MUST share this exact hierarchy so RPC node paths always match:

```text
GameWorld (Node3D, GameWorld.gd)
├── WorldEnvironment
├── DirectionalLight3D
├── IsometricCamera (Node3D, IsometricCamera.gd)
│   └── Camera3D
├── MapRoot (Node3D)               # Procedural terrain, cliffs, trees, sanctum gates (uses WorldFog.gdshader)
├── Systems (Node)
│   ├── GridManager (GridManager.gd)
│   ├── PathfindingManager (PathfindingManager.gd)
│   ├── BuildingManager (BuildingManager.gd)
│   ├── EconomyManager (EconomyManager.gd)
│   ├── CombatManager (CombatManager.gd)
│   ├── AbilityManager (AbilityManager.gd)
│   ├── FogOfWarManager (FogOfWarManager.gd)
│   ├── BotManager (BotManager.gd)
│   └── DayNightManager (DayNightManager.gd)
├── Units (Node3D)                 # Spawned via UnitSpawner (MultiplayerSpawner)
├── UnitSpawner (MultiplayerSpawner)
├── Buildings (Node3D)             # Synced via BuildingManager RPCs (deterministic "Bldg_<id>")
├── VFX (Node3D)                   # Client-local projectiles, click rings, ability effects
└── UI (CanvasLayer)
    └── HUD (HUD.tscn)             # Resources, Unit Portrait, Q/W/E/R bar, BuildMenu, Shop, Minimap
```

### 6.3 Match Start Ready-Handshake Protocol (Prevents Load Race)
1. Host clicks **Start Match** in `Lobby.tscn`.
2. Server locks lobby, runs team assignment, builds `match_config: Dictionary` (`{ "players": ..., "headstart_sec": 45, "map_seed": 1 }`), and calls `GameManager.rpc_begin_loading.rpc(match_config)`.
3. Every peer (including Host) changes scene to `res://scenes/main/GameWorld.tscn`.
4. At the end of `GameWorld._ready()` (after `MapBlueprint` finishes building the map and `GridManager` initializes), each peer calls `GameManager.rpc_client_world_ready.rpc_id(1)`.
5. Server tracks `ready_peers: Dictionary`. Once all connected peers report ready (or `15.0s` timeout), Server spawns all Human units & Elder Vampire units, broadcasts initial resources, and enters `MatchState.HEADSTART`.

### 6.4 Entity Synchronization Matrix
| Entity Type | Mechanism | Update Rate | Notes |
| :--- | :--- | :---: | :--- |
| **Units** (Humans, Slayers, Vampires, Familiars) | `MultiplayerSpawner` + `MultiplayerSynchronizer` (`public_visibility = false`) | `20 Hz` (`replication_interval = 0.05`) | Syncs `net_pos`, `net_yaw`, `hp`, `max_hp`, `level`, `anim_state`, `buff_flags`. Clients smoothly `lerp` visual child mesh toward `net_pos` at 60+ FPS. |
| **Buildings** | Reliable Event RPCs (`BuildingManager`) | On change only | `rpc_building_spawned`, `rpc_building_hp_updated`, `rpc_building_upgraded`, `rpc_building_removed`. Server sends full building snapshot on late-ready if needed. |
| **Projectiles & VFX** | One-shot Cosmetic RPCs (`CombatManager` / `AbilityManager`) | On cast/fire | Server computes hit delay (`dist / speed`) and applies damage authoritatively; clients animate visual projectile & hit sparks. |
| **Player Economy & Cooldowns** | Targeted Reliable RPCs (`rpc_id(peer_id, ...)`) | On change / `1 Hz` | Private data (your Lumber, Gold, XP, skill points, shop ranks) is sent only to your owning `peer_id` (plus public scoreboard stats). |
| **Match Timer & State** | Reliable Broadcast RPC (`GameManager`) | On transition + `1 Hz` sync | Keeps Headstart countdown and Match clock drift-free. |

### 6.5 Complete RPC Contract Table
All Client → Server RPCs use `@rpc("any_peer", "call_local", "reliable")` called via `.rpc_id(1, ...)`.
All Server → Client RPCs use `@rpc("authority", "call_local", "reliable")` (or `"unreliable_ordered"` for cosmetic VFX).

| Owner Node | RPC Name & Signature | Direction | Server Validation Rules |
| :--- | :--- | :---: | :--- |
| `GameManager` | `rpc_request_team_change(team: int)` | C → S | Only in `LOBBY`. Updates player preference, broadcasts lobby state. |
| `GameManager` | `rpc_client_world_ready()` | C → S | Only in `LOADING`. Marks `sender_id` ready; starts `HEADSTART` when all ready. |
| `GameManager` | `rpc_match_state_changed(state: int, timer: float, winner_team: int)` | S → All | Updates local HUD phase banner, timer, and end-game screen. |
| `UnitController` | `rpc_cmd_move(target_pos: Vector3, attack_move: bool)` | C → S | Verify `sender_id == owner_peer_id`, unit alive, match in `HEADSTART` or `HUNT`. |
| `UnitController` | `rpc_cmd_attack_unit(target_unit_id: int)` | C → S | Verify ownership, target alive & opposing team & currently visible to sender's team! |
| `UnitController` | `rpc_cmd_attack_building(building_id: int)` | C → S | Verify ownership, building exists & opposing team. |
| `UnitController` | `rpc_cmd_harvest_tree(tree_cell: Vector2i)` | C → S | Verify ownership, unit is `HUMAN`, `tree_cell` is `CellType.TREE`. |
| `UnitController` | `rpc_cmd_repair_building(building_id: int)` | C → S | Verify ownership, unit is `HUMAN`, building belongs to `Team.HUMAN` and `hp < max_hp`. |
| `UnitController` | `rpc_set_fog_visibility(is_visible: bool)` | S → Peer | Toggles `visual_root.visible` & snaps interpolation when re-appearing from Fog of War. |
| `BuildingManager` | `rpc_request_place_building(data_id: String, cell: Vector2i)` | C → S | Verify sender is `Team.HUMAN`, alive Human within `BUILD_RANGE` of `footprint_to_world_center`, `GridManager.can_place_building`, sufficient Lumber/Gold, `limit_group` cap (`econ_house <= 2`, `lumber_mill <= 4`, `watchtower <= 2`, `slayer_guild <= 1`). |
| `BuildingManager` | `rpc_request_upgrade_building(building_id: int)` | C → S | Verify sender owns building, not already upgrading, has `upgrade_to_id`, sufficient Lumber/Gold. |
| `BuildingManager` | `rpc_request_sell_building(building_id: int)` | C → S | Verify sender owns building, not mid-upgrade, `now - last_damaged_time >= 5.0`. Refunds 50% cost. |
| `BuildingManager` | `rpc_request_recruit_slayer(guild_id: int)` | C → S | Verify sender owns `slayer_guild`, no living Slayer, cooldown ready, sufficient `100 L / 75 G`. |
| `EconomyManager` | `rpc_request_buy_slayer_upgrade(upgrade_id: String)` | C → S | Verify sender is `Team.HUMAN`, owns a completed `slayer_guild`, rank below max, sufficient Gold. Persists across Slayer re-recruits. |
| `AbilityManager` | `rpc_request_cast_ability(unit_id: int, slot: int, target_pos: Vector3, target_id: int)` | C → S | Verify ownership, unit alive, ability unlocked (`rank >= 1`), off cooldown, not silenced/ethereal, target in range. |
| `AbilityManager` | `rpc_request_level_ability(unit_id: int, slot: int)` | C → S | Verify ownership, `skill_points > 0`, rank below max, `R` requires `level >= 4`. |
| `EconomyManager` | `rpc_request_buy_shop_item(upgrade_id: String)` | C → S | Verify sender is `Team.VAMPIRE`, unit alive within `14m` of Blood Sanctum, rank below max / off CD, sufficient Gold. |
| `CombatManager` | `rpc_spawn_projectile_vfx(from_pos: Vector3, to_pos: Vector3, duration: float, style: String)` | S → Vis | Purely cosmetic projectile flight + impact particle burst on clients. |

### 6.6 Disconnect & Host-Loss Handling
* **Client Disconnects Mid-Match:** Server removes the player's units/buildings cleanly (triggers win-condition check so matches never soft-lock waiting for a disconnected player!).
* **Host Disconnects:** `multiplayer.server_disconnected` fires on all clients → `NetworkManager` resets peer, loads `MainMenu.tscn`, and shows a clean `"Host disconnected from the match"` modal dialog.

---

## 7. Fog of War & Anti-Maphack Architecture

### 7.1 Server-Side Anti-Maphack (`FogOfWarManager.gd`)
Runs on the Server every `0.1s` (`10 Hz`):
1. Clears two `PackedByteArray` vision grids (`96 * 96`): `human_vision` and `vampire_vision`.
2. Stamps circular vision footprints onto `human_vision` for:
   * Every alive `Team.HUMAN` unit (`vision_radius`).
   * Every `Team.HUMAN` building (`data.vision_radius`).
   * Active `Silver Flare` / `Sun Flare` reveal zones.
3. Stamps circular vision footprints onto `vampire_vision` for:
   * Every alive `Team.VAMPIRE` unit (`vision_radius` + `Blood Scent` bonus).
   * Active `Blood Wards`.
4. **Unit Network Visibility Enforcement:**
   * For each Unit `u` belonging to Team `T`, let opposing team be `E = 1 - T`.
   * Check `can_see: bool = (vision_grid[E][u_cell] == 1)`.
   * Special check: If `u` is in `Mist Form`, `can_see` is only `true` if a `True Sight` source (`tower_t3` or `Silver Flare`) covers `u_cell`!
   * For every connected `peer_id` on Team `E`:
     * Call `u.synchronizer.set_visibility_for(peer_id, can_see)`.
     * If visibility changed since last tick, call `u.rpc_set_fog_visibility.rpc_id(peer_id, can_see)`.
   * For every `peer_id` on Team `T` (teammates): always `set_visibility_for(peer_id, true)`.
5. **Anti-Leak Invariants (Spawn-Flash, Radar Chase & VFX/SFX):**
   * **No Spawn Flash:** `MultiplayerSpawner` instantiates enemy `Unit` nodes on all clients even when `public_visibility = false`. Inside `UnitController._ready()`, default `visual_root.visible = (team == GameManager.local_team)` so newly spawned enemy units stay hidden until `rpc_set_fog_visibility(true)` arrives (and snap interpolation position on `false -> true` transitions).
   * **No Invisible Radar Chase:** If a chasing unit's `target_unit_id` re-enters Fog of War (`can_see == false`), `UnitController` MUST drop `target_unit_id`, walk to the target's last-known position, and return to `IDLE` rather than auto-tracking hidden enemies across the map.
   * **Vision-Filtered VFX & SFX:** `CombatManager` and `AbilityManager` MUST broadcast cosmetic ability/hit VFX & SFX only to peers whose team currently has vision of the event cell (`FogOfWarManager.send_rpc_to_seeing_peers(world_pos, callable)`), preventing players from seeing or hearing Vampires farming in the dark.
6. **Building Visibility Rule:**
   * Enemy buildings are hidden until their cell has been explored (`explored == 1`) by your team. Once explored, they remain visible under greyed-out shroud (standard RTS behavior) and update whenever re-seen.

### 7.2 Client-Side Visual Fog (`WorldFog.gdshader`) & Minimap
* Register a **Global Shader Parameter** in `Project Settings → Shader Globals`: `fog_tex` (`sampler2D`).
* Every client computes its **own team's** local `96x96` `Image` (`Image.FORMAT_RG8`) at `10 Hz` using only friendly units/buildings/flares that the client knows about (zero server bandwidth needed for the fog texture itself!):
  * `R` channel (`0..255`): Smoothly interpolated active vision (`255` = visible, `0` = unseen).
  * `G` channel (`0..255`): Persistent explored mask (`max(old_g, current_r)` — once explored, stays `255`!).
* Uploads via `fog_image_texture.update(fog_image)` (`<0.15ms` per tick) and binds it globally via `RenderingServer.global_shader_parameter_set("fog_tex", fog_image_texture)`.
* **Why NOT a flat ground plane?** A flat overlay at `y = 0.06` lets 3D cliffs, trees, and buildings poke through at full brightness. Instead, apply `WorldFog.gdshader` to the materials of **ground, cliffs, trees, and buildings** (using a helper `FogOfWarManager.apply_fog_shader(mesh_instance, base_color)` for Slice 1–8 greybox meshes and Slice 9 `.glb` meshes):
  ```glsl
  shader_type spatial;

  global uniform sampler2D fog_tex : filter_linear, repeat_disable;
  uniform vec4 base_color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
  uniform sampler2D albedo_tex : source_color, hint_default_white;
  uniform vec2 map_size = vec2(192.0, 192.0);
  varying vec3 world_pos;

  void vertex() {
      world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
  }

  void fragment() {
      vec2 uv = clamp(world_pos.xz / map_size, vec2(0.0), vec2(1.0));
      vec2 fg = texture(fog_tex, uv).rg;
      float active_vis = fg.r;
      float explored = fg.g;
      // Unexplored: 0.12 brightness; Explored shroud: 0.45 brightness; Active vision: 1.0 full
      float shroud_mult = mix(0.12, 0.45, explored);
      float vis_mult = mix(shroud_mult, 1.0, active_vis);
      vec3 tex_col = texture(albedo_tex, UV).rgb * base_color.rgb;
      ALBEDO = tex_col * vis_mult;
  }
  ```
* **`Minimap.tscn` (`Control`):** Draws static terrain base texture, layers friendly/visible-enemy dots, camera frustum rectangle, and overlays `fog_image_texture` with a matching 2D canvas shader! Left-clicking or dragging on the minimap moves the camera; right-clicking on the minimap issues a Move order to that world position.

---

## 8. Project Structure & Core Data Schemas

### 8.1 Canonical Directory Layout
```text
res://
├── project.godot
├── addons/                          # Slice 9: EOSG plugin (optional)
├── assets/
│   ├── models/                      # Slice 9: Quaternius & KayKit .glb files
│   ├── audio/                       # Slice 9: SFX (hits, build, siren, abilities)
│   └── shaders/
│       └── WorldFog.gdshader
├── scenes/
│   ├── main/
│   │   ├── MainMenu.tscn
│   │   ├── Lobby.tscn
│   │   └── GameWorld.tscn
│   ├── units/
│   │   └── Unit.tscn                # Unified parameterized unit scene (role configured at spawn)
│   ├── buildings/
│   │   └── Building.tscn            # Unified parameterized building scene (data_id configured at spawn)
│   └── ui/
│       ├── HUD.tscn
│       ├── BuildMenu.tscn
│       ├── BloodShop.tscn
│       ├── Minimap.tscn
│       └── EndGamePanel.tscn
└── scripts/
    ├── autoload/
    │   ├── GameDatabase.gd          # Single source of truth for all stats, buildings, abilities, shop
    │   ├── NetworkManager.gd        # ENet (Slices 0-8) + EOSG adapter (Slice 9)
    │   └── GameManager.gd           # Match state machine, player roster, win conditions, conversions
    ├── data/
    │   ├── UnitStatsData.gd         # class_name UnitStatsData extends Resource
    │   ├── BuildingData.gd          # class_name BuildingData extends Resource
    │   ├── AbilityData.gd           # class_name AbilityData extends Resource
    │   └── ShopUpgradeData.gd       # class_name ShopUpgradeData extends Resource
    ├── camera/
    │   └── IsometricCamera.gd
    ├── systems/
    │   ├── MapBlueprint.gd          # Deterministic 96x96 handcrafted map definition + greybox builder
    │   ├── GridManager.gd
    │   ├── PathfindingManager.gd    # Dual AStarGrid2D + Siege Pathing + Smoothing
    │   ├── BuildingManager.gd
    │   ├── EconomyManager.gd
    │   ├── CombatManager.gd
    │   ├── AbilityManager.gd
    │   ├── FogOfWarManager.gd
    │   ├── BotManager.gd
    │   └── DayNightManager.gd
    ├── entities/
    │   ├── UnitController.gd
    │   └── BuildingEntity.gd
    └── ui/
        ├── MainMenuUI.gd
        ├── LobbyUI.gd
        ├── HUDController.gd
        ├── BuildMenuUI.gd
        ├── BloodShopUI.gd
        └── MinimapUI.gd
```

> **Architectural Simplification for AI Reliability:** Notice there is ONE `Unit.tscn` (`UnitController.gd`) and ONE `Building.tscn` (`BuildingEntity.gd`), parameterized cleanly by `role_id` / `data_id` from `GameDatabase`. This eliminates duplicated inheritance bugs across 20 nearly identical scene files while Slice 9 easily attaches different `.glb` visual models per `role_id` / `data_id`!

### 8.2 Exact Typed Data Schemas (`res://scripts/data/`)

#### `BuildingData.gd`
```gdscript
class_name BuildingData
extends Resource

enum Category { DEFENSE, ECONOMY, UTILITY, OFFENSE }

var id: String = ""
var display_name: String = ""
var category: Category = Category.DEFENSE
var hotkey: String = ""
var footprint: Vector2i = Vector2i(1, 1)
var lumber_cost: int = 0
var gold_cost: int = 0
var max_hp: float = 200.0
var armor: float = 0.0
var build_time: float = 2.0
var vision_radius: float = 10.0
var upgrade_to_id: String = ""
var upgrade_time: float = 3.0
var requires_tree_nearby: bool = false
var limit_group: String = "" # e.g., "econ_house", "lumber_mill", "watchtower", "slayer_guild"
var max_per_player: int = 0  # Enforced across all buildings sharing limit_group (0 = unlimited)
var lumber_per_sec: float = 0.0
var gold_per_sec: float = 0.0
var attack_damage: float = 0.0
var attack_range: float = 0.0
var attack_cooldown: float = 1.0
var projectile_speed: float = 28.0
var slow_percent: float = 0.0
var slow_duration: float = 0.0
var true_sight: bool = false
var thorns_damage: float = 0.0
var vampire_gold_cap: int = 20
var vampire_kill_gold: int = 10
var color: Color = Color.GRAY
var mesh_height: float = 2.0
```

#### `AbilityData.gd`
```gdscript
class_name AbilityData
extends Resource

enum TargetType { INSTANT, POINT, DIRECTION, UNIT_ENEMY, UNIT_ALLY, BUILDING_ALLY }

var id: String = ""
var slot: int = 0 # 0=Q, 1=W, 2=E, 3=R
var display_name: String = ""
var description: String = ""
var target_type: TargetType = TargetType.INSTANT
var unlock_level: int = 1
var max_rank: int = 3
var cooldowns: Array[float] = [10.0]
var values_primary: Array[float] = [50.0]   # Damage / Shield / Heal
var values_secondary: Array[float] = [0.0]  # Duration / Bonus %
var cast_range: float = 8.0
var radius: float = 0.0
var building_damage_mult: float = 1.0
```

#### `UnitStatsData.gd`
```gdscript
class_name UnitStatsData
extends Resource

var role_id: String = "" # "human", "slayer", "elder_vampire", "familiar"
var display_name: String = ""
var team: int = 0 # 0=HUMAN, 1=VAMPIRE
var max_hp: float = 150.0
var hp_per_level: float = 0.0
var hp_regen: float = 1.0
var armor: float = 0.0
var move_speed: float = 6.2
var attack_damage: float = 10.0
var damage_per_level: float = 0.0
var attack_range: float = 2.0
var attack_cooldown: float = 1.2
var is_ranged: bool = false
var projectile_speed: float = 30.0
var vision_radius: float = 14.0
var collision_radius: float = 0.6
var can_level: bool = false
var ability_ids: Array[String] = []
var mesh_color: Color = Color.CORNFLOWER_BLUE
var mesh_scale: Vector3 = Vector3.ONE
```

#### `ShopUpgradeData.gd`
```gdscript
class_name ShopUpgradeData
extends Resource

var id: String = ""
var display_name: String = ""
var is_consumable: bool = false
var max_rank: int = 5
var costs: Array[int] = [40, 70, 110, 160, 220]
var cooldown: float = 0.0
var stat_key: String = "" # "damage", "hp_armor", "move_speed", "siege_mult", "heal_vial", "ward"
var bonus_per_rank: float = 0.0
```

---

## 9. Step-by-Step End-to-End Implementation Plan (10 Vertical Slices)

> **Execution Rule for AI Builders:** Implement strictly one slice at a time in numerical order. After finishing a slice, verify EVERY item in its **Acceptance Checklist** before starting the next slice. Do not skip ahead or combine slices.

---

### Slice 0 — Project Bootstrap, Config & `GameDatabase`
* **Goal:** Configure Godot 4 project settings, Input Map, Physics Layer names, Autoload singletons, and populate `GameDatabase` with every unit, building, ability, and shop item from Section 3.
* **Files to Create:**
  * `project.godot` (Input actions: `cam_up/down/left/right`, `cam_center` [Space], `cam_lock` [Y], `ability_q/w/e/r`, `toggle_build` [B], `toggle_shop` [P], `upgrade_building` [U], `sell_building` [Delete], `attack_move` [A], `stop_unit` [S], `select_hero_1` [1], `select_hero_2` [2], `cancel` [Escape]).
  * `res://scripts/data/UnitStatsData.gd`, `BuildingData.gd`, `AbilityData.gd`, `ShopUpgradeData.gd`.
  * `res://scripts/autoload/GameDatabase.gd` (registered as Autoload `GameDatabase`).
  * `res://scripts/autoload/NetworkManager.gd` (stubbed Autoload `NetworkManager`).
  * `res://scripts/autoload/GameManager.gd` (stubbed Autoload `GameManager`).
* **Acceptance Checklist:**
  * Project opens in Godot 4 with zero parser or script errors.
  * Calling `GameDatabase.get_building("wall_t1")`, `GameDatabase.get_unit("familiar")`, and `GameDatabase.get_ability("dark_ascension")` returns fully populated typed `Resource` objects.

---

### Slice 1 — Handcrafted Greybox Map, Camera & `AStarGrid2D` Movement
* **Goal:** Generate the `96x96` map with Blood Sanctum, 8 cliff-walled base pockets, chokepoints, and indestructible trees; control an isometric camera; right-click to move a test Human unit smoothly around obstacles.
* **Files to Create:**
  * `res://scripts/systems/MapBlueprint.gd` (defines the exact `96x96` cell map and instantiates greybox `StaticBody3D` terrain plane, brown/dark-grey cliff boxes, green tree cylinders/cones, and Sanctum Gate walls).
  * `res://scripts/systems/GridManager.gd`
  * `res://scripts/systems/PathfindingManager.gd` (dual `AStarGrid2D` + `_smooth_path`).
  * `res://scripts/camera/IsometricCamera.gd` (Arrow Keys + edge pan + wheel zoom + `Space` center + map clamping).
  * `res://scenes/units/Unit.tscn` & `res://scripts/entities/UnitController.gd` (basic movement state, green click-indicator ring VFX, capsule mesh with forward indicator).
  * `res://scenes/main/GameWorld.tscn` & `res://scripts/systems/GameWorld.gd`.
* **Acceptance Checklist:**
  * Running `GameWorld.tscn` renders the full `192m x 192m` map with central Blood Sanctum, 8 walled base pockets with narrow chokepoints, and tree clusters.
  * Camera pans smoothly via Arrow Keys and screen edges, zooms via scroll wheel, snaps to unit on `Space`.
  * Right-clicking anywhere moves the unit smoothly around cliffs/trees without diagonal clipping or getting stuck.
  * Clicking on a UI stub element does NOT move the unit (`_unhandled_input` verified).

---

### Slice 2 — Local Multiplayer Lobby (ENet), Team Select & Ready-Handshake
* **Goal:** Host and join games via IP/port using `ENetMultiplayerPeer`, choose teams (Human / Vampire / Auto), pass the Ready-Handshake barrier, and see all connected players moving in real time.
* **Files to Create / Update:**
  * `res://scripts/autoload/NetworkManager.gd` (implement `host_enet`, `join_enet`, peer connect/disconnect signals, `server_disconnected` handler).
  * `res://scripts/autoload/GameManager.gd` (roster dictionary `players[peer_id]`, team auto-assignment, `rpc_begin_loading`, `rpc_client_world_ready` barrier).
  * `res://scenes/main/MainMenu.tscn` + `res://scripts/ui/MainMenuUI.gd` (Player Name, Host Game, IP Input + Join Game).
  * `res://scenes/main/Lobby.tscn` + `res://scripts/ui/LobbyUI.gd` (Player list, Team selector buttons, Headstart duration dropdown `30s/45s/60s`, Host-only Start Match button).
  * Update `GameWorld.tscn` with `UnitSpawner` (`MultiplayerSpawner`) and `Unit.tscn` with `MultiplayerSynchronizer` (`20Hz` + client mesh `lerp` interpolation).
* **Acceptance Checklist:**
  * Launch 2 instances locally (Godot *Debug → Customize Run Instances: 2*). Instance 1 Hosts, Instance 2 Joins `127.0.0.1:7777`.
  * Both pick teams (e.g., 1 Human, 1 Vampire), Host clicks Start → both cleanly load `GameWorld.tscn` with zero RPC errors.
  * Instance 1 moves its Human, Instance 2 moves its Elder Vampire; both see each other move smoothly without jitter.
  * Closing Host cleanly returns Client to Main Menu with disconnect message.

---

### Slice 3 — Match Phases, Blood Sanctum Cage & Core HUD
* **Goal:** Implement the `HEADSTART -> HUNT` transition, physical Blood Sanctum Gates locking Vampires inside until countdown reaches `0`, and the core HUD framework.
* **Files to Create / Update:**
  * Update `GameManager.gd`: Headstart countdown timer (`1Hz` sync + `5..1` final countdown signal), `HEADSTART -> HUNT` transition calling `GridManager.open_sanctum_gates()`.
  * `res://scenes/ui/HUD.tscn` + `res://scripts/ui/HUDController.gd`:
    * Top bar: Match Phase label (`HEADSTART: 0:45` / `THE HUNT: 2:14`), Alive Humans / Vampires counters, Lumber & Gold display.
    * Bottom bar: Selected Unit portrait, HP bar, Level/XP bar (Vampires), 4 ability slot boxes (placeholders until Slice 7), Building Inspector panel (hidden until building selected).
  * Add debug hotkeys in `GameWorld.gd` (`F8` skip Headstart in debug builds).
* **Acceptance Checklist:**
  * During `HEADSTART`, Elder Vampire cannot pathfind or walk out of the Blood Sanctum; Human can roam freely and enter base pockets.
  * When timer hits `0` (or `F8` pressed), Sanctum Gates disappear on all peers, grid cells unlock, and Elder Vampire can immediately exit and roam the map.

---

### Slice 4 — Grid Building System, Upgrades, Salvage, Repair & Siege Pathing
* **Goal:** Complete Human base-building loop with ghost preview, server placement validation, in-place upgrades, salvage, repair, and Vampire Siege Pathing into walled bases.
* **Files to Create / Update:**
  * `res://scenes/buildings/Building.tscn` & `res://scripts/entities/BuildingEntity.gd` (colored greybox mesh scaled to footprint + height, world-space HP bar above damaged buildings, construction/upgrade progress bar).
  * `res://scripts/systems/BuildingManager.gd` (server-authoritative placement, upgrade timer, sell/salvage with 5s anti-deny check, `rpc_building_spawned/hp_updated/upgraded/removed`).
  * `res://scenes/ui/BuildMenu.tscn` + `res://scripts/ui/BuildMenuUI.gd` (`B` toggle, buttons for the 7 starter buildings, green/red grid-snapped 3D ghost preview on client).
  * Update `UnitController.gd`: Human right-click damaged friendly building → `REPAIRING` state; Vampire right-click inside a walled pocket → `PathfindingManager` returns `blocking_building_id` → Vampire walks to that wall and targets it!
* **Acceptance Checklist:**
  * Human presses `B`, previews a `Wooden Palisade` snapped to `2m` cells (turns red on cliffs, `NO_BUILD` zones, out of build range, or occupied cells; green on valid cells), and seals a pocket chokepoint.
  * Vampire right-clicks behind the sealed wall → automatically walks straight to the blocking wall instead of circling around the map!
  * Human left-clicks wall → HUD shows Upgrade (`U` → Stone Wall) and Sell (`Del` → 50% refund). Upgrading increases HP and changes visual color/height across all clients.

---

### Slice 5 — Economy (Indestructible Trees, Lumber Huts, Gold Ramp-Up) & Blood Shop
* **Goal:** Implement full Human resource loop (tree harvesting, Woodcutter's Huts, Tent→Treasury Gold ramp-up) and Vampire/Familiar Blood Sanctum Shop.
* **Files to Create / Update:**
  * `res://scripts/systems/EconomyManager.gd`:
    * Tracks per-player `lumber`, `gold`, and fractional gold accumulator (so `+0.25 Gold/s` cleanly ticks `+1 Gold` every `4s`).
    * `1.0s` server economy tick summing all completed `lumber_per_sec` and `gold_per_sec` buildings per Human.
    * Handles `rpc_request_buy_shop_item` (validates `14m` Sanctum proximity, applies permanent stat upgrades to unit, executes `Blood Vial` HoT or spawns `Blood Ward`).
  * Update `UnitController.gd`: Human right-clicking any `TREE` cell walks adjacent and chops (`+5 Lumber/s`, floating `+5` green text VFX).
  * `res://scenes/ui/BloodShop.tscn` + `res://scripts/ui/BloodShopUI.gd` (`P` toggle, shows all 6 Blood Sanctum items, ranks, costs, greyed out if out of Sanctum range or insufficient Gold).
* **Acceptance Checklist:**
  * Human chops trees indefinitely (trees never vanish); placing a `Woodcutter's Hut` >3 cells from trees is rejected with clear HUD toast; placing within 3 cells grants `+6 Lumber/s`.
  * Upgrading `Tent -> Cottage -> Manor -> Treasury` produces slow then accelerating Gold income synced to HUD.
  * Vampire walks to Blood Sanctum, opens Shop (`P`), buys `Claws of Ruin` and `Boots`, and immediately gains damage & move speed (verified on server & client).

---

### Slice 6 — Combat, Towers, Leveling, Human → Familiar Conversion & Win Conditions
* **Goal:** Make the full Vampirism Forever match playable end-to-end! Melee/ranged combat, automated Towers, Gold-capped wall farming, XP/leveling, Human → Familiar conversion, Blood Pact respawns, and Victory/Defeat screens.
* **Files to Create / Update:**
  * `res://scripts/systems/CombatManager.gd`:
    * Unified damage pipeline (Armor formula, `siege_fangs` building multiplier, `Silver Wall` thorns reflect, `vampire_gold_cap` enforcement, lifesteal, Frost slow debuff, kill bounties, XP awards, assist checks).
    * Server-timed projectile queue + `rpc_spawn_projectile_vfx`.
  * Update `BuildingEntity.gd`: Server-side tower target acquisition (targets closest visible enemy unit in `attack_range`, fires projectiles on `attack_cooldown`, applies `Frost Brazier` slow).
  * Update `GameManager.gd`:
    * `on_unit_killed(victim, killer)`:
      * If `victim.role == "human"` → despawn victim's Slayer + all victim's buildings, switch player to `Team.VAMPIRE`, spawn **Familiar** at Blood Sanctum, broadcast conversion banner!
      * If `victim.role == "familiar"` → if `alive_elder_vampires > 0`, start `15 + 3*level` respawn timer; else permanent death.
      * If `victim.role == "elder_vampire"` → permanent death; if `alive_elder_vampires == 0`, trigger **Blood Pact Shattered** (cancel pending Familiar respawns).
      * Evaluate win conditions → transition to `MATCH_OVER` with scoreboard data.
  * `res://scenes/ui/EndGamePanel.tscn` (Winner banner, player stats table, Host-only "Return to Lobby" button).
* **Acceptance Checklist:**
  * Vampire attacks Human wall → earns Gold/XP up to `vampire_gold_cap` (further repair-farming stops granting Gold!), destroys wall for bounty.
  * Arrow Tower & Frost Brazier automatically shoot and slow Vampire in range.
  * Vampire kills Human → Human's buildings vanish, player immediately respawns at Blood Sanctum as a **Familiar** with Vampire team controls and can level up & buy from the Blood Shop!
  * Killing last Human triggers **Vampire Victory**; killing Elder Vampire shatters the Blood Pact and killing remaining Familiars triggers **Human Victory**.

---

### Slice 7 — `Q/W/E/R` Ability Framework & Vampire Slayer
* **Goal:** Implement all 16 abilities across Human, Vampire Slayer, Elder Vampire, and Familiar, plus Slayer's Guild recruitment and `1`/`2` unit selection.
* **Files to Create / Update:**
  * `res://scripts/systems/AbilityManager.gd`:
    * Generic cooldown tracker, skill-point level-up (`Ctrl+Q/W/E/R` & HUD `+` buttons), status effect/buff manager (`ROOTED`, `SLOWED`, `ETHEREAL_MIST`, `FRENZY`, `ASCENDED`, `SHIELD`, `BUILDING_INVULN`).
    * Implements all 4 kits from Section 3.4 + `Watchtower` Sun Flare.
  * Update `BuildingManager.gd` & `EconomyManager.gd`: `rpc_request_recruit_slayer` spawns player's `Vampire Slayer` next to their `Slayer's Guild` (tracks `30s` re-recruit CD); `rpc_request_buy_slayer_upgrade` handles the 3 **Slayer Armory** upgrades (`slayer_bolts`, `slayer_plate`, `slayer_boots`) persisting across re-recruits.
  * Update `HUDController.gd`: Dynamic ability bar icons, cooldown radial/number sweeps, tooltips, rank pips, `+` level-up buttons, and `1`/`2` hero switcher portrait.
* **Acceptance Checklist:**
  * Every single `Q/W/E/R` ability for Human, Elder Vampire, Familiar, and Vampire Slayer works over multiplayer with visible cooldowns and VFX.
  * Familiar levels to Level 4, levels `R` (`Dark Ascension`), and temporarily transforms with boosted stats and glow.
  * Human builds `Slayer's Guild`, recruits `Vampire Slayer`, switches between Human (`1`) and Slayer (`2`), roots a Vampire with `W` (`Silver Net`), and kills them with `R` (`Stake of Dawn`).

---

### Slice 8 — Fog of War, Minimap & Server Anti-Maphack
* **Goal:** Implement shared team vision, parallax-free `FogOfWar.gdshader`, interactive Minimap, True Sight detection, and strict server-side network visibility filtering.
* **Files to Create / Update:**
  * `res://assets/shaders/WorldFog.gdshader` (registered with `global uniform sampler2D fog_tex` in Project Settings)
  * `res://scripts/systems/FogOfWarManager.gd` (10Hz server vision grids, `set_visibility_for`, `rpc_set_fog_visibility`, spawn-flash prevention, radar-chase target drop, vision-filtered VFX/SFX helper, explored enemy building memory, client `RG8` `ImageTexture` + `apply_fog_shader` helper).
  * `res://scenes/ui/Minimap.tscn` + `res://scripts/ui/MinimapUI.gd` (terrain map, fog overlay, unit/building pings, Blood Scent directional ping, click-to-pan, right-click-to-move).
* **Acceptance Checklist:**
  * Enemy units outside friendly vision completely disappear from both 3D world and Minimap, never flash on spawn, stop receiving `MultiplayerSynchronizer` updates, and drop attacker chase tracking when re-entering fog.
  * Unexplored 3D cliffs, trees, and buildings are darkened cleanly (`0.12` brightness) without poking through the fog; explored shroud sits at `0.45`; active vision is `1.0` with zero camera parallax.
  * Teammates share vision smoothly, and enemy ability/combat VFX & SFX are not visible or audible through Fog of War.
  * Elder Vampire in `Mist Form` is invisible to Arrow Towers but revealed by `Silver Sun Spire` (`True Sight`) or `Silver Flare`.

---

### Slice 9 — Art/Audio Pass, EOSG Online Lobbies & itch.io Release
* **Goal:** Replace greybox primitives with CC0 Quaternius/KayKit 3D models & animations, add juicy SFX/VFX, wire up optional EOSG online lobbies, and export playable builds for friends.
* **Steps:**
  1. **3D Asset Swap (Non-Breaking):** Import Quaternius (*Ultimate Fantasy RTS*, *Medieval Village MegaKit*) and KayKit (*Adventurers*, *Skeletons/Spooky*) `.glb` assets into `res://assets/models/`. Swap only the visual child nodes inside `UnitController`, `BuildingEntity`, and `MapBlueprint`—leave all colliders, grid footprints, and gameplay logic untouched!
  2. **Animation State Machine:** Bind `AnimationPlayer` states (`Idle`, `Run`, `Attack`, `Chop`, `Cast`, `Die`) to the already-synced `anim_state` enum on `UnitController`.
  3. **Audio Feedback:** Add `AudioStreamPlayer3D` / UI `AudioStreamPlayer` SFX (wood chop, building place/upgrade, tower shot, sword/claw hit, Headstart release horn, Human conversion scream, Blood Pact shatter, Victory fanfare).
  4. **Online Networking (`EOSG` Integration):**
     * Install Epic Online Services Godot (`EOSG`) plugin in `res://addons/`.
     * Add `host_eos_lobby()` and `join_eos_lobby(lobby_code)` inside `NetworkManager.gd` using `EOSMultiplayerPeer` (keep `ENetMultiplayerPeer` as a fallback tab for LAN/Tailscale!).
     * Store EOS Product/Sandbox/Deployment public client keys in a dedicated config resource (never commit private admin secrets).
  5. **Export & Distribute:** Export Windows x64 and macOS Universal builds via Godot Export Presets; note macOS Gatekeeper right-click→Open instructions for unsigned itch.io zips; upload to an unlisted/free itch.io page for friends.
* **Acceptance Checklist:**
  * All units, buildings, cliffs, and trees display stylized low-poly 3D art with working animations and readable team silhouettes/rings under units.
  * Two players on different home networks connect via EOSG Lobby Code (or Tailscale ENet fallback) and play a complete match from Lobby to Victory screen without desyncs.

---

## 10. Known Limitations, Trade-offs & Post-MVP Roadmap

### 10.1 Accepted Scope Trade-offs
* **Listen Server Host Dependency:** If the Host crashes or leaves, the match ends (no host migration). Acceptable for friend-group sessions; mitigated by clean disconnect handling.
* **Host Latency Advantage:** Host runs at `0ms` while remote clients experience RTT latency (`30–100ms`). Mitigated by instant local click/placement VFX and smooth 20Hz interpolation.
* **Fixed 2.5D Elevation:** Map uses a flat `Y = 0` playable plane (`AStarGrid2D`) with decorative raised cliffs. True multi-level bridges/ramps are intentionally excluded to preserve crisp RTS pathfinding and building grid alignment.
* **EOSG Platform Packaging:** On macOS, unsigned GDExtension `.dylib` binaries trigger Gatekeeper prompts unless signed with an Apple Developer certificate ($99/yr). To remain strictly `$0`, distribute macOS builds with clear Gatekeeper bypass instructions or use **Tailscale + ENet** as a zero-extension alternative.

### 10.2 Post-MVP Expansion Ideas (Only After Slice 9 Is Shipped)
* **Vampire Sub-Classes:** Pick between *Blood Lord* (bruiser/siege), *Shadow Stalker* (assassin/stealth), and *Necro-Alchemist* (summoner/support) in the Lobby.
* **Day / Night Blood Moon Cycle:** Every 3 minutes of Hunt time, a 15-second warning precedes a 45-second Blood Moon that increases Elder Vampire and Familiar vision and siege damage, pushing matches toward decisive climaxes. Cycle state is server-authoritative (`DayNightManager`) and paused outside `HUNT`.
* **AI Bots:** Simple behavior-tree bots for filling empty Human or Familiar slots in 2–3 player friend games.
* **Second Handcrafted Map:** Add a second `MapBlueprint` selectable in Lobby (e.g., *Sunken Crypt* with dual-choke mega-pockets and river shortcuts).
