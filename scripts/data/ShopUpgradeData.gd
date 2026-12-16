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
