extends RefCounted
## Blender 正交图集。锚点是模型世界原点，角色翻向只镜像 X，不重新裁切。
const ROOT := "res://assets/league/Yasuo/"
const REQUIRED := ["idle","walk","run","jump","fall","air","hurt","down","cut","rise",
	"cleave","chop","thrust","thrust_b","storm","spin","wall","dash","finish",
	"idle_b","ready","sheathe","walk_drawn","walk_sheathe","run_sheathed","run_sheathe",
	"joke","taunt","laugh","flute_in","flute"]
static var _clips: Dictionary = {}
static var _frames: SpriteFrames


static func ready() -> bool:
	if _clips.is_empty():
		_clips = ConfigStore.read_dict_optional(ROOT+"atlas.json").get("clips",{})
	if not _clips.has_all(REQUIRED):
		return false
	for id: String in REQUIRED + ["face","standing"]:
		if not FileAccess.file_exists(ROOT+id+".png"):
			return false
	return true


static func frames() -> SpriteFrames:
	if _frames != null:
		return _frames
	if not ready():
		push_warning("亚索本地图集不完整，请用提供的 GLB 重新烘焙")
		return null
	var result := SpriteFrames.new()
	result.remove_animation(&"default")
	for id: String in REQUIRED:
		var clip: Dictionary = _clips[id]
		var count := int(clip.count)
		var cols := int(clip.columns)
		var cell := Vector2i(int(clip.cell[0]),int(clip.cell[1]))
		var img := Image.new()
		if count <= 0 or cols <= 0 or clip.sword.size() != count or img.load(ROOT+id+".png") != OK \
				or img.get_size() != cell*Vector2i(cols,ceili(float(count)/cols)):
			push_warning("亚索图集与动作清单不符 "+id)
			return null
		var sheet := ImageTexture.create_from_image(img)
		result.add_animation(id)
		result.set_animation_loop(id,clip.loop)
		for i in count:
			var tile := AtlasTexture.new()
			tile.atlas = sheet
			@warning_ignore("integer_division")
			tile.region = Rect2i(Vector2i(i%cols,i/cols)*cell,cell)
			tile.filter_clip = true
			result.add_frame(id,tile)
	_frames = result
	return result


static func offset(id: String) -> Vector2:
	var clip: Dictionary = _clips[id]
	return Vector2(0,float(clip.cell[1])*0.5-float(clip.baseline))


static func seconds(id: String) -> float:
	var span: Array = _clips[id].span
	return absf(float(span[1])-float(span[0]))/30.0


static func blade(id: String, frame: int) -> Array:
	return _clips[id].sword[frame]
