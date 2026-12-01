class_name BotVote
## Modelo de sospechas y estrategia de voto de los bots.

const W_LLM := 0.45
const W_HEUR := 0.30
const W_SOCIAL := 0.25


static func update_suspicion(bot: Bot, target: String, llm: float, heur: float, social: float) -> void:
	var fresh := W_LLM * llm + W_HEUR * heur + W_SOCIAL * social
	var prev: float = bot.suspicion.get(target, 0.3)
	var stubborn: float = bot.persona.get("stubbornness", 0.4)
	# Los tercos cambian poco de opinión.
	bot.suspicion[target] = lerpf(fresh, prev, stubborn)


static func choose_vote(bot: Bot, alive: Array, rng: RandomNumberGenerator) -> String:
	var difficulty: String = bot.persona.get("difficulty", "normal")
	var temperature: float = {"tonto": 0.35, "normal": 0.15, "ingenioso": 0.05}.get(difficulty, 0.15)
	var best := ""
	var best_s := -INF
	for id in alive:
		if id == bot.bot_name:
			continue
		var s: float = bot.suspicion.get(id, 0.3)
		s += rng.randf_range(-temperature, temperature)  # ruido humano
		if s > best_s:
			best_s = s
			best = id
	return best if best_s >= 0.35 else ""  # "" = abstención


## Devuelve el expulsado, o "" si hay empate o nadie votó.
static func resolve(votes: Dictionary) -> String:
	var tally := {}
	for voter in votes:
		var t: String = votes[voter]
		if t != "":
			tally[t] = tally.get(t, 0) + 1
	var top := 0
	var leaders: Array = []
	for id in tally:
		if tally[id] > top:
			top = tally[id]
			leaders = [id]
		elif tally[id] == top:
			leaders.append(id)
	return leaders[0] if leaders.size() == 1 else ""
