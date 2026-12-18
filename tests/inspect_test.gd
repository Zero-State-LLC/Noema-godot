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
	var deed := {"cycle":1, "sequence":3, "line":"Work began on lift", "verb":"build", "kind":"deed", "target_label":"Lift"}
	var site := {"room_id":"port", "name":"Port", "active":true, "room_activity":[deed], "exits":[{"to_room_id":"ridge"}], "entities":[{"label":"Lift", "entity_type":"INFRASTRUCTURE", "in_progress":true}]}
	var ridge := {"room_id":"ridge", "name":"Ridge", "exits":[], "entities":[]}
	var resident := {"room_id":"port","resident_id":"resident.rivet","label":"Rivet","last_verb":"move"}
	var snap := {"watch_live":"watch-live/1.0", "projection":"public", "world_id":"test", "cycle":1, "sequence":4,
		"rooms":[site,ridge], "agents":[resident], "recent_events":[]}
	check(watch._apply(snap), "first frame")
	watch._jump("active")
	check(watch.focus == "port", "active site")
	watch._jump("work")
	check(watch.details.text.contains("Work began on lift") and not watch.details.text.contains("Rivet"), "unattributed project")
	check(watch.district.marker.visible, "project marker")
	snap.sequence = 6
	site.entities[0].erase("in_progress")
	check(watch._apply(snap) and watch.details.text.contains("No build flag"), "follow public work label")
	watch._jump("resident")
	check(watch.details.text.contains("Rivet") and not watch.details.text.contains("Work began"), "no attribution by location")
	resident.room_id = "ridge"
	resident.label = "Changed"
	snap.sequence = 7
	check(watch._apply(snap) and watch.focus == "ridge" and watch.details.text.contains("Changed"), "follow approved identity")
	snap.agents.clear()
	check(watch._apply(snap) and not watch.details.text.contains("Changed") and not watch.district.marker.visible, "withdrawal")
	watch._select("port")
	watch._jump("exit")
	check(watch.focus == "ridge", "public exit navigation")
	for field in ["sequence","verb","kind","line","resident_id","target_label","cycle"]:
		var bad := snap.duplicate(true)
		bad.rooms[0].room_activity[0][field] = 1000 if field in ["sequence","cycle"] else {}
		check(not watch._apply(bad) and watch.jump.item_count == 0 and not watch.district.visible, "bad activity "+field)
	check(watch._apply(snap), "recovery")
	site.entities.append(site.entities[0].duplicate())
	snap.sequence += 1
	check(watch._apply(snap), "duplicate public labels allowed")
	watch._jump("work")
	check(watch.details.text.contains("Activity withheld") and not watch.details.text.contains("Work began"), "ambiguous target")
	check(watch._apply(snap) and watch.inspector.selected.is_empty(), "ambiguous follow cleared")
	snap.agents.append({"room_id":"ridge","label":"No ID"})
	check(watch._apply(snap), "anonymous agent")
	watch._jump("resident")
	check(watch.details.text.contains("Frame only"), "anonymous selection")
	check(watch._apply(snap) and watch.inspector.selected.is_empty(), "no follow by label")
	var args := OS.get_cmdline_user_args()
	if args.size():
		var replay := Watch.new()
		root.add_child(replay)
		check(replay._replay(args), "worker replay")
		for i in args.size():
			replay.timeline.seek(i)
			if replay.view.sequence == 10:
				replay._jump("work")
				check(replay.details.text.contains("Work began on workshop") and replay.district.marker.visible, "worker public scaffold")
			if replay.view.sequence == 12:
				check(replay.details.text.contains("Collaborative build progressed") and replay.details.text.contains("No build flag"), "worker public handoff")
		replay.timeline.seek(0)
		check(not replay.details.text.contains("workshop"), "no future project leak")
	print("Inspection failures = ",failures)
	quit(1 if failures else 0)
