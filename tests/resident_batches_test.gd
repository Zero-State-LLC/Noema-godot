extends SceneTree

const View = preload("res://projection.gd")
const District = preload("res://district.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var frame: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/browser-watch-valid.json"))
	var view := View.new()
	var district := District.new()
	root.add_child(district)
	check(view.accept(frame), "public fixture is valid")
	district.rebuild(view)
	var first_room: String = frame.agents[0].room_id
	var next_room := "frontier-gate" if first_room != "frontier-gate" else "market-hall"
	var caption_id: int = district.caption_nodes[first_room].get_instance_id()
	var first_slots := district.facility_slots.duplicate(true)
	var first_places := district.places.duplicate(true)
	var first_static_meshes := mesh_ids(district)
	var first_shapes: int = district.shape_count

	frame = frame.duplicate(true)
	frame.sequence += 1
	frame.agents[0].room_id = next_room
	check(view.accept(frame), "resident movement advances the view")
	district.rebuild(view)
	check(district.caption_nodes[first_room].get_instance_id() == caption_id, "movement preserves room nodes")
	check(mesh_ids(district) == first_static_meshes, "movement keeps the existing mesh batches")
	check(district.places == first_places and district.facility_slots == first_slots, "movement preserves topology and facilities")
	check(not district.anchors.has([first_room,"resident",0]) and district.anchors.has([next_room,"resident",0]),
		"resident anchor moves without leaving a stale picking target")
	check(district.shape_count == first_shapes, "moving preserves total visible instances")

	frame = frame.duplicate(true)
	frame.sequence += 1
	frame.agents.clear()
	check(view.accept(frame), "empty resident update advances the view")
	district.rebuild(view)
	check(district.caption_nodes[first_room].get_instance_id() == caption_id, "departure preserves caption nodes")
	check(not district.anchors.has([next_room,"resident",0]), "departure removes resident anchors")
	check(district.shape_count == first_shapes-9, "departure removes the nine resident instances")
	check(visible_instances(district) == district.shape_count, "departed instances are no longer visible")
	var allocated := 0
	for node in district.get_children():
		if node is MultiMeshInstance3D:
			allocated += node.multimesh.instance_count
	check(allocated == first_shapes, "departure retains allocated capacity without showing it")

	frame = frame.duplicate(true)
	frame.sequence += 1
	for index in 13:
		frame.agents.append({"resident_id":"resident.grow.%d"%index,"label":"Resident %d"%index,"room_id":next_room})
	check(view.accept(frame), "larger population advances the view")
	district.rebuild(view)
	check(mesh_ids(district) == first_static_meshes, "batch growth retains mesh nodes")
	check(district.shape_count == first_shapes-9+12*9, "growth respects the per-site resident limit")
	check(district.anchors.has([next_room,"resident",11]) and not district.anchors.has([next_room,"resident",12]),
		"only the first twelve resident rows have scene anchors")

	frame = frame.duplicate(true)
	frame.sequence += 1
	frame.agents.pop_front()
	check(view.accept(frame), "resident reordering advances the view")
	district.rebuild(view)
	check(district.anchors.has([next_room,"resident",11]) and view.agents[11].resident_id == "resident.grow.12",
		"a resident outside the previous display limit is promoted in current frame order")
	check(visible_instances(district) == district.shape_count, "batch visibility equals the visible scene instance count")

	frame = frame.duplicate(true)
	frame.sequence += 1
	frame.rooms[0].name += " Annex"
	check(view.accept(frame), "room update advances the view")
	district.rebuild(view)
	check(district.caption_nodes[first_room].get_instance_id() != caption_id, "room changes rebuild static geometry")
	frame = frame.duplicate(true)
	frame.sequence += 1
	frame.rooms.clear()
	frame.agents.clear()
	check(view.accept(frame), "empty world projection advances the view")
	district.rebuild(view)
	check(district.shape_count == 0 and district.anchors.is_empty() and district.caption_nodes.is_empty()
		and mesh_ids(district).is_empty(), "empty world clears old mesh batches and selection targets")
	print("Resident batch failures = ",failures)
	quit(1 if failures else 0)

func visible_instances(district: Node3D) -> int:
	var count := 0
	for node in district.get_children():
		if node is MultiMeshInstance3D:
			count += node.multimesh.visible_instance_count
	return count

func mesh_ids(district: Node3D) -> Array:
	return district.get_children().filter(func(node): return node is MultiMeshInstance3D).map(
		func(node): return node.get_instance_id()
	)

func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ",message)
	else:
		failures += 1
		push_error("FAIL: " + message)
