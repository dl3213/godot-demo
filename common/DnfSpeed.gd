extends RefCounted
## DNF速度以1000为中性值；百分比加成先聚合，再作用于职业基础千分值。
## 86移速/攻速/施放getter：基础整数×倍率，截断后限为至少1；中性值1000。
## 方向表/普通跳跃：86 DNF.exe，取证见Obsidian《86幻境原版Move与Dash及跳跃物理取证》。
const NEUTRAL_RAW: float = 1000.0
const KEYS: Array[String] = ["move speed", "attack speed", "cast speed"]
const WALK_STRAIGHT := Vector2(143.0, 114.0)
const WALK_DIAGONAL := Vector2(119.0, 95.0)
const DASH_STRAIGHT := Vector2(286.0, 136.0)
const DASH_DIAGONAL := Vector2(238.0, 114.0)
const DEFAULT_GRAVITY: float = -1500.0

static func effective_raw(base: float, bonus_percent: float = 0.0) -> float:
	# 核心812E40/520EF0/5B0090三条getter均如此；不代表特殊技能/PVP全部分支。
	return float(maxi(1, int(base * (1.0 + bonus_percent / 100.0))))

static func rate(raw: float) -> float:
	return maxf(1.0, raw) / NEUTRAL_RAW

static func duration(base_seconds: float, raw: float) -> float:
	return base_seconds / rate(raw)

## 86 828AA0→1091E60→5B00F0：float32百分率及逐帧整数毫秒。
## 中性1000也经过两次mulss，百分率为100.0000076，而非数学上的精确100。
static func animation_frame_ms(original_ms: int, playback_rate: float) -> int:
	var percent: float = PackedFloat32Array([PackedFloat32Array([playback_rate * 1000.0])[0] * 100.0])[0]
	percent = PackedFloat32Array([percent * PackedFloat32Array([0.001])[0]])[0]
	var numerator: float = PackedFloat32Array([float(maxi(0, original_ms)) * 100.0])[0]
	return maxi(1, int(PackedFloat32Array([numerator / maxf(percent, 0.00001)])[0]))

## 86移速getter先截断生效属性，再限为至少1；方向分量不做向量归一化。
static func movement_velocity(direction: Vector2, raw: float, dash: bool = false, airborne: bool = false) -> Vector2:
	var diagonal: bool = not is_zero_approx(direction.x) and not is_zero_approx(direction.y)
	var basis: Vector2 = WALK_DIAGONAL if diagonal else WALK_STRAIGHT
	if dash:
		basis = DASH_DIAGONAL if diagonal else DASH_STRAIGHT
	if airborne:
		# 普通Jump分支先将Y基准作整数除2：114→57，95→47。
		basis.y = float(int(basis.y) / 2)
	return Vector2(signf(direction.x) * basis.x, signf(direction.y) * basis.y) * rate(maxi(1, int(raw)))

## 普通起跳（Z向上），返回(v0,g)。有效weight暂取已接入的CHR值；不猜装备重量。
static func jump_motion(power: float, weight: float, jump_speed: float) -> Vector2:
	var force: int = maxi(0, int(power))
	var tempo: int = maxi(1, int(jump_speed))
	var quotient: int = int(maxf(1.0, weight)) * 100 / tempo
	var denominator: float = 2100.0 + float(quotient - 10000) * 0.0121
	if denominator <= 0.0:
		push_warning("DNF跳跃参数超出已核定范围")
		return Vector2.ZERO
	return Vector2(float(force * 4000) / denominator, float(int(DEFAULT_GRAVITY * tempo / 100.0)))

## 86 STATE_JUMP(6) data=[1,1,skill169.static_data[0]]：后跳固定质量换算S=100、世界重力。
## 不使用普通jump power/jump speed，不把SKL level info的-600当距离或速度。
static func backstep_motion(power: float, weight: float) -> Vector2:
	return jump_motion(power, weight, 100.0)

## 后跳分支两种X基准均为286、Y为0，物理速度类型为Move，方向与身体朝向相反。
static func backstep_velocity(move_raw: float) -> float:
	return DASH_STRAIGHT.x * rate(move_raw)
