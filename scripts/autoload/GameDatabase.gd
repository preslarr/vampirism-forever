extends Node

var _units: Dictionary[String, UnitStatsData] = {}
var _buildings: Dictionary[String, BuildingData] = {}
var _abilities: Dictionary[String, AbilityData] = {}
var _shop_upgrades: Dictionary[String, ShopUpgradeData] = {}


func _ready() -> void:
	_build_units()
	_build_buildings()
	_build_abilities()
	_build_shop_upgrades()


func get_unit(role_id: String) -> UnitStatsData:
	if _units.has(role_id):
		return _units[role_id]
	return null


func get_building(data_id: String) -> BuildingData:
	if _buildings.has(data_id):
		return _buildings[data_id]
	return null


func get_ability(ability_id: String) -> AbilityData:
	if _abilities.has(ability_id):
		return _abilities[ability_id]
	return null


func get_shop_upgrade(upgrade_id: String) -> ShopUpgradeData:
	if _shop_upgrades.has(upgrade_id):
		return _shop_upgrades[upgrade_id]
	return null


func _build_units() -> void:
	_units["human"] = _make_unit(
		"human",
		"Human (Builder)",
		0,
		150.0,
		0.0,
		1.0,
		0.0,
		6.2,
		10.0,
		0.0,
		2.0,
		1.2,
		false,
		14.0,
		0.6,
		false,
		["blink_step", "emergency_repair", "silver_flare", "sanctuary_ward"] as Array[String],
		Color.CORNFLOWER_BLUE
	)
	_units["slayer"] = _make_unit(
		"slayer",
		"Vampire Slayer",
		0,
		420.0,
		0.0,
		3.0,
		3.0,
		6.8,
		38.0,
		0.0,
		9.0,
		0.8,
		true,
		16.0,
		0.65,
		false,
		["silver_volley", "silver_net", "hunters_dash", "stake_of_dawn"] as Array[String],
		Color.SILVER
	)
	_units["elder_vampire"] = _make_unit(
		"elder_vampire",
		"Elder Vampire",
		1,
		650.0,
		90.0,
		4.0,
		3.0,
		7.0,
		35.0,
		8.0,
		2.2,
		1.0,
		false,
		16.0,
		0.75,
		true,
		["shadow_strike", "sanguine_cleave", "mist_form", "blood_frenzy"] as Array[String],
		Color.DARK_RED
	)
	_units["familiar"] = _make_unit(
		"familiar",
		"Familiar",
		1,
		480.0,
		75.0,
		3.0,
		2.0,
		6.7,
		26.0,
		7.0,
		2.2,
		0.95,
		false,
		15.0,
		0.65,
		true,
		["dark_bolt", "siphon_barrier", "blood_scent", "dark_ascension"] as Array[String],
		Color.MEDIUM_PURPLE
	)


func _build_buildings() -> void:
	_buildings["wall_t1"] = _make_building(
		"wall_t1", "Wooden Palisade", BuildingData.Category.DEFENSE, "1",
		Vector2i(1, 1), 15, 0, 300.0, 1.0, 1.0, 8.0, "wall_t2", false, "", 0,
		0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 15, 10,
		Color(0.55, 0.36, 0.18), 2.0
	)
	_buildings["wall_t2"] = _make_building(
		"wall_t2", "Stone Wall", BuildingData.Category.DEFENSE, "",
		Vector2i(1, 1), 60, 5, 850.0, 3.0, 2.0, 8.0, "wall_t3", false, "", 0,
		0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 40, 25,
		Color(0.55, 0.55, 0.58), 2.4
	)
	_buildings["wall_t3"] = _make_building(
		"wall_t3", "Silver Wall", BuildingData.Category.DEFENSE, "",
		Vector2i(1, 1), 160, 35, 2200.0, 6.0, 2.0, 10.0, "", false, "", 0,
		0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, false, 8.0, 80, 50,
		Color(0.82, 0.84, 0.90), 2.8
	)
	_buildings["tower_t1"] = _make_building(
		"tower_t1", "Arrow Tower", BuildingData.Category.DEFENSE, "2",
		Vector2i(1, 1), 35, 0, 200.0, 1.0, 2.0, 14.0, "tower_t2", false, "", 0,
		0.0, 0.0, 18.0, 12.0, 1.1, 0.0, 0.0, false, 0.0, 25, 15,
		Color(0.62, 0.48, 0.28), 4.0
	)
	_buildings["tower_t2"] = _make_building(
		"tower_t2", "Crossbow Bastion", BuildingData.Category.DEFENSE, "",
		Vector2i(1, 1), 100, 15, 450.0, 3.0, 2.0, 16.0, "tower_t3", false, "", 0,
		0.0, 0.0, 45.0, 14.0, 0.9, 0.0, 0.0, false, 0.0, 55, 35,
		Color(0.50, 0.50, 0.54), 4.6
	)
	_buildings["tower_t3"] = _make_building(
		"tower_t3", "Silver Sun Spire", BuildingData.Category.DEFENSE, "",
		Vector2i(1, 1), 220, 65, 800.0, 5.0, 2.0, 18.0, "", false, "", 0,
		0.0, 0.0, 110.0, 16.0, 0.85, 0.0, 0.0, true, 0.0, 100, 65,
		Color(0.95, 0.88, 0.45), 5.4
	)
	_buildings["tower_frost"] = _make_building(
		"tower_frost", "Frost Brazier", BuildingData.Category.DEFENSE, "3",
		Vector2i(1, 1), 70, 10, 250.0, 2.0, 2.0, 14.0, "", false, "", 0,
		0.0, 0.0, 12.0, 12.0, 1.2, 0.35, 2.5, false, 0.0, 45, 30,
		Color(0.35, 0.75, 0.95), 3.2
	)
	_buildings["watchtower"] = _make_building(
		"watchtower", "Watchtower", BuildingData.Category.UTILITY, "4",
		Vector2i(1, 1), 50, 5, 200.0, 1.0, 2.0, 22.0, "", false, "watchtower", 2,
		0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 35, 20,
		Color(0.92, 0.78, 0.22), 6.0
	)
	_buildings["lumber_t1"] = _make_building(
		"lumber_t1", "Woodcutter's Hut", BuildingData.Category.ECONOMY, "5",
		Vector2i(1, 1), 40, 0, 180.0, 0.0, 2.0, 10.0, "lumber_t2", true, "lumber_mill", 4,
		6.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 30, 20,
		Color(0.28, 0.55, 0.28), 2.2
	)
	_buildings["lumber_t2"] = _make_building(
		"lumber_t2", "Sawmill", BuildingData.Category.ECONOMY, "",
		Vector2i(1, 1), 120, 10, 380.0, 2.0, 2.0, 12.0, "", false, "lumber_mill", 4,
		16.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 60, 40,
		Color(0.18, 0.42, 0.22), 2.8
	)
	_buildings["econ_t1"] = _make_building(
		"econ_t1", "Tent", BuildingData.Category.ECONOMY, "6",
		Vector2i(1, 1), 20, 0, 150.0, 0.0, 2.0, 10.0, "econ_t2", false, "econ_house", 2,
		2.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 20, 10,
		Color(0.72, 0.62, 0.38), 1.6
	)
	_buildings["econ_t2"] = _make_building(
		"econ_t2", "Cottage", BuildingData.Category.ECONOMY, "",
		Vector2i(1, 1), 60, 0, 300.0, 1.0, 2.0, 10.0, "econ_t3", false, "econ_house", 2,
		0.0, 0.25, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 40, 25,
		Color(0.70, 0.55, 0.32), 2.4
	)
	_buildings["econ_t3"] = _make_building(
		"econ_t3", "Manor", BuildingData.Category.ECONOMY, "",
		Vector2i(1, 1), 150, 15, 550.0, 2.0, 2.0, 12.0, "econ_t4", false, "econ_house", 2,
		0.0, 0.75, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 75, 45,
		Color(0.62, 0.48, 0.28), 3.2
	)
	_buildings["econ_t4"] = _make_building(
		"econ_t4", "Treasury", BuildingData.Category.ECONOMY, "",
		Vector2i(1, 1), 300, 60, 900.0, 4.0, 2.0, 14.0, "", false, "econ_house", 2,
		0.0, 2.5, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 120, 80,
		Color(0.85, 0.70, 0.22), 3.8
	)
	_buildings["slayer_guild"] = _make_building(
		"slayer_guild", "Slayer's Guild", BuildingData.Category.OFFENSE, "7",
		Vector2i(2, 2), 200, 80, 600.0, 3.0, 2.0, 14.0, "", false, "slayer_guild", 1,
		0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, false, 0.0, 110, 70,
		Color(0.45, 0.28, 0.62), 4.0
	)


func _build_abilities() -> void:
	_abilities["blink_step"] = _make_ability(
		"blink_step", 0, "Blink Step",
		"Teleports Human to the nearest walkable cell in walk_grid up to 8m toward cursor. Grid ray-check allows crossing BUILDING cells (hopping your own wall) but blocks crossing CLIFF or locked SANCTUM_GATE cells (clamps before the cliff/gate).",
		AbilityData.TargetType.POINT, 1, 1,
		[14.0] as Array[float], [8.0] as Array[float], [0.0] as Array[float],
		8.0, 0.0, 1.0
	)
	_abilities["emergency_repair"] = _make_ability(
		"emergency_repair", 1, "Emergency Repair",
		"Instantly restores 150 HP to target friendly structure and doubles repair rate for 4.0s.",
		AbilityData.TargetType.BUILDING_ALLY, 1, 1,
		[18.0] as Array[float], [150.0] as Array[float], [4.0] as Array[float],
		8.0, 0.0, 1.0
	)
	_abilities["silver_flare"] = _make_ability(
		"silver_flare", 2, "Silver Flare",
		"Launches a flare revealing a 12m radius for 6.0s (reveals Vampires in Mist Form).",
		AbilityData.TargetType.POINT, 1, 1,
		[25.0] as Array[float], [0.0] as Array[float], [6.0] as Array[float],
		24.0, 12.0, 1.0
	)
	_abilities["sanctuary_ward"] = _make_ability(
		"sanctuary_ward", 3, "Sanctuary Ward",
		"Renders target friendly Wall or Tower invulnerable for 3.0s (golden barrier VFX).",
		AbilityData.TargetType.BUILDING_ALLY, 1, 1,
		[60.0] as Array[float], [0.0] as Array[float], [3.0] as Array[float],
		10.0, 0.0, 1.0
	)
	_abilities["silver_volley"] = _make_ability(
		"silver_volley", 0, "Silver Volley",
		"Fires a fast piercing silver bolt dealing 95 damage (+25 bonus vs Mist Form) to all Vampire-team units in a line.",
		AbilityData.TargetType.DIRECTION, 1, 1,
		[6.0] as Array[float], [95.0] as Array[float], [25.0] as Array[float],
		12.0, 0.0, 1.0
	)
	_abilities["silver_net"] = _make_ability(
		"silver_net", 1, "Silver Net",
		"Launches a homing net that roots target Vampire/Familiar for 2.0s (prevents movement and dashes; deals 40 damage).",
		AbilityData.TargetType.UNIT_ENEMY, 1, 1,
		[14.0] as Array[float], [40.0] as Array[float], [2.0] as Array[float],
		10.0, 0.0, 1.0
	)
	_abilities["hunters_dash"] = _make_ability(
		"hunters_dash", 2, "Hunter's Dash",
		"Quick roll/dash + grants +25% move speed for 2.0s.",
		AbilityData.TargetType.DIRECTION, 1, 1,
		[10.0] as Array[float], [0.25] as Array[float], [2.0] as Array[float],
		6.0, 0.0, 1.0
	)
	_abilities["stake_of_dawn"] = _make_ability(
		"stake_of_dawn", 3, "Stake of Dawn",
		"Fires an execution bolt dealing 140 + 25% of target's missing HP as damage.",
		AbilityData.TargetType.UNIT_ENEMY, 1, 1,
		[35.0] as Array[float], [140.0] as Array[float], [0.25] as Array[float],
		8.0, 0.0, 1.0
	)
	_abilities["shadow_strike"] = _make_ability(
		"shadow_strike", 0, "Shadow Strike",
		"Dashes rapidly through units (stops at walls/cliffs), dealing 60 / 95 / 135 damage to the first enemy unit or building struck.",
		AbilityData.TargetType.DIRECTION, 1, 3,
		[9.0, 8.0, 7.0] as Array[float], [60.0, 95.0, 135.0] as Array[float], [0.0, 0.0, 0.0] as Array[float],
		8.0, 0.0, 1.0
	)
	_abilities["sanguine_cleave"] = _make_ability(
		"sanguine_cleave", 1, "Sanguine Cleave",
		"Blood shockwave dealing 55 / 90 / 130 damage (1.5x bonus vs Buildings) and healing self for 30% of damage dealt.",
		AbilityData.TargetType.INSTANT, 1, 3,
		[10.0, 9.0, 8.0] as Array[float], [55.0, 90.0, 130.0] as Array[float], [0.30, 0.30, 0.30] as Array[float],
		4.5, 4.5, 1.5
	)
	_abilities["mist_form"] = _make_ability(
		"mist_form", 2, "Mist Form",
		"Becomes ethereal for 2.5s / 3.0s / 3.5s: +40% move speed, 50% damage reduction, ignores unit collision, cannot attack or cast.",
		AbilityData.TargetType.INSTANT, 1, 3,
		[16.0, 14.0, 12.0] as Array[float], [0.50, 0.50, 0.50] as Array[float], [2.5, 3.0, 3.5] as Array[float],
		0.0, 0.0, 1.0
	)
	_abilities["blood_frenzy"] = _make_ability(
		"blood_frenzy", 3, "Blood Frenzy",
		"For 7.0s / 9.0s: +60% / +80% attack speed, +30% / +40% lifesteal, +25% move speed, crimson aura VFX.",
		AbilityData.TargetType.INSTANT, 4, 2,
		[45.0, 35.0] as Array[float], [0.60, 0.80] as Array[float], [7.0, 9.0] as Array[float],
		0.0, 0.0, 1.0
	)
	_abilities["dark_bolt"] = _make_ability(
		"dark_bolt", 0, "Dark Bolt",
		"Fires a shadow projectile dealing 50 / 80 / 115 damage to first enemy unit/building hit and slowing units by 30% for 2.0s.",
		AbilityData.TargetType.DIRECTION, 1, 3,
		[6.0, 5.5, 5.0] as Array[float], [50.0, 80.0, 115.0] as Array[float], [0.30, 0.30, 0.30] as Array[float],
		11.0, 0.0, 1.0
	)
	_abilities["siphon_barrier"] = _make_ability(
		"siphon_barrier", 1, "Siphon Barrier",
		"Grants a 100 / 160 / 230 HP shield for 4.0s; next 3 melee attacks deal +35 / +55 / +80 bonus damage to buildings and heal for 50% of bonus damage.",
		AbilityData.TargetType.INSTANT, 1, 3,
		[12.0, 11.0, 10.0] as Array[float], [100.0, 160.0, 230.0] as Array[float], [4.0, 4.0, 4.0] as Array[float],
		0.0, 0.0, 1.0
	)
	_abilities["blood_scent"] = _make_ability(
		"blood_scent", 2, "Blood Scent",
		"Reveals a directional pulse on the minimap & world toward the nearest Human for 4.0s, plus +25% / +35% / +45% move speed and +6m vision radius for 4.0s.",
		AbilityData.TargetType.INSTANT, 1, 3,
		[18.0, 15.0, 12.0] as Array[float], [0.25, 0.35, 0.45] as Array[float], [4.0, 4.0, 4.0] as Array[float],
		0.0, 6.0, 1.0
	)
	_abilities["dark_ascension"] = _make_ability(
		"dark_ascension", 3, "Dark Ascension",
		"Ascends into full vampiric form for 8.0s / 10.0s: +40% / +55% attack damage, +30% temporary Max HP (healed), +35% attack speed, wings/crimson VFX.",
		AbilityData.TargetType.INSTANT, 4, 2,
		[50.0, 40.0] as Array[float], [0.40, 0.55] as Array[float], [8.0, 10.0] as Array[float],
		0.0, 0.0, 1.0
	)
	_abilities["sun_flare"] = _make_ability(
		"sun_flare", 0, "Sun Flare",
		"Watchtower active: 16m global reveal for 6.0s.",
		AbilityData.TargetType.INSTANT, 1, 1,
		[45.0] as Array[float], [0.0] as Array[float], [6.0] as Array[float],
		0.0, 16.0, 1.0
	)


func _build_shop_upgrades() -> void:
	_shop_upgrades["slayer_bolts"] = _make_shop(
		"slayer_bolts", "Silvered Bolts", false, 5,
		[40, 70, 110, 160, 220] as Array[int], 0.0, "damage", 16.0
	)
	_shop_upgrades["slayer_plate"] = _make_shop(
		"slayer_plate", "Inquisitor Plate", false, 5,
		[40, 70, 110, 160, 220] as Array[int], 0.0, "hp_armor", 140.0
	)
	_shop_upgrades["slayer_boots"] = _make_shop(
		"slayer_boots", "Hunter Boots", false, 3,
		[50, 100, 160] as Array[int], 0.0, "move_speed", 0.6
	)
	_shop_upgrades["claws"] = _make_shop(
		"claws", "Claws of Ruin", false, 5,
		[40, 70, 110, 160, 220] as Array[int], 0.0, "damage", 12.0
	)
	_shop_upgrades["carapace"] = _make_shop(
		"carapace", "Sanguine Carapace", false, 5,
		[40, 70, 110, 160, 220] as Array[int], 0.0, "hp_armor", 120.0
	)
	_shop_upgrades["boots"] = _make_shop(
		"boots", "Shadowstep Boots", false, 3,
		[50, 100, 160] as Array[int], 0.0, "move_speed", 0.8
	)
	_shop_upgrades["siege_fangs"] = _make_shop(
		"siege_fangs", "Siege Fangs", false, 5,
		[45, 80, 120, 170, 230] as Array[int], 0.0, "siege_mult", 0.20
	)
	_shop_upgrades["blood_vial"] = _make_shop(
		"blood_vial", "Blood Vial", true, 1,
		[35] as Array[int], 30.0, "heal_vial", 0.40
	)
	_shop_upgrades["blood_ward"] = _make_shop(
		"blood_ward", "Blood Ward", true, 1,
		[25] as Array[int], 45.0, "ward", 100.0
	)


func _make_unit(
	role_id: String,
	display_name: String,
	team: int,
	max_hp: float,
	hp_per_level: float,
	hp_regen: float,
	armor: float,
	move_speed: float,
	attack_damage: float,
	damage_per_level: float,
	attack_range: float,
	attack_cooldown: float,
	is_ranged: bool,
	vision_radius: float,
	collision_radius: float,
	can_level: bool,
	ability_ids: Array[String],
	mesh_color: Color
) -> UnitStatsData:
	var data: UnitStatsData = UnitStatsData.new()
	data.role_id = role_id
	data.display_name = display_name
	data.team = team
	data.max_hp = max_hp
	data.hp_per_level = hp_per_level
	data.hp_regen = hp_regen
	data.armor = armor
	data.move_speed = move_speed
	data.attack_damage = attack_damage
	data.damage_per_level = damage_per_level
	data.attack_range = attack_range
	data.attack_cooldown = attack_cooldown
	data.is_ranged = is_ranged
	data.vision_radius = vision_radius
	data.collision_radius = collision_radius
	data.can_level = can_level
	data.ability_ids = ability_ids
	data.mesh_color = mesh_color
	data.mesh_scale = Vector3.ONE
	return data


func _make_building(
	id: String,
	display_name: String,
	category: BuildingData.Category,
	hotkey: String,
	footprint: Vector2i,
	lumber_cost: int,
	gold_cost: int,
	max_hp: float,
	armor: float,
	build_time: float,
	vision_radius: float,
	upgrade_to_id: String,
	requires_tree_nearby: bool,
	limit_group: String,
	max_per_player: int,
	lumber_per_sec: float,
	gold_per_sec: float,
	attack_damage: float,
	attack_range: float,
	attack_cooldown: float,
	slow_percent: float,
	slow_duration: float,
	true_sight: bool,
	thorns_damage: float,
	vampire_gold_cap: int,
	vampire_kill_gold: int,
	color: Color,
	mesh_height: float
) -> BuildingData:
	var data: BuildingData = BuildingData.new()
	data.id = id
	data.display_name = display_name
	data.category = category
	data.hotkey = hotkey
	data.footprint = footprint
	data.lumber_cost = lumber_cost
	data.gold_cost = gold_cost
	data.max_hp = max_hp
	data.armor = armor
	data.build_time = build_time
	data.vision_radius = vision_radius
	data.upgrade_to_id = upgrade_to_id
	data.upgrade_time = 3.0
	data.requires_tree_nearby = requires_tree_nearby
	data.limit_group = limit_group
	data.max_per_player = max_per_player
	data.lumber_per_sec = lumber_per_sec
	data.gold_per_sec = gold_per_sec
	data.attack_damage = attack_damage
	data.attack_range = attack_range
	data.attack_cooldown = attack_cooldown
	data.projectile_speed = 28.0
	data.slow_percent = slow_percent
	data.slow_duration = slow_duration
	data.true_sight = true_sight
	data.thorns_damage = thorns_damage
	data.vampire_gold_cap = vampire_gold_cap
	data.vampire_kill_gold = vampire_kill_gold
	data.color = color
	data.mesh_height = mesh_height
	return data


func _make_ability(
	id: String,
	slot: int,
	display_name: String,
	description: String,
	target_type: AbilityData.TargetType,
	unlock_level: int,
	max_rank: int,
	cooldowns: Array[float],
	values_primary: Array[float],
	values_secondary: Array[float],
	cast_range: float,
	radius: float,
	building_damage_mult: float
) -> AbilityData:
	var data: AbilityData = AbilityData.new()
	data.id = id
	data.slot = slot
	data.display_name = display_name
	data.description = description
	data.target_type = target_type
	data.unlock_level = unlock_level
	data.max_rank = max_rank
	data.cooldowns = cooldowns
	data.values_primary = values_primary
	data.values_secondary = values_secondary
	data.cast_range = cast_range
	data.radius = radius
	data.building_damage_mult = building_damage_mult
	return data


func _make_shop(
	id: String,
	display_name: String,
	is_consumable: bool,
	max_rank: int,
	costs: Array[int],
	cooldown: float,
	stat_key: String,
	bonus_per_rank: float
) -> ShopUpgradeData:
	var data: ShopUpgradeData = ShopUpgradeData.new()
	data.id = id
	data.display_name = display_name
	data.is_consumable = is_consumable
	data.max_rank = max_rank
	data.costs = costs
	data.cooldown = cooldown
	data.stat_key = stat_key
	data.bonus_per_rank = bonus_per_rank
	return data
