## A medical panel for a GoreMedical patient (ACE3-style): a body diagram coloured by bleeding,
## tourniquets and fractures, the vitals, recent events and the treatment keys. Set `patient` to show
## someone; `selected_part` is the part treatments go to.
class_name GoreMedicalHUD
extends Control

var patient: GoreMedical
var patient_name := "You"
var selected_part := "body"
var show_treatment := false
var show_inventory := false
## Who treats, and where equipment comes from.
var medic: GoreMedic
var inventory: GoreInventory              # the player's (shown in the inventory panel)
var patient_inventory: GoreInventory      # the patient's own kit, if any
var selected := 0                         # index into GoreMedic.ORDER
var message := ""
## The character last hit, and what the round did (show_hit).
var hit_target: GoreComponent
var hit_report := {}
var hit_time := -1000.0
var hit_display_seconds := 12.0
var message_time := 0.0

var _font: Font
const PART_RECTS := {
	"head": Rect2(28, 0, 24, 26),
	"body": Rect2(20, 28, 40, 58),
	"left_arm": Rect2(62, 30, 14, 56),
	"right_arm": Rect2(4, 30, 14, 56),
	"left_leg": Rect2(42, 88, 17, 66),
	"right_leg": Rect2(21, 88, 17, 66),
}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font


func _process(delta: float) -> void:
	message_time = maxf(message_time - delta, 0.0)
	if get_parent() is CanvasLayer:
		size = get_viewport_rect().size
	queue_redraw()


func next_part() -> void:
	var i := GoreMedical.PARTS.find(selected_part)
	selected_part = GoreMedical.PARTS[(i + 1) % GoreMedical.PARTS.size()]


## Starts the selected treatment (or treatment `id`) on the selected part. Returns "" or why not.
func apply_selected(id := "") -> String:
	if patient == null or medic == null:
		return "no patient"
	if id == "":
		id = GoreMedic.ORDER[selected]
	var why := medic.begin(patient, patient_inventory, selected_part, id)
	message = why if why != "" else ""
	message_time = 2.5
	return why


func select_next(step := 1) -> void:
	selected = posmod(selected + step, GoreMedic.ORDER.size())


## Shows what a round did to a character: its vitals and the round's path, for hit_display_seconds.
func show_hit(target: GoreComponent, report: Dictionary) -> void:
	hit_target = target
	hit_report = report
	hit_time = Time.get_ticks_msec() / 1000.0


## The last round's effect, as short lines for the panel.
static func hit_lines(r: Dictionary) -> Array:
	var out := []
	var part := String(r.get("part", "")).replace("_", " ")
	out.append("Hit: " + (part if part != "" else "?") + ("" if r.get("exit", true) else ", round lodged"))
	var org: Array = r.get("organs", [])
	if not org.is_empty():
		out.append("Organs: " + ", ".join(PackedStringArray(org)))
	var cav: Array = r.get("organs_cone", [])
	if not cav.is_empty():
		out.append("Cavity: " + ", ".join(PackedStringArray(cav)))
	var bones: Array = r.get("bones_broken", r.get("bones", []))
	if not bones.is_empty():
		out.append("Broken: " + ", ".join(PackedStringArray(bones)))
	var jts: Array = r.get("joints", [])
	if not jts.is_empty():
		out.append("Joint: " + ", ".join(PackedStringArray(jts)))
	var sev: Array = r.get("severed", [])
	if not sev.is_empty():
		out.append("Severed: " + ", ".join(PackedStringArray(sev.map(func(x): return String(x)))))
	if org.is_empty() and bones.is_empty() and jts.is_empty():
		out.append("Soft tissue only")
	return out


func _draw() -> void:
	# The small panel: while treating, the patient; otherwise, the character you last hit and what the
	# round did to it.
	var m: GoreMedical = null
	var title := ""
	var round_lines := []
	if show_treatment:
		m = patient
		title = patient_name
	elif is_instance_valid(hit_target) and hit_target.medical and Time.get_ticks_msec() / 1000.0 - hit_time < hit_display_seconds:
		m = hit_target.medical
		title = "Target"
		round_lines = hit_lines(hit_report)
	if m == null:
		_draw_extras()
		return
	var origin := Vector2(18, size.y - 250)
	var panel := Rect2(origin - Vector2(10, 26), Vector2(205 if round_lines.is_empty() else 285,
			262 + maxi(round_lines.size() - 4, 0) * 14))
	if not round_lines.is_empty():
		panel.position.y -= maxi(round_lines.size() - 4, 0) * 14
		origin.y -= maxi(round_lines.size() - 4, 0) * 14
	draw_rect(panel, Color(0, 0, 0, 0.55))
	var st: String = ["", "UNCONSCIOUS", "CARDIAC ARREST", "DEAD"][m.state]
	draw_string(_font, origin + Vector2(0, -8), title + ("  " + st if st != "" else ""),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 0.35, 0.3) if st != "" else Color.WHITE)
	# Body diagram.
	var pb := m.part_bleeding()
	for p in GoreMedical.PARTS:
		var r: Rect2 = PART_RECTS[p]
		r.position += origin + Vector2(0, 8)
		var bleed: float = pb[p]
		var dmg: float = m.part_damage[p]
		var col := Color(0.75, 0.75, 0.75).lerp(Color(0.95, 0.6, 0.2), clampf(dmg, 0.0, 1.0))
		if bleed > 0.0:
			col = Color(0.9, 0.15, 0.1).lerp(Color(0.5, 0.0, 0.0), clampf(bleed * 2.0, 0.0, 1.0))
		draw_rect(r, col)
		if m.fractures[p] > 0:
			draw_line(r.position + Vector2(2, r.size.y * 0.4), r.end - Vector2(2, r.size.y * 0.4),
					Color.BLACK if m.fractures[p] == 1 else Color(0.2, 0.4, 1.0), 2.5)
		if m.tourniquets[p] >= 0.0:
			draw_rect(Rect2(r.position + Vector2(0, 4), Vector2(r.size.x, 4)), Color(0.1, 0.1, 0.1))
		if show_treatment and p == selected_part:
			draw_rect(r.grow(2), Color(1, 1, 0.3), false, 2.0)
	# Vitals.
	var x := origin.x + 96
	var y := origin.y + 12
	var lines := [
		"HR %d" % m.heart_rate,
		"BP %d/%d" % [m.blood_pressure.y, m.blood_pressure.x],
		"SpO2 %d%%" % m.spo2,
		"Blood %.2f L" % m.blood_volume,
		"Loss %d mL/min" % roundi(m.blood_loss_rate * 60000.0),
		"Class %s" % ["-", "I", "II", "III", "IV"][m.hemorrhage_class()],
		"Pain %d%%" % roundi(m.perceived_pain() * 100.0),
	]
	if m.state == GoreMedical.State.CARDIAC_ARREST:
		lines.append("Arrest %ds" % roundi(m.cardiac_arrest_time - m.arrest_elapsed))
	if m.limping():
		lines.append("Limping")
	for l in lines:
		draw_string(_font, Vector2(x, y), l, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
		y += 16
	_draw_extras()
	y = origin.y + 172
	if not round_lines.is_empty():
		y = origin.y + 182
		for l in round_lines.slice(0, 7):
			draw_string(_font, Vector2(origin.x, y), l, HORIZONTAL_ALIGNMENT_LEFT, 270, 11, Color(1.0, 0.85, 0.6))
			y += 14
		return
	for i in range(maxi(m.log.size() - 4, 0), m.log.size()):
		draw_string(_font, Vector2(origin.x, y), m.log[i], HORIZONTAL_ALIGNMENT_LEFT, 195, 10, Color(0.85, 0.85, 0.85))
		y += 14


func _draw_extras() -> void:
	var origin := Vector2(18, size.y - 250)
	# Treatments: what the selected part needs, with the equipment to hand.
	if show_treatment and medic:
		var tx := origin.x + 214
		var ty := size.y - 300.0
		draw_rect(Rect2(Vector2(tx - 6, ty - 14), Vector2(268, 18 + GoreMedic.ORDER.size() * 14 + 40)), Color(0, 0, 0, 0.55))
		draw_string(_font, Vector2(tx, ty), "Treat: %s   (Tab part, wheel / arrows, LMB)" % selected_part.replace("_", " "),
				HORIZONTAL_ALIGNMENT_LEFT, 262, 11, Color(1, 1, 0.3))
		ty += 15
		for i in GoreMedic.ORDER.size():
			var id: String = GoreMedic.ORDER[i]
			var t: Dictionary = GoreMedic.TREATMENTS[id]
			var why := medic.check(patient, patient_inventory, selected_part, id)
			var have := 0
			for it in t.items:
				have += (inventory.count(it) if inventory else 0) + (patient_inventory.count(it) if patient_inventory else 0)
			var label := "%s%s %s" % ["> " if i == selected else "  ", ("%d" % (i + 1)) if i < 9 else " ", t.label]
			if not (t.items as Array).is_empty():
				label += "  x%d" % have
			var col := Color(0.85, 0.95, 1.0) if why == "" else Color(0.5, 0.5, 0.55)
			if i == selected:
				col = Color(1, 1, 0.4) if why == "" else Color(0.85, 0.6, 0.4)
			draw_string(_font, Vector2(tx, ty), label, HORIZONTAL_ALIGNMENT_LEFT, 262, 11, col)
			ty += 14
		var sel_why := medic.check(patient, patient_inventory, selected_part, GoreMedic.ORDER[selected])
		if message_time > 0.0 and message != "":
			sel_why = message
		if sel_why != "":
			draw_string(_font, Vector2(tx, ty + 4), sel_why, HORIZONTAL_ALIGNMENT_LEFT, 262, 11, Color(1, 0.55, 0.45))
	# Progress of a treatment under way.
	if medic and medic.busy():
		var c := size * 0.5 + Vector2(-110, 60)
		draw_rect(Rect2(c, Vector2(220, 14)), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(c, Vector2(220 * medic.progress(), 14)), Color(0.4, 0.85, 0.5))
		draw_string(_font, c + Vector2(0, -4), String(GoreMedic.TREATMENTS[medic.active].label).replace(" on/off", "") + "...", HORIZONTAL_ALIGNMENT_LEFT, 220, 13, Color.WHITE)
	# Inventory.
	if show_inventory and inventory:
		var ix := size.x - 280
		var iy := 40.0
		var rows := inventory.listing()
		draw_rect(Rect2(Vector2(ix - 10, iy - 22), Vector2(270, 34 + rows.size() * 15)), Color(0, 0, 0, 0.6))
		draw_string(_font, Vector2(ix, iy - 4), "Inventory  %.1f / %.0f kg" % [inventory.weight(), inventory.max_weight],
				HORIZONTAL_ALIGNMENT_LEFT, 260, 13, Color.WHITE)
		iy += 14
		for r in rows:
			draw_string(_font, Vector2(ix, iy), "%3d  %s" % [r[1], GoreInventory.item_name(r[0])], HORIZONTAL_ALIGNMENT_LEFT, 260, 12, Color(0.85, 0.9, 0.95))
			iy += 15

