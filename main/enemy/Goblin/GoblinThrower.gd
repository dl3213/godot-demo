class_name GoblinThrower extends Goblin
## 投掷哥布林（洛兰 Boss）
## PVF 数据源: monster/Goblin/GoblinThrower.mob（monster.lst id=2，Lv2-6 远程丢石）
## 动作帧: sprite_monster_goblin.NPK → Animation_Thrower/Stay|Move|Throw|Damage1|Down（与哥布林同帧布局）
## 攻击: [throw attack] ThrowStone.ptl（石头直线投掷，attack delay 3000ms）

const FRAME_DIR_THROWER := "res://main/enemy/Goblin/assets/thrower/"
## runtime 直读：body0 + 4 个 equ 部件（DNF 怪物 equ 机制：客户端渲染 = body 帧 + 部件同序帧叠加）。
## ⚠️ 原烘焙 PNG（`assets/thrower/`）是离线合成的，且在帧 5-16 掉了 `acc2`（背包）——见 AGENTS.md。
const IMG_THROWER_BODY := "sprite/monster/goblin/body0.img"   # sprite_monster_goblin.NPK
const IMG_THROWER_PARTS := [                                  # sprite_monster_goblin_equipment.NPK
	"sprite/monster/goblin/equipment/tcc2.img",
	"sprite/monster/goblin/equipment/acc2.img",
	"sprite/monster/goblin/equipment/hcc3.img",
	"sprite/monster/goblin/equipment/gcc1.img",
]
const STONE_DAMAGE := 12.0
const STONE_SPEED := 420.0
## 出手帧（attack 第 3 帧=挥臂瞬间）
const THROW_FRAME := 2

var _thrown := false
## 领主标识（真 boss 房实例由 Lorien._build_cell 置 true）：头顶紫名"领主 - 投掷哥布林"
var is_lord := false
const LORD_TITLE := "领主 - 投掷哥布林"


func _init() -> void:
	frame_dir = FRAME_DIR_THROWER
	frame_img = IMG_THROWER_BODY
	frame_parts = IMG_THROWER_PARTS
	display_name = "投掷哥布林"


func _ready() -> void:
	super._ready()
	# 覆盖数值（远程 Boss：肉度高、移速慢、判定距离远）
	stats.hp = 160
	stats.hp_max = 160
	stats.attack = 12
	stats.move_speed = 90
	stats.armor = 4
	hurt_box.owner_stats = stats
	attack_range = 380.0
	if is_lord:
		_add_lord_tag()


func _add_lord_tag() -> void:
	var tag := Label.new()
	tag.text = LORD_TITLE
	tag.add_theme_font_size_override("font_size", 13)
	tag.add_theme_color_override("font_color", Color(0.85, 0.35, 1.0))
	tag.add_theme_color_override("font_outline_color", Color(0.1, 0.02, 0.15))
	tag.add_theme_constant_override("outline_size", 6)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.size = Vector2(160, 20)
	tag.position = Vector2(-80, -108)
	tag.z_index = 10
	add_child(tag)


func _on_frame_hook() -> void:
	super._on_frame_hook()  # 攻击盒帧激活（基类）
	if animated_sprite.animation != "attack":
		return
	if animated_sprite.frame == 0:
		_thrown = false
	elif animated_sprite.frame >= THROW_FRAME and not _thrown:
		_thrown = true
		_throw_stone()


func _throw_stone() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var stone := GoblinStone.new()
	stone.damage = STONE_DAMAGE
	var from := global_position + Vector2(20.0 * facing, -40.0)
	var to: Vector2 = player.global_position + Vector2(0, -20)
	stone.velocity = (to - from).normalized() * STONE_SPEED
	stone.position = from
	get_parent().add_child(stone)


## PVF Animation_Thrower（body0.img）帧表实测：Stay=[0] / Throw=[0,1,2,3,4]（80ms/帧，帧2 出手，末帧 200ms）/ Damage1=[5] / Down=[5,6,7,8,9] / Move=[11..16]（100ms/帧）
func _build_anims(sf: SpriteFrames) -> void:
	_add_anim(sf, "idle", [0], true, 12.5)
	_add_anim(sf, "alert", [10], true, 2.0)
	_add_anim(sf, "walk", [11, 12, 13, 14, 15, 16], true, 10.0)
	_add_anim(sf, "run", [11, 12, 13, 14, 15, 16], true, 11.0)
	_add_anim(sf, "attack", [0, 1, 2, 3, 4], false, 12.5)
	_add_anim(sf, "damage", [5, 6], false, 10.0)
	_add_anim(sf, "death", [7, 8, 9], false, 7.0)
