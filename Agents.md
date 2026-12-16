# Agents.md — Vampirism Forever

## Source of Truth
`docs/vampirism_forever_design.md` is the single source of truth for schemas, directory layout, RPCs, and slices. Read the relevant sections before changing code. Do not invent alternate layouts, types, RPC names, or slice order.

## Slice Workflow (strict)
- Implement **ONLY one vertical slice at a time**, in numerical order (Slice 0 → Slice 9).
- Stay inside that slice's **Goal**, **Files to Create/Update**, and **Acceptance Checklist** (Section 9).
- After finishing a slice, verify **every** checklist item. Do **not** skip ahead or combine slices.
- **Never start the next slice until explicitly told.**

## Godot 4 Guardrails (Section 2.2 — do not violate)
Every script MUST obey these rules.

### 1. Godot 4 Syntax Only
- Use `@export`, `@onready`, `@rpc(...)`, `super()`, `CharacterBody3D`, `StaticBody3D`, `MeshInstance3D`, `Camera3D`, `DirectionalLight3D`, `AStarGrid2D`.
- NEVER use Godot 3 APIs (`KinematicBody`, `Spatial`, `yield`, `move_and_slide(vel)`, `rpc_config`, `get_tree().network_peer`, `Vector3.UP` passed to `move_and_slide`).
- Emit signals via `my_signal.emit(arg)` and connect via `my_signal.connect(_handler)`.

### 2. No Invented UIDs or Complex Hand-Written `.tscn` Files
- When creating `.tscn` files as text, omit `uid="uid://..."` (Godot generates UIDs safely on open).
- Keep `.tscn` files minimal (root node + script + core structural children).
- Instantiate dynamic visual meshes/colliders in GDScript `_ready()` for Slices 0–8 so scene corruption cannot happen.

### 3. Server Authority Boilerplate
- Client-to-Server intent RPCs: `@rpc("any_peer", "call_local", "reliable")`, invoked via `.rpc_id(1, ...)`.
- Server-to-Client RPCs (Section 6.5): `@rpc("authority", "call_local", "reliable")`, or `"unreliable_ordered"` for cosmetic VFX.
- The FIRST 4 lines of every intent RPC MUST be:
  ```gdscript
  if not multiplayer.is_server():
      return
  var sender_id: int = multiplayer.get_remote_sender_id()
  if sender_id == 0:
      sender_id = 1
  ```
- NEVER trust client-provided `damage`, `cost`, `peer_id`, or `team`. Always derive player identity from `sender_id`.
- Implement only the RPC names, signatures, owners, and validation rules in Section 6.5.

### 4. Input Hygiene
- Handle world mouse clicks ONLY inside `_unhandled_input(event: InputEvent)`.
- Full-screen HUD container `Control` nodes MUST set `mouse_filter = Control.MOUSE_FILTER_IGNORE`.
- Clickable UI panels/buttons MUST set `mouse_filter = Control.MOUSE_FILTER_STOP`.

### 5. Collision Layer Table (Project Settings → Layer Names → 3D Physics)
| Bit | Layer Value | Name | Used By |
| :---: | :---: | :--- | :--- |
| 1 | `1` | `Ground` | Terrain raycast plane (`StaticBody3D`) |
| 2 | `2` | `Units_Human` | Human Builders & Vampire Slayers |
| 3 | `4` | `Units_Vampire` | Elder Vampires & Familiars |
| 4 | `8` | `Buildings` | All Human structures + Blood Sanctum Altar |
| 5 | `16` | `Trees` | Indestructible tree clusters (click-to-harvest) |
| 6 | `32` | `Obstacles` | Cliffs, map boundary walls, Sanctum Gate |

### 6. Coordinate System Invariant
- Map lives strictly in positive XZ: `X in [0.0, 192.0]`, `Z in [0.0, 192.0]`, ground plane at `Y = 0.0`.
- `CELL_SIZE = 2.0`. `GRID_WIDTH = 96`, `GRID_HEIGHT = 96`.
- Conversions live only in `GridManager`:
  - `world_to_cell(pos: Vector3) -> Vector2i`: `Vector2i(int(floor(pos.x / 2.0)), int(floor(pos.z / 2.0)))`
  - `cell_to_world(cell: Vector2i) -> Vector3`: `Vector3((cell.x + 0.5) * 2.0, 0.0, (cell.y + 0.5) * 2.0)`
  - `footprint_to_world_center(origin: Vector2i, footprint: Vector2i) -> Vector3`: `Vector3((origin.x + footprint.x * 0.5) * 2.0, 0.0, (origin.y + footprint.y * 0.5) * 2.0)`
- Use `footprint_to_world_center` for all building placement, ghost previews, range checks, and projectile origins so `2x2` structures (e.g. Slayer's Guild) align to the grid.

## Layout & Data (Section 8)
Follow the canonical `res://` tree in Section 8.1. Use the typed Resource schemas in Section 8.2 (`UnitStatsData`, `BuildingData`, `AbilityData`, `ShopUpgradeData`) and `GameDatabase` as the stats source of truth. Keep one `Unit.tscn` / `UnitController.gd` and one `Building.tscn` / `BuildingEntity.gd`, parameterized by `role_id` / `data_id`.
