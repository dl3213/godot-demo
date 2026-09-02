@tool
extends Node2D
## k9999 —— MUGEN 角色预览（常量差异 + 生命周期转发，MugenController 驱动）。
## 通用逻辑（加载/状态机/帧推进/输入/音效/调试）见 main/player/MugenController.gd
## （组合优于继承，2026-09-02 模板去重）。
## 基本招式 asd zxc：Z轻拳 X重拳 A轻脚 S重脚 C必杀；方向键 ←→ 移动 ↑↓ y 轴。
## 编辑器: Q/E 切动作  数字键跳动作  空格暂停  F 切换 hitbox

const CHARACTER_ID := "k9999"
const PREVIEW_SCALE := Vector2(3.0, 3.0)
## asd zxc 键 → MUGEN 状态（原 .cns 语义）
const KEY_ATTACKS := {
	KEY_Z: 200,  # 轻拳
	KEY_X: 210,  # 重拳
	KEY_A: 220,  # 轻脚
	KEY_S: 230,  # 重脚
	KEY_C: 3100, # 必杀（Statedef 3100）
}
## 多段连招：首段 → 后续段
const COMBO_ATTACKS := {
	200: [200, 205],  # 轻拳 → 二段
	210: [210, 215],  # 重拳 → 二段
	220: [220, 225],  # 轻脚 → 二段
	230: [230, 235],  # 重脚 → 二段
}
## 基础攻击音效集合（原 .snd：动作 snd 200,0~4 + 喊声 snd 5000,0~4 轮播）
const BASIC_ATTACKS := [200, 210, 220, 230, 250, 260, 270, 280]
const ACTION_SOUND_GROUP := 200
const ACTION_SOUND_COUNT := 5
const ATTACK_SOUND_GROUP := 5000
const ATTACK_SOUND_COUNT := 5

var playable = null  # 由 MugenController 创建并回填（声明供外部查看）

const MugenControllerScript := preload("res://main/player/MugenController.gd")
var _controller = null  # MugenController


func _ready() -> void:
	_controller = MugenControllerScript.new(self, _make_cfg())
	if Engine.is_editor_hint():
		_controller.editor_preview()
	else:
		_controller.setup_runtime()


func _process(delta: float) -> void:
	if _controller:
		_controller.process(delta)


func _input(event: InputEvent) -> void:
	if _controller:
		_controller.input(event)


func _make_cfg() -> Dictionary:
	return {
		"character_id": CHARACTER_ID,
		"preview_scale": PREVIEW_SCALE,
		"key_attacks": KEY_ATTACKS,
		"combo_attacks": COMBO_ATTACKS,
		"basic_attacks": BASIC_ATTACKS,
		"action_sound_group": ACTION_SOUND_GROUP,
		"action_sound_count": ACTION_SOUND_COUNT,
		"attack_sound_group": ATTACK_SOUND_GROUP,
		"attack_sound_count": ATTACK_SOUND_COUNT,
		"debug_hint": "C必杀（连按出第2段）",
	}
