extends SceneTree

const Watch = preload("res://watch.gd")
var failures := 0

func check(condition: bool, reason: String) -> void:
	if not condition:
		push_error(reason)
		failures += 1

func _initialize() -> void:
	call_deferred("_run")

func _delivery(watch: Watch) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_D
	key.pressed = true
	watch._unhandled_input(key)

func _run() -> void:
	var watch := Watch.new()
	root.add_child(watch)
	var entity := {"label":"Mill","entity_type":"INFRASTRUCTURE","condition_band":"ok"}
	var room := {"room_id":"port","name":"Port","entities":[entity],"exits":[]}
	var snap := {"watch_live":"watch-live/1.0","projection":"public","world_id":"test","cycle":3,"sequence":4,
		"rooms":[room],"agents":[],"recent_events":[]}
	check(watch._apply(snap), "no report")
	_delivery(watch)
	check(watch.inspector.selected.is_empty() and not watch.details.text.contains("Delivered"), "no inferred supply")
	snap.sequence += 1
	entity.industry = {"cycle":3,"delivered_milli":1250}
	check(watch._apply(snap), "delivery frame")
	_delivery(watch)
	check(watch.details.text.contains("1.250") and watch.details.text.contains("CYCLE 3") and watch.district.marker.visible, "delivery focus")
	watch._control("Home")
	if watch.jump.item_count > 1:
		check(watch.jump.get_item_text(1).contains("Delivery"), "global menu")
		watch.jump.item_selected.emit(1)
	check(watch.details.text.contains("1.250"), "menu focus")
	entity.industry.delivered_milli = 1600
	check(not watch._apply(snap) and watch.details.text == "", "same-sequence mutation")
	snap.sequence += 1
	for invalid in [null,[],{},{"cycle":3,"delivered_milli":1,"condition":80},{"cycle":2,"delivered_milli":1},{"cycle":4,"delivered_milli":1}]:
		entity.industry = invalid
		check(not watch._apply(snap), "reject invalid report")
	for value in [-1,0,1.5,2001,"1000",true]:
		entity.industry = {"cycle":3,"delivered_milli":value}
		check(not watch._apply(snap), "reject invalid quantity")
	entity.industry.delivered_milli = 1
	for invalid in ["in_progress","scar","unclaimed","condition"]:
		entity[invalid] = 75 if invalid == "condition" else true
		check(not watch._apply(snap), "invalid producer disclosure "+invalid)
		entity.erase(invalid)
	check(watch._apply(snap), "recover at lower bound")
	_delivery(watch)
	check(watch.details.text.contains("0.001"), "one milli")
	snap.sequence += 1
	entity.industry.delivered_milli = 2000
	check(watch._apply(snap) and watch.details.text.contains("2.000"), "follow upper bound")
	snap.sequence += 1
	snap.cycle += 1
	entity.erase("industry")
	check(watch._apply(snap) and not watch.details.text.contains("2.000"), "report removed")
	snap.sequence += 1
	entity.erase("industry")
	entity.unclaimed = true
	check(watch._apply(snap), "unclaimed sample")
	watch._control("Home")
	var key := InputEventKey.new()
	key.keycode = KEY_U
	key.pressed = true
	watch._unhandled_input(key)
	check(watch.details.text.contains("UNCLAIMED") and not watch.details.text.contains("Delivered"), "locate retirement")
	snap.sequence += 1
	entity.erase("unclaimed")
	check(watch._apply(snap) and not watch.details.text.contains("UNCLAIMED"), "remove ownership warning")
	var args := OS.get_cmdline_user_args()
	if args.size():
		var replay := Watch.new()
		root.add_child(replay)
		check(replay._replay(args), "load public delivery history")
		var reports := 0
		for i in args.size():
			replay.timeline.seek(i)
			var frame: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[i]))
			for site in frame.rooms:
				for item in site.entities:
					if item.get("unclaimed",false):
						replay._unhandled_input(key)
						check(replay.details.text.contains("UNCLAIMED") and not replay.details.text.contains("Delivered"), "actual unclaimed")
					if item.has("industry"):
						_delivery(replay)
						check(replay.focus == site.room_id and replay.details.text.contains("Workshop Annex"), "producer mapped to public deck")
						check(replay.details.text.contains("%.3f" % (item.industry.delivered_milli/1000.0)), "actual delivery")
						reports += 1
		check(reports > 0, "Worker issued at least one report")
		replay.timeline.seek(0)
		check(not replay.details.text.contains("Delivered") and replay.inspector.selected.is_empty(), "rewind")
		print("WATCH_DELIVERY_FRAME_REPORTS ",reports)
	print("Industry failures = ",failures)
	quit(1 if failures else 0)
