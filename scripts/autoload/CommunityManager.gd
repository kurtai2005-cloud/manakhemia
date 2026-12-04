extends Node
## Pet list, stock, and free-station queries. Pathing stays in Phase1Actions.

var running := false
var doc: Dictionary = {}
var pets: Array[PetAgent] = []
var stations: Array[Workstation] = []
var food := 0
var materials := 0
var shards := 0
var clock_min := 8.0 * 60.0
var selected: PetAgent
var reserve_log: Array = []
var _card_t := 0.0
var _focus_i := -1
var _world: Node


func bind(phase1: Node) -> void:
	if running:
		return
	running = true
	_world = phase1.get("world")
	doc = _load()
	if Sim:
		Phase1Registry.ensure(Sim.state)
	_make_stations()
	_make_pets()
	food = 2
	var actions: Node = phase1.get("actions")
	if actions and actions.has_signal("pet_arrived") and not actions.is_connected("pet_arrived", _on_arrived):
		actions.connect("pet_arrived", _on_arrived)


func _process(dt: float) -> void:
	if not running:
		return
	clock_min += dt * 0.35
	_expire_reserves()
	_card_t += dt
	if _card_t > 0.5 and selected:
		_card_t = 0.0
		refresh_card()
	if CollectionSystem and CollectionSystem.has_method("stardust"):
		shards = int(CollectionSystem.call("stardust"))


func top_line() -> String:
	var h := int(clock_min / 60.0) % 24
	var m := int(clock_min) % 60
	return "寵物 %d  食物 %d  材料 %d  碎片 %d  %02d:%02d" % [pets.size(), food, materials, shards, h, m]


func add_material(n: int) -> void:
	materials = maxi(0, materials + n)


func add_food(n: int) -> void:
	food = maxi(0, food + n)


func food_count() -> int:
	return food


func material_count() -> int:
	return materials


func cfg_num(key: String, fallback: float) -> float:
	return float(doc.get(key, fallback))


func pace_of(which: String) -> Dictionary:
	var all: Dictionary = doc.get("personalities", {})
	var row: Variant = all.get(which, {})
	if row is Dictionary:
		return row
	return {}


func free_station(kind: String, asker: String) -> Workstation:
	for station in stations:
		if station.kind == kind and station.is_free_for(asker):
			return station
	return null


func note_reserve(station_id: String, pet_id: String, op: String) -> void:
	reserve_log.append({"station": station_id, "pet": pet_id, "op": op})
	print("RESERVE ", op, " ", station_id, " ", pet_id)


func reserve_conflict() -> bool:
	var held := {}
	for ev in reserve_log:
		var sid := str(ev.get("station", ""))
		if str(ev.get("op", "")) == "reserve":
			if held.has(sid):
				return true
			held[sid] = str(ev.get("pet", ""))
		else:
			held.erase(sid)
	return false


func select(pet: PetAgent) -> void:
	if pet and pet.has_method("on_interrupt"):
		pet.on_interrupt(true)
	selected = pet
	var hud: Node = _hud()
	if hud and hud.has_method("show_pet_card"):
		hud.call("show_pet_card", pet)
	if AudioManager:
		AudioManager.play("sfx_ui_card_open")
		if AudioManager.has_method("tune_last"):
			AudioManager.tune_last("UI", 1.0, 0.0)


func refresh_card() -> void:
	if selected and is_instance_valid(selected):
		var hud: Node = _hud()
		if hud and hud.has_method("show_pet_card"):
			hud.call("show_pet_card", selected)


func pat_selected() -> void:
	if selected:
		selected.play_pat()
		refresh_card()


func snack_selected() -> void:
	if selected:
		selected.play_snack()
		refresh_card()


func assign_selected(role: String) -> void:
	if selected:
		selected.set_role(role)
		refresh_card()


func weights_for(role: String) -> Dictionary:
	var all: Variant = doc.get("role_weights", {})
	if all is Dictionary:
		var row: Variant = (all as Dictionary).get(role, {})
		if row is Dictionary:
			return row
	return {}


func cycle_focus() -> void:
	if pets.is_empty():
		return
	_focus_i = (_focus_i + 1) % pets.size()
	var pet := pets[_focus_i]
	selected = pet
	var p1 := get_node_or_null("/root/Phase1")
	var main: Node = p1.get("host") if p1 else null
	if main:
		var look := Vector3(pet.global_position.x, 58.0, pet.global_position.z)
		main.set("phase1_manual", true)
		main.set("follow_walker", null)
		main.set("phase1_from", main.get("phase1_to"))
		main.set("phase1_to", look)
		main.set("phase1_t", 0.0)
	refresh_card()


func nearest_other(pet: PetAgent) -> PetAgent:
	var best: PetAgent
	var best_d := 1.0e9
	for other in pets:
		if other == pet:
			continue
		var d := other.global_position.distance_to(pet.global_position)
		if d < best_d:
			best_d = d
			best = other
	return best


func camera_subject() -> PetAgent:
	for pet in pets:
		if pet.state == PetAgent.State.COOK or pet.state == PetAgent.State.WORK_GARDEN or pet.state == PetAgent.State.EAT:
			return pet
	for pet in pets:
		if pet.carrying:
			return pet
	return pets[0] if not pets.is_empty() else null


func _on_arrived(id: String, kind: String) -> void:
	for pet in pets:
		if pet.data and pet.data.id == id:
			pet.note_arrived(kind)
			return


func _load() -> Dictionary:
	var raw := FileAccess.get_file_as_string("res://data/phase1_community.json")
	var parsed: Variant = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else {}


func _make_stations() -> void:
	if _world == null:
		return
	var parent := _world.get("zones") as Node3D
	if parent == null:
		return
	for i in 4:
		var focus: Vector3 = _world.call("bed_pos", i)
		var box := PlanterBox.new()
		parent.add_child(box)
		box.setup_world("bed_%d" % i, "planter", focus, Vector3(focus.x + 10.0, 0.0, focus.z + 12.0))
		stations.append(box)
	var stove_at: Vector3 = _world.call("stove_pos")
	var stove := CookingStove.new()
	parent.add_child(stove)
	stove.setup_world("stove", "stove", stove_at, Vector3(stove_at.x + 10.0, 0.0, stove_at.z + 30.0))
	stations.append(stove)
	var crate_node := parent.find_child("ShopCrate", true, false) as Node3D
	var crate_at := crate_node.global_position if crate_node else Vector3(482, 0, 34)
	var crate := StorageCrate.new()
	parent.add_child(crate)
	crate.setup_world("crate", "crate", crate_at, Vector3(crate_at.x - 16.0, 0.0, crate_at.z + 12.0))
	stations.append(crate)
	var bowl := FoodBowl.new()
	parent.add_child(bowl)
	# Beside plaza WorkOutdoorStove (358, 0, -18) and ShopCrateB (362, 0, 48).
	var bowl_at := Vector3(348, 0, 4)
	bowl.setup_world("bowl", "bowl", bowl_at, Vector3(348, 0, 16))
	var packed := load("res://art/phase1/props/prop_food_bowl.glb") as PackedScene
	if packed:
		var art := packed.instantiate() as Node3D
		art.name = "BowlArt"
		bowl.add_child(art)
	stations.append(bowl)


func _expire_reserves() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var limit := cfg_num("reserve_timeout_sec", 30.0)
	for station in stations:
		if station.reserved_by == "" or now - station.reserved_since < limit:
			continue
		var holder: PetAgent
		for pet in pets:
			if pet.data and pet.data.id == station.reserved_by:
				holder = pet
				break
		if holder:
			holder.on_interrupt(true)
		else:
			station.release(station.reserved_by)


func _make_pets() -> void:
	var parent := _world.get("zones") as Node3D
	if parent == null:
		return
	var rows: Array = doc.get("pets", [])
	var spots := [Vector3(12, 0, 52), Vector3(-16, 0, 58), Vector3(8, 0, 34)]
	for i in rows.size():
		var row: Dictionary = rows[i]
		var data := PetData.new()
		data.id = str(row.get("id", "pet%d" % i))
		data.pet_name = str(row.get("name", data.id))
		var tint: Array = row.get("tint", [1, 1, 1])
		data.color_tint = Color(float(tint[0]), float(tint[1]), float(tint[2]))
		var traits: Array = row.get("traits", [])
		for bit in traits:
			data.traits.append(str(bit))
		data.role = str(row.get("role", "free"))
		data.satiety = float(row.get("satiety", 70))
		data.mood = float(row.get("mood", 70))
		data.stamina = float(row.get("stamina", 70))
		for parent_id in row.get("parents_ids", []):
			data.parents_ids.append(str(parent_id))
		data.age_stage = str(row.get("age_stage", "幼年"))
		data.generation = int(row.get("generation", 1))
		data.lane = float(row.get("lane", 0))
		var pet := PetAgent.new()
		parent.add_child(pet)
		pet.setup(data)
		pet.global_position = spots[mini(i, spots.size() - 1)]
		pets.append(pet)


func _hud() -> Node:
	var p1 := get_node_or_null("/root/Phase1")
	return p1.get("hud") if p1 else null
