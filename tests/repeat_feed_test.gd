extends SceneTree

class ObservedWatch extends "res://watch.gd":
	var presentations := 0
	func _present() -> void:
		presentations += 1
		super()

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var paths := OS.get_cmdline_user_args()
	var body: String
	var next: String
	if paths.is_empty():
		var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/browser-watch-valid.json"))
		fixture.agents[0].erase("resident_id")
		body = JSON.stringify(fixture)
		fixture.sequence += 1
		next = JSON.stringify(fixture)
	elif paths.size() == 2:
		body = FileAccess.get_file_as_string(paths[0])
		next = FileAccess.get_file_as_string(paths[1])
	else:
		quit(2)
		return
	var viewer := ObservedWatch.new()
	root.add_child(viewer)
	viewer._consume(body)
	check(viewer.presentations == 1 and viewer.district.visible, "renders first valid response")
	for index in range(1, viewer.jump.item_count):
		if viewer.jump.get_item_metadata(index).kind == "resident":
			viewer._choose(index)
			break
	var inspected: Dictionary = viewer.inspector.selected.duplicate(true)
	viewer._consume(body)
	check(viewer.presentations == 1 and viewer.delay == 5.0, "identical response only renews polling")
	check(inspected.get("kind") == "resident" and viewer.inspector.selected == inspected,
		"identical response preserves frame-local resident inspection")
	var changed: Dictionary = JSON.parse_string(body)
	changed["freshness"] = "maintenance"
	var prior := viewer.presentations
	viewer._consume(JSON.stringify(changed))
	check(viewer.presentations == prior + 1 and viewer.view.freshness == "maintenance", "changed metadata at the same sequence renders")
	viewer._consume(body)
	viewer._retry()
	check(not viewer.district.visible and viewer.delay == 10.0, "disconnected feed clears scene and backs off")
	prior = viewer.presentations
	viewer._consume(body)
	check(viewer.presentations == prior + 1 and viewer.district.visible and viewer.delay == 5.0,
		"identical bytes restore the scene after an outage")
	prior = viewer.presentations
	viewer._consume(next)
	check(viewer.presentations == prior + 1 and viewer.view.sequence == int(JSON.parse_string(next).sequence),
		"the next authoritative sequence still renders")
	prior = viewer.presentations
	viewer._consume("[]")
	check(not viewer.district.visible and viewer.presentations == prior, "an invalid response never renders")
	viewer._consume(next)
	check(viewer.district.visible and viewer.presentations == prior + 1, "a valid response restores the scene after invalid input")
	var large := next + " ".repeat(64 * 1024)
	prior = viewer.presentations
	viewer._consume(large)
	viewer._consume(large)
	check(viewer.presentations == prior + 2, "large valid responses render without a retained copy")
	print("Repeat feed failures = ", failures)
	quit(1 if failures else 0)

func check(condition: bool, message: String) -> void:
	print(("PASS " if condition else "FAIL ") + message)
	if not condition:
		failures += 1
