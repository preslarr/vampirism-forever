class_name VampireSubclasses
extends RefCounted

const DEFAULT_ID: String = "blood_lord"
const IDS: Array[String] = ["blood_lord", "shadow_stalker", "necro_alchemist"]

const BLOOD_LORD: String = "blood_lord"
const SHADOW_STALKER: String = "shadow_stalker"
const NECRO_ALCHEMIST: String = "necro_alchemist"

const AMBUSH_WINDOW_SEC: float = 2.0
const FAMILIAR_AURA_RADIUS: float = 8.0
const PLAGUE_DURATION_SEC: float = 3.0


static func normalize(raw_id: String) -> String:
	var cleaned: String = raw_id.strip_edges().to_lower()
	if IDS.has(cleaned):
		return cleaned
	return DEFAULT_ID


static func is_valid(raw_id: String) -> bool:
	return IDS.has(raw_id.strip_edges().to_lower())


static func cycle_id(index: int) -> String:
	if IDS.is_empty():
		return DEFAULT_ID
	var wrapped: int = index % IDS.size()
	if wrapped < 0:
		wrapped += IDS.size()
	return IDS[wrapped]


static func spec_for(subclass_id: String) -> Dictionary:
	var normalized: String = normalize(subclass_id)
	if normalized == SHADOW_STALKER:
		return {
			"id": SHADOW_STALKER,
			"display_name": "Shadow Stalker",
			"short_label": "Stalker",
			"tooltip": "High-mobility assassin with faster attacks, longer vision, and ambush strikes.",
			"max_hp": 540.0,
			"armor": 2.0,
			"move_speed": 8.1,
			"attack_damage": 33.0,
			"attack_cooldown": 0.82,
			"vision_radius": 19.5,
			"siege_mult": 1.0,
			"lifesteal_percent": 0.0,
			"ambush_bonus": 0.40,
			"ability_damage_mult": 1.0,
			"ability_cooldown_mult": 1.0,
			"shadow_strike_cooldown_mult": 0.72,
			"cleave_radius_bonus": 0.0,
			"cleave_heal_bonus": 0.0,
			"cleave_building_mult": 1.5,
			"plague_dps": 0.0,
			"familiar_damage_mult": 1.0,
			"familiar_armor_bonus": 0.0,
			"tint": Color(0.42, 0.28, 0.72),
			"aura": Color(0.38, 0.22, 0.78, 0.42),
			"spawn_sfx": "ability_cast",
			"spawn_pitch": 1.28,
		}
	if normalized == NECRO_ALCHEMIST:
		return {
			"id": NECRO_ALCHEMIST,
			"display_name": "Necro-Alchemist",
			"short_label": "Alchemist",
			"tooltip": "Area-denial caster with stronger abilities, plague DoT, and a Familiar aura.",
			"max_hp": 610.0,
			"armor": 3.0,
			"move_speed": 6.8,
			"attack_damage": 32.0,
			"attack_cooldown": 1.05,
			"vision_radius": 16.5,
			"siege_mult": 1.08,
			"lifesteal_percent": 0.0,
			"ambush_bonus": 0.0,
			"ability_damage_mult": 1.22,
			"ability_cooldown_mult": 0.84,
			"shadow_strike_cooldown_mult": 0.84,
			"cleave_radius_bonus": 1.4,
			"cleave_heal_bonus": 0.0,
			"cleave_building_mult": 1.5,
			"plague_dps": 9.0,
			"familiar_damage_mult": 1.15,
			"familiar_armor_bonus": 1.0,
			"tint": Color(0.28, 0.62, 0.32),
			"aura": Color(0.22, 0.72, 0.28, 0.40),
			"spawn_sfx": "building_upgrade",
			"spawn_pitch": 0.82,
		}
	return {
		"id": BLOOD_LORD,
		"display_name": "Blood Lord",
		"short_label": "Blood Lord",
		"tooltip": "Frontline siege bruiser with bonus building damage and melee lifesteal.",
		"max_hp": 780.0,
		"armor": 4.0,
		"move_speed": 6.7,
		"attack_damage": 38.0,
		"attack_cooldown": 1.05,
		"vision_radius": 15.5,
		"siege_mult": 1.28,
		"lifesteal_percent": 0.18,
		"ambush_bonus": 0.0,
		"ability_damage_mult": 1.0,
		"ability_cooldown_mult": 1.0,
		"shadow_strike_cooldown_mult": 1.0,
		"cleave_radius_bonus": 0.9,
		"cleave_heal_bonus": 0.12,
		"cleave_building_mult": 1.75,
		"plague_dps": 0.0,
		"familiar_damage_mult": 1.0,
		"familiar_armor_bonus": 0.0,
		"tint": Color(0.72, 0.12, 0.16),
		"aura": Color(0.82, 0.10, 0.14, 0.45),
		"spawn_sfx": "melee_hit",
		"spawn_pitch": 0.74,
	}


static func display_name(subclass_id: String) -> String:
	return str(spec_for(subclass_id).get("display_name", "Blood Lord"))


static func tooltip(subclass_id: String) -> String:
	return str(spec_for(subclass_id).get("tooltip", ""))


static func tint_for(subclass_id: String) -> Color:
	return spec_for(subclass_id).get("tint", Color.DARK_RED) as Color


static func aura_for(subclass_id: String) -> Color:
	return spec_for(subclass_id).get("aura", Color(0.8, 0.1, 0.14, 0.45)) as Color


static func apply_to_unit(unit: UnitController) -> void:
	if unit == null or unit.role_id != "elder_vampire":
		return
	unit.vampire_subclass = normalize(unit.vampire_subclass)
	var spec: Dictionary = spec_for(unit.vampire_subclass)
	unit.max_hp = float(spec.get("max_hp", unit.max_hp))
	unit.hp = unit.max_hp
	unit.armor = float(spec.get("armor", unit.armor))
	unit.move_speed = float(spec.get("move_speed", unit.move_speed))
	unit.attack_damage = float(spec.get("attack_damage", unit.attack_damage))
	unit.attack_cooldown = float(spec.get("attack_cooldown", unit.attack_cooldown))
	unit.vision_radius = float(spec.get("vision_radius", unit.vision_radius))
	unit.siege_mult = float(spec.get("siege_mult", 1.0))
	unit.lifesteal_percent = float(spec.get("lifesteal_percent", 0.0))


static func resolved_ability(unit: UnitController, ability: AbilityData) -> AbilityData:
	if ability == null:
		return null
	if unit == null or unit.role_id != "elder_vampire":
		return ability
	var spec: Dictionary = spec_for(unit.vampire_subclass)
	var copy: AbilityData = _clone_ability(ability)
	if copy == null:
		return ability
	copy.cooldowns = _scaled_floats(ability.cooldowns, _cooldown_mult_for(spec, ability.id))
	copy.values_primary = ability.values_primary.duplicate()
	copy.values_secondary = ability.values_secondary.duplicate()
	copy.radius = ability.radius
	copy.building_damage_mult = ability.building_damage_mult
	copy.display_name = ability.display_name
	copy.description = ability.description
	var damage_mult: float = float(spec.get("ability_damage_mult", 1.0))
	if ability.id == "shadow_strike" or ability.id == "sanguine_cleave":
		copy.values_primary = _scaled_floats(ability.values_primary, damage_mult)
	if ability.id == "sanguine_cleave":
		copy.radius = ability.radius + float(spec.get("cleave_radius_bonus", 0.0))
		copy.building_damage_mult = float(spec.get("cleave_building_mult", ability.building_damage_mult))
		var heal_bonus: float = float(spec.get("cleave_heal_bonus", 0.0))
		if heal_bonus > 0.0:
			copy.values_secondary = _offset_floats(ability.values_secondary, heal_bonus)
	_apply_ability_flavor(copy, str(spec.get("id", DEFAULT_ID)))
	return copy


static func ability_for_unit_slot(unit: UnitController, slot: int) -> AbilityData:
	if unit == null:
		return null
	var stats: UnitStatsData = GameDatabase.get_unit(unit.role_id)
	if stats == null or slot < 0 or slot >= stats.ability_ids.size():
		return null
	return resolved_ability(unit, GameDatabase.get_ability(stats.ability_ids[slot]))


static func _cooldown_mult_for(spec: Dictionary, ability_id: String) -> float:
	if ability_id == "shadow_strike":
		return float(spec.get("shadow_strike_cooldown_mult", 1.0))
	return float(spec.get("ability_cooldown_mult", 1.0))


static func _apply_ability_flavor(ability: AbilityData, subclass_id: String) -> void:
	if subclass_id == BLOOD_LORD:
		if ability.id == "shadow_strike":
			ability.display_name = "Crimson Rush"
			ability.description = "Blood Lord dash that smashes the first enemy or wall, backed by siege plating and lifesteal."
		elif ability.id == "sanguine_cleave":
			ability.display_name = "Crimson Cleave"
			ability.description = "Wider blood shockwave with heavier building damage and stronger self-heal."
		elif ability.id == "mist_form":
			ability.description = "Blood Lord mist: durable ethereal escape with the same damage reduction and speed."
		elif ability.id == "blood_frenzy":
			ability.description = "Blood Lord frenzy: attack speed, lifesteal, and move speed stacked on innate melee sustain."
		return
	if subclass_id == SHADOW_STALKER:
		if ability.id == "shadow_strike":
			ability.display_name = "Umbral Strike"
			ability.description = "Faster Shadow dash. Hitting a foe opens a short ambush window for bonus strike damage."
		elif ability.id == "sanguine_cleave":
			ability.description = "Quick cleave for finishing isolated prey after a Shadow ambush."
		elif ability.id == "mist_form":
			ability.display_name = "Shadow Veil"
			ability.description = "Enter living shadow. The first strike after the veil drops is an ambush."
		elif ability.id == "blood_frenzy":
			ability.description = "Stalker frenzy: extreme attack speed to convert ambush openings into kills."
		return
	if subclass_id == NECRO_ALCHEMIST:
		if ability.id == "shadow_strike":
			ability.display_name = "Blight Lunge"
			ability.description = "Alchemical dash that infects the first target with plague."
		elif ability.id == "sanguine_cleave":
			ability.display_name = "Plague Burst"
			ability.description = "Wider corruption nova with bonus ability damage and plague on every victim."
		elif ability.id == "mist_form":
			ability.description = "Alchemist mist for repositioning while plague and Familiar auras keep working."
		elif ability.id == "blood_frenzy":
			ability.display_name = "Virulent Surge"
			ability.description = "Shorter-cooldown surge that empowers plague attacks and nearby Familiars."


static func _clone_ability(ability: AbilityData) -> AbilityData:
	if ability == null:
		return null
	var copy: AbilityData = AbilityData.new()
	copy.id = ability.id
	copy.slot = ability.slot
	copy.display_name = ability.display_name
	copy.description = ability.description
	copy.target_type = ability.target_type
	copy.unlock_level = ability.unlock_level
	copy.max_rank = ability.max_rank
	copy.cooldowns = ability.cooldowns.duplicate()
	copy.values_primary = ability.values_primary.duplicate()
	copy.values_secondary = ability.values_secondary.duplicate()
	copy.cast_range = ability.cast_range
	copy.radius = ability.radius
	copy.building_damage_mult = ability.building_damage_mult
	return copy


static func _scaled_floats(values: Array[float], mult: float) -> Array[float]:
	var result: Array[float] = []
	for value: float in values:
		result.append(value * mult)
	return result


static func _offset_floats(values: Array[float], bonus: float) -> Array[float]:
	var result: Array[float] = []
	for value: float in values:
		result.append(value + bonus)
	return result
