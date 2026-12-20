extends RefCounted

# Full public frames can skip sequences. Never apply a partial frame as a patch.
const MAX_BYTES := 4194304
const MAX_ROOMS := 256
var world := ""
var sequence := -1
var cycle := 0
var rooms := {}
var agents := []
var organizations := {}
var events := []
var building_count := 0
var freshness := ""
var error := ""

func _counter(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 9007199254740991 and floor(value) == value

func _text(value: Variant) -> bool:
	return value is String and value.length() <= 512 and not value.strip_edges().is_empty()

func _array(value: Variant, limit: int) -> bool:
	return value is Array and value.size() <= limit

func _optional_text(row: Dictionary, fields: Array) -> bool:
	for field in fields:
		if row.has(field) and not _text(row[field]):
			return false
	return true

# Public head metadata, facility presentation and presence can change without a new ledger event.
# Compare the projected structure as multisets to ignore harmless array ordering.
func _structure(map: Dictionary) -> Dictionary:
	var graph := {}
	for id in map:
		var site: Dictionary = map[id]
		var exits := []
		for link in site.exits:
			exits.append([link.to_room_id, link.get("direction","")])
		exits.sort()
		var objects := []
		for item in site.entities:
			objects.append([item.label,item.entity_type,item.get("condition_band",""),
				int(item.get("in_progress",false)),int(item.get("scar",false)),int(item.get("unclaimed",false)),
				int(item.get("industry",{}).get("delivered_milli",0)),
				int(item.get("fabrication",{}).get("completed",0)),
				int(item.get("fabrication",{}).get("sequence",0))])
		objects.sort()
		graph[id] = [site.name,site.get("description",""),exits,objects]
	return graph

# Retain only WatchOrganizationSummary fields. Office rows may be partial.
func _organizations(rows: Variant, result: Dictionary) -> bool:
	if not _array(rows,256):
		return false
	for row in rows:
		if not row is Dictionary or not _text(row.get("org_id")) or not row.org_id.begins_with("org.") or result.has(row.org_id):
			return false
		if not _text(row.get("name")) or not _optional_text(row,["charter","public_notice"]):
			return false
		if not _counter(row.get("office_count")) or not _counter(row.get("active_agreement_count")):
			return false
		var summary := {"name":row.name,"charter":row.get("charter",""),"public_notice":row.get("public_notice",""),
			"office_count":int(row.office_count),"active_agreement_count":int(row.active_agreement_count),"offices":[]}
		if not _array(row.get("offices",[]), mini(128,summary.office_count)):
			return false
		for office in row.get("offices",[]):
			if not office is Dictionary or not _text(office.get("title")) or office.get("status") not in ["OCCUPIED","VACANT"]:
				return false
			if office.has("holder_label") and (office.status != "OCCUPIED" or not _text(office.holder_label)):
				return false
			summary.offices.append({"title":office.title,"status":office.status,"holder_label":office.get("holder_label","")})
		result[row.org_id] = summary
	return true

# Holder labels follow current public visibility. Order has no semantic meaning.
func _offices(rows: Dictionary) -> Dictionary:
	var structure := {}
	for id in rows:
		var summary: Dictionary = rows[id]
		var offices := []
		for office in summary.offices:
			offices.append([office.title,office.status])
		offices.sort()
		structure[id] = [summary.name,summary.office_count,summary.active_agreement_count,offices]
	return structure

# The public report is a current-cycle service measurement. No raw condition,
# ownership, producer identity or internal stock rows belong in this field.
func _industry(entity: Dictionary, current_cycle: int) -> bool:
	var report: Variant = entity.industry
	if entity.entity_type != "INFRASTRUCTURE" or entity.get("in_progress",false) or entity.get("scar",false) or entity.get("unclaimed",false):
		return false
	if current_cycle < 1 or not report is Dictionary or report.size() != 2 or not _counter(report.get("cycle")) or report.cycle != current_cycle:
		return false
	return _counter(report.get("delivered_milli")) and report.delivered_milli >= 1 and report.delivered_milli <= 2000

static func is_workshop(entity: Dictionary) -> bool:
	var kind: Variant = entity.get("facility_kind")
	return entity.get("entity_type") == "INFRASTRUCTURE" and kind is String and kind == "workshop"

# Public completions are a bounded event-window aggregate, never cumulative.
func _fabrication(entity: Dictionary, current_cycle: int, head: int) -> bool:
	var report: Variant = entity.fabrication
	if entity.get("scar",false) or entity.get("unclaimed",false):
		return false
	if entity.entity_type != "INFRASTRUCTURE" or entity.get("in_progress",false) or entity.has("industry"):
		return false
	# Keep reports in legacy captures readable. Their label is never a mesh selector.
	if not is_workshop(entity) and entity.label != "workshop":
		return false
	if not report is Dictionary or report.size() != 3 or not _counter(report.get("cycle")) or report.cycle != current_cycle:
		return false
	if not _counter(report.get("sequence")) or report.sequence < 1 or report.sequence > head:
		return false
	return _counter(report.get("completed")) and report.completed >= 1 and report.completed <= mini(40, int(report.sequence))

# A pulse can borrow a world sequence. Its ID must not suppress the deed.
# Keep equal-sequence rows stable and unnumbered legacy lines in input order.
func _recent(rows: Array) -> Array:
	var seen := {}
	var by_sequence := {}
	for row in rows:
		var seq := int(row.get("sequence", -1))
		var identity := ""
		if row.has("synthetic_id"):
			identity = "pulse:" + row.synthetic_id
		elif seq >= 0 and row.get("event_source") != "pulse":
			identity = "event:" + str(seq)
		if identity != "":
			if seen.has(identity):
				continue
			seen[identity] = true
		if not by_sequence.has(seq):
			by_sequence[seq] = []
		by_sequence[seq].append(row)
	var keys := by_sequence.keys()
	keys.sort()
	keys.reverse()
	var ordered := []
	for seq in keys:
		ordered.append_array(by_sequence[seq])
	return ordered.duplicate(true)

func accept(data: Variant) -> bool:
	error = "Incompatible or unavailable public feed"
	if not data is Dictionary or data.get("watch_live") != "watch-live/1.0" or data.get("projection") != "public":
		return false
	if not _text(data.get("world_id")) or (world != "" and data.world_id != world):
		error = "Unexpected world"
		return false
	if not _counter(data.get("sequence")) or not _counter(data.get("cycle")) or data.sequence < sequence or data.cycle < cycle:
		error = "Invalid or outdated sequence or cycle"
		return false
	if data.has("freshness") and data.freshness not in ["live","stale","maintenance","incident"]:
		return false
	error = "Invalid public map"
	if not _array(data.get("rooms"), MAX_ROOMS) or not _array(data.get("agents"), 2048) or not _array(data.get("recent_events"), 256):
		return false
	var next := {}
	var building := 0
	var fabrication_sequences := {}
	var completions := 0
	for room in data.rooms:
		if not room is Dictionary or not _text(room.get("room_id")) or next.has(room.room_id) or not _text(room.get("name")):
			return false
		if room.get("hidden", false) != false or not _array(room.get("tags", []), 128):
			return false
		for tag in room.get("tags", []):
			if not _text(tag) or tag.to_lower() in ["hidden", "secret", "unpublished"]:
				return false
		if not _array(room.get("exits"), 128) or not _array(room.get("entities"), 256):
			return false
		if not room.get("active",false) is bool or not room.get("description","") is String or room.get("description","").length() > 8192:
			return false
		if not _array(room.get("room_activity",[]), 256):
			return false
		for row in room.get("room_activity",[]):
			if not row is Dictionary or not _text(row.get("verb")) or not _text(row.get("line")):
				return false
			if row.get("kind") not in ["deed","speech","posture"] or not _optional_text(row, ["target_label","actor_label","resident_id"]):
				return false
			if not _counter(row.get("sequence")) or row.sequence > data.sequence or not _counter(row.get("cycle")) or row.cycle > data.cycle:
				return false
		for entity in room.entities:
			if not entity is Dictionary or not _text(entity.get("label")) or not _text(entity.get("entity_type")):
				return false
			if not entity.get("in_progress", false) is bool or not entity.get("scar",false) is bool or not entity.get("unclaimed",false) is bool:
				return false
			if entity.has("condition_band") and entity.condition_band not in ["ok","degraded","failed"]:
				return false
			if entity.has("condition") or (entity.has("industry") and not _industry(entity, int(data.cycle))):
				error = "Invalid public delivery report"
				return false
			if entity.has("fabrication"):
				if not _fabrication(entity, int(data.cycle), int(data.sequence)):
					error = "Invalid public fabrication report"
					return false
				var latest := int(entity.fabrication.sequence)
				completions += int(entity.fabrication.completed)
				if completions > 40 or fabrication_sequences.has(latest):
					error = "Inconsistent public fabrication window"
					return false
				fabrication_sequences[latest] = true
			if entity.get("in_progress", false):
				building += 1
		next[room.room_id] = room
	for room in next.values():
		for link in room.exits:
			if not link is Dictionary or not _text(link.get("to_room_id")) or not next.has(link.to_room_id):
				return false
			if link.get("hidden", false) != false:
				return false
			if not _optional_text(link, ["direction", "to_room_name"]):
				return false
	if data.sequence == sequence and (data.cycle != cycle or _structure(next) != _structure(rooms)):
		error = "Inconsistent public map for this sequence"
		return false
	for agent in data.agents:
		if not agent is Dictionary or not _text(agent.get("label")) or not _text(agent.get("room_id")) or not next.has(agent.room_id):
			return false
		if not _optional_text(agent, ["resident_id","last_verb","last_target_label","room_name"]):
			return false
		if not agent.get("public_activity",false) is bool or not agent.get("active",false) is bool:
			return false
	for event in data.recent_events:
		if not event is Dictionary or not _text(event.get("line")):
			return false
		if event.has("sequence") and (not _counter(event.sequence) or event.sequence > data.sequence):
			return false
		if event.has("synthetic_id") and not _text(event.synthetic_id):
			return false
	var institutions := {}
	if not _organizations(data.get("organizations",[]),institutions):
		error = "Invalid public institutions"
		return false
	if data.sequence == sequence and _offices(institutions) != _offices(organizations):
		error = "Inconsistent public offices for this sequence"
		return false
	organizations = institutions
	rooms = next.duplicate(true)
	agents = data.agents.duplicate(true)
	events = _recent(data.recent_events)
	sequence = int(data.sequence)
	cycle = int(data.cycle)
	world = data.world_id
	freshness = data.get("freshness", "recorded")
	building_count = building
	error = ""
	return true
