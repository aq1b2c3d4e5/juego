# TURING ROOM — MVP (modo Infiltrado, IA local)

Eres el único humano en un chat con 3 bots que corren en tu PC (sin API, sin internet).
Sobrevive a las votaciones hasta quedar solo con un bot.

## Arrancar

1. Instala **Ollama**: https://ollama.com/download (Windows). Queda abierto en la bandeja del sistema.
2. Descarga el modelo (una vez, ~4,7 GB). En una terminal:
   ```
   ollama pull qwen2.5:7b
   ```
3. Instala **Godot 4** (versión estable "Standard"): https://godotengine.org/download
4. Abre Godot → **Importar** → elige `project.godot` de esta carpeta → **Importar y editar**.
5. Pulsa **F5** (Play).

Si va lento, en `ui/main.gd` cambia `MODEL` a `"qwen2.5:3b"` (y haz `ollama pull qwen2.5:3b`).
Para probar rápido, baja `CHAT_TIME` a 40.

## Cómo se juega

- **Chat (90 s)**: escribe sobre el tema de la ronda.
- **Acusación (30 s)**: escribe un argumento y pulsa "Acusar a …".
- **Voto (15 s)**: pulsa "Votar a …".
- Si te expulsan: "ERA HUMANO", pierdes. Al final ves tu % de humanidad y lo que pensaban los bots de ti.

## Estructura

| Archivo | Qué hace |
| --- | --- |
| `ui/main.gd` | Pantalla, fases, votación, revelación (configuración arriba del todo) |
| `bots/bot.gd` | Cerebro del bot: cuándo habla, prompts, sospechas |
| `bots/llm/local_llm.gd` | Conexión con Ollama (`http://127.0.0.1:11434`) |
| `bots/humanizer/humanizer.gd` | Typos, minúsculas, mensajes partidos, tiempo de tecleo |
| `bots/guard/guard.gd` | Filtro anti "soy una IA" y anti prompt injection |
| `bots/brain/bot_vote.gd` | Modelo de sospechas y voto |
| `bots/personas/*.json` | Personalidades (añade más copiando una) |
| `data/round_prompts_es.json` | Temas de ronda |
