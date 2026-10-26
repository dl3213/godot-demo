extends CanvasLayer
## 共享悬停说明。静态场景负责样式；持有弱引用，不改变玩法输入或存档。
const Data := preload("res://main/ui/dnf/ExplanationData.gd")
const META := &"dnf_explanation"
var _source: WeakRef
var _payload: Dictionary = {}
var _revision := 0
@onready var panel: Panel = $Panel
@onready var _body: RichTextLabel = $Panel/Content/BodyScroll/Text

static func bind_item(control: Control, player: Node, entry: Dictionary) -> void:
	_bind(control,player,{"kind":"item","entry":entry.duplicate()})

static func bind_skill(control: Control, player: Node, key: String) -> void:
	_bind(control,player,{"kind":"skill","key":key})

static func _bind(control: Control, player: Node, payload: Dictionary) -> void:
	if Engine.is_editor_hint(): return
	control.tooltip_text = ""
	payload.player = weakref(player) if is_instance_valid(player) else null
	control.set_meta(META,payload)
	if not control.mouse_entered.is_connected(_request.bind(control)):
		control.mouse_entered.connect(_request.bind(control))
		control.mouse_exited.connect(_leave.bind(control))
		control.tree_exiting.connect(_leave.bind(control))
	var service := _service(control)
	if service != null and service.source_control() == control:
		service.request(control)

static func _service(control: Control) -> Node:
	return control.get_tree().root.get_node_or_null("GameHUD/ExplanationTooltip") if control.is_inside_tree() else null

static func _request(control: Control) -> void:
	var service := _service(control)
	if service != null: service.request(control)

static func _leave(control: Control) -> void:
	var service := _service(control)
	if service != null and service.source_control() == control: service.dismiss()

func _ready() -> void:
	Data.database() # 一次加载，悬停热路径不重复解析整份PVF显示表。
	$Delay.timeout.connect(_show_source)
	get_viewport().size_changed.connect(_on_viewport_size_changed)

func _on_viewport_size_changed() -> void:
	if is_node_ready() and panel.visible: _layout.call_deferred(_revision)

func source_control() -> Control:
	return _source.get_ref() as Control if _source != null else null

func request(control: Control) -> void:
	dismiss()
	if not control.is_visible_in_tree(): return
	_source = weakref(control)
	$Delay.start()

func dismiss() -> void:
	_revision += 1
	_source = null
	_payload.clear()
	if is_node_ready():
		$Delay.stop()
		panel.hide()

func _show_source() -> void:
	var control := source_control()
	if not is_instance_valid(control) or not control.is_visible_in_tree(): dismiss(); return
	var binding: Dictionary = control.get_meta(META,{})
	var owner_ref: WeakRef = binding.get("player")
	var player: Node = owner_ref.get_ref() if owner_ref != null else null
	if not is_instance_valid(player): dismiss(); return
	_payload = Data.item(player,binding.get("entry",{})) if binding.get("kind") == "item" else Data.skill(player,str(binding.get("key","")))
	if _payload.is_empty(): dismiss(); return
	$Panel/Content/Header/Icon.texture = _payload.icon
	$Panel/Content/Header/Icon.visible = _payload.icon != null
	$Panel/Content/Header/Name.text = _payload.title
	_body.text = _payload.body
	$Panel/Content/BodyScroll.scroll_vertical = 0
	panel.show()
	_layout.call_deferred(_revision)

func _layout(revision: int) -> void:
	if revision != _revision or not panel.visible: return
	var width := minf(248.0,get_viewport().get_visible_rect().size.x-16.0)
	panel.size.x = width
	$Panel/Content.size.x = width-14.0
	_body.custom_minimum_size.x = width-22.0
	await get_tree().process_frame
	if revision != _revision or not panel.visible: return
	var header: float = $Panel/Content/Header.get_combined_minimum_size().y
	var maximum := maxf(80.0,get_viewport().get_visible_rect().size.y-16.0)
	var body_height := float(_body.get_content_height())
	var total: float = header+body_height+25.0
	var overflow: bool = total > maximum
	$Panel/Content/More.visible = overflow
	$Panel/Content/BodyScroll.custom_minimum_size.y = minf(body_height,maxf(30.0,maximum-header-43.0)) if overflow else body_height
	panel.size.y = minf(total+18.0 if overflow else total,maximum)
	$Panel/Content.size = panel.size-Vector2(14,12)
	_place()

func _place() -> void:
	if not is_node_ready() or not panel.visible: return
	var control := source_control()
	if control == null: return
	var rect := control.get_global_rect()
	var viewport := get_viewport().get_visible_rect().size
	var x := rect.end.x+10.0
	if x+panel.size.x > viewport.x-8.0: x = rect.position.x-panel.size.x-10.0
	panel.position = Vector2(x,rect.position.y).clamp(Vector2(8,8),(viewport-panel.size-Vector2(8,8)).max(Vector2(8,8))).round()

func _process(_delta: float) -> void:
	var control := source_control()
	if control == null: return
	var hovered := get_viewport().gui_get_hovered_control()
	if not control.is_visible_in_tree() or get_viewport().gui_is_dragging() or hovered == null or (hovered != control and not control.is_ancestor_of(hovered)):
		dismiss()
	elif panel.visible: _place()

func _input(event: InputEvent) -> void:
	if source_control() == null: return
	if event is InputEventMouseButton and event.pressed:
		if panel.visible and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			$Panel/Content/BodyScroll.scroll_vertical += 42 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -42
			get_viewport().set_input_as_handled()
		else: dismiss()
	elif event is InputEventKey and event.pressed: dismiss()
