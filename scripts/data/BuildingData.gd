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
