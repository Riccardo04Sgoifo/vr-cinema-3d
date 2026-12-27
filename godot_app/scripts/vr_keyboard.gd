class_name VRKeyboard
extends PanelContainer

# Laser-clickable Pop-Up VR On-Screen Keyboard for ConsoleUI
# Supports QWERTY + Shift/Caps + Symbols (?123) + Quick URL/LAN chips + Password masking

signal keyboard_changed
signal keyboard_closed

const COL_BG := Color(0.038, 0.046, 0.068, 0.96)
const COL_KEY := Color(0.115, 0.138, 0.195, 0.96)
const COL_KEY_SPEC := Color(0.155, 0.185, 0.255, 0.96)
const COL_BORDER := Color(0.42, 0.52, 0.70, 0.92)
const COL_ACCENT := Color(0.95, 0.62, 0.22)
const COL_TEXT := Color(0.96, 0.97, 1.0)
const COL_MUTED := Color(0.66, 0.70, 0.80)

const ROW0 := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "_"]
const ROW1_ALPHA := ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
const ROW2_ALPHA := ["a", "s", "d", "f", "g", "h", "j", "k", "l", ":", "/"]
const ROW3_ALPHA := ["z", "x", "c", "v", "b", "n", "m", ".", ",", "?"]

const ROW1_SYM := ["!", "@", "#", "$", "%", "^", "&", "*", "(", ")"]
const ROW2_SYM := ["+", "=", "[", "]", "{", "}", ";", "'", "\"", "\\", "|"]
const ROW3_SYM := ["~", "`", "<", ">", "/", ":", "_", "-", ".", "?"]

var _target: LineEdit = null
var _field_label: Label
var _preview_label: Label
var _reveal_btn: Button
var _shift_btn: Button
var _sym_btn: Button
var _alpha_btns: Array[Dictionary] = []  # [{ btn, alpha, sym }]

var _shift := false
var _symbols := false
var _reveal_secret := false


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", _sb(COL_BG, COL_ACCENT.lerp(COL_BORDER, 0.45), 14, 2, 12))
	_build_keys()


func _sb(bg: Color, border: Color, radius: int = 8, bw: int = 1, pad: int = 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


func _style_key(btn: Button, accent: bool = false, special: bool = false, fsize: int = 18) -> void:
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", fsize)
	if accent:
		btn.add_theme_color_override("font_color", Color(0.05, 0.04, 0.03))
		btn.add_theme_color_override("font_hover_color", Color(0.04, 0.04, 0.04))
		btn.add_theme_stylebox_override("normal", _sb(COL_ACCENT, COL_ACCENT, 8, 1, 6))
		btn.add_theme_stylebox_override("hover", _sb(COL_ACCENT.lightened(0.14), COL_ACCENT, 8, 1, 6))
		btn.add_theme_stylebox_override("pressed", _sb(COL_ACCENT.darkened(0.10), COL_ACCENT, 8, 1, 6))
	else:
		var bg := COL_KEY_SPEC if special else COL_KEY
		btn.add_theme_color_override("font_color", COL_TEXT)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_stylebox_override("normal", _sb(bg, COL_BORDER, 8, 1, 6))
		btn.add_theme_stylebox_override("hover", _sb(bg.lightened(0.20), COL_ACCENT, 8, 1, 6))
		btn.add_theme_stylebox_override("pressed", _sb(COL_ACCENT.darkened(0.35), COL_ACCENT, 8, 1, 6))


func _build_keys() -> void:
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 7)
	add_child(root)

	# ── Preview & Utility Bar ────────────────────────────────
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	root.add_child(top)

	_field_label = Label.new()
	_field_label.text = "INPUT"
	_field_label.add_theme_font_size_override("font_size", 14)
	_field_label.add_theme_color_override("font_color", COL_ACCENT)
	_field_label.custom_minimum_size.x = 130
	_field_label.clip_text = true
	_field_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top.add_child(_field_label)

	var prev_box := PanelContainer.new()
	prev_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prev_box.custom_minimum_size.y = 40
	prev_box.add_theme_stylebox_override("panel", _sb(Color(0.02, 0.025, 0.04, 0.96), COL_BORDER, 8, 1, 8))
	top.add_child(prev_box)

	_preview_label = Label.new()
	_preview_label.text = ""
	_preview_label.add_theme_font_size_override("font_size", 18)
	_preview_label.add_theme_color_override("font_color", COL_TEXT)
	_preview_label.clip_text = true
	_preview_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_preview_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	prev_box.add_child(_preview_label)

	var left_cur := Button.new()
	left_cur.text = "◀"
	left_cur.custom_minimum_size = Vector2(44, 40)
	_style_key(left_cur, false, true, 16)
	left_cur.pressed.connect(func(): _move_caret(-1))
	top.add_child(left_cur)

	var right_cur := Button.new()
	right_cur.text = "▶"
	right_cur.custom_minimum_size = Vector2(44, 40)
	_style_key(right_cur, false, true, 16)
	right_cur.pressed.connect(func(): _move_caret(1))
	top.add_child(right_cur)

	_reveal_btn = Button.new()
	_reveal_btn.text = "👁"
	_reveal_btn.custom_minimum_size = Vector2(46, 40)
	_reveal_btn.visible = false
	_style_key(_reveal_btn, false, true, 16)
	_reveal_btn.pressed.connect(func():
		_reveal_secret = not _reveal_secret
		_style_key(_reveal_btn, _reveal_secret, true, 16)
		_refresh_preview()
		keyboard_changed.emit()
	)
	top.add_child(_reveal_btn)

	var paste_btn := Button.new()
	paste_btn.text = "📋 Paste"
	paste_btn.custom_minimum_size = Vector2(92, 40)
	_style_key(paste_btn, false, true, 14)
	paste_btn.pressed.connect(func():
		var clip := DisplayServer.clipboard_get()
		if not clip.is_empty():
			_insert_text(clip)
	)
	top.add_child(paste_btn)

	var clr_btn := Button.new()
	clr_btn.text = "Clear"
	clr_btn.custom_minimum_size = Vector2(72, 40)
	_style_key(clr_btn, false, true, 14)
	clr_btn.pressed.connect(_clear_text)
	top.add_child(clr_btn)

	var close_btn := Button.new()
	close_btn.text = "✕ Done"
	close_btn.custom_minimum_size = Vector2(88, 40)
	_style_key(close_btn, true, false, 15)
	close_btn.pressed.connect(close_keyboard)
	top.add_child(close_btn)

	# ── Quick Chips Row (LAN / URL / Common) ─────────────────
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 6)
	root.add_child(chips)
	for snippet: String in ["http://", "https://", "192.168.", "10.0.0.", ":8096", ".local", ".com", "4K ", "3D SBS "]:
		var cb := Button.new()
		cb.text = snippet.strip_edges()
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.custom_minimum_size.y = 32
		_style_key(cb, false, true, 13)
		var sn := snippet
		cb.pressed.connect(func(): _insert_text(sn))
		chips.add_child(cb)

	# ── Row 0: Numbers + Backspace ───────────────────────────
	var r0 := HBoxContainer.new()
	r0.add_theme_constant_override("separation", 6)
	root.add_child(r0)
	for ch: String in ROW0:
		var b := Button.new()
		b.text = ch
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 46
		_style_key(b, false, false, 19)
		var c := ch
		b.pressed.connect(func(): _insert_text(c))
		r0.add_child(b)
	var bs := Button.new()
	bs.text = "⌫"
	bs.custom_minimum_size = Vector2(106, 46)
	_style_key(bs, false, true, 20)
	bs.pressed.connect(_backspace)
	r0.add_child(bs)

	# ── Row 1: QWERTYUIOP ────────────────────────────────────
	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 6)
	root.add_child(r1)
	for i in range(ROW1_ALPHA.size()):
		_add_switchable_key(r1, ROW1_ALPHA[i], ROW1_SYM[i])

	# ── Row 2: ASDFGHJKL:/ + Enter ───────────────────────────
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 6)
	root.add_child(r2)
	for i in range(ROW2_ALPHA.size()):
		_add_switchable_key(r2, ROW2_ALPHA[i], ROW2_SYM[i])
	var ent := Button.new()
	ent.text = "↵ Enter"
	ent.custom_minimum_size = Vector2(118, 46)
	_style_key(ent, true, false, 16)
	ent.pressed.connect(_submit_and_close)
	r2.add_child(ent)

	# ── Row 3: Shift + ZXCVBNM.,? + ?123 ─────────────────────
	var r3 := HBoxContainer.new()
	r3.add_theme_constant_override("separation", 6)
	root.add_child(r3)

	_shift_btn = Button.new()
	_shift_btn.text = "⇧ Shift"
	_shift_btn.custom_minimum_size = Vector2(106, 46)
	_style_key(_shift_btn, false, true, 16)
	_shift_btn.pressed.connect(func():
		_shift = not _shift
		_refresh_key_caps()
		keyboard_changed.emit()
	)
	r3.add_child(_shift_btn)

	for i in range(ROW3_ALPHA.size()):
		_add_switchable_key(r3, ROW3_ALPHA[i], ROW3_SYM[i])

	_sym_btn = Button.new()
	_sym_btn.text = "?123"
	_sym_btn.custom_minimum_size = Vector2(96, 46)
	_style_key(_sym_btn, false, true, 16)
	_sym_btn.pressed.connect(func():
		_symbols = not _symbols
		_refresh_key_caps()
		keyboard_changed.emit()
	)
	r3.add_child(_sym_btn)

	# ── Row 4: Spacebar ──────────────────────────────────────
	var r4 := HBoxContainer.new()
	r4.add_theme_constant_override("separation", 8)
	root.add_child(r4)

	var left_sp := Control.new()
	left_sp.custom_minimum_size.x = 120
	r4.add_child(left_sp)

	var space := Button.new()
	space.text = "Space"
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	space.custom_minimum_size.y = 44
	_style_key(space, false, true, 16)
	space.pressed.connect(func(): _insert_text(" "))
	r4.add_child(space)

	var right_sp := Control.new()
	right_sp.custom_minimum_size.x = 120
	r4.add_child(right_sp)


func _add_switchable_key(parent: HBoxContainer, alpha: String, sym: String) -> void:
	var b := Button.new()
	b.text = alpha
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 46
	_style_key(b, false, false, 19)
	var entry := { "btn": b, "alpha": alpha, "sym": sym }
	_alpha_btns.append(entry)
	b.pressed.connect(func():
		var ch := String(entry["sym"]) if _symbols else String(entry["alpha"])
		if not _symbols and _shift:
			ch = ch.to_upper()
		_insert_text(ch)
	)
	parent.add_child(b)


func _refresh_key_caps() -> void:
	_style_key(_shift_btn, _shift and not _symbols, true, 16)
	_style_key(_sym_btn, _symbols, true, 16)
	_sym_btn.text = "ABC" if _symbols else "?123"
	for entry in _alpha_btns:
		var b: Button = entry["btn"]
		if _symbols:
			b.text = String(entry["sym"])
		else:
			var a := String(entry["alpha"])
			b.text = a.to_upper() if _shift else a


func open_for(edit: LineEdit, label_hint: String = "") -> void:
	if edit == null:
		return
	var switching := (_target != edit)
	_target = edit
	if switching:
		_target.caret_column = _target.text.length()
	_reveal_secret = false
	_reveal_btn.visible = edit.secret
	_style_key(_reveal_btn, false, true, 16)
	_field_label.text = label_hint if not label_hint.is_empty() else (edit.placeholder_text if not edit.placeholder_text.is_empty() else "TEXT INPUT")
	_refresh_preview()
	visible = true
	keyboard_changed.emit()


func sync_caret_preview() -> void:
	if visible and _target and is_instance_valid(_target):
		_refresh_preview()
		keyboard_changed.emit()


func close_keyboard() -> void:
	if _target and is_instance_valid(_target):
		_target.release_focus()
	_target = null
	visible = false
	keyboard_closed.emit()
	keyboard_changed.emit()


func is_open_for(edit: LineEdit) -> bool:
	return visible and _target == edit


func _move_caret(delta: int) -> void:
	if not _target or not is_instance_valid(_target):
		return
	var col := clampi(_target.caret_column + delta, 0, _target.text.length())
	_target.caret_column = col
	_refresh_preview()
	keyboard_changed.emit()


func _refresh_preview() -> void:
	if not _target or not is_instance_valid(_target):
		_preview_label.text = ""
		return
	var txt := _target.text
	var col := clampi(_target.caret_column, 0, txt.length())
	if _target.secret and not _reveal_secret:
		var left_dots := ""
		var right_dots := ""
		for i in range(txt.length()):
			if i < col:
				left_dots += "•"
			else:
				right_dots += "•"
		_preview_label.text = left_dots + "|" + right_dots
	else:
		_preview_label.text = txt.substr(0, col) + "|" + txt.substr(col)


func _insert_text(s: String) -> void:
	if not _target or not is_instance_valid(_target):
		return
	var txt := _target.text
	var col := clampi(_target.caret_column, 0, txt.length())
	_target.text = txt.substr(0, col) + s + txt.substr(col)
	_target.caret_column = col + s.length()
	_target.text_changed.emit(_target.text)
	_refresh_preview()
	keyboard_changed.emit()


func _backspace() -> void:
	if not _target or not is_instance_valid(_target):
		return
	var txt := _target.text
	var col := clampi(_target.caret_column, 0, txt.length())
	if col > 0:
		_target.text = txt.substr(0, col - 1) + txt.substr(col)
		_target.caret_column = col - 1
		_target.text_changed.emit(_target.text)
	_refresh_preview()
	keyboard_changed.emit()


func _clear_text() -> void:
	if not _target or not is_instance_valid(_target):
		return
	_target.text = ""
	_target.caret_column = 0
	_target.text_changed.emit("")
	_refresh_preview()
	keyboard_changed.emit()


func _submit_and_close() -> void:
	if _target and is_instance_valid(_target):
		var t := _target
		var txt := t.text
		close_keyboard()
		t.text_submitted.emit(txt)
	else:
		close_keyboard()
