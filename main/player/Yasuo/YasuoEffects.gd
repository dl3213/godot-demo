extends Node2D
## 风轨按烘焙骨骼投影绘制，音频由 YasuoAudio 独立管理。
const Art := preload("res://main/player/Yasuo/YasuoArt.gd")
const MINT := Color("80dafa")
const LIGHT := Color("ecfff4")
const GOLD := Color("ffd17b")
const INK := Color("142038")
const GLYPH := {}  # Icon path data omitted from the source distribution.
static var _icons: Dictionary = {}
var _clock := 0.0
var _sparks: Array[Dictionary] = []
var _arrival := Vector2.ZERO
var _arrival_time := 0.0
var _arrival_side := 1.0
var _arrival_charged := false


const WIND := preload("res://main/player/Yasuo/YasuoWind.gdshader")
const CYAN := Color("5dfbf5")
const SKY := Color("389bff")
const DEEP := Color("042049")
@onready var _aura: Sprite2D = $"../Aura"
@onready var _guard: Sprite2D = $Guard
@onready var _cyclone: Sprite2D = $Cyclone
@onready var _wall: Sprite2D = $Wall
var _shield_age := 2.0
var _pulse := 0.0
var _dissolve := 1.0
var _wind_fade := 0.0
var _blocked := 0
var _slashes: Array[Dictionary] = []
var _wake: Array[Dictionary] = []
var _glow: GradientTexture2D


static func icon(id: String) -> Texture2D:
	if not GLYPH.has(id):
		return null
	if not _icons.has(id):
		var art: String = GLYPH[id]
		var image := Image.new()
		if image.load_svg_from_string(art) != OK:
			push_warning("亚索技能图标读取失败 "+id)
			return null
		_icons[id] = ImageTexture.create_from_image(image)
	return _icons[id]


func _ready() -> void:
	# 每个角色各持有一份材质。多个风场并存时互不覆盖参数。
	var layers: Array[Sprite2D] = [_guard,_aura,_cyclone,_wall]
	for i in layers.size():
		var mat := ShaderMaterial.new()
		mat.shader = WIND
		mat.set_shader_parameter("kind",i)
		layers[i].material = mat
	_glow = GradientTexture2D.new()
	_glow.width = 96
	_glow.height = 96
	_glow.fill = GradientTexture2D.FILL_RADIAL
	_glow.fill_from = Vector2(0.5,0.5)
	_glow.fill_to = Vector2(1,0.5)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0,0.15,0.45,1])
	g.colors = PackedColorArray([Color.WHITE,Color(Color.WHITE,0.77),Color(Color.WHITE,0.22),Color(Color.WHITE,0)])
	_glow.gradient = g


func _layer(sprite: Sprite2D, center: Vector2, size: Vector2, age: float, fade: float) -> void:
	sprite.position = center
	sprite.scale = size
	var mat := sprite.material as ShaderMaterial
	mat.set_shader_parameter("age",age)
	mat.set_shader_parameter("release",fade)


func guard_hit() -> void:
	if _dissolve >= 1.0 or _shield_age >= 1.0:
		_shield_age = 0
	_dissolve = 0
	_pulse = 1.0


func sync() -> void:
	var p: Variant = get_parent()
	var pos: Vector2 = p.animated_sprite.position
	var live: bool = p.motion != "down"
	_guard.visible = live and _dissolve < 1
	_aura.visible = live and _wind_fade > 0
	_wall.visible = live and p.field.wall_time > 0
	_cyclone.visible = live and p.storm_left > 0
	if _guard.visible:
		_layer(_guard,pos+Vector2.UP*62,Vector2(87,88),_shield_age,_dissolve)
		(_guard.material as ShaderMaterial).set_shader_parameter("pulse",_pulse)
	if _aura.visible:
		_layer(_aura,pos+Vector2.UP*54,Vector2(82,78),_clock,1.-_wind_fade)
	if _wall.visible:
		var age: float = 4.-p.field.wall_time
		var side: float = p.field.wall_sign
		var height := 121.*(0.16+0.84*smoothstep(0.,0.28,age))
		var base := to_local(Vector2(p.field.wall_x,p.field.wall_origin.y))
		_layer(_wall,base-Vector2(0,height*0.72),Vector2(67.*side,height),age,1.-smoothstep(0.,0.33,p.field.wall_time))
	if _cyclone.visible:
		var base := to_local(p.vortex.lane.global_position)
		var size := 0.55+0.45*smoothstep(0.,104.,540.-p.storm_left)
		_layer(_cyclone,base-Vector2(0,81)*size,Vector2(73*p.storm_sign,98)*size,_clock,1.-smoothstep(0.,76.,p.storm_left))
	if _blocked != p.field.blocked:
		_blocked = p.field.blocked
		spark(p.field.last_block,"wall")
	if p.motion == "dash":
		_wake.append({"point":p.global_position+Vector2(0,-51),"time":0.0})
	queue_redraw()


func spark(point: Vector2, id: String) -> void:
	_sparks.append({"point":point,"time":0.0,"id":id})


func slash(point: Vector2, index: int, side: float) -> void:
	# 追击末段在结算后立即回待机，保留独立的落地风圈。
	_slashes.append({"point":point,"time":0.0,"index":index,"side":side})


func _advance(events: Array[Dictionary], delta: float, lifetime: float) -> void:
	for entry: Dictionary in events:
		entry.time += delta
	while not events.is_empty() and events[0].time > lifetime:
		events.pop_front()


func tick(delta: float) -> void:
	var p: Variant = get_parent()
	_clock += delta
	_arrival_time = maxf(0,_arrival_time-delta)
	_shield_age += delta
	_pulse = maxf(0.,_pulse-delta*5.6)
	if p.shield <= 0 and _shield_age > 0.065:
		_dissolve = minf(1.,_dissolve+delta*7.)
	elif p.shield > 0:
		_dissolve = 1.-smoothstep(0.,0.19,p.shield_time)
	_wind_fade = move_toward(_wind_fade,1. if p.wind == 2 else 0.,delta*7.)
	_advance(_sparks,delta,0.23)
	_advance(_slashes,delta,0.40)
	_advance(_wake,delta,0.18)


func spin_at(point: Vector2, side: float, charged: bool) -> void:
	_arrival_side = side
	_arrival_charged = charged
	_arrival = point
	_arrival_time = 0.28


func _halo(center: Vector2, radius: Vector2, color: Color) -> void:
	draw_texture_rect(_glow,Rect2(center-radius,radius*2),false,color)


# 一次采样同时绘制深色轮廓、柔光和亮刃。尾部不齐切，连招时仍能分辨方向。
func _stroke(line: PackedVector2Array, color: Color, alpha: float, width: float, ink: bool = false) -> void:
	if line.size() < 2 or alpha <= 0.001:
		return
	var tint := PackedColorArray()
	var glow := PackedColorArray()
	var core := PackedColorArray()
	for i in line.size():
		var t := float(i)/(line.size()-1)
		var a := alpha*smoothstep(0.,0.59,t)*(1.-smoothstep(0.84,1.,t))
		tint.append(Color(color,a))
		glow.append(Color(color,a*0.19))
		core.append(Color(LIGHT,a*0.88))
	if ink:
		draw_polyline(line,Color(DEEP,0.38*alpha),width*1.75,true)
	draw_polyline_colors(line,glow,width*2.7,true)
	draw_polyline_colors(line,tint,width,true)
	draw_polyline_colors(line,core,maxf(0.75,width*0.31),true)


func _arc(center: Vector2, radius: Vector2, start: float, sweep: float, color: Color, alpha: float, width: float, tilt: float = 0., ink: bool = false) -> void:
	var line := PackedVector2Array()
	for i in 39:
		var point := Vector2.from_angle(start+sweep*i/38.)*radius
		line.append(center+point.rotated(tilt))
	_stroke(line,color,alpha,width,ink)


func _wind_body(pos: Vector2) -> void:
	if _aura.visible:
		var a := _wind_fade
		_halo(pos+Vector2.UP*9,Vector2(63,24),Color(CYAN,0.41*a))
		for i in 5:
			var t := fmod(_clock*1.35+i*0.2,1.)
			var r := 30.+t*20.
			var path := PackedVector2Array()
			for j in 22:
				var f := j/21.
				var angle := _clock*8.+f*3.6+i*2.4
				path.append(pos+Vector2(cos(angle)*r,sin(angle)*r*0.32-93*t-18*f+3))
			_stroke(path,CYAN if i%2==0 else MINT,sin(t*PI)*0.55*a,3.1 if i%2==0 else 1.2)
		for i in 12:
			var t := fmod(i*0.617+_clock*1.19,1.)
			var point := pos+Vector2(cos(_clock*6.+i*5.)*(33+t*13),-116*t)
			draw_line(point,point+Vector2(2,-8),Color(LIGHT,sin(t*PI)*a*0.8),1.,true)
	if _cyclone.visible:
		var base := _cyclone.position+Vector2.DOWN*81.*_cyclone.scale.y
		var power := smoothstep(0.,76.,get_parent().storm_left)
		_arc(base,Vector2(33,10),_clock*13.,4.8,CYAN,power,2.5)
		for i in 14:
			var t := fmod(_clock*1.38+i*0.472,1.)
			var angle := i*2.71+_clock*13.
			var point := base+Vector2(cos(angle)*(19+45*t)-_cyclone.scale.x*t*14,sin(angle)*11-151*t)*_cyclone.scale.y
			draw_line(point,point+Vector2(-sin(angle)*6,-4),Color(MINT,power*sin(t*PI)),1.3,true)
	if _guard.visible:
		var center := pos+Vector2.UP*62
		var a := 1.-_dissolve
		_arc(center,Vector2(71,36),_clock*7.,3.8,CYAN,a*0.85,2.,-0.30)
		_arc(center,Vector2(69,59),-_clock*5.,2.9,LIGHT,a*0.57,1.8,0.53)
		if _pulse > 0:
			_halo(center,Vector2(81,81),Color(MINT,_pulse*0.68))
			_arc(center,Vector2.ONE*(68+19*(1.-_pulse)),_clock*5.,6.25,LIGHT,_pulse,3.)


func _blade(id: String, frame: int, origin: Vector2, side: float, t: float) -> void:
	var axis := Vector2(side,1)
	var blade := Art.blade(id,frame)
	var hand := origin+Vector2(blade[0],blade[1])*axis
	var tip := origin+Vector2(blade[2],blade[3])*axis
	var a := smoothstep(0.09,0.26,t)*(1.-smoothstep(0.56,0.85,t))
	if id in ["thrust","thrust_b"]:
		var end := tip+Vector2(side*29,0)
		var line := PackedVector2Array()
		for i in 14:
			line.append(hand.lerp(end,i/13.))
		_stroke(line,MINT,a,3.8,true)
		_halo(tip,Vector2(39,10),Color(MINT,a*0.68))
		for i in [-1,1]:
			_arc(hand+Vector2(side*33,0),Vector2(69,11),PI,PI*i,MINT,a*0.39,1.4)
		return
	var path := PackedVector2Array()
	for i in range(maxi(0,frame-5),frame+1):
		var sample := Art.blade(id,i)
		var next := origin+Vector2(sample[2],sample[3])*axis
		if path.is_empty() or path[-1].distance_squared_to(next)>3:
			path.append(next)
	if path.size() >= 3:
		# 图集有跳帧，刀尖用相邻采样点插值，避免拐角出现折线。
		var curve := PackedVector2Array()
		for i in range(path.size()-1):
			for j in 5:
				curve.append(path[i].cubic_interpolate(path[i+1],path[maxi(i-1,0)],path[mini(i+2,path.size()-1)],j/5.))
		curve.append(tip)
		_stroke(curve,CYAN,a*0.81,4.)
	if id in ["finish","spin","storm"]:
		draw_line(hand,tip,Color(SKY,a*0.6),7.,true)
		draw_line(hand,tip,Color(LIGHT,a),2.,true)
		_halo(tip,Vector2.ONE*18,Color(CYAN,a*0.66))


func _spin(center: Vector2, t: float, side: float, charged: bool) -> void:
	var a := 1.-smoothstep(0.62,1.,t)
	var radius := Vector2(123,51)*(0.86+0.16*smoothstep(0.,0.44,t))
	var angle := t*9.*side
	_arc(center,radius,angle,5.94*side,CYAN,a,7.,-0.05*side,true)
	_arc(center,radius*1.03,angle+2.9,4.6*side,LIGHT,a*0.83,2.,-0.05*side)
	_arc(center,radius*0.9,angle+1.4,4.5*side,SKY,a*0.73,3.4,-0.05*side)
	if charged:
		_arc(center-Vector2(0,t*68),radius*0.90,angle+0.7,5.8*side,MINT,a,5.)
		_arc(center+Vector2(0,21-t*42),radius*0.82,angle+3.,5.6*side,CYAN,a*0.82,3.)


func _strike(s: Dictionary) -> void:
	var t := float(s.time)/0.40
	var a := 1.-smoothstep(0.18,1.,t)
	var side: float = s.side
	var center := to_local(s.point)+Vector2.UP*151
	if s.index < 3:
		var tilt := (0.59 if s.index == 1 else -0.74)*side
		var span := Vector2(111,32)
		var start := t*4.5*side
		_arc(center,span,start,4.45*side,CYAN,a,7.,tilt,true)
		_arc(center,span*1.07,start+0.25,4.21*side,LIGHT,a,1.6,tilt)
		_halo(center,Vector2(62,42),Color(SKY,0.42*a))
	else:
		var base := to_local(s.point)+Vector2.UP*31
		var r := 52.+89.*(1.-pow(1.-t,3))
		var line := PackedVector2Array()
		for i in 18:
			line.append((center+Vector2(-side*32,-80)).lerp(base+Vector2(side*16,28),i/17.))
		_stroke(line,MINT,a*a,12.)
		_halo(base,Vector2(r,65),Color(CYAN,0.77*a))
		for i in 3:
			_arc(base,Vector2(r,r*0.34)*(1.-0.11*i),i*2.12+t*4.,4.32,CYAN if i==0 else SKY,a,6.-i,0.,true)


func _hit(s: Dictionary) -> void:
	var t := float(s.time)/0.23
	var origin := to_local(s.point)
	var steel: bool = s.id in ["cut","chop","rise","cleave","air"]
	var color := GOLD if steel else CYAN
	var span := 26. if steel else 42.
	var a := 1.-t
	_halo(origin,Vector2(1.6,1.)*span,Color(color,a*a*0.79))
	_halo(origin,Vector2.ONE*span*0.68,Color(LIGHT,a*a))
	for i in 9:
		var v := Vector2.from_angle(i*2.4+origin.x)
		var length := (0.53+0.39*sin(i*7.1))*span
		var end := origin+v*length*(0.37+1.18*sqrt(t))+Vector2.DOWN*14*t*t
		var start := end-v*length*(0.55*a+0.09)
		draw_line(start,end,Color(color,a*0.86),2.8*a,true)
		draw_line(start,end,Color(LIGHT,a),1.,true)


func _draw() -> void:
	var p: Variant = get_parent()
	if not p.is_node_ready() or p.motion == "down":
		return
	var pos: Vector2 = p.animated_sprite.position
	var t: float = p.age/p.duration
	var side := 1.0 if p.facing_right else -1.0
	var mid := pos+Vector2(0,-58)
	if _wake.size() > 1:
		for i in 3:
			var line := PackedVector2Array()
			for s: Dictionary in _wake:
				var offset := Vector2(0,(i-1)*(5.+float(s.time)*118.))
				line.append(to_local(s.point)+offset)
			_stroke(line,CYAN if i==1 else MINT,1.-float(_wake[-1].time)/0.18,7. if i==1 else 2.)
	if p.motion in ["cut","rise","cleave","chop","spin","finish","air","storm","thrust","thrust_b"] and t < 0.88:
		_blade(p.motion,p.animated_sprite.frame,pos,side,t)
	if _arrival_time > 0:
		_spin(to_local(_arrival)+Vector2.UP*55,1.-_arrival_time/0.28,_arrival_side,_arrival_charged)
	elif p.motion == "spin":
		_spin(mid,t,side,p._charged)
	for s: Dictionary in _slashes:
		_strike(s)
	_wind_body(pos)
	for mob: Variant in p.field.marks:
		if is_instance_valid(mob):
			var center := to_local(mob.global_position)
			var angle: float = TAU*p.field.marks[mob]/6.
			_arc(center,Vector2(37,14),-1.57,angle,CYAN,0.94,1.8)
			_halo(center+Vector2.from_angle(angle-1.57)*Vector2(37,14),Vector2.ONE*11,Color(CYAN,0.9))
	for s: Dictionary in _sparks:
		_hit(s)
	var bar := pos+Vector2(-24,-138)
	draw_rect(Rect2(bar-Vector2.ONE,Vector2(50,6)),INK)
	draw_rect(Rect2(bar,Vector2(48*p.stats.mp/p.stats.mp_max,4)),GOLD if p.edge_time>0 else MINT)
	for i in 2:
		draw_circle(bar+Vector2(54+i*8,2),4,INK)
		draw_circle(bar+Vector2(54+i*8,2),3,MINT if p.wind>i else Color("496075"))
