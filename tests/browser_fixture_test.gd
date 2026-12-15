extends SceneTree

const Watch = preload("res://watch.gd")
const FIXTURE = "res://tests/fixtures/browser-watch-valid.json"

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var file := FileAccess.open(FIXTURE, FileAccess.READ)
	check(file != null, "fixture opens")
	if file == null:
		quit(1)
		return
	var snapshot: Variant = JSON.parse_string(file.get_as_text())
	var watch := Watch.new()
	root.add_child(watch)
	check(watch._apply(snapshot), "fixture enters the WATCH scene: " + watch.view.error)
	check(watch.view.world == "browser-smoke" and watch.view.cycle == 3 and watch.view.sequence == 1, "fixture identifies one stable world head")
	check(watch.district.visible and watch.district.places.size() == 4 and watch.view.agents.size() == 1, "scene builds four connected locations and one resident")
	check(watch.view.rooms.has("north-landing") and watch.view.rooms["market-hall"].exits.size() == 2, "fixture keeps traversable topology")
	var invalid: Dictionary = snapshot.duplicate(true)
	invalid.sequence = 2
	invalid.projection = "operator"
	check(not watch._apply(invalid) and not watch.district.visible and watch.details.text == "", "invalid update hides prior world state")
	var recovery: Dictionary = snapshot.duplicate(true)
	recovery.sequence = 3
	check(watch._apply(recovery) and watch.district.visible and watch.view.sequence == 3, "later valid update restores the public scene")
	print("Browser fixture failures = ", failures)
	quit(1 if failures else 0)

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + label)
	else:
		print("PASS: " + label)
