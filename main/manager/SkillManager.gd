class_name SkillManager

static var instance: SkillManager = null

var _cooldowns: Dictionary = {}  # skill_id 鈫?remaining cooldown (seconds)

# 鈹€鈹€ 淇″彿 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
signal skill_unlocked(skill_id: String)


static func _initialize() -> void:
	log.info("SkillManager 初始化完成")
	instance = SkillManager.new()


func _update(delta: float) -> void:
	var expired: Array[String] = []
	for skill_id: String in _cooldowns:
		_cooldowns[skill_id] -= delta
		if _cooldowns[skill_id] <= 0:
			expired.append(skill_id)
	for skill_id in expired:
		_cooldowns.erase(skill_id)


func is_on_cooldown(skill_id: String) -> bool:
	return _cooldowns.has(skill_id)


func get_cooldown_remaining(skill_id: String) -> float:
	return _cooldowns.get(skill_id, 0.0)


func start_cooldown(skill_id: String, duration: float) -> void:
	if duration > 0:
		_cooldowns[skill_id] = duration


## 瑙ｉ攣鎶€鑳藉苟鑷姩瀛樻。
func unlock_skill(skill_id: String) -> void:
	skill_unlocked.emit(skill_id)

	# 鏋勫缓瀛樻。鏁版嵁
	var data := SaveData.new()
	var existing := SaveManager.instance.load_save()
	if existing:
		data = existing

	if not data.unlocked_skills.has(skill_id):
		data.unlocked_skills.append(skill_id)

	SaveManager.instance.save(data)

	# 鏄剧ず淇濆瓨鎻愮ず
	var scene: Node = Engine.get_main_loop().current_scene if Engine.get_main_loop() else null
	if scene:
		SaveIndicator.show_save(scene)
