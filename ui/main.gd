extends Control
## TURING ROOM — MVP modo Infiltrado.
## Eres el único humano entre bots que corren en un LLM local (Ollama).

# ------------------------------------------------------------ configuración
const MODEL := "qwen2.5:7b"     # cambia a "qwen2.5:3b" si va lento
const PLAYER_NAME := "nico"     # tu nombre en la sala
const BOT_COUNT := 3
const MAX_ROUNDS := 5
const CHAT_TIME := 90.0
const ACCUSE_TIME := 30.0
const VOTE_TIME := 15.0

const C_BG := Color("#0B0E1A")
const C_PANEL := Color("#161B2E")
const C_TEXT := Color("#E8E6F0")
const C_MUTED := Color("#8B90A8")
const C_CYAN := Color("#3DF5D2")
const C_ORANGE := Color("#FF7A30")
const C_VIOLET := Color("#8C5CFF")
const C_AMBER := Color("#FFC56B")
const NAME_COLORS := ["#3DF5D2", "#FF4FB8", "#8C5CFF", "#FFC56B", "#7AD3FF", "#B8F55A"]

# ------------------------------------------------------------ estado
var phase := "lobby"
var phase_id := 0
var phase_end := 0.0
var round_num := 0
var current_prompt := ""
var participants: Array = []     # [{name, is_human, alive, color}]
var bots: Array = []             # [Bot]
var chat_log: Array = []         # [{author, text}]
var stats := {}                  # nombre -> {count, words}
var accusations := {}            # nombre -> nº de acusaciones esta ronda
var votes := {}                  # votante -> objetivo
var player_accused := false
var typing := {}
var prompts: Array = []
var llm: LocalLLM
var rng := RandomNumberGenerator.new()

# ------------------------------------------------------------ UI
var header: Label
var topic: Label
var chat: RichTextLabel
var typing_label: Label
var roster: VBoxContainer
var input: LineEdit
var send_btn: Button
var target_box: HBoxContainer
var overlay: Label


func _ready() -> void:
	rng.randomize()
	_build_ui()
	llm = LocalLLM.new()
	llm.model = MODEL
	add_child(llm)
	prompts = _load_json("res://data/round_prompts_es.json", ["¿qué comiste hoy?"])
	_setup_participants()
	_start()


func _start() -> void:
	_sys("Conectando con el modelo local [b]%s[/b]... (la primera vez tarda)" % MODEL)
	var ok := await llm.warmup()
	if ok:
		_sys("Modelo listo. Eres [color=#3DF5D2]%s[/color]. Los demás creen que todos son bots y expulsarán al que parezca [b]menos humano[/b]. Sobrevive." % PLAYER_NAME)
	else:
		_sys("[color=#FF7A30]No pude usar el modelo: %s.\nAbre Ollama y ejecuta en una terminal:  ollama pull %s\nMientras tanto los bots usarán frases de respaldo.[/color]" % [llm.last_error, MODEL])
	await get_tree().create_timer(2.0).timeout
	await _game_loop()


func _process(_delta: float) -> void:
	if header == null:
		return
	var left := maxf(0.0, phase_end - _now())
	var names := {"lobby": "PREPARANDO", "chat": "CHAT", "accuse": "ACUSACIÓN", "vote": "VOTO", "reveal": "REVELACIÓN", "end": "FIN"}
	var t := "" if phase in ["lobby", "reveal", "end"] else "   %02d s" % int(ceil(left))
	header.text = "RONDA %d/%d   ·   %s%s" % [round_num, MAX_ROUNDS, names.get(phase, phase), t]


# ------------------------------------------------------------ loop de juego

func _game_loop() -> void:
	for r in range(1, MAX_ROUNDS + 1):
		round_num = r
		current_prompt = prompts[rng.randi_range(0, prompts.size() - 1)]
		topic.text = "Tema: " + current_prompt
		accusations.clear()
		votes.clear()
		player_accused = false
		_sys("[b]— RONDA %d —[/b]  Tema: [color=#FFC56B]%s[/color]" % [r, current_prompt])
		await _run_phase("chat", CHAT_TIME)
		await _run_phase("accuse", ACCUSE_TIME)
		await _run_phase("vote", VOTE_TIME)
		var result := await _reveal()
		if result == "lose":
			return
		if alive_names().size() <= 2:
			break
	_end_game(true)


func _run_phase(p: String, duration: float) -> void:
	phase = p
	phase_id += 1
	phase_end = _now() + duration
	var pid := phase_id
	match p:
		"chat":
			_sys("Chatea. Tienes %d s." % int(duration))
			_set_targets(false)
			for b in _alive_bots():
				b.run_chat(pid)
		"accuse":
			_sys("[color=#FF7A30]Fase de acusación:[/color] escribe un argumento y pulsa a quién acusas.")
			_set_targets(true, "Acusar a ")
			for b in _alive_bots():
				b.run_accuse(pid)
		"vote":
			_sys("[color=#FF7A30]Vota en secreto[/color] a quién expulsar.")
			_set_targets(true, "Votar a ")
	await get_tree().create_timer(duration).timeout
	typing.clear()
	_refresh_typing()


func _reveal() -> String:
	phase = "reveal"
	phase_id += 1
	_set_targets(false)
	for b in _alive_bots():
		votes[b.bot_name] = b.choose_vote()
	var out := BotVote.resolve(votes)
	for voter in votes:
		var t: String = votes[voter]
		_sys("  %s → %s" % [_tag(voter), _tag(t) if t != "" else "(abstención)"])
	if out == "":
		_sys("Empate o sin votos. Nadie sale esta ronda.")
		await get_tree().create_timer(2.0).timeout
		return "ok"

	await _show_overlay("Expulsando a %s..." % out, C_TEXT, 2.0)
	if out == PLAYER_NAME:
		await _show_overlay("ERA HUMANO", C_AMBER, 3.0)
		_end_game(false)
		return "lose"
	_mark_dead(out)
	await _show_overlay("%s ERA UN BOT" % out.to_upper(), C_VIOLET, 2.5)
	return "ok"


func _end_game(won: bool) -> void:
	phase = "end"
	_set_targets(false)
	input.editable = false
	var total := 0.0
	for b in bots:
		total += float(b.suspicion.get(PLAYER_NAME, 0.3))
	var humanity := int(round((1.0 - total / maxf(1.0, bots.size())) * 100.0))
	if won:
		_sys("[color=#3DF5D2][b]SOBREVIVISTE.[/b][/color] Nadie sospechó lo suficiente.")
	else:
		_sys("[color=#FFC56B][b]TE DESCUBRIERON.[/b][/color]")
	_sys("¿Qué tan humano pareces? [b]%d %%[/b]" % humanity)
	_sys("Lo que pensaban de ti:")
	for b in bots:
		var why: String = b.reasons.get(PLAYER_NAME, "no se fijó mucho en ti")
		_sys("  %s: [i]%s[/i]" % [_tag(b.bot_name), _esc(why)])
	_sys("Cierra y vuelve a pulsar Play (F5) para otra partida.")


# ------------------------------------------------------------ eventos

func _on_send() -> void:
	var text := Guard.sanitize_player(input.text)
	if text == "":
		return
	if phase == "chat":
		_post(PLAYER_NAME, text)
		input.clear()
	elif phase == "accuse":
		_sys("Ahora pulsa el botón de a quién acusas.")


func _on_target(target: String) -> void:
	if phase == "accuse" and not player_accused:
		var arg := Guard.sanitize_player(input.text)
		if arg == "":
			arg = "no me convence"
		player_accused = true
		input.clear()
		_register_accusation(PLAYER_NAME, target, arg)
	elif phase == "vote":
		votes[PLAYER_NAME] = target
		_sys("Votaste a %s (puedes cambiarlo hasta que acabe el tiempo)." % _tag(target))


func _on_bot_said(author: String, text: String) -> void:
	_post(author, text)


func _on_bot_accused(author: String, target: String, text: String) -> void:
	_register_accusation(author, target, text)


func _on_bot_typing(author: String, is_typing: bool) -> void:
	if is_typing:
		typing[author] = true
	else:
		typing.erase(author)
	_refresh_typing()


func _post(author: String, text: String) -> void:
	chat_log.append({"author": author, "text": text})
	var s: Dictionary = stats.get(author, {"count": 0, "words": 0})
	s["count"] += 1
	s["words"] += text.split(" ", false).size()
	stats[author] = s
	chat.append_text("%s  %s\n" % [_tag(author), _esc(text)])
	for b in _alive_bots():
		b.on_message(author, text)


func _register_accusation(author: String, target: String, text: String) -> void:
	accusations[target] = accusations.get(target, 0) + 1
	chat_log.append({"author": author, "text": "[ACUSA a %s] %s" % [target, text]})
	chat.append_text("%s [color=#FF7A30]acusa a[/color] %s: %s\n" % [_tag(author), _tag(target), _esc(text)])
	for b in _alive_bots():
		b.on_message(author, text)


# ------------------------------------------------------------ API para los bots

func is_alive(n: String) -> bool:
	for p in participants:
		if p.name == n:
			return p.alive
	return false


func alive_names() -> Array:
	return participants.filter(func(p): return p.alive).map(func(p): return p.name)


func resolve_name(raw: String) -> String:
	var low := raw.strip_edges().to_lower().trim_prefix("@")
	if low == "":
		return ""
	for p in participants:
		var n: String = p.name
		if n.to_lower() == low or n.to_lower().split(".")[0] == low.split(".")[0]:
			return n
	return ""


func recent_chat(n: int) -> String:
	var lines: Array = []
	for m in chat_log.slice(maxi(0, chat_log.size() - n)):
		lines.append("%s: %s" % [m.author, m.text])
	return "\n".join(PackedStringArray(lines)) if lines.size() > 0 else "(nadie ha escrito todavía)"


## Heurística sin LLM: callarse o escribir muy distinto al grupo es sospechoso.
func heuristic_for(n: String) -> float:
	var s: Dictionary = stats.get(n, {"count": 0, "words": 0})
	if s.count == 0:
		return 0.6
	var all_words := 0
	var all_count := 0
	for k in stats:
		all_words += stats[k].words
		all_count += stats[k].count
	var group_avg := float(all_words) / maxf(1.0, all_count)
	var avg := float(s.words) / s.count
	var dev := absf(avg - group_avg) / maxf(group_avg, 1.0)
	return clampf(0.2 + dev * 0.5, 0.0, 1.0)


func social_for(n: String) -> float:
	return clampf(accusations.get(n, 0) / 3.0, 0.0, 1.0)


# ------------------------------------------------------------ montaje

func _setup_participants() -> void:
	var personas: Array = []
	var dir := DirAccess.open("res://bots/personas")
	if dir:
		for f in dir.get_files():
			if f.ends_with(".json"):
				var p = _load_json("res://bots/personas/" + f, {})
				if p is Dictionary and not p.is_empty():
					personas.append(p)
	personas.shuffle()
	var names: Array = [PLAYER_NAME]
	for i in mini(BOT_COUNT, personas.size()):
		var b := Bot.new()
		add_child(b)
		b.setup(personas[i], self, llm)
		b.said.connect(_on_bot_said)
		b.accused.connect(_on_bot_accused)
		b.typing_changed.connect(_on_bot_typing)
		bots.append(b)
		names.append(b.bot_name)
	names.shuffle()  # el humano no siempre aparece primero
	for i in names.size():
		participants.append({"name": names[i], "is_human": names[i] == PLAYER_NAME, "alive": true, "color": NAME_COLORS[i % NAME_COLORS.size()]})
	_refresh_roster()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = C_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	header = _label("", 26, C_CYAN)
	col.add_child(header)
	topic = _label("", 18, C_AMBER)
	col.add_child(topic)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)

	var chat_panel := PanelContainer.new()
	chat_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_panel.add_theme_stylebox_override("panel", _box(C_PANEL))
	row.add_child(chat_panel)
	chat = RichTextLabel.new()
	chat.bbcode_enabled = true
	chat.scroll_following = true
	chat.selection_enabled = true
	chat.add_theme_font_size_override("normal_font_size", 18)
	chat.add_theme_font_size_override("bold_font_size", 18)
	chat.add_theme_font_size_override("italics_font_size", 18)
	chat.add_theme_color_override("default_color", C_TEXT)
	chat_panel.add_child(chat)

	var side_panel := PanelContainer.new()
	side_panel.custom_minimum_size = Vector2(240, 0)
	side_panel.add_theme_stylebox_override("panel", _box(C_PANEL))
	row.add_child(side_panel)
	roster = VBoxContainer.new()
	roster.add_theme_constant_override("separation", 8)
	side_panel.add_child(roster)

	typing_label = _label(" ", 15, C_MUTED)
	col.add_child(typing_label)

	target_box = HBoxContainer.new()
	target_box.add_theme_constant_override("separation", 8)
	target_box.visible = false
	col.add_child(target_box)

	var input_row := HBoxContainer.new()
	col.add_child(input_row)
	input = LineEdit.new()
	input.placeholder_text = "Escribe aquí y pulsa Enter..."
	input.max_length = 140
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.add_theme_font_size_override("font_size", 18)
	input.text_submitted.connect(func(_t): _on_send())
	input_row.add_child(input)
	send_btn = Button.new()
	send_btn.text = "Enviar"
	send_btn.pressed.connect(_on_send)
	input_row.add_child(send_btn)

	overlay = _label("", 64, C_TEXT)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.visible = false
	add_child(overlay)
	input.grab_focus.call_deferred()


func _set_targets(enabled: bool, prefix := "") -> void:
	for c in target_box.get_children():
		c.queue_free()
	target_box.visible = enabled
	if not enabled:
		return
	for n in alive_names():
		if n == PLAYER_NAME:
			continue
		var btn := Button.new()
		btn.text = prefix + n
		btn.add_theme_font_size_override("font_size", 16)
		btn.pressed.connect(_on_target.bind(n))
		target_box.add_child(btn)


func _refresh_roster() -> void:
	for c in roster.get_children():
		c.queue_free()
	roster.add_child(_label("PARTICIPANTES", 14, C_MUTED))
	for p in participants:
		var txt: String = p.name + ("  (tú)" if p.is_human else "")
		var l := _label(txt if p.alive else txt + "  ✕ fuera", 18, Color(p.color) if p.alive else C_MUTED)
		roster.add_child(l)


func _refresh_typing() -> void:
	var who: Array = typing.keys()
	if who.is_empty():
		typing_label.text = " "
	elif who.size() == 1:
		typing_label.text = "%s está escribiendo..." % who[0]
	else:
		typing_label.text = "%s están escribiendo..." % ", ".join(PackedStringArray(who))


func _mark_dead(n: String) -> void:
	for p in participants:
		if p.name == n:
			p["alive"] = false
	_refresh_roster()


func _show_overlay(text: String, color: Color, secs: float) -> void:
	overlay.text = text
	overlay.add_theme_color_override("font_color", color)
	overlay.modulate.a = 0.0
	overlay.visible = true
	var tw := create_tween()
	tw.tween_property(overlay, "modulate:a", 1.0, 0.4)
	await get_tree().create_timer(secs).timeout
	overlay.visible = false


# ------------------------------------------------------------ utilidades

func _alive_bots() -> Array:
	return bots.filter(func(b): return is_alive(b.bot_name))


func _sys(text: String) -> void:
	chat.append_text("[color=#8B90A8]%s[/color]\n" % text)


func _tag(n: String) -> String:
	for p in participants:
		if p.name == n:
			return "[color=%s][b]%s[/b][/color]" % [p.color, n]
	return n


func _esc(t: String) -> String:
	return t.replace("[", "[lb]")


func _label(text: String, px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	return l


func _box(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	return sb


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _load_json(path: String, fallback):
	if not FileAccess.file_exists(path):
		return fallback
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data != null else fallback
