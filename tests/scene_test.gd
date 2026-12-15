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
	for i in 40:
		var id := "site%d" % i
		site.exits.append({"to_room_id":id,"direction":"north"})
		snap.rooms.append({"room_id":id,"name":id,"entities":[],"exits":[]})
	snap.sequence = 50
	check(watch._apply(snap) and watch.district.places.port == position_before, "stable existing layout")
	var occupied := {}
	for point in watch.district.places.values():
		occupied[point] = true
	check(occupied.size() == 41, "unique site placement")
	watch._control("Home")
	check(watch.focus == "", "overview")
	watch._select("site0")
	watch._control("+")
	watch._control("↶")
	watch._orbit(1)
	check(watch.camera.size > 0 and watch.camera.transform.is_finite(), "camera")
	snap.rooms = [site]
	site.exits = []
	snap.sequence = 51
	check(watch._apply(snap) and watch.focus == "" and watch.district.places.size() == 1, "remove selected site")
	print("Scene failures = ", failures)
	quit(1 if failures else 0)
