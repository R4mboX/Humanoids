extends Node
## A device preference, independent of server profiles and game saves.
signal changed
var choice := "auto"
var available := PackedStringArray()
var path := "user://language.txt"


func _ready() -> void:
	if not OS.has_feature("web"):
		path = OS.get_config_dir().path_join("Humanoids/language.txt")
	if OS.has_feature("editor"):
		for file in ResourceLoader.list_directory("res://locales"):
			if file.ends_with(".po") and file!="de.po":
				TranslationServer.add_translation(load("res://locales/"+file))
	available = TranslationServer.get_loaded_locales()
	available.sort()
	select_language(FileAccess.get_file_as_string(path).strip_edges() if FileAccess.file_exists(path) else "auto")


func resolve(requested: String) -> String:
	var tag := TranslationServer.standardize_locale(requested.replace("-","_"))
	if tag in available:
		return tag
	var base := tag.get_slice("_",0)
	if base in available:
		return base
	for language in available:
		if language.get_slice("_",0)==base:
			return language
	return "de"


func select_language(value: String) -> void:
	choice = "auto" if value.is_empty() or value=="auto" else resolve(value)
	TranslationServer.set_locale(resolve(OS.get_locale()) if choice=="auto" else choice)
	changed.emit()
	if is_node_ready():
		_redraw(get_tree().root)


func _redraw(node: Node) -> void:
	if node is CanvasItem:
		node.queue_redraw()
	for child in node.get_children():
		_redraw(child)


func save() -> bool:
	if not OS.has_feature("web"):
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path,FileAccess.WRITE)
	if not file:
		return false
	file.store_line(choice)
	file.flush()
	return file.get_error()==OK


func fit(font: Font,text: String,px: int,width: float) -> int:
	if width<=0:
		return px
	var actual := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	if actual<=width:
		return px
	return maxi(9,floori(px*width/actual))


func server(packet: Dictionary,field: String) -> String:
	var id = packet.get("message_id","")
	var legacy = packet.get(field,"")
	if not id is String or id.is_empty():
		return legacy if legacy is String else tr("server.unknown")
	if not id.begins_with("server."):
		return tr("server.unknown")
	var params: Dictionary = packet.params.duplicate() if packet.get("params") is Dictionary else {}
	if id=="server.death":
		var cause: String = str(params.get("cause_id",""))
		params.cause = tr(cause) if cause in ["server.fall","server.drown"] else tr("server.unknown")
	if params.has("item_id"):
		params.item = Contract.items.get(int(params.item_id),{}).get("name","?")
	var value := tr_n(id,id+".other",int(params.count)) if params.has("count") else tr(id)
	return tr("server.unknown") if value==id else value.format(params)
