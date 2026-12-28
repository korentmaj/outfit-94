# OUTFIT '94 — architecture contract (read first, all agents)

Godot 4.8 stable, GDScript only, Forward+, Jolt physics. Editor/runtime binary:
`G=godot`
Project root: `P=.`

Setting: Chicago, winter 1994. Player = Don Vittorio "Vito" Russo, boss of the outfit. Sit-down in the back room of
"Trattoria Sorrento" with the Morelli family. A Moscow bratva crew in black G-Wagons storms it. Bodyguards
(Sal, Frankie, Nicky) escort the player out and die one by one. Route: back room -> dining room -> kitchen ->
back alley -> snowy street (big old sedans + G-Wagons) -> getaway car (Lincoln, engine running) = level end.

## Hard rules for every agent
- Statically typed GDScript (`var x: float`, `-> void`). Tabs for indent. No editor-only APIs at runtime.
- Build everything from code. Only `scenes/main.tscn` exists as a scene; it has `scripts/core/main.gd`.
- Never capture the mouse when `Game.test_mode` is true. Never open a visible window: every run uses
  `--audio-driver Dummy --position -4000,-4000 --resolution 1280x720` (or `--headless` for logic-only runs).
- Do not run `--import` (only the assets agent does, once). For syntax: `$G --path $P --headless --check-only --script res://path.gd`
  or a short headless run `$G --path $P --headless --quit-after 300`.
- Stay in your own folders. Shared files below are owned by one agent; others only read them.
- Missing asset? Fall back to a primitive (CSG/BoxMesh/CapsuleMesh) through `Assets` helpers, never crash.

## Folders and owners
| Path | Owner |
|---|---|
| scripts/core/game.gd (autoload `Game`), scripts/core/main.gd, scripts/core/assets.gd | core-gameplay agent |
| scripts/player/*, scripts/combat/*, scripts/ui/*, scripts/fx/impact_fx.gd | core-gameplay agent |
| scripts/ai/* | AI agent |
| scripts/level/*, scripts/fx/post_fx.gd, shaders/*, scripts/test/*, export_presets.cfg | level+look agent |
| assets/thirdparty/*, assets/MANIFEST.md, CREDITS.md, assets/voice/* | assets agent |

## Layers (collision_layer bits, 1-based)
1 world (static geometry, props) · 2 player · 3 actors (AI, both teams) · 4 hitboxes (unused, keep free) ·
5 pickups (Area3D) · 6 triggers (Area3D) · 7 bullet-only blockers (glass etc.)
Bullet rays use mask = 1|2|3|7. Movement uses 1|7 (+2/3 for bodies). Nav bake uses layers 1|7 (glass blocks movement, not sight).

## Groups and metadata
- `"damageable"`: any node with `func take_damage(info: DamageInfo) -> void`.
- `"cover"`: Marker3D. Position = where an actor stands/crouches. `-basis.z` = direction the cover protects
  against (facing the threat). Meta: `cover_height: String` "low" (crouch, peek over) or "high" (peek around side),
  `peek_side: int` -1 left, +1 right, 0 over.
- `"pickup"`: Area3D, meta `kind` "ammo_primary" | "ammo_secondary" | "health", `amount: int`.
- `"crew"` / `"bratva"`: actor teams. Player is in `"crew"` and `"player"`.
- Surface meta on every collider (StaticBody3D / CollisionObject3D): `surface: String`, one of
  `wood, drywall, glass, metal_thin, car_body, fabric, concrete, brick, metal_thick, engine, flesh, snow`.

## Penetration table (combat/ballistics.gd owns it, everyone uses the names)
| surface | pen cost per meter (x1000 = per mm feel) | damage kept after exit | stops? |
|---|---|---|---|
| glass | 5 | 0.95 | no |
| fabric | 5 | 0.95 | no |
| drywall | 40 | 0.75 (x0.6 wall rule) | no |
| plaster | 40 | 0.75 (x0.6 wall rule) | no |
| wood | 70 | 0.6 (x0.6 wall rule) | no |
| car_body | 120 (doors are thin: ~0.1 m) | 0.55 | no |
| metal_thin | 160 | 0.5 | no |
| flesh | 60 | 0.5 | no |
| snow | 300 | 0.2 | no |
| concrete, brick, metal_thick, engine, stone, wood_thick | inf | 0 | yes |
Each weapon has `penetration` power (Tommy .45 ACP = 22, M1911 = 16). A segment of thickness t costs cost*t.
Exit point found by a reverse ray from far inside (before the damage is applied, so a pane that shatters on the hit still
lets the round through). Max 4 segments per shot.
v2 (playtest: "bullets go through ALL walls: wrong"): `Ballistics.MAX_PEN_THICKNESS` caps every soft surface (wood 0.15 m,
drywall/plaster 0.3, glass 0.12, car_body 0.3, metal_thin 0.08): thicker = stops. Tag solid furniture/bar counters
`wood_thick`, stone sills/splash walls `stone`. `--selftest=pen` proves it on the real level and audits every collider tag.
Wall rule (one multiplier, `Ballistics.WALL_PEN_DAMAGE_MULT` = 0.6, see v2 section): every penetrated non-flesh surface
takes an extra x0.6, so a Tommy round (34) keeps 15.3 after drywall or plaster, 12.2 after wood, 6.9 after two drywalls.
Soft interior walls are `DestructiblePanel`s (scripts/level/destructible_panel.gd): 0.3 m cells that break
(drywall 3 Tommy hits, plaster 4, wood 5); a removed cell has no collider, so bullets and sight pass at full damage.

## Shared API (signatures are fixed; implement or call exactly these)
```gdscript
# scripts/combat/damage_info.gd
class_name DamageInfo extends RefCounted
var amount: float; var point: Vector3; var dir: Vector3; var normal: Vector3
var attacker: Node; var surface: String; var penetrated: bool; var headshot: bool

# scripts/combat/ballistics.gd
class_name Ballistics extends RefCounted
static func fire(world: World3D, from: Vector3, dir: Vector3, damage: float, penetration: float,
		range_m: float, attacker: Node, exclude: Array[RID]) -> Array[Dictionary]
# returns hits in order: {pos, normal, collider, surface, damage, penetrated, exit_pos}
# calls take_damage on damageables, spawns ImpactFx, emits Game.shot_fired / Game.bullet_impact.

# scripts/core/game.gd  (autoload Game)
signal shot_fired(shooter: Node, pos: Vector3, loud: bool)       # AI hearing
signal bullet_impact(pos: Vector3, surface: String, shooter: Node) # AI suppression (near-miss)
signal actor_died(actor: Node, team: String)
signal player_damaged(amount: float, from_pos: Vector3)
signal objective_changed(text: String)
signal subtitle(speaker: String, text: String, duration: float)
signal level_finished(success: bool)
var test_mode: bool; var args: Dictionary; var player: Node3D; var stats: Dictionary
func play_sfx(name: String, pos: Vector3, volume_db: float = 0.0) -> void   # 3D one-shot, name from MANIFEST
func play_voice(id: String, pos: Vector3) -> void                          # voice line id from MANIFEST
func log_event(kind: String, data: Dictionary = {}) -> void               # appended to stats["events"], used by tests

# scripts/core/assets.gd  (class_name Assets, static)
static func model(id: String) -> Node3D     # instantiates glb by MANIFEST id, or a primitive fallback
static func material(id: String) -> Material # PBR material by MANIFEST id (Poly Haven / ambientCG), or flat color
static func sound(id: String) -> AudioStream

# player (scripts/player/player.gd)  class_name Player extends CharacterBody3D, group "player","crew","damageable"
var health: float; var max_health: float = 100.0; var is_crouching: bool; var lean: float (-1..1); var is_ads: bool
func take_damage(info: DamageInfo) -> void
func get_eye_position() -> Vector3            # AI aims here / at chest
func give_ammo(kind: String, amount: int) -> void
# test hooks used by the playthrough bot (scripts/test):
var bot_input: Dictionary  # when Game.test_mode: {move: Vector2, look_at: Vector3 or null, fire: bool, ads: bool, crouch: bool, lean: float, reload: bool, switch: int}

# actors (scripts/ai/actor.gd)  class_name Actor extends CharacterBody3D, group "damageable" + team group
@export var team: String; @export var display_name: String; @export var weapon_id: String # "tommy","m1911","ak","shotgun"
var health: float; var state: String
func take_damage(info: DamageInfo) -> void
func get_eye_position() -> Vector3
static func spawn(parent: Node, team: String, pos: Vector3, weapon_id: String, role: String) -> Actor
# role: "guard" (ally escort), "assault", "flanker", "holder" (holds a spot), "driver"
# allies: func set_escort_target(n: Node3D) / func escort_to(pos: Vector3); AI reads cover markers from group "cover".

# level (scripts/level/level.gd)  class_name Level extends Node3D
func build() -> void            # geometry, lights, cover, pickups, nav region bake, spawns, script events
var player_spawn: Transform3D; var exit_area: Area3D
# The level drives the story with Area3D triggers -> Game.objective_changed / Game.subtitle / spawn waves.

# post fx (scripts/fx/post_fx.gd)  class_name PostFx extends CanvasLayer + WorldEnvironment setup
static func apply(root: Node) -> void
```

## Boot order (scripts/core/main.gd, core agent)
main.gd: read Game.args -> Level.new().build() -> PostFx.apply(self) -> spawn Player at level.player_spawn ->
HUD -> intro text -> start. `--test=playthrough` adds `scripts/test/playthrough_bot.gd`;
`--shots=<dir>` adds `scripts/test/screenshot_tour.gd`. Both write results to `res://screens/` and
`user://`-independent absolute paths given in args, then `get_tree().quit(code)`.

## Controls
WASD move, Shift sprint, Ctrl/C crouch, Q/E lean, RMB aim down iron sights, LMB fire, R reload, 1/2 or wheel
switch, F use/pick up (pickups are also automatic on touch), Esc pause. Mouse sensitivity in Game.settings.

## Performance
60 fps at 1080p on RTX 2060 is the target (playtest). Spend the rest on look: SDFGI or VoxelGI off by default;
use baked-feel lighting with OmniLight shadows on only near the player, volumetric fog on, SSAO on, glow on.

---

## v2 (Mission 1 "Sorrento", wave 0 contract)

Design: `outfit-94-swarm/v2/DESIGN.md`. Work repo: `PersonalProjects/outfit-94-v2`, branch `v2` (set `P` to it).
Everything above stays valid; this section adds to it. Stubs marked **(stub)** exist in code now so parallel agents
compile; their owners fill them in.

### Folder owners (v2 waves)
| Path | Owner |
|---|---|
| `scripts/story/*` (cutscene_player.gd, cutscenes.gd, mission1.gd glue, hub_director.gd), `scripts/ui/letterbox.gd`, `scripts/ui/choice_menu.gd` | **story** agent |
| `scripts/vehicle/*` (rail_car.gd, pursuer.gd, car_part.gd) | **vehicle** agent |
| `scripts/level/*` (incl. `sections/*.gd`, interactable.gd, door.gd, destructible_panel.gd, water_volume.gd, sluice.gd, mission1.gd), `scripts/fx/post_fx.gd`, `shaders/*`, `scripts/test/*` | **level** agent |
| `scripts/core/*` (game.gd, main.gd, assets.gd, save_game.gd), `scripts/player/*` (incl. player_mount.gd), `scripts/combat/*`, `scripts/settings/*` | **core** agent |
| `scripts/ai/*` | **AI** agent |
| `assets/*`, `swarm/*`, `ui94/*`, `CREDITS.md` | assets / voice agents (only they run `--import`) |
Shared files (`game.gd`, `player.gd`, `ballistics.gd`) are edited only by core; others request changes.

### S8 sections (level agent)
One `Level` node, many sections. `Level.load_section(name: String) -> void` (async, `await` it):
fade out 0.4 s → free the previous section's nodes (player and allies stay) → build the section →
bake nav **only for that section's bounds** → place player + Nicky at the section's spawn → fade in →
`Game.section_loaded.emit(name)`.
Section names (fixed): `"restaurant"` (restaurant + hub, one world as in v1), `"sewer"` (route A), `"chase"` (route B),
`"roofs"` (route C), `"safehouse"`. Builders live in `scripts/level/sections/<name>.gd`
(`hub.gd` extends the restaurant world). Each section file also holds its bot route and tour points (S16).

### New Game signals (core; declared in `game.gd` now)
```gdscript
signal cutscene_started(id: String)                    # cutscene ids: "c1_taylor", "c2_trucks", "c3_storm", "c4_safe"
signal cutscene_ended(id: String)
signal choice_made(choice_id: String, option: String)  # ("m1_sitdown", "<line id>"), ("m1_safehouse", "strike"|"alderman"|"morelli")
signal section_loaded(name: String)
signal slow_mo_changed(scale: float)                   # 1.0 when slow-mo ends
func slow_mo(scale: float, dur: float, ease_out: float = 0.3) -> void   # (stub: time_scale + signal) never nests, strongest wins
var save: Dictionary                                   # live save (format below)
```
Every emit also goes through `Game.log_event()` (kinds `cutscene_start`, `cutscene_end`, `choice`, `section`, `slow_mo`) so tests see it.

### Surfaces (penetration table additions, `ballistics.gd`)
| surface | pen cost per m | damage kept | note |
|---|---|---|---|
| rubber | 100 | 0.6 | tyres, car seats (route B) |
| plaster | 40 | 0.75 | = drywall values; old apartment walls, destructible panels |
| water | – | – | reserved name, no collider (WaterVolume is an Area3D); never put it on a StaticBody3D |
Surface meta list is now: `wood, drywall, plaster, glass, metal_thin, car_body, rubber, fabric, concrete, brick, metal_thick, engine, flesh, snow`.

**Less damage through walls (playtest, v2):** after every penetrated surface except `flesh`, damage is multiplied by
`KEEP[surface]` **and** by `Ballistics.WALL_PEN_DAMAGE_MULT = 0.6`. Example: Tommy 34 dmg through a 0.1 m drywall
= 34 × 0.75 × 0.6 = 15.3 (v1: 25.5); through a car door = 34 × 0.55 × 0.6 = 11.2 (v1: 18.7). Through a body
(flesh) stays 0.5. Pen power and stop rules are unchanged, so wallbangs still go through; they just hurt less.

### Input actions (core; registered in `Game._setup_input_map()` now)
| action | key | rule |
|---|---|---|
| `flashlight` | T | toggle the player SpotLight3D (S11). Rebindable in the settings KEYS tab. |
| `interact_hold` | F held | same key as `use`: a tap is `use`, holding ≥ `hold_s` (Interactable meta, default 0.6 s) triggers `interact_hold` (manholes, ladders, sluice wheel, route commit). |
| `swap_seat` | Space | same key as `jump`; read only while the player is mounted in a car (S3), `jump` is ignored then. |
`interact_hold` and `swap_seat` are not separate rows in the KEYS tab; they follow F / Space. Pad: interact_hold = D-pad up held (same as use).

### Save format (core, S7 `scripts/core/save_game.gd`)
File `user://outfit94_save.json`, written atomically (`.tmp` then `DirAccess.rename_absolute`) at every checkpoint
and at the choice confirm. Tests pass `--save=<abs path>` to redirect it.
```json
{
  "version": 2,
  "mission": 2,
  "checkpoint": "",
  "m1": {
    "done": true, "route": "C", "choice": "morelli",
    "carlo_trust": 1, "carlo_alive": true, "nicky_alive": true,
    "bratva_killed": 41, "police_heat": 0, "heat": "low",
    "saw_leader": true, "has_walkie": false, "civilians_ok": true,
    "time_s": 1472.3, "deaths": 2
  }
}
```
`route` ∈ `"A" | "B" | "C"`, `choice` ∈ `"strike" | "alderman" | "morelli"`, `heat` ∈ `"low" | "mid" | "high"`.
Checkpoint ids: `K, A, H, A3, A4, B1..B6, C2, C5, SAFE`. API (core builds it in wave 1; `Game.save` exists now):
`SaveGame.load() -> Dictionary`, `SaveGame.save() -> void`, `SaveGame.set_flag(key: String, v: Variant)`,
`SaveGame.checkpoint(id: String, xform: Transform3D)`; the live dictionary is `Game.save`.

### Mission 1 stages (`scripts/level/mission1.gd`, S9)
`cold_open, sitdown, storm, dining, kitchen, alley, hub, route_A1, route_A2, route_A3, route_A4, route_A5,
route_B1, route_B2, route_B3, route_B4, route_B5, route_B6, route_C1, route_C2, route_C3, route_C4, route_C5, route_C6,
safehouse, choice, done`. Each stage change calls `Game.log_event("stage", {"name": <stage>})` (the playthrough bot keys on it).
v1 `story.gd` stays for the v1 tests until `mission1.gd` replaces it.

### Cast and names (all fictional; never real car brands in strings or VO)
| name | who | voice id |
|---|---|---|
| Vito Russo | player, outfit boss | `boss` |
| Nicky Bellini | youngest bodyguard, the buddy; survives wounded, `kill_protected` (goes down 8 s, gets up) | `crew_c` |
| Sal Amato | old bodyguard, dies in the dining room | `crew_b` |
| Frankie Lupo | bodyguard, dies in the alley | `crew_d` |
| Paulie Greco | driver, dies in the hub when a truck rams the Regent | `crew_a` |
| Carlo Morelli | son of the Morelli boss, at the table | new voice (older, calm) |
| Arkady Volkov | bratva crew leader (cutscene 2, route C) | `bratva_a` |
| Alderman Ray Dunleavy | crooked ward alderman (choice 2, Mission 2) | – |
Vehicles: the getaway sedan is **"the Regent"** (`swarm/vehicles/car_sedan_lux.glb`), bratva SUVs are **"the trucks"**
(`car_suv_bratva.glb`). Do not use `vo_crew_car_out_back_1` (names a real make); use `_2` / `_3`.
Places: Trattoria Sorrento (Taylor Street), Vesuvio Social Club basement (Grand Avenue, safe house).

### Test args (v2)
`--route=A|B|C`, `--choice=strike|alderman|morelli`, `--start=hub|A|B|C|safe`, `--nocutscene` (cutscenes at 8x, subtitles logged),
`--save=<abs path>`. Bot target: `--test=playthrough --route=C --choice=morelli` reaches the choice and writes the save JSON.

### v2 slice wiring (HEAD merge, wave B)
- Flow: cold open (player **unarmed**, `WeaponController.holster()`) -> take the Thompson from Sal (`draw(0)`) -> storm ->
  dining d1/d2 -> kitchen -> alley -> stage `route_c`: the fire-escape Interactable (`sections/hub_exit.gd`, meta
  `route_exit = "C"`, disabled until the alley is clear) -> `Level.load_section("roofs")` -> street door ->
  `load_section("safehouse")` -> player holds [F] at the card table (`Section.sat_down`) -> C4 anchored at marker
  `choice_spot` -> choice -> save JSON -> "MISSION 2" card -> `Game.level_finished(true)`. No black-card fallback.
- `mission1.gd` calls `Game.objective / hint / checkpoint / set_combat_caps` directly and restarts the wave on
  `Game.player_respawned`. `Game.set_combat_caps` forwards to `Brain.set_combat_caps` (scripts/ai/brain.gd).
- Shader prewarm: `mission1._prewarm(root, frames)` puts a sub-pixel copy of every unique mesh/material/particle in front
  of the active camera for a few frames (cold open; and in `sections/loader.gd` behind the black fade of each section).
- Cold-open cast (Vito, Carlo, two Morelli men, Arkady) are real `CharLooks.make()` people playing a sit/idle clip
  (`mission1._person`), box figures only when the private character assets are missing.
- Tests: `--test=playthrough [--choice=...]` covers the whole slice incl. route C (bot follows each section's
  `bot_route`, presses [F] via `{"interact": id}` actions); `--test=perf` runs through main.gd;
  `--test=slice_tour --nostory [--slice_shots=<dir>]` writes one 1080p shot per area (screens/v2_slice).

### Wave 0 state
- AI review fix H1 (peek_shoot lock-up) is in `brain.gd` (ai-tuning patch 0003): guards in `peek_shoot`/`suppress`
  go back to `follow` with no target or when the boss is > `GUARD_COVER_RADIUS + 3` m away, so Nicky follows the player.
- Merged into `v2`: swarm review-fixes, weapon-feel, ai-tuning (both balance passes), perf (pass 1+2), integration packs
  (ui94, restaurant props, vehicles, audio, voice/music, characters, fx), settings menu.
