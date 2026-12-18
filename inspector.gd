extends RefCounted

# Choice indices select an exact row within one frame. Across frames we can
# follow a unique public resident or institution ID or a unique local facility label.
var choices: Array[Dictionary] = []
var selected := {}

func _work(room: Dictionary, entity: Dictionary) -> bool:
	if entity.get("in_progress",false):
		return true
	for row in room.get("room_activity",[]):
		if row.kind == "deed" and row.verb == "build" and row.get("target_label") == entity.label:
			return true
	return false

func refresh(view: RefCounted) -> String:
	var key: Array = selected.get("key",[])
	selected = {}
	choices.clear()
	for room in view.rooms.values():
		if room.get("active",false):
			choices.append({"kind":"active","room":room.room_id,"name":room.name})
	for id in view.organizations:
		choices.append({"kind":"institution","room":"","name":view.organizations[id].name,"key":["institution",id]})
	for i in view.agents.size():
		var agent: Dictionary = view.agents[i]
		var identity := ["resident",agent.resident_id] if agent.has("resident_id") else []
		choices.append({"kind":"resident","room":agent.room_id,"name":agent.label,"index":i,"key":identity})
	for room in view.rooms.values():
		for i in room.entities.size():
			var entity: Dictionary = room.entities[i]
			var identity := ["object",room.room_id,entity.entity_type,entity.label]
			var kind := "work" if _work(room,entity) else "object"
			choices.append({"kind":kind,"room":room.room_id,"name":entity.label,"index":i,"key":identity,
				"fabrication":entity.has("fabrication"),"latest":int(entity.get("fabrication",{}).get("sequence",0)),
				"delivery":entity.has("industry"),"unclaimed":entity.get("unclaimed",false)})
	if not key.is_empty():
		var matches := choices.filter(func(item): return item.get("key") == key)
		if matches.size() == 1:
			selected = matches[0]
	return selected.get("room","")

func destination(view: RefCounted, link: Dictionary) -> String:
	return str(link.get("direction","Go to")).to_upper()+"   /   "+view.rooms[link.to_room_id].name

func populate(menu: OptionButton, view: RefCounted, focus: String) -> void:
	menu.clear()
	menu.add_item("Inspect or navigate…")
	if view.rooms.has(focus):
		for link in view.rooms[focus].exits:
			menu.add_item(destination(view,link))
			menu.set_item_metadata(menu.item_count-1,{"kind":"exit","room":link.to_room_id})
	for item in choices:
		if item.kind == "object" and item.room != focus and not item.delivery and not item.unclaimed and not item.fabrication:
			continue
		var title: String = {"active":"Active","institution":"Institution","work":"Project","resident":"Agent","object":"Object"}[item.kind]
		if item.get("fabrication",false):
			title = "Fabrication"
		elif item.get("delivery",false):
			title = "Delivery"
		elif item.get("unclaimed",false):
			title = "Unclaimed"
		var label := title+"   /   "+str(item.name)
		if item.kind not in ["active","institution"]:
			label += "   ·   "+view.rooms[item.room].name
		menu.add_item(label)
		menu.set_item_metadata(menu.item_count-1,item)
		if item == selected:
			menu.select(menu.item_count-1)

func institution(view: RefCounted) -> String:
	var org: Dictionary = view.organizations[selected.key[1]]
	var lines := PackedStringArray(["PUBLIC INSTITUTION",org.name])
	if org.charter != "":
		lines.append("\nCHARTER\n"+org.charter)
	if org.public_notice != "":
		lines.append("\nNOTICE\n"+org.public_notice)
	lines.append("\nActive agreements   ·   %d" % org.active_agreement_count)
	lines.append("\nOFFICES   /   %d of %d shown" % [org.offices.size(),org.office_count])
	for office in org.offices:
		lines.append("\n"+office.title+"   ·   "+office.status.capitalize())
		if office.status == "OCCUPIED":
			lines.append("Holder   /   "+office.holder_label if office.holder_label != "" else "Holder not disclosed")
	return "\n".join(lines)

func describe(view: RefCounted) -> String:
	var room: Dictionary = view.rooms[selected.room]
	var text: String = str(selected.name)+"\n"+room.name+"\n\n"
	if selected.kind == "resident":
		var agent: Dictionary = view.agents[selected.index]
		text += "LAST PUBLIC ACTION\n"+str(agent.get("last_verb","No action disclosed"))
		if agent.has("last_target_label"):
			text += "   ·   "+agent.last_target_label
		if not agent.has("resident_id"):
			return text+"\n\nFrame only. No persistent public ID."
		text += "\n\nFollowing public resident ID"
		for row in room.get("room_activity",[]):
			if row.get("resident_id") == agent.resident_id and row.kind == "deed":
				text += "\n\n#%d  %s" % [row.sequence,row.line]
		return text
	var entity: Dictionary = room.entities[selected.index]
	if entity.get("unclaimed",false):
		text += "UNCLAIMED\n\n"
	if entity.has("fabrication"):
		var completed: Dictionary = entity.fabrication
		text += "FABRICATION   /   CYCLE %d\n" % completed.cycle
		text += "%d completed in the visible event window\n" % completed.completed
		text += "Latest completion   ·   #%d\n\n" % completed.sequence
	if entity.has("industry"):
		var report: Dictionary = entity.industry
		text += "PRODUCTION   /   CYCLE %d\n" % report.cycle
		text += "Delivered   ·   %.3f material units\n\n" % (report.delivered_milli / 1000.0)
	text += entity.entity_type.capitalize()+"\n"
	text += "Build in progress" if entity.get("in_progress",false) else "No build flag"
	if entity.has("condition_band"):
		text += "   ·   "+entity.condition_band
	if entity.has("fabrication"):
		return text
	var matches: Array = room.entities.filter(func(item): return item.label == entity.label)
	if matches.size() != 1:
		return text+"\n\nSeveral objects share this label. Activity withheld."
	text += "\n\nPUBLIC ACTIVITY\nMatched by site and label"
	for row in room.get("room_activity",[]):
		if row.get("target_label") == entity.label and row.kind == "deed":
			text += "\n\n#%d  %s" % [row.sequence,row.line]
	return text
