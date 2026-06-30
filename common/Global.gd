class_name Global

static var instance: Global = null

var main = null
var bgm_player = null

var current_character_id: String = ""

static var configFilePath = "res://config/config.json"
var config = null

static func _initialize(root: Node) -> void: 
	log.info("Global 初始化完成") 
	instance = Global.new()
	instance.main = root
	var bgm_player = AudioStreamPlayer.new() 
	instance.bgm_player = bgm_player
	root.get_tree().root.call_deferred("add_child", bgm_player)
	instance.config = instance.read_json(configFilePath)

func get_tree() -> SceneTree:
	return main.get_tree()

func write_json(file_path: String, data: Dictionary) -> bool:
	var json_string = JSON.stringify(data, "\t")
	
	var file = FileAccess.open(file_path, FileAccess.WRITE)
	if file == null:
		var error = FileAccess.get_open_error()
		push_error("文件打开失败: %s, 错误码: %d" % [file_path, error])
		return false
	
	file.store_string(json_string)
	file.close()
	
	print("文件已保存: ", file_path)
	return true

func read_json(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		push_error("文件不存在: ", file_path)
		return {}
	
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		var error = FileAccess.get_open_error()
		push_error("文件打开失败: %s, 错误码: %d" % [file_path, error])
		return {}
	
	var content = file.get_as_text()
	file.close()
	
	var json = JSON.new()
	var parse_result = json.parse(content)
	
	if parse_result != OK:
		push_error("JSON解析失败: ", json.get_error_message())
		push_error("错误发生在第 %d 行: %s" % [json.get_error_line(), json.get_error_message()])
		return {}
	
	return json.get_data()


func configSave(data: Dictionary):
	write_json(configFilePath, data)
	pass

func bgmPlay(resource: Resource):
	bgm_player.stream = resource
	bgm_player.stream.loop = true
	bgm_player.play()
	pass

func bgmPlayFade(resource: Resource, fade_in_time: float = 2.0) -> void:
	bgm_player.stream = resource
	bgm_player.stream.loop = true
	bgm_player.volume_db = -80.0
	bgm_player.play()
	var tween: Tween = bgm_player.create_tween()
	tween.tween_property(bgm_player, "volume_db", 0.0, fade_in_time).set_ease(Tween.EASE_OUT)

func bgmFadeOut(fade_out_time: float = 1.0) -> Tween:
	if not bgm_player or not bgm_player.playing:
		return null
	var tween: Tween = bgm_player.create_tween()
	tween.tween_property(bgm_player, "volume_db", -80.0, fade_out_time).set_ease(Tween.EASE_IN)
	return tween

func systemQuit(): 
	main.get_tree().quit()
	pass
