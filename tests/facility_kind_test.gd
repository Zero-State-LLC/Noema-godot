extends SceneTree

const Watch = preload("res://watch.gd")
const PORT := "annex"
const HOSTED_ANNEX := "room.annex.1"
const PRESS := Vector3(1.39, 0.34, 1.09)
const SHUTTER := Vector3(0.89, 0.95, 0.08)
const PRESS_OFFSET := Vector3(0, 1.94, 0)
const SHUTTER_OFFSET := Vector3(0, 0.71, 0.58)
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _has_part(watch: Watch, room: String, index: int, offset: Vector3, size: Vector3) -> bool:
	var base: Variant = watch.district.anchors.get([room, "object", index])
	var instance: MultiMeshInstance3D = watch.district.batch_nodes.get(0)
	if not base is Vector3 or instance == null or not instance.multimesh.mesh is BoxMesh:
		return false
	var parts: Array = watch.district.static_batches.get(0, [])
	for i in mini(parts.size(), instance.multimesh.visible_instance_count):
		var transform: Transform3D = parts[i][0]
		if transform.origin.is_equal_approx(base - Vector3.UP + offset) and transform.basis.get_scale().is_equal_approx(size):
			return true
	return false

func _press(watch: Watch, room: String, index: int = 0) -> bool:
	return _has_part(watch, room, index, PRESS_OFFSET, PRESS)

func _shutter(watch: Watch, room: String, index: int = 0) -> bool:
	return _has_part(watch, room, index, SHUTTER_OFFSET, SHUTTER)

func _frame() -> Dictionary:
	return {"watch_live":"watch-live/1.0","projection":"public","world_id":"facility-kind-fixture",
		"cycle":0,"sequence":12,"rooms":[{"room_id":PORT,"name":"Annex","exits":[],
			"entities":[{"label":"Spindle Station","entity_type":"INFRASTRUCTURE","condition_band":"ok"},
				{"label":"workshop","entity_type":"INFRASTRUCTURE","condition_band":"ok"}]}],
		"agents":[],"recent_events":[]}

func _run() -> void:
	var watch := Watch.new()
	root.add_child(watch)
	var snap := _frame()
	var renamed: Dictionary = snap.rooms[0].entities[0]
	var lookalike: Dictionary = snap.rooms[0].entities[1]
	check(watch._apply(snap) and _shutter(watch, PORT) and _shutter(watch, PORT, 1),
		"An absent class keeps both infrastructure meshes generic, including the exact legacy label")
	var generic := watch.district.marker.get_instance_id()
	renamed.facility_kind = "workshop"
	watch._consume(JSON.stringify(snap))
	check(watch.district.visible and watch.view.sequence == 12 and watch.view.cycle == 0 and watch.view.events.is_empty(),
		"A same-head class refresh does not create an event or advance time")
	check(_press(watch, PORT) and not _shutter(watch, PORT) and _shutter(watch, PORT, 1)
		and not _press(watch, PORT, 1) and watch.district.marker.get_instance_id() != generic,
		"The renamed Workshop selects the press mesh and the lookalike keeps the shutter mesh")
	var typed := watch.district.marker.get_instance_id()
	watch._consume(JSON.stringify(snap))
	check(watch.district.marker.get_instance_id() == typed, "An identical same-head frame reuses the press mesh")
	for bad in ["generator", "Workshop", "", null, 1, false, [], {"kind":"workshop"}]:
		renamed.facility_kind = bad
		check(watch._apply(snap) and _shutter(watch, PORT) and not _press(watch, PORT),
			"An optional unknown or malformed class keeps the feed and generic mesh")
	renamed.erase("facility_kind")
	check(watch._apply(snap) and _shutter(watch, PORT), "Same-head omission removes the Workshop geometry")
	snap.sequence += 1
	lookalike.entity_type = "RUIN"
	lookalike.facility_kind = "workshop"
	check(watch._apply(snap) and not _press(watch, PORT, 1) and not _shutter(watch, PORT, 1),
		"A Workshop hint on a non-infrastructure object cannot change its type or geometry")
	snap.sequence += 1
	renamed.facility_kind = "workshop"
	renamed.in_progress = true
	check(watch._apply(snap) and watch.view.building_count == 1 and not _press(watch, PORT),
		"The existing construction lifecycle still selects the scaffold")
	snap.sequence += 1
	renamed.erase("in_progress")
	renamed.condition_band = "failed"
	check(watch._apply(snap) and _press(watch, PORT) and watch.view.rooms[PORT].entities[0].condition_band == "failed",
		"A failed Workshop keeps its class and condition without claiming readiness")
	snap.sequence += 1
	snap.recent_events = [{"line":"Private or public prose never names a mesh"}]
	renamed.erase("facility_kind")
	check(watch._apply(snap) and _shutter(watch, PORT), "Event prose cannot select a Workshop mesh")
	_rewind()
	var archives := OS.get_cmdline_user_args()
	if not archives.is_empty() and archives[0] == "--typed-hosted":
		_typed_hosted_archives(archives.slice(1))
	elif not archives.is_empty():
		_legacy_archives(archives)
	print("Facility kind failures = ", failures)
	quit(1 if failures else 0)

func _rewind() -> void:
	var old := _frame()
	var next := old.duplicate(true)
	next.rooms[0].entities[0].facility_kind = "workshop"
	var later := next.duplicate(true)
	later.sequence += 1
	later.rooms[0].entities[0].facility_kind = "unrecognized"
	var paths := PackedStringArray()
	var bytes: Array[PackedByteArray] = []
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	for row in [old, next, later]:
		var path := "res://build/facility-kind-replay-%d.json" % paths.size()
		var body := JSON.stringify(row).to_utf8_buffer()
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_buffer(body)
		file.close()
		paths.append(path)
		bytes.append(body)
	var watch := Watch.new()
	root.add_child(watch)
	if not watch._replay(paths):
		check(false, "Replay accepts mixed old, typed and unknown fields at their original heads")
		return
	check(watch.timeline.frames == bytes and _shutter(watch, PORT), "Replay retains exact bytes and begins on generic old geometry")
	watch.timeline.next_button.pressed.emit()
	check(watch.view.sequence == 12 and _press(watch, PORT), "Replay steps to the typed mesh at the same head")
	watch.timeline.next_button.pressed.emit()
	check(watch.view.sequence == 13 and _shutter(watch, PORT), "The later unknown class renders generic")
	watch.timeline.previous_button.pressed.emit()
	check(_press(watch, PORT), "Rewind restores the recorded class")
	watch.timeline.previous_button.pressed.emit()
	check(_shutter(watch, PORT) and not watch.view.rooms[PORT].entities[0].has("facility_kind"),
		"Rewind does not enrich the older recording")
	for path in paths:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _legacy_archives(paths: PackedStringArray) -> void:
	var watch := Watch.new()
	root.add_child(watch)
	if not watch._replay(paths):
		check(false, "Read the unmodified pre-extension hosted archive")
		return
	var visible_workshop := 0
	for i in paths.size():
		watch.timeline.seek(i)
		check(watch.timeline.frames[i] == FileAccess.get_file_as_bytes(paths[i]), "Legacy archive bytes stay exact")
		var annex: Dictionary = watch.view.rooms.get(HOSTED_ANNEX, {})
		for entity in annex.get("entities", []):
			if entity.get("label") != "Commissioned Workshop":
				continue
			visible_workshop += 1
			check(not entity.has("facility_kind") and _shutter(watch, HOSTED_ANNEX) and not _press(watch, HOSTED_ANNEX),
				"An unannotated hosted Workshop remains generic")
	check(visible_workshop == 3, "Exercise all three unannotated commissioned legacy frames")

func _typed_hosted_archives(paths: PackedStringArray) -> void:
	if paths.size() != 4:
		check(false, "Expected the four ordered annotated Workshop captures")
		return
	var watch := Watch.new()
	root.add_child(watch)
	if not watch._replay(paths):
		check(false, "Read the exact annotated public capture through normal replay")
		return
	var sequences: Array[int] = []
	var first_workshop := -1
	for i in paths.size():
		watch.timeline.seek(i)
		var bytes := FileAccess.get_file_as_bytes(paths[i])
		var body: Dictionary = JSON.parse_string(bytes.get_string_from_utf8())
		check(watch.timeline.frames[i] == bytes and watch.view.sequence == int(body.sequence),
			"Frame %d retains its exact bytes and authoritative head" % i)
		check(sequences.is_empty() or watch.view.sequence > sequences[-1], "Ordered hosted capture")
		sequences.append(watch.view.sequence)
		if i == 0:
			check(not watch.view.rooms.has(HOSTED_ANNEX) and not watch.district.places.has(HOSTED_ANNEX),
				"The annex has no geometry before commissioning")
			continue
		var annex: Dictionary = watch.view.rooms.get(HOSTED_ANNEX, {})
		var entities: Array = annex.get("entities", [])
		var workshops := 0
		for index in entities.size():
			var entity: Dictionary = entities[index]
			if entity.get("facility_kind") != "workshop":
				continue
			workshops += 1
			if i == 1:
				first_workshop = index
			check(entity.get("entity_type") == "INFRASTRUCTURE" and not entity.get("in_progress",false)
				and entity.get("condition_band") == "ok" and _press(watch, HOSTED_ANNEX, index)
				and not _shutter(watch, HOSTED_ANNEX, index),
				"Frame %d submits the typed Workshop press instead of the generic shutter" % i)
		check(workshops == 1, "Frame %d contains one authoritative Workshop class in the annex" % i)
		if i >= 2:
			check(annex.get("players_present",0) > 0, "Visitor visible in the recovered annex")
	watch.timeline.seek(0)
	check(not watch.district.places.has(HOSTED_ANNEX), "Rewinding removes the commissioned Workshop")
	watch.timeline.seek(1)
	check(watch.view.sequence == sequences[1] and first_workshop >= 0 and _press(watch, HOSTED_ANNEX, first_workshop),
		"Seeking forward restores the actual Workshop press at its original head")
	print("TYPED_WORKSHOP_GEOMETRY frames=", paths.size(), " sequences=", sequences)
