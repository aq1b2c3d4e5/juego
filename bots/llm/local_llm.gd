class_name LocalLLM
extends Node
## Habla con un modelo local servido por Ollama (http://127.0.0.1:11434).
## No usa ninguna API en la nube ni claves.

const URL := "http://127.0.0.1:11434/api/chat"

var model := "qwen2.5:7b"
var connected := false
var last_error := ""


## Carga el modelo en memoria (la primera vez tarda unos segundos).
func warmup() -> bool:
	var body := {
		"model": model,
		"messages": [{"role": "user", "content": "hola"}],
		"stream": false,
		"keep_alive": "30m",
		"options": {"num_predict": 1},
	}
	var r: Dictionary = await _post(body, 180.0)
	connected = not r.is_empty()
	return connected


## Pide una respuesta en JSON que cumpla `schema`. Devuelve {} si algo falla.
func ask(system: String, user: String, schema: Dictionary) -> Dictionary:
	if not connected:
		return {}
	var body := {
		"model": model,
		"messages": [
			{"role": "system", "content": system},
			{"role": "user", "content": user},
		],
		"stream": false,
		"format": schema,
		"keep_alive": "30m",
		"options": {"temperature": 0.9, "num_predict": 180},
	}
	var r: Dictionary = await _post(body, 40.0)
	if r.is_empty():
		return {}
	var msg = r.get("message", {})
	if not (msg is Dictionary):
		return {}
	var parsed = JSON.parse_string(str(msg.get("content", "")))
	if parsed is Dictionary:
		return parsed
	return {}


func _post(body: Dictionary, timeout: float) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = timeout
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := http.request(URL, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		http.queue_free()
		last_error = "no se pudo enviar la petición (%d)" % err
		return {}
	var res: Array = await http.request_completed
	http.queue_free()
	var result: int = res[0]
	var code: int = res[1]
	var raw: PackedByteArray = res[3]
	if result != HTTPRequest.RESULT_SUCCESS:
		last_error = "Ollama no responde (¿está abierto?)"
		return {}
	if code != 200:
		last_error = "Ollama respondió %d: %s" % [code, raw.get_string_from_utf8().left(200)]
		return {}
	var data = JSON.parse_string(raw.get_string_from_utf8())
	if data is Dictionary:
		return data
	return {}
