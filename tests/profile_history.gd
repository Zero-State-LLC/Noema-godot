extends SceneTree

const Watch = preload("res://watch.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var files := OS.get_cmdline_user_args()
	if files.is_empty():
		quit(2)
		return
	var raw: Array[String] = []
	for path in files:
		raw.append(FileAccess.get_file_as_string(path))
	for trial in 4:
		var viewer := Watch.new()
		root.add_child(viewer)
		var costs: Array[int] = []
		var changed := 0
		var fingerprint := 0
		var previous := 0
		for text in raw:
			var start := Time.get_ticks_usec()
			if not viewer._apply(JSON.parse_string(text)):
				push_error(viewer.status.text)
				quit(1)
				return
			costs.append(Time.get_ticks_usec()-start)
			var marker: int = viewer.district.marker.get_instance_id()
			changed += int(marker != previous)
			previous = marker
			fingerprint = hash([fingerprint,viewer.district.places,viewer.district.anchors,viewer.district.shape_count,
				viewer.district.facility_slots,viewer.details.text,viewer.status.text,viewer.inspector.choices])
		costs.sort()
		print("WATCH_CPU ",JSON.stringify({"trial":trial,"frames":costs.size(),"rebuilds":changed,"fingerprint":fingerprint,
			"total_us":costs.reduce(func(a,b): return a+b,0),"p50_us":costs[costs.size()/2],
			"p95_us":costs[floori(costs.size()*0.95)]}))
		viewer.free()
	quit()
