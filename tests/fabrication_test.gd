extends SceneTree

const Watch = preload("res://watch.gd")
var failures := 0

func check(condition: bool, reason: String) -> void:
	if not condition:
		push_error(reason)
		failures += 1

func _initialize() -> void:
	call_deferred("_run")

func _jump(watch: Watch) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_F
	key.pressed = true
	watch._unhandled_input(key)

func _run() -> void:
	var watch := Watch.new()
	root.add_child(watch)
	var entity := {"label":"workshop","entity_type":"INFRASTRUCTURE","condition_band":"ok"}
	var room := {"room_id":"annex","name":"Workshop Annex","entities":[entity],"exits":[],
		"room_activity":[{"kind":"deed","verb":"build","target_label":"workshop","line":"Do not attribute","cycle":0,"sequence":1}]}
	var snap := {"watch_live":"watch-live/1.0","projection":"public","world_id":"test","cycle":0,"sequence":42,
		"rooms":[room],"agents":[],"recent_events":[]}
	check(watch._apply(snap), "initial frame")
	var baseline := watch.district.shape_count
	_jump(watch)
	check(watch.inspector.selected.is_empty(), "public deed alone cannot imply output")
	snap.sequence += 1
	entity.fabrication = {"cycle":0,"completed":1,"sequence":41}
	check(watch._apply(snap), "cycle zero")
	check(watch.district.shape_count == baseline+3, "check and beacon")
	var marked := watch.district.marker.get_instance_id()
	_jump(watch)
	check(watch.focus == "annex" and watch.district.marker.visible and watch.details.text.contains("CYCLE 0"), "focus workshop")
	check(watch.details.text.contains("1 completed in the visible event window") and not watch.details.text.contains("Do not attribute"), "bounded unattributed report")
	snap.sequence += 1
	entity.fabrication = {"cycle":0,"completed":40,"sequence":43}
	check(watch._apply(snap) and watch.details.text.contains("40 completed") and watch.details.text.contains("#43"), "refresh count")
	check(watch.district.marker.get_instance_id() == marked, "same display state reuses geometry")
	watch._control("Home")
	check(watch.jump.get_item_text(1).contains("Fabrication"), "global menu")
	watch.jump.item_selected.emit(1)
	check(watch.details.text.contains("40 completed"), "menu focus")
	for field in ["completed","sequence"]:
		entity.fabrication[field] -= 1
		check(not watch._apply(snap) and watch.details.text == "" and not watch.district.visible, "reject same head mutation")
		entity.fabrication[field] += 1
	snap.sequence += 1
	for bad in [null,[],{},{"cycle":0,"completed":1},{"cycle":0,"completed":1,"sequence":41,"actor":"hidden"}]:
		entity.fabrication = bad
		check(not watch._apply(snap), "reject incomplete or excessive report")
	for field in ["cycle","completed","sequence"]:
		for bad in [false,"1",-1,1.5,46,null]:
			entity.fabrication = {"cycle":0,"completed":1,"sequence":43}
			entity.fabrication[field] = bad
			check(not watch._apply(snap), "invalid "+field)
	for pair in [[0,43],[1,0],[41,42],[2,1]]:
		entity.fabrication = {"cycle":0,"completed":pair[0],"sequence":pair[1]}
		check(not watch._apply(snap), "impossible count or sequence")
	entity.fabrication = {"cycle":0,"completed":1,"sequence":43}
	for field in ["in_progress","scar","unclaimed","label","entity_type"]:
		var bad := snap.duplicate(true)
		bad.rooms[0].entities[0][field] = "other" if field in ["label","entity_type"] else true
		check(not watch._apply(bad), "invalid machine "+field)
	var second := room.duplicate(true)
	second.room_id = "east"
	second.erase("room_activity")
	snap.rooms.append(second)
	check(not watch._apply(snap), "do not count one event twice")
	second.entities[0].fabrication = {"cycle":0,"completed":40,"sequence":44}
	check(not watch._apply(snap), "bounded global event window")
	second.entities[0].fabrication.completed = 1
	check(watch._apply(snap), "independent workshops")
	_jump(watch)
	check(watch.focus == "east", "latest completion first")
	_jump(watch)
	check(watch.focus == "annex", "cycle workshops")
	snap.rooms.pop_back()
	snap.sequence += 1
	entity.erase("fabrication")
	check(watch._apply(snap) and not watch.details.text.contains("completed") and watch.district.shape_count == baseline, "within-cycle expiry")
	snap.sequence += 1
	snap.cycle += 1
	entity.fabrication = {"cycle":0,"completed":1,"sequence":43}
	check(not watch._apply(snap), "reject expired cycle")
	entity.fabrication.cycle = 1
	entity.industry = {"cycle":1,"delivered_milli":30}
	check(not watch._apply(snap), "reject combined reports")
	var args := OS.get_cmdline_user_args()
	if args.size():
		_history(args)
	print("Fabrication failures = ",failures)
	quit(1 if failures else 0)

func _history(args: PackedStringArray) -> void:
	var replay := Watch.new()
	root.add_child(replay)
	check(replay._replay(args), "load public fabrication history")
	var reports := 0
	var unique := {}
	replay.sounds.enable(true)
	for i in args.size():
		replay.timeline.seek(i)
		replay._control("Home")
		_jump(replay)
		var frame: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[i]))
		var latest := 0
		var target := ""
		var completed := 0
		for site in frame.rooms:
			for item in site.entities:
				if item.has("fabrication") and item.fabrication.sequence > latest:
					latest = int(item.fabrication.sequence)
					completed = int(item.fabrication.completed)
					target = site.room_id
		check(replay.focus == target, "replay workshop focus")
		if latest:
			reports += 1
			unique[latest] = true
			check(replay.details.text.contains("%d completed" % completed) and replay.details.text.contains("#%d" % latest), "public replay count")
	check(reports > 0, "at least one Worker report")
	check(replay.sounds.cues == unique.size(), "one audible signal per completion event")
	replay.timeline.seek(0)
	check(not replay.details.text.contains("completed in the visible event window"), "rewind")
	print("WATCH_FABRICATION_FRAMES ",reports)
