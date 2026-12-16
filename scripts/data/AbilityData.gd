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
