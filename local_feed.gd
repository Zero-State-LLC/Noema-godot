extends RefCounted

const View = preload("res://projection.gd")
const STALE_SECONDS := 15
var path: String
var bytes := PackedByteArray()
var error := ""
var stale := false

# Require a local filesystem path provided by the operator. The publishing
# directory must be trusted. Godot cannot open relative to a pinned parent fd.
func configure(value: String) -> bool:
	var native := value.replace("\\","/") if OS.get_name() == "Windows" else value
	if native.is_empty() or native.contains("\\") or native.contains("//") or native != native.simplify_path():
		return false
	if OS.get_name() == "Windows":
		if native.length() < 4 or native.substr(1,2) != ":/" or native.substr(2).contains(":"):
			return false
	elif not native.begins_with("/") or native.get_slice("/",1) in ["dev","proc","sys"]:
		return false
	path = native
	return true

func _regular() -> bool:
	var current := path
	while true:
		var parent := current.get_base_dir()
		if current == parent:
			break
		var directory := DirAccess.open(parent)
		if directory == null or directory.is_link(current.get_file()):
			return false
		current = parent
	return FileAccess.file_exists(path)

func read_snapshot() -> PackedByteArray:
	error = "Missing or unsafe local file"
	if not _regular():
		return PackedByteArray()
	var modified := FileAccess.get_modified_time(path)
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null:
		return PackedByteArray()
	var length := file.get_length()
	error = "Invalid local file size"
	if length < 1 or length > View.MAX_BYTES:
		return PackedByteArray()
	var body := file.get_buffer(length)
	file.close()
	if body.size() != length:
		return PackedByteArray()
	error = ""
	var age := Time.get_unix_time_from_system() - modified
	stale = age >= STALE_SECONDS or age < -1
	return body

func decode(body: PackedByteArray) -> Variant:
	var parser := JSON.new()
	var text := body.get_string_from_utf8()
	if text.to_utf8_buffer() != body or parser.parse(text) != OK:
		return null
	return parser.data
