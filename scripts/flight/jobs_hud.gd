extends HBoxContainer
## Gauges of a career job on the objective plate: altitude, orbit, g, time, landing. Each is a
## short word, a value and a thin bar. Hidden without a limit to watch.

const WIDTH := 132.0
const GOOD := SetDressing.TEAL
const TIGHT := SetDressing.ORANGE
const BAD := Color("#ff6a4d")
var cells := []


func _init() -> void:
	name = "JobGauges"
	add_theme_constant_override("separation",22)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()


func _cell(i: int) -> Dictionary:
	while cells.size()<=i:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation",1)
		box.custom_minimum_size.x = WIDTH
		add_child(box)
		var label := Label.new()
		label.add_theme_font_size_override("font_size",15)
		label.add_theme_font_override("font",SetDressing.font("bold"))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(label)
		var bar := ProgressBar.new()
		bar.custom_minimum_size.y = 5
		bar.show_percentage = false
		bar.max_value = 1.
		bar.step = .001
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_theme_stylebox_override("background",SetDressing.surface(Color("#06151d"),2))
		bar.add_theme_stylebox_override("fill",SetDressing.surface(GOOD,2))
		box.add_child(bar)
		cells.append({"box":box,"label":label,"bar":bar})
	return cells[i]


## Rows are [text, fill 0..1, tint].
func put(rows: Array) -> void:
	visible = not rows.is_empty()
	for i in maxi(rows.size(),cells.size()):
		var cell := _cell(i)
		cell.box.visible = i<rows.size()
		if i>=rows.size(): continue
		cell.label.text = rows[i][0]
		cell.label.add_theme_color_override("font_color",rows[i][2] if rows[i][2]!=GOOD else SetDressing.TEXT)
		cell.bar.value = rows[i][1]
		(cell.bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = rows[i][2]


static func clock(seconds: float) -> String:
	var s := maxi(0,ceili(seconds))
	return "%d:%02d" % [s/60,s%60]


static func km(metres: float) -> String:
	return "%.1f" % (metres/1000.) if metres<20000. else str(int(metres/1000.))


func refresh(flight) -> void:
	var jobs = flight.jobs
	var c: Dictionary = jobs.job()
	var rows := []
	if c.is_empty():
		put(_goods(flight) if Contracts.active() else [])
		return
	var b: RocketBody = flight.rocket
	var run: Dictionary = jobs.run
	if c.kind=="flight":
		if jobs.ALTITUDE.has(c.id):
			var top: float = jobs.ALTITUDE[c.id]
			var done: bool = run.top>=top
			rows.append(["%s / %s km%s" % [km(minf(run.top,top)),km(top) if fmod(top,1000.)>0. else str(int(top/1000.)),"   ·   now land" if done else ""],run.top/top,GOOD if not done else SetDressing.PROMPT])
		var field = flight.puffins.field
		if c.id==&"polar_round" and field.built:
			rows.append(["Gate %d of %d" % [mini(run.gate+1,field.GATES.size()),field.GATES.size()],float(run.gate)/field.GATES.size(),GOOD])
			var rest: float = field.LAP-run.lap
			rows.append(["%s left" % clock(rest),rest/field.LAP,GOOD if rest>35. else TIGHT if rest>15. else BAD])
		if c.id==&"polar_air": rows.append(["Best jump  %.1f / %.0f s" % [run.air,field.AIR],run.air/field.AIR,GOOD])
		if c.id==&"polar_breakfast": rows.append_array(_goods(flight))
		if c.id==&"office_soft": rows.append(_speed(flight,jobs.SOFT))
		if c.id==&"office_stage": rows.append(["Stage away   ·   now land" if run.staged else "Both stages attached",float(run.staged),GOOD])
		if c.id==&"office_orbit": rows.append(["%d° of 360°" % int(rad_to_deg(run.turn)),run.turn/TAU,GOOD])
		if c.id==&"office_wave":
			var high: bool = b.altitude()>=80000.
			rows.append(["Above 80 km" if high else "%s / 80 km" % km(b.altitude()),b.altitude()/80000.,GOOD])
			if high: rows.append(["B   Wave" if flight.boarding.eva.active else "Engines off, hold F",1.,SetDressing.PROMPT])
	elif jobs.note!="": rows.append([jobs.note,1.,BAD])
	else:
		rows.append_array(_goods(flight))
		if c.limits.has("g"):
			var peak: float = run.g
			rows.append(["%.1f g   ·   peak %.1f of %.1f" % [jobs.smooth_g if jobs.collected() else 1.,peak,c.limits.g],peak/c.limits.g,TIGHT if peak>c.limits.g*.8 else GOOD])
		if c.limits.has("minutes"):
			var left: float = c.limits.minutes*60.-run.clock
			rows.append([clock(left)+(" left" if run.rolling else " from lift-off"),left/(c.limits.minutes*60.),TIGHT if left<120. else GOOD])
		if c.limits.has("soft"): rows.append(_speed(flight,c.limits.soft))
		if c.limits.has("night") or c.need.has("film"):
			var id: StringName = c.station
			var dark := Navigation.is_night(Vector3.UP if id==jobs.HOME else Stations.direction(Stations.place(id)))
			rows.append(["Night there now" if dark else "Daylight there now",1. if dark else 0.,GOOD if dark else TIGHT])
	put(rows)


## One cell for every kind that can be spoiled: the worst crate of it.
func _goods(flight) -> Array:
	var need: Dictionary = Contracts.current().get("need",{})
	var worst := {}
	for body in flight.jobs._bodies():
		for row in body.stack.entries:
			var cells := Cargo.contents(row)
			for i in cells.size():
				if need.has(cells[i]): worst[cells[i]] = minf(worst.get(cells[i],1.),Cargo.conditions(row)[i])
	for id in flight.cargo.crates:
		var crate = flight.cargo.crates[id]
		if is_instance_valid(crate) and need.has(crate.kind): worst[crate.kind] = minf(worst.get(crate.kind,1.),crate.cond)
	for v in flight.puffins.list.values():
		if need.has(v.kind): worst[v.kind] = minf(worst.get(v.kind,1.),v.cond)
	var rows := []
	for kind in need:
		var cond: float = worst.get(kind,1.)
		var word := Goods.state_word(kind,cond)
		if word!="": rows.append(["%s   %s" % [Goods.title(kind),word],cond,GOOD if cond>=Goods.FINE else TIGHT if cond>.4 else BAD])
	return rows


func _speed(flight, most: float) -> Array:
	var v: float = flight.telemetry.velocity.length()
	var low: bool = flight.launched and not flight.rocket.on_ground and flight.telemetry.altitude_agl<1500.
	return ["Touch down under %.1f m/s" % most if not low else "%.1f m/s   ·   max %.1f" % [v,most],clampf(v/most,0,1) if low else 0.,TIGHT if low and v>most else GOOD]
