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
	var snap := {"watch_live":"watch-live/1.0", "projection":"public", "world_id":"test", "cycle":1, "sequence":4,
		"rooms":[site], "agents":[], "recent_events":[]}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	var paths := PackedStringArray()
	for i in 3:
		var path := "res://build/replay-test-%d.json" % i
		var file := FileAccess.open(path,FileAccess.WRITE)
		file.store_string(JSON.stringify(snap))
		file.close()
		paths.append(path)
		snap.sequence = 6
		site.entities[0].erase("in_progress")
	check(not watch._replay([]), "no frames")
	check(not watch._replay([paths[0],"res://build/missing.json"]), "missing file")
	check(not watch._replay([paths[1],paths[0]]), "reject regression before showing first frame")
	check(not watch.district.visible and watch.timeline == null, "invalid timeline hidden")
	check(watch._replay(paths), "load ordered capture")
	# Subsequent file changes must not affect the validated recording.
	var changed := FileAccess.open(paths[0], FileAccess.WRITE)
	changed.store_string("{}")
	changed.close()
	var timeline = watch.timeline
	check(watch.timer.is_stopped() and watch.endpoint == "" and not watch.request.request_completed.is_connected(watch._received), "offline only")
	check(watch.status.text.contains("HISTORY") and timeline.index == 0 and watch.view.sequence == 4, "paused at start")
	watch._select("port")
	timeline.next_button.pressed.emit()
	check(watch.view.sequence == 6 and not watch.details.text.contains("building"), "next")
	timeline.slider.value = 3
	check(timeline.index == 2 and timeline.next_button.disabled, "equal head remains seekable")
	timeline.previous_button.pressed.emit()
	check(timeline.index == 1, "previous")
	timeline.slider.value = 1
	check(watch.view.sequence == 4 and watch.details.text.contains("building"), "backward inspection")
	var key := InputEventKey.new()
	key.keycode = KEY_P
	key.pressed = true
	timeline._unhandled_key_input(key)
	check(not timeline.clock.is_stopped() and timeline.play_button.text == "Pause", "keyboard play")
	timeline.clock.timeout.emit()
	check(timeline.index == 1 and not timeline.clock.is_stopped(), "advance")
	timeline.play_button.pressed.emit()
	check(timeline.clock.is_stopped(), "pause")
	timeline.play_button.pressed.emit()
	timeline.clock.timeout.emit()
	check(timeline.index == 2 and timeline.clock.is_stopped(), "stop at end")
	timeline.play_button.pressed.emit()
	check(timeline.index == 0 and not timeline.clock.is_stopped(), "replay")
	key.keycode = KEY_L
	timeline._unhandled_key_input(key)
	check(timeline.index == 1 and timeline.clock.is_stopped(), "step pauses")
	key.keycode = KEY_J
	timeline._unhandled_key_input(key)
	check(timeline.index == 0, "step back")
	print("Replay failures = ", failures)
	quit(1 if failures else 0)
