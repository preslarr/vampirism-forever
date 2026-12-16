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
