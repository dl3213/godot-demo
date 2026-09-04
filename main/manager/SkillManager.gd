class_name SkillManager

static var instance: SkillManager = null

## 冷却到期时间戳（毫秒，Time.get_ticks_msec()）：skill_id → 到期 ms。
## 时间戳到期模型替代逐帧递减——帧率无关、无需外部 _update 每帧驱动（2026-09-02 R4）。
var _cooldowns: Dictionary = {}

signal skill_unlocked(skill_id: String)


static func _initialize() -> void:
	log.info("SkillManager 初始化完成")
	instance = SkillManager.new()


func is_on_cooldown(skill_id: String) -> bool:
	var expires: int = _cooldowns.get(skill_id, 0)
	if expires <= Time.get_ticks_msec():
		_cooldowns.erase(skill_id)  # 惰性过期清理（顺带删键防泄漏）
		return false
	return true


func get_cooldown_remaining(skill_id: String) -> float:
	return maxf(0.0, (int(_cooldowns.get(skill_id, 0)) - Time.get_ticks_msec()) / 1000.0)


func start_cooldown(skill_id: String, duration: float) -> void:
	if duration > 0:
		_cooldowns[skill_id] = Time.get_ticks_msec() + int(duration * 1000)


func unlock_skill(skill_id: String) -> void:
	skill_unlocked.emit(skill_id)

	if not SaveManager.instance:
		SaveManager._initialize()

	var data := SaveData.new()
	var existing := SaveManager.instance.load_save()
	if existing:
		data = existing

	if not data.unlocked_skills.has(skill_id):
		data.unlocked_skills.append(skill_id)

	SaveManager.instance.save(data)

	var scene: Node = Engine.get_main_loop().current_scene if Engine.get_main_loop() else null
	if scene:
		SaveIndicator.show_save(scene)
