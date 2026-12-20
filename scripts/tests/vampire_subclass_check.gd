extends Node

const HEADSTART_WAIT_SEC: float = 20.0

var _failures: PackedStringArray = PackedStringArray()
var _notes: PackedStringArray = PackedStringArray()


func _ready() -> void:
	call_deferred("_boot")


func _boot() -> void:
	if name != "SubclassCheckRunner":
		var runner: Node = Node.new()
		runner.name = "SubclassCheckRunner"
		runner.set_script(get_script())
		get_tree().root.add_child(runner)
		return
	await _run()
	_print_report()
	if NetworkManager.has_active_peer():
		NetworkManager.disconnect_session()
	var scene: Node = get_tree().current_scene
	if scene != null:
		scene.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	_check_data_specs()
	_expect(NetworkManager.host_enet(7791, 8) == OK, "Host must open an ENet listen server for subclass checks")
	if not NetworkManager.has_active_peer():
		return
	GameManager.local_player_name = "SubclassHost"
	GameManager.prepare_host_lobby()
	_expect(
		str((GameManager.players[1] as Dictionary).get("vampire_subclass", "")) == VampireSubclasses.DEFAULT_ID,
		"New lobby players must default to blood_lord"
	)
	GameManager.rpc_request_team_change.rpc_id(1, GameManager.TeamPreference.HUMAN)
	GameManager.rpc_request_vampire_subclass.rpc_id(1, VampireSubclasses.SHADOW_STALKER)
	await get_tree().process_frame
	_expect(
		GameManager.vampire_subclass_of(1) == VampireSubclasses.SHADOW_STALKER,
		"Lobby subclass RPC must store the host choice"
	)
	GameManager.rpc_request_vampire_subclass.rpc_id(1, "not_a_class")
	await get_tree().process_frame
	_expect(
		GameManager.vampire_subclass_of(1) == VampireSubclasses.SHADOW_STALKER,
		"Invalid subclass IDs must be rejected by the server"
	)
	GameManager.rpc_request_vampire_subclass.rpc_id(1, VampireSubclasses.BLOOD_LORD)
	await get_tree().process_frame

	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.VAMPIRE)
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.VAMPIRE)
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.VAMPIRE)
	await get_tree().process_frame
	var bot_classes: Array[String] = []
	for bot_id: int in GameManager.bot_ids():
		bot_classes.append(GameManager.vampire_subclass_of(bot_id))
	_expect(bot_classes.size() == 3, "Host must be able to add three Vampire bots")
	_expect(bot_classes.has(VampireSubclasses.BLOOD_LORD), "Vampire bots must cycle onto Blood Lord")
	_expect(bot_classes.has(VampireSubclasses.SHADOW_STALKER), "Vampire bots must cycle onto Shadow Stalker")
	_expect(bot_classes.has(VampireSubclasses.NECRO_ALCHEMIST), "Vampire bots must cycle onto Necro-Alchemist")
	_notes.append("Vampire bot subclasses: %s" % ", ".join(bot_classes))

	var normalized: Dictionary = GameManager._normalize_players({
		1: {"name": "Host", "preference": 1, "team": -1, "vampire_subclass": "SHADOW_STALKER"},
		-1: {"name": "Bot", "preference": 1, "is_bot": true, "vampire_subclass": "bogus"},
	})
	_expect(
		str((normalized[1] as Dictionary).get("vampire_subclass", "")) == VampireSubclasses.SHADOW_STALKER,
		"_normalize_players must accept mixed-case subclass IDs"
	)
	_expect(
		str((normalized[-1] as Dictionary).get("vampire_subclass", "")) == VampireSubclasses.DEFAULT_ID,
		"_normalize_players must fall back to blood_lord for unknown IDs"
	)

	GameManager.rpc_request_headstart_change.rpc_id(1, 30)
	GameManager.start_match()
	var loaded: bool = await _wait_until(func() -> bool:
		return get_tree().current_scene != null and str(get_tree().current_scene.name) == "GameWorld"
	, 8.0)
	_expect(loaded, "Starting a subclass match must load GameWorld")
	if not loaded:
		return

	var headstart: bool = await _wait_until(func() -> bool:
		return GameManager.match_state == GameManager.MatchState.HEADSTART
	, HEADSTART_WAIT_SEC)
	_expect(headstart, "Ready-handshake must enter HEADSTART with subclassed vampires")
	if not headstart:
		return

	var elders: Array[UnitController] = _living_elders()
	_expect(elders.size() >= 3, "Three Vampire bots must spawn as Elder Vampires")
	var seen: Dictionary = {}
	for elder: UnitController in elders:
		seen[VampireSubclasses.normalize(elder.vampire_subclass)] = elder
		_expect(elder.vision_radius > 0.0, "Elder vision_radius must be applied from the subclass spec")
		var visual: Node = elder.get_node_or_null("VisualRoot/SubclassAura")
		_expect(visual != null, "Each Elder Vampire must receive a subclass aura visual")
		var anim: AnimationPlayer = elder.animation_player()
		_expect(anim != null and ArtLibrary.player_has_required_anims(anim), "Subclass visuals must keep all 6 AnimationPlayer states")
	_expect(seen.has(VampireSubclasses.BLOOD_LORD), "A Blood Lord Elder must spawn")
	_expect(seen.has(VampireSubclasses.SHADOW_STALKER), "A Shadow Stalker Elder must spawn")
	_expect(seen.has(VampireSubclasses.NECRO_ALCHEMIST), "A Necro-Alchemist Elder must spawn")

	if seen.has(VampireSubclasses.BLOOD_LORD) and seen.has(VampireSubclasses.SHADOW_STALKER) and seen.has(VampireSubclasses.NECRO_ALCHEMIST):
		_check_spawned_stats(
			seen[VampireSubclasses.BLOOD_LORD] as UnitController,
			seen[VampireSubclasses.SHADOW_STALKER] as UnitController,
			seen[VampireSubclasses.NECRO_ALCHEMIST] as UnitController
		)
		await _check_passives_and_abilities(
			seen[VampireSubclasses.BLOOD_LORD] as UnitController,
			seen[VampireSubclasses.SHADOW_STALKER] as UnitController,
			seen[VampireSubclasses.NECRO_ALCHEMIST] as UnitController
		)

	var world: Node = get_tree().current_scene
	_expect(world.get_node_or_null("Systems/BotManager") != null, "GameWorld must include BotManager for subclassed bots")
	GameManager.request_skip_headstart()
	await _wait_until(func() -> bool:
		return GameManager.match_state == GameManager.MatchState.HUNT
	, 8.0)
	await get_tree().create_timer(1.2).timeout
	_expect(_living_elders().size() >= 1, "Subclassed Vampire bots must remain valid during THE HUNT")


func _check_data_specs() -> void:
	_expect(VampireSubclasses.normalize("") == VampireSubclasses.DEFAULT_ID, "Empty subclass IDs must normalize to blood_lord")
	_expect(VampireSubclasses.cycle_id(0) == VampireSubclasses.BLOOD_LORD, "Bot cycle must start on Blood Lord")
	_expect(VampireSubclasses.cycle_id(1) == VampireSubclasses.SHADOW_STALKER, "Bot cycle must include Shadow Stalker")
	_expect(VampireSubclasses.cycle_id(2) == VampireSubclasses.NECRO_ALCHEMIST, "Bot cycle must include Necro-Alchemist")
	var lord: Dictionary = VampireSubclasses.spec_for(VampireSubclasses.BLOOD_LORD)
	var stalker: Dictionary = VampireSubclasses.spec_for(VampireSubclasses.SHADOW_STALKER)
	var necro: Dictionary = VampireSubclasses.spec_for(VampireSubclasses.NECRO_ALCHEMIST)
	_expect(float(lord.get("max_hp", 0.0)) > float(stalker.get("max_hp", 0.0)), "Blood Lord must have higher HP than Shadow Stalker")
	_expect(float(stalker.get("move_speed", 0.0)) > float(lord.get("move_speed", 0.0)), "Shadow Stalker must move faster than Blood Lord")
	_expect(float(necro.get("ability_damage_mult", 1.0)) > 1.0, "Necro-Alchemist must gain bonus ability damage")
	_expect(float(lord.get("lifesteal_percent", 0.0)) > 0.0, "Blood Lord must have passive melee lifesteal")
	_expect(float(stalker.get("ambush_bonus", 0.0)) > 0.0, "Shadow Stalker must have an ambush strike bonus")
	_expect(float(necro.get("plague_dps", 0.0)) > 0.0, "Necro-Alchemist must have a plague DoT")


func _check_spawned_stats(lord: UnitController, stalker: UnitController, necro: UnitController) -> void:
	_expect(lord.max_hp > stalker.max_hp, "Spawned Blood Lord HP must exceed Shadow Stalker HP")
	_expect(lord.siege_mult > stalker.siege_mult, "Spawned Blood Lord must keep bonus siege damage")
	_expect(lord.lifesteal_percent > 0.0, "Spawned Blood Lord must keep melee lifesteal")
	_expect(stalker.move_speed > lord.move_speed, "Spawned Shadow Stalker must be faster")
	_expect(stalker.attack_cooldown < lord.attack_cooldown, "Spawned Shadow Stalker must attack faster")
	_expect(stalker.vision_radius > lord.vision_radius, "Spawned Shadow Stalker must see farther")
	_expect(necro.attack_damage < lord.attack_damage, "Spawned Necro-Alchemist should trade melee power for casting")
	var lord_cleave: AbilityData = VampireSubclasses.ability_for_unit_slot(lord, 1)
	var necro_cleave: AbilityData = VampireSubclasses.ability_for_unit_slot(necro, 1)
	var stalker_strike: AbilityData = VampireSubclasses.ability_for_unit_slot(stalker, 0)
	var base_strike: AbilityData = GameDatabase.get_ability("shadow_strike")
	_expect(lord_cleave != null and lord_cleave.radius > 4.5, "Blood Lord cleave must be wider than the base kit")
	_expect(necro_cleave != null and necro_cleave.values_primary[0] > 55.0, "Necro-Alchemist cleave must deal bonus ability damage")
	_expect(
		stalker_strike != null and base_strike != null and stalker_strike.cooldowns[0] < base_strike.cooldowns[0],
		"Shadow Stalker Shadow Strike cooldown must be shorter"
	)
	_notes.append("Lord HP %.0f / Stalker HP %.0f / Necro HP %.0f" % [lord.max_hp, stalker.max_hp, necro.max_hp])


func _check_passives_and_abilities(lord: UnitController, stalker: UnitController, necro: UnitController) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		_failures.append("GameWorld missing during passive checks")
		return
	var combat: CombatManager = world.get_node_or_null("Systems/CombatManager") as CombatManager
	var abilities: AbilityManager = world.get_node_or_null("Systems/AbilityManager") as AbilityManager
	if combat == null or abilities == null:
		_failures.append("CombatManager and AbilityManager are required for subclass passive checks")
		return

	var dummy: UnitController = _spawn_dummy_human(lord.global_position + Vector3(1.4, 0.0, 0.0))
	_expect(dummy != null, "Passive checks need a dummy Human target")
	if dummy == null:
		return

	lord.hp = lord.max_hp * 0.5
	var lord_hp_before: float = lord.hp
	_place_target_near(dummy, lord)
	combat.apply_unit_attack(lord, dummy)
	_expect(lord.hp > lord_hp_before, "Blood Lord melee attacks must lifesteal")

	_place_target_near(dummy, stalker)
	var plain_hp: float = dummy.hp
	combat.apply_unit_attack(stalker, dummy)
	var plain_damage: float = plain_hp - dummy.hp
	_place_target_near(dummy, stalker)
	stalker.grant_ambush_window()
	combat.apply_unit_attack(stalker, dummy)
	var ambush_damage: float = dummy.max_hp - dummy.hp
	_expect(ambush_damage > plain_damage + 0.5, "Shadow Stalker ambush strikes must deal bonus damage")
	_expect(not stalker.has_ambush(), "Ambush bonus must be consumed by the strike")

	_place_target_near(dummy, necro)
	combat.apply_unit_attack(necro, dummy)
	var after_hit: float = dummy.hp
	await get_tree().create_timer(0.7).timeout
	_expect(dummy.is_alive and dummy.hp < after_hit, "Necro-Alchemist attacks must apply plague damage over time")

	abilities.server_cast_for(necro.owner_peer_id, necro.unit_id, 0, necro.global_position + Vector3(0.0, 0.0, -2.0), -1)
	var necro_cd: float = abilities.cooldown_left(necro, 0)
	abilities.server_cast_for(lord.owner_peer_id, lord.unit_id, 0, lord.global_position + Vector3(0.0, 0.0, -2.0), -1)
	var lord_cd: float = abilities.cooldown_left(lord, 0)
	_expect(necro_cd > 0.0 and lord_cd > 0.0, "Subclass ability casts must start cooldowns")
	_expect(necro_cd < lord_cd, "Necro-Alchemist ability cooldowns must be shorter than Blood Lord")

	abilities.server_cast_for(stalker.owner_peer_id, stalker.unit_id, 0, stalker.global_position + Vector3(0.0, 0.0, -3.0), -1)
	_expect(stalker.has_ambush(), "Shadow Stalker must gain an ambush window after Shadow Strike")
	_notes.append("Ambush damage %.1f vs plain %.1f" % [ambush_damage, plain_damage])


func _place_target_near(target: UnitController, attacker: UnitController) -> void:
	if target == null or attacker == null:
		return
	target.global_position = attacker.global_position + Vector3(1.3, 0.0, 0.0)
	target.hp = target.max_hp
	target.invuln_left = 0.0
	target.is_alive = true


func _spawn_dummy_human(spawn_pos: Vector3) -> UnitController:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	var units_root: Node3D = world.get_node_or_null("Units") as Node3D
	var grid: GridManager = world.get_node_or_null("Systems/GridManager") as GridManager
	var pathfinding: PathfindingManager = world.get_node_or_null("Systems/PathfindingManager") as PathfindingManager
	if units_root == null or grid == null or pathfinding == null:
		return null
	var unit_scene: PackedScene = load("res://scenes/units/Unit.tscn") as PackedScene
	if unit_scene == null:
		return null
	var unit: UnitController = unit_scene.instantiate() as UnitController
	unit.role_id = "human"
	unit.owner_peer_id = 1
	unit.unit_id = GameManager.allocate_unit_id()
	unit.name = "Unit_%d" % unit.unit_id
	unit.position = spawn_pos
	units_root.add_child(unit)
	unit.bind_world(grid, pathfinding)
	unit.hp = 5000.0
	unit.max_hp = 5000.0
	return unit


func _living_elders() -> Array[UnitController]:
	var result: Array[UnitController] = []
	var world: Node = get_tree().current_scene
	if world == null:
		return result
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return result
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.is_alive and unit.role_id == "elder_vampire":
			result.append(unit)
	return result


func _wait_until(predicate: Callable, timeout_sec: float) -> bool:
	var elapsed: float = 0.0
	while elapsed < timeout_sec:
		if bool(predicate.call()):
			return true
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	return bool(predicate.call())


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failures.append(message)


func _print_report() -> void:
	print("=== Vampire Subclass Check ===")
	for note: String in _notes:
		print("NOTE: %s" % note)
	if _failures.is_empty():
		print("PASS: lobby sync, subclass stats, passives, abilities, and bot cycling")
		return
	print("FAIL: %d issue(s)" % _failures.size())
	for failure: String in _failures:
		print(" - %s" % failure)
