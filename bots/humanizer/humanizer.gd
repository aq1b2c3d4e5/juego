class_name Humanizer
## Convierte el texto limpio del LLM en texto "humano": minúsculas, sin tildes,
## errores de tecla vecina, mensajes partidos y tiempo de tecleo.
## El LLM nunca inventa los errores: los pone este código, de forma coherente.

const ADJ := {
	"a": "sq", "b": "vn", "c": "xv", "d": "sf", "e": "wr", "f": "dg", "g": "fh",
	"h": "gj", "i": "uo", "j": "hk", "k": "jl", "l": "kñ", "m": "n", "n": "bm",
	"o": "ip", "p": "o", "q": "w", "r": "et", "s": "ad", "t": "ry", "u": "yi",
	"v": "cb", "w": "qe", "x": "zc", "y": "tu", "z": "x", "ñ": "l",
}


## Devuelve {"text": texto_con_errores, "correction": "*palabra" o ""}.
static func apply(text: String, persona: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var style: Dictionary = persona.get("style", {})
	var typos: Dictionary = persona.get("typos", {})
	var kinds: Array = typos.get("kinds", [])
	var out := text.strip_edges()

	if style.get("lowercase", false):
		out = out.to_lower()
	if style.get("punctuation", "normal") == "minimal":
		out = out.replace("¿", "").replace("¡", "").trim_suffix(".")
	if "no_accents" in kinds and rng.randf() < 0.7:
		out = strip_accents(out)

	var fixed := ""
	var rate: float = typos.get("rate", 0.0)
	var words := out.split(" ")
	for i in words.size():
		var w: String = words[i]
		if w.length() >= 4 and rng.randf() < rate:
			var t := _typo(w, kinds, rng)
			if t != w:
				fixed = w
				words[i] = t
				break  # como mucho un error por mensaje
	out = " ".join(words)

	var correction := ""
	if fixed != "" and rng.randf() < float(typos.get("self_correct", 0.0)):
		correction = "*" + fixed
	return {"text": out, "correction": correction}


static func _typo(w: String, kinds: Array, rng: RandomNumberGenerator) -> String:
	var pos := rng.randi_range(1, w.length() - 2)
	var c: String = w[pos]
	var options := kinds.filter(func(k): return k != "no_accents")
	var kind: String = options[rng.randi_range(0, options.size() - 1)] if options.size() > 0 else "adjacent_key"
	match kind:
		"double_letter":
			return w.substr(0, pos) + c + w.substr(pos)
		"swap":
			return w.substr(0, pos) + w[pos + 1] + c + w.substr(pos + 2)
		_:
			var lc := c.to_lower()
			if ADJ.has(lc):
				var near: String = ADJ[lc]
				return w.substr(0, pos) + near[rng.randi_range(0, near.length() - 1)] + w.substr(pos + 1)
			return w


static func strip_accents(s: String) -> String:
	var pairs := {"á": "a", "é": "e", "í": "i", "ó": "o", "ú": "u", "Á": "A", "É": "E", "Í": "I", "Ó": "O", "Ú": "U"}
	for k in pairs:
		s = s.replace(k, pairs[k])
	return s


## A veces parte un mensaje en dos ráfagas, como hace la gente.
static func split(msg: String, persona: Dictionary, rng: RandomNumberGenerator) -> Array:
	var typing: Dictionary = persona.get("typing", {})
	if msg.length() > 30 and rng.randf() < float(typing.get("split_messages", 0.0)):
		for sep in [". ", ", ", "? "]:
			var i := msg.find(sep)
			if i > 5 and i < msg.length() - 5:
				return [msg.substr(0, i + 1).strip_edges(), msg.substr(i + sep.length()).strip_edges()]
	return [msg]


## Segundos que tardaría esta persona en teclear `text`.
static func typing_time(text: String, persona: Dictionary, rng: RandomNumberGenerator) -> float:
	var typing: Dictionary = persona.get("typing", {})
	var wpm: float = typing.get("wpm", 50.0)
	var jitter: float = typing.get("jitter", 0.3)
	var cps := wpm * 5.0 / 60.0
	var t := text.length() / cps
	t *= rng.randf_range(1.0 - jitter, 1.0 + jitter)
	return clampf(t, 0.8, 12.0)
