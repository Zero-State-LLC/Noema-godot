extends SceneTree

const Watch = preload("res://watch.gd")
var failures := 0

func check(condition: bool, reason: String) -> void:
	if not condition:
		push_error(reason)
		failures += 1

func _initialize() -> void:
	call_deferred("_run")

func _exercise(watch: Watch, base: String, upper: String) -> void:
	var deck: Vector3 = watch.district.places[upper]
	var origin: Vector3 = watch.district.places[base]
	check(deck.y > origin.y and deck.x > origin.x and deck.z < origin.z,
		"up exit follows the shared WATCH projection direction")
	watch._select(base)
	check(watch.details.text.contains("UP   /   Workshop Annex"), "public direction in site")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_PAGEUP
	watch._unhandled_input(key)
	check(watch.focus == upper and watch.details.text.contains("workshop"), "follow up past other exits")
	key.keycode = KEY_PAGEDOWN
	watch._unhandled_input(key)
	check(watch.focus == base, "follow down")
	watch._control("Home")
	watch._orbit(1.0)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = watch.camera.unproject_position(deck)
	watch._unhandled_input(click)
	check(watch.focus == upper, "select raised deck from overview")

func _run() -> void:
	var watch := Watch.new()
	root.add_child(watch)
	var site := {"room_id":"port","name":"Port","exits":[{"direction":"east","to_room_id":"ridge"}],
		"entities":[{"label":"annex gantry","entity_type":"PROJECT","in_progress":true}]}
	var snap := {"watch_live":"watch-live/1.0","projection":"public","world_id":"test","cycle":1,"sequence":4,
		"rooms":[site,{"room_id":"ridge","name":"Ridge","entities":[],"exits":[]}],"agents":[],"recent_events":[]}
	check(watch._apply(snap), "gantry frame")
	var before := watch.district.places.duplicate()
	watch._jump("work")
	check(watch.details.text.contains("Build in progress"), "inspect gantry")
	var previous := snap.duplicate(true)
	snap.sequence += 1
	site.entities[0].erase("in_progress")
	site.exits.append({"direction":"up","to_room_id":"annex"})
	snap.rooms.append({"room_id":"annex","name":"Workshop Annex","exits":[{"direction":"down","to_room_id":"port"}],
		"entities":[{"label":"workshop","entity_type":"INFRASTRUCTURE"}]})
	check(watch._apply(snap), "commission frame")
	var commissioned_positions := watch.district.places.duplicate(true)
	snap.sequence += 1
	check(watch._apply(snap) and watch.district.places == commissioned_positions, "shared topology layout remains deterministic")
	_exercise(watch,"port","annex")
	watch._show_recording(previous)
	check(watch.district.places == before and watch.focus == "" and not watch.details.text.contains("Workshop Annex"), "rewind clears withdrawn site")
	var args := OS.get_cmdline_user_args()
	if args.size():
		var replay := Watch.new()
		root.add_child(replay)
		check(replay._replay(args), "load public Worker history")
		var build := false
		var commissioned := false
		for i in args.size():
			replay.timeline.seek(i)
			var base := "room.civic-exchange"
			var upper := base+".annex"
			if replay.view.rooms.has(upper):
				_exercise(replay,base,upper)
				commissioned = true
			elif replay.view.rooms[base].entities.any(func(e): return e.label == "annex gantry" and e.get("in_progress",false)):
				build = true
		check(build and commissioned, "Worker gantry and workshop")
		replay.timeline.seek(0)
		check(not replay.district.places.has("room.civic-exchange.annex"), "Worker rewind")
	print("Elevation failures = ",failures)
	quit(1 if failures else 0)
