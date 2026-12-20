extends SceneTree

const Watch = preload("res://watch.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1440,900)
	root.add_child(viewport)
	var watch := Watch.new()
	viewport.add_child(watch)
	var world: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/browser-watch-valid.json"))
	check(watch._apply(world), "public fixture builds the scene")
	await process_frame
	check(watch.panel.visible and not watch.compact_button.visible, "desktop keeps the side inspector")
	check_stage(watch, Vector2(1440,900), false, "desktop")
	var rotations := []
	for button in watch.panel.find_children("*", "Button", true, false):
		if button.text in ["Left", "Right"]:
			rotations.append(button.accessibility_name)
	check(rotations == ["Rotate left", "Rotate right"], "rotation buttons have readable direction labels")
	check("1 agent\n" in watch.details.text, "one visible agent uses singular text")

	viewport.size = Vector2i(390,844)
	await process_frame
	check(not watch.panel.visible and watch.compact_button.visible, "portrait keeps controls reachable without obscuring the initial scene")
	check_stage(watch, Vector2(390,844), false, "portrait")
	watch.compact_button.pressed.emit()
	await process_frame
	check(watch.panel.visible and watch.compact_button.text == "Hide controls", "portrait controls open")
	check_stage(watch, Vector2(390,844), true, "portrait sheet")
	check(watch.panel.get_rect().size.x < 390 and watch.panel.get_rect().end.y <= 844, "portrait inspector stays within the viewport")

	viewport.size = Vector2i(568,320)
	await process_frame
	check(watch.panel.visible, "rotation preserves an open compact inspector")
	check_stage(watch, Vector2(568,320), true, "compact landscape sheet")
	check(watch.panel.get_rect().position.y >= 0 and watch.panel.get_rect().end.y <= 320, "short inspector stays within the viewport")
	watch.compact_button.pressed.emit()
	check(not watch.panel.visible and watch.compact_button.text == "Show controls", "compact controls close")
	check_stage(watch, Vector2(568,320), false, "compact landscape")
	viewport.size = Vector2i(1440,900)
	await process_frame
	check(watch.panel.visible and not watch.compact_button.visible, "resizing back restores the desktop inspector")
	check(watch.view.sequence == 1 and watch.district.places.size() == 4, "viewport changes preserve the current authoritative projection")
	# The root Window uses project.godot rather than the test SubViewport.
	# A fixed 1280×800 stretch base would hide the compact breakpoint.
	var original_window_size := root.size
	root.size = Vector2i(390,844)
	var window_watch := Watch.new()
	root.add_child(window_watch)
	await process_frame
	check(root.get_visible_rect().size == Vector2(390,844), "root window reports the actual narrow layout size")
	check(window_watch.compact_button.visible and not window_watch.panel.visible, "project window activates compact controls")
	window_watch.free()
	root.size = original_window_size
	print("Compact WATCH failures = ", failures)
	quit(1 if failures else 0)

func check_stage(watch: Watch, size: Vector2, compact_open: bool, description: String) -> void:
	watch._orbit(1.0)
	var stage: Rect2 = watch._stage_rect(size)
	var projected := watch.camera.unproject_position(watch.aim)
	check(stage.size.x >= 320 and stage.size.y >= 96, description + " has a usable scene area")
	check(projected.distance_to(stage.get_center()) < 1.0, description + " camera centers on the unobstructed scene")
	if compact_open:
		check(stage.end.y <= watch.panel.get_rect().position.y, description + " camera area excludes the inspector")

func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)
