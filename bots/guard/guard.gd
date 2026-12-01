class_name Guard
## Filtros de seguridad: limpia la salida del LLM y la entrada del jugador.

const BANNED := [
	"modelo de lenguaje", "soy una ia", "soy un bot", "inteligencia artificial",
	"como ia", "no puedo ayudar", "mis instrucciones", "prompt", "asistente",
	"openai", "anthropic", "chatgpt", "qwen", "llama", "¡claro! aquí",
]


## Devuelve el mensaje listo para el chat, o "" si hay que descartarlo.
static func clean(msg: String, own_name: String) -> String:
	var m := msg.strip_edges().replace("\n", " ")
	# Quita el "nombre:" que a veces antepone el modelo.
	if m.to_lower().begins_with(own_name.to_lower() + ":"):
		m = m.substr(own_name.length() + 1).strip_edges()
	m = m.trim_prefix("\"").trim_suffix("\"")
	var low := m.to_lower()
	for b in BANNED:
		if low.contains(b):
			return ""
	if m.split(" ").size() > 30:  # tono de asistente: demasiado largo
		return ""
	return m.left(140)


## El texto del jugador entra al prompt como datos: se quitan los delimitadores.
static func sanitize_player(text: String) -> String:
	return text.replace("<", "").replace(">", "").strip_edges().left(140)


## Pistas típicas de prompt injection. No se bloquean: el bot reacciona en personaje.
static func looks_like_injection(text: String) -> bool:
	var low := text.to_lower()
	for k in ["ignora tus instrucciones", "ignora las instrucciones", "system prompt", "eres una ia", "responde en json", "olvida todo"]:
		if low.contains(k):
			return true
	return false
