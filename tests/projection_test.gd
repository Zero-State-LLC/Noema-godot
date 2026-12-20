extends SceneTree

const PublicView = preload("res://projection.gd")
var failures := 0

func check(condition: bool, reason: String) -> void:
	if not condition:
		push_error(reason)
		failures += 1

func _init() -> void:
	var p := PublicView.new()
	var site := {"room_id":"port", "name":"Port", "exits":[], "entities":[{"label":"Lift", "entity_type":"facility", "in_progress":true}]}
	var snap := {"watch_live":"watch-live/1.0", "projection":"public", "world_id":"test", "cycle":1, "sequence":4,
		"rooms":[site], "agents":[{"room_id":"port","resident_id":"resident.rivet","label":"Rivet"}], "recent_events":[]}
	check(p.accept(snap), "valid snapshot")
	check(p.building_count == 1, "progress")
	var ordered := snap.duplicate(true)
	var deed := {"line":"Moved", "sequence":4, "room_id":"port", "occurred_at":8000}
	var pulse := {"line":"Ambient", "event_source":"pulse", "synthetic_id":"pulse.4", "sequence":4}
	ordered.recent_events = [{"line":"Earlier","sequence":2}, deed, pulse, deed.duplicate(), pulse.duplicate(),
		{"line":"Legacy"}, {"line":"Earlier","sequence":3}, {"line":"Legacy again"}]
	check(p.accept(ordered), "accept out-of-order public rows")
	check(p.events.map(func(row): return row.line) == ["Moved","Ambient","Earlier","Earlier","Legacy","Legacy again"],
		"newest first, stable ties, separate pulse IDs and legacy order")
	check(p.events[0] == deed and ordered.recent_events[0].sequence == 2, "preserve timestamp, place and input")
	deed.line = "modified"
	check(p.events[0].line == "Moved", "accepted rows own their snapshot")
	for invalid in [5, -1, 1.5, "1"]:
		var bad_event := snap.duplicate(true)
		bad_event.recent_events = [{"line":"Bad","sequence":invalid}]
		check(not p.accept(bad_event) and p.events[0].line == "Moved", "invalid event head is atomic")
	var presence := snap.duplicate(true)
	presence.agents.clear()
	presence.rooms[0].active = false
	presence.freshness = "stale"
	check(p.accept(presence) and p.agents.is_empty(), "presence can change at same sequence")
	check(p.accept(snap), "presence restored")
	for field in ["cycle","name","entities","exits"]:
		var rewritten := snap.duplicate(true)
		match field:
			"cycle": rewritten.cycle = 2
			"name": rewritten.rooms[0].name = "Other"
			"entities": rewritten.rooms[0].entities[0].erase("in_progress")
			"exits": rewritten.rooms[0].exits.append({"to_room_id":"port"})
		check(not p.accept(rewritten), "rewrite at same head " + field)
	var older := snap.duplicate(true)
	older.sequence += 1
	older.cycle = 0
	check(not p.accept(older) and p.cycle == 1 and p.sequence == 4, "cycle regression")
	for field in ["freshness","description","active","condition_band","scar","last_verb","public_activity","recent_events","direction"]:
		var bad := snap.duplicate(true)
		bad.sequence += 1
		match field:
			"freshness": bad.freshness = "done"
			"description","active": bad.rooms[0][field] = []
			"condition_band","scar": bad.rooms[0].entities[0][field] = "incorrect"
			"last_verb","public_activity": bad.agents[0][field] = {}
			"recent_events": bad.recent_events = [{"line":42}]
			"direction": bad.rooms[0].exits.append({"to_room_id":"port","direction":[]})
		check(not p.accept(bad), "invalid optional field " + field)
	check(p.agents[0].resident_id == "resident.rivet", "stable approved identity")
	site.entities[0].in_progress = false
	check(p.rooms.port.entities[0].in_progress, "snapshots must be independent")
	snap.sequence = 1
	check(not p.accept(snap) and p.sequence == 4, "regression")
	snap.sequence = 12
	snap.rooms.append(site)
	check(not p.accept(snap) and p.building_count == 1, "duplicate room, atomic rejection")
	snap.rooms.pop_back()
	site.exits = [{"to_room_id":"lift"}]
	check(not p.accept(snap), "dangling public exit")
	snap.rooms.append({"room_id":"lift","name":"Lift","entities":[],"exits":[]})
	check(p.accept(snap) and p.building_count == 0 and p.rooms.size() == 2, "coalesced completion")
	var reordered := snap.duplicate(true)
	reordered.rooms.reverse()
	check(p.accept(reordered), "new ordering for same graph")
	snap.projection = "operator"
	check(not p.accept(snap), "visibility")
	snap.projection = "public"
	snap.world_id = "another"
	check(not p.accept(snap), "wrong world")
	snap.world_id = "test"
	snap.sequence = 12.5
	check(not p.accept(snap), "fractional sequence")
	snap.sequence = 13
	snap.watch_live = "unknown"
	check(not p.accept(snap), "future incompatible protocol")
	snap.watch_live = "watch-live/1.0"
	snap.agents[0].room_id = "hidden"
	check(not p.accept(snap), "outside public graph")
	snap.agents = [null]
	check(not p.accept(snap), "malformed agent")
	check(not p.accept({"freshness":"unavailable"}), "unavailable")
	check(not p.accept(null), "null")
	print("PublicView failures = ", failures)
	quit(1 if failures else 0)
