@tool
extends Node2D
## Kyo Kusanagi —— MUGEN 角色预览（常量差异 + 生命周期转发，MugenController 驱动）。
## 通用逻辑（加载/状态机/帧推进/输入/音效/调试）见 main/player/MugenController.gd
## （组合优于继承，2026-09-02 模板去重）。
## 基本招式 asd zxc：Z轻拳 X重拳 A轻脚(无220用230) S重脚(240=CD攻) C必杀；方向键 ←→ 移动 ↑↓ y 轴。
## 编辑器: Q/E 切动作  数字键跳动作  空格暂停  F 切换 hitbox

const CHARACTER_ID := "Kyo Kusanagi"
const PREVIEW_SCALE := Vector2(3.0, 3.0)
## asd zxc 键 → MUGEN 状态（原 .cns 语义）
const KEY_ATTACKS := {
	KEY_Z: 200,  # 轻拳
	KEY_X: 210,  # 重拳
	KEY_A: 230,  # 轻脚（Kyo 无 220，用 230）
	KEY_S: 240,  # 重脚（Kyo 240 = CD 攻击）
	KEY_C: 1800, # 必杀（Statedef 1800）
}
## 多段连招：首段 → 后续段
const COMBO_ATTACKS := {
	200: [200, 205],  # 轻拳 → 二段
	210: [210, 215],  # 重拳 → 二段
	230: [230, 235],  # 轻脚 → 二段
	240: [240, 245],  # 重脚 → 二段
}
## 基础攻击音效集合（原 .snd：动作 snd 200,0~2 + 喊声 snd 500,0~4 轮播）
const BASIC_ATTACKS := [200, 205, 210, 215, 230, 235, 240, 245]
const ACTION_SOUND_GROUP := 200
const ACTION_SOUND_COUNT := 3
const ATTACK_SOUND_GROUP := 500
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
		"debug_hint": "C必杀",
	}
