extends SceneTree

## 烘焙玩家角色 SpriteFrames → .tres（编辑器动画帧列表/原生播放的数据源）。
##
## 为什么需要：运行期 `_build_sprite_frames()` 用 `SpriteFrames.new()` 现建帧表，是"资源对象"
## 而非资源文件——Godot 编辑器的动画底部面板/帧列表只认真实资源文件，内联 SubResource 每次
## 保存场景都只会写进"当次已加载的那几个动画"（其余为空），表现就是"点别的动画一片空白"。
## 因此把完整帧表烘焙成独立 .tres，由角色 tscn 的 AnimatedSprite2D.sprite_frames 外链引用；
## BasePlayerCharacter 在编辑器下不再覆盖它（运行期照旧重建，二者互不干扰）。
##
## **数据源（2026-10-03）**：随 `config/skill_asset_source.json` 走——`categories.body_frame` 为
## runtime 时读客户端 NPK（`sm_body0000.img`，见 `_load_body_frames_runtime`），否则读烘焙
## `body_atlas.png`。产物**自包含**：帧以 `PortableCompressedTexture2D`（无损 + keep_compressed_buffer）
## 内嵌进 .tres，**不再引用 `assets/` 下的 PNG**（13.5MB → ~0.5MB；裸 ImageTexture 序列化会把
## 每个像素写成十进制文本，故必须压缩内嵌）。
##
## 用法（cwd=项目根）：
##   Godot --headless --path . --script tools/dnf/bake_player_frames.gd
##
## ⚠️ 必须补 `_resolve_equipment_ids()`：`_preload_body_textures_packed()` 依赖已解析的
##    equip/skin.layers.body.frames_dir，否则 body atlas 加载失败 → 所有动画帧为空。
## ⚠️ runtime 数据源需要 `main/player/{char}/npk/` 里有 skin NPK（`sprite_character_*_equipment_avatar_skin.NPK`）。

const CHARS := ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]


func _initialize() -> void:
	var fail := 0
	for char_name in CHARS:
		var scene_path := "res://main/player/%s/%s.tscn" % [char_name, char_name]
		var packed := load(scene_path) as PackedScene
		if packed == null:
			print("FAIL %s: 场景加载失败" % char_name)
			fail += 1
			continue
		var n: Node = packed.instantiate()
		n._apply_config()
		n._resolve_equipment_ids()
		n._build_nodes()
		n._build_sprite_frames()
		var sf: SpriteFrames = n.animated_sprite.sprite_frames if n.animated_sprite else null
		if sf == null:
			print("FAIL %s: sprite_frames 未构建" % char_name)
			n.free()
			fail += 1
			continue
		var names := sf.get_animation_names()
		var total := 0
		var empty := 0
		for a in names:
			var fc: int = sf.get_frame_count(a)
			total += fc
			if fc == 0:
				empty += 1
		var out_path := "res://main/player/%s/%s_frames.tres" % [char_name, char_name]
		var err := ResourceSaver.save(_to_self_contained(sf), out_path)
		print("%s: 动画 %d 个, 总帧 %d, 空动画 %d, 保存=%d(0=OK) -> %s" % [char_name, names.size(), total, empty, err, out_path])
		if total == 0:
			fail += 1
		n.free()
	print("DONE fail=%d" % fail)
	quit(0 if fail == 0 else 1)


## 帧表 → 自包含版：每帧纹理换成 `PortableCompressedTexture2D`（无损，保留压缩缓冲以便序列化）。
## 直接存 ImageTexture 会把像素以十进制文本写进 .tres（13.5MB）；无损压缩后 ~0.5MB，像素不变。
func _to_self_contained(sf: SpriteFrames) -> SpriteFrames:
	var out := SpriteFrames.new()
	if out.has_animation("default"):
		out.remove_animation("default")   # SpriteFrames.new() 自带空 default，去掉（与运行期现建的一致）
	for a: String in sf.get_animation_names():
		out.add_animation(a)
		out.set_animation_speed(a, sf.get_animation_speed(a))
		out.set_animation_loop(a, sf.get_animation_loop(a))
		for fi in sf.get_frame_count(a):
			var t: Texture2D = sf.get_frame_texture(a, fi)
			var im: Image = t.get_image() if t != null else null
			if im == null:
				continue
			var pct := PortableCompressedTexture2D.new()
			pct.keep_compressed_buffer = true
			pct.create_from_image(im, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS, 1.0)
			out.add_frame(a, pct, sf.get_frame_duration(a, fi))
	if out.get_animation_names().is_empty() and sf.get_animation_names().size() > 0:
		push_error("自包含转换失败（无可用帧）")
		return sf
	return out
