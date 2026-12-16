extends SceneTree

const Watch = preload("res://watch.gd")
var failures := 0

func check(condition: bool, reason: String) -> void:
	if not condition:
		push_error(reason)
		failures += 1

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var watch := Watch.new()
	root.add_child(watch)
	var site := {"room_id":"port", "name":"Port", "exits":[], "entities":[{"label":"Lift", "entity_type":"facility", "in_progress":true}]}
	site.entities.append({"label":"Battery", "entity_type":"production"})
	var snap := {"watch_live":"watch-live/1.0", "projection":"public", "world_id":"test", "cycle":1, "sequence":4,
		"rooms":[site], "agents":[{"room_id":"port","resident_id":"resident.rivet","label":"Rivet"}], "recent_events":[]}
	check(watch._apply(snap), "first frame")
	watch._select("port")
	check(watch.details.text.contains("Rivet") and watch.details.text.contains("Lift   ·   building"), "inspector")
	var slots: Array = watch.district.facility_slots.port
	var first_count: int = watch.district.shape_count
	snap.sequence = 6
	site.entities[0].erase("in_progress")
	check(watch._apply(snap) and first_count != watch.district.shape_count, "completion changes mesh")
	check(not watch.details.text.contains("building"), "inspector refresh")
	check(watch.district.facility_slots.port == slots, "stable facility slots")
	check(not watch._apply({}) and not watch.district.visible and watch.details.text == "", "fail closed")
	watch._control("Home")
	check(watch.details.text == "", "home cannot reveal stale details")
	check(watch._apply(snap) and watch.district.visible and watch.focus == "port", "recover from equal head")
	var original: int = watch.district.marker.get_instance_id()
	snap.sequence += 1
	snap.agents[0].label = "New public label"
	check(watch._apply(snap) and watch.details.text.contains("New public label"), "refresh text without changing identity")
	check(watch.district.marker.get_instance_id() == original, "reuse unchanged geometry")
	for field in ["active","condition","ownership","resident","order","name"]:
		snap.sequence += 1
		match field:
			"active": site.active = true
			"condition": site.entities[1].condition_band = "failed"
			"ownership": site.entities[1].unclaimed = true
			"resident": snap.agents[0].resident_id = "resident.brook"
			"order": site.entities.reverse()
			"name": site.name = "Upper Port"
		check(watch._apply(snap) and watch.district.marker.get_instance_id() != original, "rebuild on "+field)
		original = watch.district.marker.get_instance_id()
	var position_before: Vector3 = watch.district.places.port
	var directions := ["north", "east", "south", "west", "northeast", "southwest", "up", "down"]
	for i in directions.size():
		var id := "site%d" % i
		site.exits.append({"to_room_id":id,"direction":directions[i]})
		snap.rooms.append({"room_id":id,"name":id,"entities":[],"exits":[]})
	snap.sequence = 52
	check(watch._apply(snap) and watch.district.places.port == position_before, "shared layout recenters around topology centroid")
	var occupied := {}
	for point in watch.district.places.values():
		occupied[point] = true
	check(occupied.size() == directions.size() + 1, "shared layout collision nudging")
	for i in range(directions.size(), 40):
		var id := "site%d" % i
		site.exits.append({"to_room_id":id, "direction":"north"})
		snap.rooms.append({"room_id":id, "name":id, "entities":[], "exits":[]})
	snap.sequence += 1
	check(watch._apply(snap) and watch.district.places.size() == 41, "dense frame retains all rooms")
	var decks: Array = watch.district.places.values()
	for i in decks.size():
		for j in range(i + 1, decks.size()):
			var delta: Vector3 = decks[i] - decks[j]
			check(maxf(absf(delta.x), absf(delta.z)) >= 8.9, "dense deck clearance and positive bridge length")
	var shared_positions: Dictionary = watch.district.places.duplicate(true)
	var marker_before_reorder: int = watch.district.marker.get_instance_id()
	site.exits.reverse()
	snap.rooms.reverse()
	snap.sequence += 1
	check(watch._apply(snap) and watch.district.marker.get_instance_id() != marker_before_reorder and
		watch.district.places == shared_positions, "shared topology layout is deterministic across a reordered rebuild")
	site.name = "Full Readable Name Preserved Beyond Thirty One"
	snap.sequence += 1
	check(watch._apply(snap) and watch.district.caption_nodes.port.text.begins_with(site.name), "full room label preserved")
	watch._control("Home")
	check(watch.focus == "", "overview")
	watch._select("site0")
	watch._control("+")
	watch._control("↶")
	watch._orbit(1)
	check(watch.camera.size > 0 and watch.camera.transform.is_finite(), "camera")
	snap.rooms = [site]
	site.exits = []
	snap.sequence += 1
	check(watch._apply(snap) and watch.focus == "" and watch.district.places.size() == 1, "remove selected site")
	var link := {"to_room_id":"annex", "direction":"north"}
	var annex := {"room_id":"annex", "name":"Annex", "entities":[], "exits":[]}
	site.exits.append(link)
	snap.rooms.append(annex)
	snap.agents.append({"room_id":"annex", "label":"Annex resident"})
	snap.sequence += 1
	for field in ["hidden room", "secret tag", "hidden exit"]:
		match field:
			"hidden room": annex.hidden = true
			"secret tag": annex.tags = ["SECRET"]
			"hidden exit": link.hidden = true
		check(not watch._apply(snap) and not watch.district.visible and watch.details.text.is_empty(),
			"public feed fails closed on " + field)
		annex.erase("hidden")
		annex.erase("tags")
		link.erase("hidden")
	check(watch._apply(snap) and watch.district.visible and watch.district.places.has("annex"),
		"corrected public frame restores topology")
	watch.district._place({
		"a":{"room_id":"a", "exits":[{"to_room_id":"b", "direction":"east"}]},
		"b":{"room_id":"b", "exits":[]}})
	check(watch.district.places.a == Vector3(-8, 0, 0) and watch.district.places.b == Vector3(8, 0, 0),
		"canonical sorted eastward layout projection")
	watch.district._place({
		"🙂":{"room_id":"🙂", "exits":[]}, "😀":{"room_id":"😀", "exits":[]},
		"é":{"room_id":"é", "exits":[]}, "a":{"room_id":"a", "exits":[]},
		"A":{"room_id":"A", "exits":[]}})
	check(watch.district.places.A.is_equal_approx(Vector3(-19.2, 0, -12.8)) and
		watch.district.places.a.is_equal_approx(Vector3(-19.2, 0, 3.2)) and
		watch.district.places["é"].is_equal_approx(Vector3(-3.2, 0, 3.2)) and
		watch.district.places["😀"].is_equal_approx(Vector3(12.8, 0, 3.2)) and
		watch.district.places["🙂"].is_equal_approx(Vector3(28.8, 0, 3.2)),
		"Unicode room ID ordering is locale-independent codepoint order")
	watch.district._place({
		"😀":{"room_id":"😀", "exits":[{"to_room_id":"🙂"}]},
		"🙂":{"room_id":"🙂", "exits":[]}})
	check(watch.district.places["😀"] == Vector3(8, 0, 0) and
		watch.district.places["🙂"] == Vector3(-8, 0, 0),
		"fallback direction uses the canonical UTF-16 ID length")
	var grid := watch.district._layout_grid({
		"0":{"room_id":"0", "exits":[
			{"direction":"east", "to_room_id":"A"},
			{"direction":"east", "to_room_id":"a"}]},
		"A":{"room_id":"A", "exits":[]}, "a":{"room_id":"a", "exits":[]}}, ["0", "A", "a"], {})
	check(grid.A == Vector2(2, 0) and grid.a == Vector2(2.5, 0.5),
		"exit destinations use codepoint tie-break ordering")
	grid = watch.district._layout_grid({
		"0":{"room_id":"0", "exits":[
			{"direction":"east", "to_room_id":"A"},
			{"direction":"East", "to_room_id":"a"}]},
		"A":{"room_id":"A", "exits":[]}, "a":{"room_id":"a", "exits":[]}}, ["0", "A", "a"], {})
	check(grid.A == Vector2(2.5, 0.5) and grid.a == Vector2(2, 0),
		"exit directions use codepoint ordering")
	print("Scene failures = ", failures)
	quit(1 if failures else 0)
