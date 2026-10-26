extends RefCounted
## 仅格式化显示元数据；不写属性/背包、学习等级、MP或冷却。
const WHITE := "#e7e4d7"
const GOLD := "#e7cf76"
const BLUE := "#72d7e6"
const DIM := "#a6a494"
static var _database: Dictionary = {}
const RARITY := ["普通", "高级", "稀有", "神器", "史诗", "勇者", "传说"]
const RARITY_COLORS := [WHITE, "#76c7ed", "#b091e9", "#f58cdd", "#f5bd38", "#e59169", "#ed8842"]
const JOBS := {"[swordman]":"鬼剑士", "[creator mage]":"女鬼剑士", "[demonic swordman]":"黑暗武士", "[gunner]":"神枪手", "[at gunner]":"女神枪手", "[atgunner]":"女神枪手", "[all]":"所有职业"}
const TYPES := {"[weapon]":"武器", "[hair avatar]":"头发装扮", "[hat avatar]":"帽子装扮", "[face avatar]":"脸部装扮", "[breast avatar]":"胸部装扮", "[coat avatar]":"上衣装扮", "[skin avatar]":"皮肤装扮", "[waist avatar]":"腰部装扮", "[pants avatar]":"下装装扮", "[shoes avatar]":"鞋装扮"}
const STATS := {"equipment physical attack":"物理攻击力", "equipment magical attack":"魔法攻击力", "separate attack":"独立攻击力", "physical attack":"力量", "magical attack":"智力", "physical defense":"体力", "magical defense":"精神", "HP MAX":"HP最大值", "MP MAX":"MP最大值", "physical critical hit":"物理暴击率", "magical critical hit":"魔法暴击率", "attack success":"命中率", "stuck":"回避率", "attack speed":"攻击速度", "cast speed":"施放速度", "move speed":"移动速度", "hit recovery":"硬直", "fire resistance":"火属性抗性", "water resistance":"冰属性抗性", "light resistance":"光属性抗性", "dark resistance":"暗属性抗性"}

static func database() -> Dictionary:
	if _database.is_empty(): _database = ConfigStore.read_dict("res://config/dnf_tooltips.json")
	return _database

static func escape(value: Variant) -> String:
	return str(value).replace("[", "[lb]").replace("\r", "").replace("%%", "%")

static func color(value: String, tint: String) -> String:
	return "[color="+tint+"]"+value+"[/color]"

static func first(fields: Dictionary, key: String, fallback: Variant = null) -> Variant:
	var values: Array = fields.get(key, [])
	return values[0] if not values.is_empty() else fallback

static func item(player: Node, entry: Dictionary) -> Dictionary:
	if entry.is_empty(): return {}
	var path := str(entry.get("equ_path", "")).replace("\\", "/").to_lower()
	var record: Dictionary = database().get("items", {}).get(path, {})
	var fields: Dictionary = record.get("display", {})
	var rarity := int(first(fields, "rarity", -1))
	var tint: String = RARITY_COLORS[clampi(rarity, 0, RARITY_COLORS.size()-1)]
	var name := str(first(fields,"name",entry.get("name", "未命名物品")))
	var lines: Array[String] = []
	var type_values: Array = fields.get("equipment type", [])
	var kind := str(type_values[0]) if not type_values.is_empty() else ""
	var type_name := str(TYPES.get(kind, entry.get("part_label", "")))
	var weapon_name := str(entry.get("weapon_type", ""))
	if not weapon_name.is_empty(): type_name = weapon_name+" · "+type_name
	var grade: String = RARITY[rarity] if rarity >= 0 and rarity < RARITY.size() else ""
	if not type_name.is_empty() or not grade.is_empty(): lines.append(escape(type_name)+"[right]"+color(escape(grade),tint)+"[/right]")
	if fields.has("weight"): lines.append("重量：%s kg"%String.num(float(first(fields,"weight"))/1000.0,2))
	if fields.has("minimum level"): lines.append("需要Lv%d"%int(first(fields,"minimum level")))
	if fields.has("attach type"):
		var attach := str(first(fields,"attach type"))
		var attachments := {"[trade]":"可交易", "[sealing]":"封装"}
		if attachments.has(attach): lines.append(color(attachments[attach],GOLD))
	if fields.has("durability"): lines.append("耐久度上限：%d"%int(first(fields,"durability")))
	var jobs: Array[String] = []
	for job: Variant in fields.get("usable job", []):
		if JOBS.has(str(job)) and not jobs.has(JOBS[str(job)]): jobs.append(JOBS[str(job)])
	if not jobs.is_empty(): lines.append("可使用职业："+"、".join(jobs))
	var stat_lines: Array[String] = []
	var has_paired_params := false
	for key: String in STATS:
		if not fields.has(key): continue
		var values: Array = fields[key]
		if values.is_empty() or not (values[0] is int or values[0] is float): continue
		var value := float(values[0])
		var speed := key in ["attack speed", "cast speed", "move speed", "attack success", "stuck"]
		var percent := speed or key in ["physical critical hit", "magical critical hit"]
		var shown := String.num(value/10.0,1) if speed else String.num(value,1) if percent else str(int(value))
		if values.size() == 2 and (values[1] is float or values[1] is int) and not is_equal_approx(value,float(values[1])):
			# 两列的完整品质/环境换算尚未接入；仅展示原首项，不猜最小/最大区间。
			has_paired_params = true
		if value >= 0: shown = "+"+shown
		if percent: shown += "%"
		stat_lines.append(color(str(STATS[key])+" "+shown,BLUE if percent else WHITE))
	if not stat_lines.is_empty(): lines.append(""); lines.append("\n".join(stat_lines))
	if has_paired_params: lines.append(color("原始属性参考，未计品质修正",DIM))
	for field: String in ["basic explain", "detail explain", "explain", "flavor text"]:
		var text := str(first(fields,field,""))
		if not text.strip_edges().is_empty():
			lines.append("")
			lines.append(color(escape(text).strip_edges(),GOLD if field != "flavor text" else DIM))
	if fields.has("value"): lines.append("\n"+color("出售价格：%d 金币"%int(first(fields,"value")),DIM))
	if record.is_empty(): lines.append(color("当前86数据未提供此物品的详细说明。",DIM))
	var icon: Texture2D
	if is_instance_valid(player): icon = EquipIconLoader.make_icon_auto(str(player.get("_packed_prefix")),entry)
	return {"title":color(escape(name),tint),"body":"\n".join(lines),"icon":icon,"kind":"item"}

static func skill(player: Node, key: String) -> Dictionary:
	if not is_instance_valid(player): return {}
	var entry: Dictionary = player.call("_get_skills_json").get(key, {})
	if entry.is_empty(): return {}
	var record: Dictionary = database().get("skills", {}).get(key, {})
	var fields: Dictionary = record.get("display", {})
	var name := str(first(fields,"name",entry.get("name", "")))
	var active := str(first(fields,"type",entry.get("type", ""))) == "[active]"
	var lines: Array[String] = []
	lines.append("主动技能" if active else "被动技能")
	if active:
		for pair: Array in [["consume MP", "MP：", 1.0], ["cool time", "冷却时间：", 0.001], ["casting time", "施放时间：", 0.001]]:
			var values: Array = fields.get(pair[0], [])
			if not values.is_empty() and (values[0] is float or values[0] is int):
				var value := float(values[0])*float(pair[2])
				var shown := String.num(value,2)+"秒" if pair[2] == 0.001 else str(int(value))
				lines.append(color(str(pair[1])+shown,"#f15f50" if pair[0] == "cool time" else WHITE))
	var command_value: Variant = first(fields,"command key explain",entry.get("command", ""))
	var command := "" if command_value == null else str(command_value)
	if not command.is_empty():
		var locked := not bool(player.call("is_skill_command_enabled",key))
		lines.append(color(escape(command)+("（已锁定）" if locked else ""),DIM if locked else BLUE))
	var required: Array = fields.get("consume item", [])
	var materials: Dictionary = database().get("required_items", {})
	for i in range(0,required.size()-2,3):
		var material: Dictionary = materials.get(str(int(required[i])), {})
		if not material.is_empty(): lines.append(escape(material.display_name)+" × "+str(int(required[i+1])))
	var properties := _properties(record)
	if not properties.is_empty(): lines.append(""); lines.append(properties)
	var text_value: Variant = first(fields,"explain",first(fields,"basic explain",entry.get("explain",entry.get("basic_explain", ""))))
	var text := "" if text_value == null else str(text_value)
	if not text.strip_edges().is_empty(): lines.append(""); lines.append(escape(text).strip_edges())
	lines.append("")
	lines.append(color("Lv1原始参数，未计人物修正",DIM))
	if not bool(player.call("is_skill_available",key)):
		lines.append(color("尚未接入，暂不可使用",DIM))
	else:
		var mp: Variant = entry.get("mp_cost")
		var cd: Variant = entry.get("cooldown")
		if mp is float or mp is int or cd is float or cd is int:
			var current: Array[String] = []
			if mp is float or mp is int: current.append("MP %d"%int(mp))
			if cd is float or cd is int: current.append("冷却%s秒"%String.num(float(cd),2))
			lines.append(color("当前使用："+" / ".join(current),DIM))
	return {"title":color(escape(name)+" Lv1 [lb]地下城]",GOLD),"body":"\n".join(lines),"icon":null,"kind":"skill"}

static func _properties(record: Dictionary) -> String:
	var row: Array = record.get("level_row", [])
	var statics: Array = record.get("source", {}).get("static data", [])
	var output: Array[String] = []
	var regex := RegEx.new()
	regex.compile("<(int|float1|float2)>")
	for block: Array in record.get("display_properties", []):
		for at in range(2,block.size()):
			if not block[at] is String: continue
			if not (block[at-2] is float or block[at-2] is int) or not (block[at-1] is float or block[at-1] is int): continue
			if int(block[at-2]) > 1 or int(block[at-1]) < 1: continue
			var finish := block.size()
			for next in range(at+1,block.size()):
				if block[next] is String: finish = next-2; break
			var bindings: Array = block.slice(at+1,finish)
			var template := str(block[at])
			var matches := regex.search_all(template)
			var values: Array[String] = []
			for i in matches.size():
				var shown := "待换算"
				if i*3+2 < bindings.size():
					var op := int(bindings[i*3])
					var index := int(bindings[i*3+1])
					var table: Array = statics if op >= 0 else row
					var slot := op if op >= 0 else index
					if (op >= 0 or op in [-1,-2,-4]) and slot >= 0 and slot < table.size() and (table[slot] is float or table[slot] is int):
						var value := float(table[slot])*float(bindings[i*3+2])
						var kind := matches[i].get_string(1)
						shown = str(int(value+0.000001*signf(value))) if kind == "int" else ("%.1f"%value if kind == "float1" else "%.2f"%value)
				values.append(shown)
			for i in range(matches.size()-1,-1,-1):
				var m: RegExMatch = matches[i]
				template = template.substr(0,m.get_start())+values[i]+template.substr(m.get_end())
			output.append(escape(template))
	return "\n".join(output)
