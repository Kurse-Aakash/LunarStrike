## A medical panel for a GoreMedical patient (ACE3-style): a body diagram coloured by bleeding,
## tourniquets and fractures, the vitals, recent events and the treatment keys. Set `patient` to show
## someone; `selected_part` is the part treatments go to.
class_name GoreMedicalHUD
extends Control

var patient: GoreMedical
var patient_name := "You"
var selected_part := "body"
var show_treatment := false

var _font: Font
const PART_RECTS := {
	"head": Rect2(28, 0, 24, 26),
	"body": Rect2(20, 28, 40, 58),
	"left_arm": Rect2(62, 30, 14, 56),
	"right_arm": Rect2(4, 30, 14, 56),
	"left_leg": Rect2(42, 88, 17, 66),
	"right_leg": Rect2(21, 88, 17, 66),
}
const KEYS := ["1 field dressing", "2 tourniquet", "3 splint", "4 morphine", "5 epinephrine",
		"6 blood IV 0.5 L", "7 CPR", "Tab part"]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	if get_parent() is CanvasLayer:
		size = get_viewport_rect().size
	queue_redraw()


func next_part() -> void:
	var i := GoreMedical.PARTS.find(selected_part)
	selected_part = GoreMedical.PARTS[(i + 1) % GoreMedical.PARTS.size()]


## Applies treatment number 1..7 to the selected part. Returns what was done (or "").
func treat(n: int) -> String:
	if patient == null:
		return ""
	var p := selected_part
	match n:
		1: return "bandaged " + p if patient.bandage(p, "field_dressing") else ""
		2:
			if patient.tourniquets.get(p, -1.0) >= 0.0:
				return "tourniquet off " + p if patient.remove_tourniquet(p) else ""
			return "tourniquet on " + p if patient.apply_tourniquet(p) else ""
		3: return "splinted " + p if patient.splint(p) else ""
		4:
			patient.give("morphine")
			return "morphine"
		5:
			patient.give("epinephrine")
			return "epinephrine"
		6:
			patient.iv("blood", 0.5)
			return "blood IV"
		7:
			patient.set_cpr(not patient.cpr_active)
			return "CPR" if patient.cpr_active else "CPR stopped"
	return ""


func _draw() -> void:
	if patient == null:
		return
	var m := patient
	var origin := Vector2(18, size.y - 250)
	var panel := Rect2(origin - Vector2(10, 26), Vector2(330 if show_treatment else 250, 262))
	draw_rect(panel, Color(0, 0, 0, 0.55))
	var st: String = ["", "UNCONSCIOUS", "CARDIAC ARREST", "DEAD"][m.state]
	draw_string(_font, origin + Vector2(0, -8), patient_name + ("  " + st if st != "" else ""),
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
	# Treatment keys and the log.
	if show_treatment:
		y = origin.y + 12
		for k in KEYS:
			draw_string(_font, Vector2(origin.x + 210, y), k, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.8, 0.9, 1.0))
			y += 15
		draw_string(_font, Vector2(origin.x + 210, y + 4), "> " + selected_part, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 0.3))
	y = origin.y + 172
	for i in range(maxi(m.log.size() - 4, 0), m.log.size()):
		draw_string(_font, Vector2(origin.x, y), m.log[i], HORIZONTAL_ALIGNMENT_LEFT, 320, 11, Color(0.85, 0.85, 0.85))
		y += 14
