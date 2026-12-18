extends SceneTree

const Watch = preload("res://watch.gd")
var failures := 0

func check(condition: bool, reason: String) -> void:
	if not condition:
		push_error(reason)
		failures += 1

func _initialize() -> void:
	call_deferred("_run")

func _choose_institution(watch: Watch) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_I
	key.pressed = true
	watch._unhandled_input(key)

func _run() -> void:
	var watch := Watch.new()
	root.add_child(watch)
	var office := {"title":"Works","status":"OCCUPIED","holder_label":"Eira","holder_player_id":"PRIVATE"}
	var org := {"org_id":"org.makers","name":"Makers","charter":"Repair bridges","office_count":2,
		"offices":[office],"active_agreement_count":3,"public_notice":"Meet here","treasury":"PRIVATE"}
	var snap := {"watch_live":"watch-live/1.0","projection":"public","world_id":"test","cycle":1,"sequence":4,
		"rooms":[],"agents":[],"recent_events":[],"organizations":[org]}
	check(watch._apply(snap), "organization frame")
	_choose_institution(watch)
	check(watch.details.text.contains("Eira") and watch.details.text.contains("Repair bridges") and
		watch.details.text.contains("Meet here") and watch.details.text.contains("1 of 2"), "public fields and partial offices")
	check(not watch.details.text.contains("PRIVATE") and not watch.district.marker.visible, "no inferred location or private data")
	check(not JSON.stringify(watch.view.organizations).contains("PRIVATE"), "no retained member or treasury fields")
	office.erase("holder_label")
	check(watch._apply(snap) and not watch.details.text.contains("Eira") and watch.details.text.contains("Holder not disclosed"), "same-head withdrawal")
	var changed := snap.duplicate(true)
	changed.organizations[0].offices[0].status = "VACANT"
	check(not watch._apply(changed), "conflicting occupancy at same head")
	for bad in [[org,org],false,[{}],[null]]:
		var invalid := snap.duplicate(true)
		invalid.organizations = bad
		check(not watch._apply(invalid) and watch.jump.item_count == 0 and watch.details.text == "", "invalid organization hidden")
	for bad in [[{"title":"Bad","status":"UNKNOWN"}],[{"title":"Works","status":"VACANT","holder_label":"Forbidden"}],[null],[office,office,office]]:
		var invalid := snap.duplicate(true)
		invalid.organizations[0].offices = bad
		check(not watch._apply(invalid), "invalid offices")
	var oversized := snap.duplicate(true)
	oversized.organizations[0].office_count = 129
	for i in 128:
		oversized.organizations[0].offices.append(office)
	check(not watch._apply(oversized), "too many published offices")
	check(watch._apply(snap), "recovery")
	watch.jump.item_selected.emit(1)
	check(watch.details.text.contains("Makers"), "menu access")
	snap.sequence += 1
	snap.erase("organizations")
	check(watch._apply(snap) and not watch.details.text.contains("Makers") and watch.inspector.selected.is_empty(), "withdrawn institution")
	var args := OS.get_cmdline_user_args()
	if args.size():
		var replay := Watch.new()
		root.add_child(replay)
		check(replay._replay(args), "load cooperative history")
		var stages := []
		for i in args.size():
			replay.timeline.seek(i)
			match replay.view.sequence:
				14:
					_choose_institution(replay)
					check(replay.details.text.contains("Annex Cooperative") and replay.details.text.contains("cargo"), "public charter")
					stages.append(14)
				22:
					check(replay.details.text.contains("Works") and replay.details.text.contains("Vacant"), "vacant")
					stages.append(22)
				24:
					check(replay.details.text.contains("Occupied") and replay.details.text.contains("Holder not disclosed"), "occupied with no inferred holder")
					stages.append(24)
		check(stages == [14,22,24], "all public stages")
		replay.timeline.seek(0)
		check(not replay.details.text.contains("Annex Cooperative") and replay.inspector.selected.is_empty(), "rewind clears selection")
	print("Institution failures = ",failures)
	quit(1 if failures else 0)
