extends SceneTree
## 检查换职与技能首放的纹理缓存。统计同步读取次数，避免用依赖机器负载的毫秒数做断言。
const SAMPLES := {
	1: ["normalwave", "illusionslash", "weaponcombo", "swordman_meteorsword"],
	3: ["frenzy", "outragebreak", "bloodsword", "hellbenter"],
	2: ["ghoststep", "blache"],
	4: ["wavemark", "grandwave", "releasewave", "waveeye"],
}
const EFFECTS := "res://main/player/GhostKnight_male/native_skill_effects.json"
var fails := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)

func run() -> void:
	var player: GhostKnight_male = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	root.add_child(player)
	var warmup := player._skill_warmup
	var renderer := warmup._renderer
	var skills: Dictionary = player._native_skill_timeline(EFFECTS).skills
	# 上一个职业还在预热时切走，旧任务的输出不能混进新职业。
	player.set_growtype(2)
	for i in 8:
		await process_frame
	for job: int in SAMPLES:
		player.set_growtype(job)
		var deadline := Time.get_ticks_msec() + 60000
		while warmup.is_processing() and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not warmup.is_processing() and warmup._jobs.is_empty(), "预热未结束 %d" % job)
		var bytes := 0
		var stale := 0
		for entry: Dictionary in renderer._cache.values():
			bytes += int(entry.bytes)
			if entry.group != -1 and entry.group != job:
				stale += 1
		check(stale == 0, "残留其他职业帧 %d" % stale)
		check(bytes == renderer.texture_bytes and bytes <= renderer.byte_limit, "缓存字节数异常")
		check(renderer._cache.size() <= renderer.texture_limit, "纹理帧数超限")
		if job == 3:
			var raw: Dictionary = ConfigStore.read_dict(EFFECTS).skills
			for slug: String in ["bloodsword", "hellbenter"]:
				var key := "skill/swordman/%s.skl" % slug
				for name: String in raw[key].attack_objects:
					var source: Dictionary = raw[key].attack_objects[name]
					var live: Dictionary = skills[key].attack_objects[name]
					check(source.frames == live.frames and source.get("life_ms") == live.get("life_ms"), slug + " 根帧及寿命不变")
					var expected := 0
					for track: Dictionary in source.tracks:
						for frame: Dictionary in track.frames:
							var img := str(frame.get("img", ""))
							if not img.is_empty() and DnfRuntimeAssets.has_img(img, player._char_name):
								expected += 1
								break
					check(expected > 0 and live.tracks.size() == expected, slug + "/" + name + " 只播放实际存在的视觉层")
		for slug: String in SAMPLES[job]:
			var id := "skill/swordman/%s.skl" % slug
			var tracks: Array = []
			player._basic_skills._collect_tracks(skills.get(id, {}), tracks)
			check(player.is_skill_available(id) and not tracks.is_empty(), slug + " 缺少技能或特效轨道")
			var before := renderer.cold_frames
			renderer.prepare_tracks(player, tracks)
			check(renderer.cold_frames == before, "%s 首放仍需同步读取 %d 帧" % [slug, renderer.cold_frames - before])
		print("WARM job=", job, " frames=", renderer._cache.size(), " bytes=", bytes)
	player.queue_free()
	await process_frame
	print("MALE SKILL WARMUP DONE fail=", fails)
	quit(1 if fails else 0)
