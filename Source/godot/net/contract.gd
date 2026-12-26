extends Node
## Describes game messages. Socket lifetime belongs to the transport layer.

var catalog: Dictionary
var wire: Dictionary
var version: String
var blocks := {}
var crops := {}
var items := {}
var grips: Dictionary
var preferences: Dictionary
var icons := {}
var models := preload("res://world/block_model.gd").new()


func _init() -> void:
	var root := "res://"
	version = ProjectSettings.get_setting("application/config/version")
	if OS.has_feature("editor"):
		root = ProjectSettings.globalize_path(root).path_join("../")
		version = FileAccess.get_file_as_string(root + "VERSION").strip_edges()
	grips = JSON.parse_string(FileAccess.get_file_as_string(root + "contracts/grips.json"))
	preferences = JSON.parse_string(FileAccess.get_file_as_string(root + "contracts/preferences.json"))
	catalog = JSON.parse_string(FileAccess.get_file_as_string(root + "contracts/catalog.json"))
	wire = JSON.parse_string(FileAccess.get_file_as_string(root + "contracts/protocol.json"))
	assert(wire.catalog == catalog.schema)
	for crop in catalog.crops:
		crops[int(crop.kind)] = crop
	for item in catalog.items:
		items[int(item.id)] = item
		if item.block:
			blocks[int(item.id)] = item


func _ready() -> void:
	Lang.changed.connect(_translate_catalog)
	_translate_catalog()


func _translate_catalog() -> void:
	for key in catalog.ids:
		var id := int(catalog.ids[key])
		if items.has(id):
			items[id].name = tr("item."+key)
			items[id].info = tr("item."+key+".info")
	for crop in catalog.crops:
		crop.name = items[int(crop.fruit)].name


func tool_base(id: int) -> int:
	return int(items.get(id,{}).get("tool_base",id))


func join_message() -> Dictionary:
	return {
		"t": "join", "version": version, "protocols": [int(wire.protocol)],
		"catalog": int(catalog.schema), "platform": OS.get_name().to_lower()
	}


func compatible(server: Dictionary) -> bool:
	return server.get("protocol", -1) == wire.protocol and server.get("catalog", -1) == catalog.schema


func encode(message: Dictionary) -> String:
	var name_key: String = message.get("t", "")
	if not wire.client.has(name_key):
		return ""
	if name_key == "action" and not wire.actions.has(message.get("kind", "")):
		return ""
	var data := JSON.stringify(message, "", false, true)
	if data.to_utf8_buffer().size() > int(wire.limits.client_bytes):
		return ""
	return data


func decode(data: PackedByteArray) -> Dictionary:
	if data.size() > int(wire.limits.server_bytes):
		return {}
	var value: Variant = JSON.parse_string(data.get_string_from_utf8())
	if value is Dictionary and wire.server.has(value.get("t", "")):
		return value
	return {}


func decode_chunk(runs: Array) -> PackedByteArray:
	var size := int(catalog.world.width)
	var volume := size * size * int(catalog.world.height)
	var data := PackedByteArray()
	if runs.size() % 2 or runs.size() > 2 * volume:
		return data
	data.resize(volume)
	var offset := 0
	for i in range(0, runs.size(), 2):
		if not (typeof(runs[i]) in [TYPE_INT, TYPE_FLOAT] and typeof(runs[i+1]) in [TYPE_INT, TYPE_FLOAT]):
			return PackedByteArray()
		var id := int(runs[i])
		var length := int(runs[i + 1])
		if id != runs[i] or length != runs[i + 1] or id > 255 or not blocks.has(id) or length <= 0 or length > volume - offset:
			return PackedByteArray()
		for j in range(offset, offset + length):
			data[j] = id
		offset += length
	return data if offset == volume else PackedByteArray()


func icon(id: int) -> Texture2D:
	if not icons.has(id):
		icons[id] = load("res://ui/items/" + items[id].icon)
	return icons[id]
