extends SceneTree
## 男鬼转职资源值/原生声音多入口回归；不依赖鼠标悬停或真实存档。
const ROLE := "GhostKnight_male"
const ROOT := "res://main/player/GhostKnight_male/"
var fails: int = 0
var events: Dictionary = {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func voice_files(id: String) -> Array[String]:
	var files: Array[String] = []
	for event: Dictionary in events.get(id, []):
		if event.get("channel", "sfx") == "voice" and not bool(event.get("silent", false)):
			files.append(str(event.get("file", "")))
	return files

func overlap(a: Array[String], b: Array[String]) -> bool:
	for file: String in a:
		if file in b: return true
	return false

func has_cue(cues: Array, id: String, frame: int) -> bool:
	for cue: Dictionary in cues:
		if str(cue.get("id", "")) == id and int(cue.get("frame", -1)) == frame: return true
	return false

func digest(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()

func tiny_img(legacy: bool) -> PackedByteArray:
	var header := PackedByteArray()
	header.resize(32)
	var magic: PackedByteArray = (DnfImgDecoder.LEGACY_MAGIC if legacy else DnfImgDecoder.MAGIC).to_ascii_buffer()
	for i in magic.size(): header[i] = magic[i]
	if not legacy: header.encode_u64(16, 44)
	header.encode_u32(24, 1 if legacy else 2)
	header.encode_u32(28, 2)
	var index := PackedByteArray()
	index.resize(36)
	index.encode_u32(0, 16)
	index.encode_u32(4, 5)
	index.encode_u32(8, 2)
	index.encode_u32(12, 1)
	index.encode_u32(16, 8)
	index.encode_s32(20, 3)
	index.encode_s32(24, -4)
	index.encode_u32(28, 10)
	index.encode_u32(32, 10)
	var link := PackedByteArray()
	link.resize(8)
	link.encode_u32(0, 17)
	link.encode_u32(4, 0)
	var pixels := PackedByteArray([30, 20, 10, 64, 60, 50, 40, 200])
	header.append_array(index)
	if legacy:
		header.append_array(pixels)
		header.append_array(link)
	else:
		header.append_array(link)
		header.append_array(pixels)
	return header

func check_coat_palette() -> void:
	if DnfRuntimeAssets.npk_source() != "client":
		return
	var pack := DnfRuntimeAssets._extra_pack_path("sprite_character_swordman_equipment_avatar_coat.NPK", ROLE)
	var reader := DnfRuntimeAssets.npk(pack)
	check(reader != null, "神迹新生上衣包")
	if reader == null:
		return
	var bytes := reader.read_bytes("sprite/character/swordman/equipment/avatar/coat/sm_coat0000a.img")
	var result := DnfImgDecoder.decode(bytes)
	check(result.version == 4 and result.frames.size() == 242, "上衣 v4 调色板和帧数")
	if result.frames.size() != 242:
		return
	var image: Image = result.frames[0].image
	check(image != null and digest(image.get_data()) == "3b825c9e97e7d4322e630d576de553d91e112e0cf8f47e2cd236c820d9b7a711", "上衣 v4 RGBA 顺序与原始透明度")
	for i in [0, 78, 241]:
		var single := DnfImgDecoder.decode_frame(bytes, i)
		var full: Image = result.frames[i].image
		check(single.get("image") != null and full != null and single.image.get_data() == full.get_data(), "上衣 v4 单帧与整表一致 " + str(i))
	check(not DnfImgDecoder.decode(bytes.slice(0, bytes.size() - 1)).error.is_empty(), "上衣 v4 拒绝截断数据")

func decoder_contract() -> void:
	check_coat_palette()
	# 混合裸帧与压缩帧时，裸 1555 帧长度字段可能按每像素 4 字节记录。
	# 构造后继帧，既测紧排，也测确有填充时不可错误前移。
	for padded: bool in [false, true]:
		var fixture := tiny_img(false).slice(0, 68)
		fixture.encode_u64(16, 72)
		var second := fixture.slice(32, 68)
		fixture.encode_u32(32, DnfImgDecoder.T_ARGB_1555)
		fixture.append_array(second)
		fixture.append_array(PackedByteArray([255, 255, 0, 0]))
		if padded:
			fixture.append_array(PackedByteArray([0, 0, 0, 0]))
		fixture.append_array(PackedByteArray([30, 20, 10, 64, 60, 50, 40, 200]))
		var pixels := PackedByteArray([10, 20, 30, 64, 40, 50, 60, 200])
		var full: Dictionary = DnfImgDecoder.decode(fixture).frames[1]
		var targeted: Dictionary = DnfImgDecoder.decode_frame(fixture, 1)
		for frame: Dictionary in [full, targeted]:
			check(frame.get("image") != null and frame.image.get_data() == pixels, "v2 裸帧后续偏移 padded=%s" % padded)
	var expected := PackedByteArray([10, 20, 30, 64, 40, 50, 60, 200])
	for legacy: bool in [false, true]:
		var fixture: PackedByteArray = tiny_img(legacy)
		var result: Dictionary = DnfImgDecoder.decode(fixture)
		check(int(result.version) == (1 if legacy else 2) and result.frames.size() == 2, "v1/v2 count/version remains correct")
		for i in result.frames.size():
			var image: Image = result.frames[i].get("image")
			check(image != null and image.get_data() == expected, "v1/v2 BGRA and source alpha remain exact")
			check(int(result.frames[i].x) == 3 and int(result.frames[i].y) == -4, "v1/v2 LINK crop origin remains exact")
			var single: Dictionary = DnfImgDecoder.decode_frame(fixture, i)
			check(single.get("image") != null and single.image.get_data() == expected, "v1/v2 targeted decode remains exact")
	# 持久回归直接读启用的实际NPK，不依赖.tmp参考图。副本只改文件名，IMG字节未修改。
	var pack: String = "shenji_source_sprite_character_swordman_effect_zig.NPK" if DnfRuntimeAssets.npk_source() == "project" else "sprite_character_swordman_effect_zig.NPK"
	var reader: DnfNpkReader = DnfRuntimeAssets.npk(DnfRuntimeAssets._extra_pack_path(pack, ROLE))
	check(reader != null, "actual v5 source package exists")
	if reader == null: return
	var bytes: PackedByteArray = reader.read_bytes("sprite/character/swordman/effect/zig/zig_start_casting_dodge.img")
	check(not bytes.is_empty(), "actual v5 IMG exists")
	if bytes.is_empty(): return
	check(digest(bytes) == "2b78f7fe98a781f50b32ba562f5774ddd0f7bc4a976a2a7337aea6305f51d62d", "actual v5 original member SHA256")
	var result: Dictionary = DnfImgDecoder.decode(bytes)
	check(str(result.error).is_empty() and int(result.version) == 5 and result.frames.size() == 5, "actual v5 shared DDS map decodes five frames")
	if result.frames.size() != 5: return
	# Godot4.7官方DDS输出；与独立Pillow DDS参考逐字节比对，最大差1（DXT插值取整）。
	# 源裁切、完整RGBA及透明度固定，避免只拿第一帧“非null”掩盖其余帧错误。
	var hashes: Array[String] = [
		"faf50a410c1fb3a1b1138eb02ceada91236c67ed8388f09f766ddfebe2910468",
		"6fc8c28abe1efcfdcaf03f4eb54e6198c164c4cca93dea155ab605c2888645c7",
		"661734ce0a510efaf85c29cc4a1f2d8c9e76ff38efd704743939f06c71cef74f",
		"6ecdfb2c672bfa2702d4850858f00dd59b7f96a66e1c2f20224e05d1ad6e3216",
		"9c09f3dd0074f1aeb4f0ce5d4317bdbdf87708c0c7b6992b87810e52ff030af6",
	]
	var sizes: Array[Vector2i] = [Vector2i(267, 192), Vector2i(230, 170), Vector2i(230, 168), Vector2i(230, 161), Vector2i(230, 151)]
	for i in 5:
		var frame: Dictionary = result.frames[i]
		var image: Image = frame.get("image")
		check(image != null, "actual v5 frame decoded " + str(i))
		if image == null: continue
		check(image.get_size() == sizes[i] and int(frame.canvas_w) == 800 and int(frame.canvas_h) == 600, "actual v5 crop/canvas " + str(i))
		check(Vector2i(int(frame.x), int(frame.y)) == (Vector2i(261, 294) if i == 0 else Vector2i(280, 316)), "actual v5 source position " + str(i))
		check(digest(image.get_data()) == hashes[i] and not bool(frame.luminance_alpha), "actual v5 RGBA/source alpha " + str(i))
		var single: Dictionary = DnfImgDecoder.decode_frame(bytes, i)
		check(single.get("image") != null and single.image.get_data() == image.get_data(), "actual v5 single/full pixel match " + str(i))
	var unknown: PackedByteArray = tiny_img(false)
	unknown.encode_u32(24, 9)
	var rejected: Dictionary = DnfImgDecoder.decode(unknown)
	check(rejected.frames.is_empty() and not str(rejected.error).is_empty(), "unsupported version fails explicitly instead of v2 reinterpretation")
	check(DnfImgDecoder.decode_frame(unknown, 0).is_empty(), "unsupported single frame rejected")
	var invalid: PackedByteArray = bytes.duplicate()
	var frame_start: int = 44 + int(invalid.decode_u32(40)) * 4 + int(invalid.decode_u32(32)) * 28
	invalid.encode_u32(frame_start + 40, 999)
	check(not str(DnfImgDecoder.decode(invalid).error).is_empty(), "invalid v5 map index rejected")
	check(not str(DnfImgDecoder.decode(bytes.slice(0, bytes.size() - 1)).error).is_empty(), "truncated v5 payload rejected")
	print("  IMG解码回归 v1/v2/LINK/实际v5五帧/非法版本与map索引")

func check_audio_lanes(skills: Dictionary, clips: Dictionary) -> void:
	var checked: int = 0
	for key: String in skills:
		var skill: Dictionary = skills[key]
		if bool(skill.get("suppress_body_audio", false)): continue
		for body: String in skill.get("frame_audio", {}):
			var original: Dictionary = clips.get(body, {}).get("sounds", {})
			var seen: Dictionary = {}
			for event: Dictionary in skill.frame_audio[body]:
				checked += 1
				var id: String = str(event.id)
				var frame: int = int(event.frame)
				var marker: String = "%s|%d" % [id, frame]
				check(not seen.has(marker), "frame_audio event only once " + key + " " + marker)
				seen[marker] = true
				# SFX可在多刀反复使用；同一帧不能叠两份，人物喊声不能另从手工轨道提前重播。
				for source_frame: String in original:
					for source_id: String in original[source_frame]:
						check(not (id == source_id and frame == int(source_frame)), "body/frame_audio same-frame cue duplicated " + key + " " + id)
						check(not overlap(voice_files(id), voice_files(source_id)), "body/frame_audio voice duplicated " + key + " " + id)
				for timed: Dictionary in skill.get("audio", {}).get(body, []):
					check(not overlap(voice_files(id), voice_files(str(timed.id))), "timeline/frame_audio voice duplicated " + key + " " + id)
	print("  原生声音入口去重检查 ", checked, " 个手工帧事件")

func run() -> void:
	decoder_contract()
	var native: Dictionary = ConfigStore.read_dict(ROOT + "native_skill_effects.json")
	var body: Dictionary = ConfigStore.read_dict(ROOT + ROLE + ".json")
	var skills: Dictionary = ConfigStore.read_dict(ROOT + ROLE + "_skills.json")
	events = ConfigStore.read_dict("res://config/dnf_audio_map.json").get("events", {})
	check_audio_lanes(native.get("skills", {}), body.get("anim_clips", {}))
	# 当前源首级；覆盖公共段、副本段、等级表冷却以及源本来就是0的资源项。
	var references: Dictionary = {
		"chargecrash": [70, 10.0], "hundredsword": [980, 145.0],
		"standalonewave": [140, 20.0], "tombstonerain": [165, 20.0],
		"flowmind": [20, 0.1], "flowmindone": [30, 5.0],
		"flowmindtwo": [30, 6.5], "flowmindthree": [50, 10.0],
		"weaponcombo": [6, 0.0], "sacrifice": [0, 3.0],
	}
	for slug: String in references:
		var key: String = "skill/swordman/" + slug + ".skl"
		var entry: Dictionary = skills.get(key, {})
		check(int(entry.get("mp_cost", -1)) == int(references[slug][0]), "source first-level MP " + slug)
		check(is_equal_approx(float(entry.get("cooldown", -1)), float(references[slug][1])), "source dungeon/common cooldown " + slug)
		check(entry.get("catalog_source", {}).get("resource_values", {}).get("policy", "") == "first_level_dungeon_else_common", "resource provenance retained " + slug)
	var ex_audio: Dictionary = native.get("skills", {}).get("skill/swordman/swordman_bladephantomex.skl", {}).get("frame_audio", {})
	check(has_cue(ex_audio.get("bladephantomex_cast_body", []), "SM_BLADE_PHANTOM_01", 0), "bladephantomex native substate0 voice")
	check(has_cue(ex_audio.get("bladephantomex_slash_body", []), "SM_BLADE_PHANTOM_02", 0), "bladephantomex native substate2 voice")
	var phantom: Dictionary = native.skills["skill/swordman/swordman_bladephantom.skl"]
	check(has_cue(phantom.frame_audio.grab, "SM_PHANTOMBLADE", 8), "布雷德伸手 flag100 召唤声")
	for id: String in ["SILVER_ATK12", "R_PHANTOMBLADE_GHOST_ATK", "PHANTOMBLADE_GHOST", "PHANTOMBLADE_SUMMON", "PHANTOMBLADE_FINISH",
			"ZIEG_CUTTER_OUT", "R_ZIEG_STAB_HIT", "ZIEG_TOMBSTONE_READY", "ZIEG_CUTTER_STAB_01", "ZIEG_CUTTER_STAB_02",
			"ZIEG_SCREAM", "ZIEG_ENCROACH", "ZIEG_ADVENT", "ZIEG_DARKSWORD", "ZIEG_SOULCUTTER"]:
		check(events.has(id), "原音效事件 " + id)
		for event: Dictionary in events.get(id, []):
			check(DnfRuntimeAssets.packed_sound_stream(event.npk, event.file, ROLE, true) != null, "来源包能解码 " + id)
	for id: String in ["SM_PHANTOMBLADE", "BLADE_PHANTOM_RISE", "BLADE_PHANTOM_EXP", "P_TOMBSTONE_EXP", "R_DARKSHOT_HIT", "R_LIGHTSHOT_HIT", "CHASERP_HIT", "R_DRAWING_SWORD_HIT", "SQUARESWDA_HIT_01", "TWINSWD_HIT_01"]:
		check(events.has(id), "object/voice audio event declared " + id)
		for event: Dictionary in events.get(id, []):
			if bool(event.get("silent", false)): continue
			check(DnfRuntimeAssets.packed_sound_stream(str(event.get("npk", "")), str(event.get("file", "")), ROLE, true) != null, "original object/voice OGG decodes " + id)
	for image: String in ["sprite/character/knight/effect/dragonburst/rock1.img", "sprite/character/swordman/equipment/avatar/skin/sm_body0085.img", "sprite/character/demonicswordsman/effect/timebreak/shock.img", "sprite/character/swordman/effect/zig/zig_start_casting_dodge.img"]:
		check(DnfRuntimeAssets.img_frame_texture(image, 0, ROLE) != null, "recovered same-source IMG decodes " + image)
	print("MALE JOB ASSETS DONE fail=", fails)
	quit(0 if fails == 0 else 1)
