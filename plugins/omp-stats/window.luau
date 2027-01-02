-- window.luau — theme-agnostic widget bar stats read from the focused pane's
-- omp session by the host half (host.luau).
--
-- Only panes running omp show stats: "—" until the first finished reply, then
-- that pane's own numbers, kept so switching back shows them at once. While omp
-- shows a subagent, they are that subagent's.

local VIEW_MS = 1000 -- how often to look which agent omp shows: no event tells
local READ_EVERY = 3 -- looks between two reads of the same session file
local CARD_MAX = 200
local BLANK = { text = "—", tone = "muted", title = "No finished omp reply yet" }

-- Panes running omp: pane id -> { file = its session file, view = the agent omp shows, views = every one shown }.
-- A view is { file = its session file, agent = a subagent's name, stats = last answer, busy = request sent }.
local omp: { [number]: any } = {}

local function trim(s: string): string
	if #s > CARD_MAX then
		return s:sub(1, CARD_MAX - 1) .. "…"
	end
	return s
end

local function compact(n: any): string
	if type(n) ~= "number" then
		return "—"
	end
	if n >= 1e9 then
		return string.format("%.1fB", n / 1e9)
	elseif n >= 1e6 then
		return string.format("%.1fM", n / 1e6)
	elseif n >= 1e4 then
		return string.format("%.0fK", n / 1e3)
	elseif n >= 1e3 then
		return string.format("%.1fK", n / 1e3)
	end
	return string.format("%d", math.floor(n + 0.5))
end

local function money(v: any): string
	if type(v) ~= "number" then
		return "—"
	end
	if v >= 0.01 then
		return string.format("$%.2f", v)
	end
	return string.format("$%.4f", v)
end

local function pct(v: any): string
	if type(v) ~= "number" then
		return "—"
	end
	return string.format("%.0f%%", v * 100)
end

local function rateShort(v: any): string
	if type(v) ~= "number" then
		return "—"
	end
	if v >= 100 then
		return string.format("%.0f/s", v)
	end
	return string.format("%.1f/s", v)
end

local function rateFull(v: any): string
	if type(v) ~= "number" then
		return "—"
	end
	return string.format("%.1f tok/s", v)
end

local function shortModel(model: any): string?
	if type(model) ~= "string" or model == "" then
		return nil
	end
	return model:match("([^/]+)$") or model
end

local function seconds(ms: any): string?
	if type(ms) ~= "number" or ms <= 0 then
		return nil
	end
	if ms >= 60000 then
		local m = math.floor(ms / 60000)
		local s = (ms - m * 60000) / 1000
		return string.format("%dm %.0fs", m, s)
	end
	return string.format("%.2fs", ms / 1000)
end

local function row(label: string, text: any, tone: string?, meter: number?): any
	return {
		label = label,
		text = trim(tostring(text)),
		tone = tone,
		meter = if type(meter) == "number" then math.clamp(meter, 0, 1) else nil,
	}
end

local function heading(text: string, right: string?): any
	return {
		heading = true,
		text = trim(text),
		label = if right and right ~= "" then trim(right) else nil,
	}
end

local function entryFor(pane: any): any
	local entry = if type(pane) == "table" then omp[pane.pane] else nil
	return entry and entry.view
end

-- A card's first line; it names the subagent whose numbers follow.
local function topHeading(view: any, text: string, right: string?): any
	return heading(if view.agent then text .. " · " .. view.agent else text, right)
end

-- Whether the pane's shell is running omp, which Tern may not have matched to a session file yet.
local function runsOmp(pane: any): boolean
	local line = if type(pane.running) == "table" then pane.running.line else nil
	if type(line) ~= "string" then
		return false
	end
	local program = line:match('^[&%s]*"([^"]+)"') or line:match("^[&%s]*'([^']+)'") or line:match("^%s*(%S+)") or ""
	local name = string.lower(program:match("[^/\\]+$") or "")
	return name == "omp" or name == "omp.exe"
end

local function history(stats: any): { any }
	return if type(stats.history) == "table" then stats.history else {}
end

-- ── Widgets ───────────────────────────────────────────────────────────────

tern.chrome.widget("stream", {
	name = "omp tok/s",
	description = "Generation speed of the latest completed omp reply",
	icon = "bolt",
	styles = { "graph", "text" },
	render = function(pane)
		local entry = entryFor(pane)
		if not entry then
			return nil
		end
		local stats = entry.stats
		if not (stats and type(stats.rate) == "number" and stats.rate > 0) then
			return BLANK
		end
		local hist = history(stats)
		local sum, count, peak = 0, 0, 0
		for _, item in hist do
			if type(item.rate) == "number" and item.rate > 0 then
				sum += item.rate
				count += 1
				if item.rate > peak then
					peak = item.rate
				end
			end
		end
		if stats.rate > peak then
			peak = stats.rate
		end
		local avg = if count > 0 then sum / count else stats.rate
		local denom = if peak > 0 then peak else 1
		local series = {}
		local bars = {}
		for _, item in hist do
			if type(item.rate) == "number" and item.rate > 0 then
				series[#series + 1] = math.clamp(item.rate / denom, 0, 1)
				bars[#bars + 1] = {
					value = item.rate,
					title = trim(string.format("#%d · %.1f tok/s · %s out", item.turn or 0, item.rate, compact(item.output))),
					tone = if item.rate >= avg * 1.15 then "accent" elseif item.rate < 15 then "warn" else nil,
				}
			end
		end

		local tone = if stats.rate >= 80 then "accent" elseif stats.rate < 15 then "warn" else nil
		local card = {
			topHeading(entry, "Throughput", shortModel(stats.model)),
			row("Last reply", rateFull(stats.rate), tone),
		}
		if type(stats.decode_rate) == "number" then
			card[#card + 1] = row("Decode", rateFull(stats.decode_rate))
		end
		local dur = seconds(stats.last_duration_ms)
		if dur then
			local text = dur
			if type(stats.last_ttft_ms) == "number" then
				text = string.format("%s · %.0f ms TTFT", dur, stats.last_ttft_ms)
			end
			card[#card + 1] = row("Duration", text)
		end
		if count > 1 then
			card[#card + 1] = row("Average", string.format("%.1f tok/s  (peak %.1f)", avg, peak), "muted")
		end
		if #bars >= 2 then
			card[#card + 1] = {
				label = string.format("Last %d turns", #bars),
				chart = {
					kind = "bars",
					series = bars,
					marks = { { value = avg, title = string.format("Avg %.1f tok/s", avg), tone = "muted" } },
					min = 0,
				},
			}
		end
		return {
			text = rateShort(stats.rate),
			tone = tone,
			series = series,
			card = card,
		}
	end,
})

tern.chrome.widget("tokens", {
	name = "omp tokens",
	description = "Tokens used in the focused omp session",
	icon = "hash",
	styles = { "text" },
	render = function(pane)
		local entry = entryFor(pane)
		if not entry then
			return nil
		end
		local stats = entry.stats
		if not (stats and type(stats.tokens) == "table") then
			return BLANK
		end
		local t = stats.tokens
		local last = stats.last_tokens or {}
		local hist = history(stats)
		local bars = {}
		for _, item in hist do
			if type(item.output) == "number" then
				bars[#bars + 1] = {
					value = item.output,
					title = trim(string.format("#%d · %s out", item.turn or 0, compact(item.output))),
				}
			end
		end

		local card = {
			topHeading(entry, "Session tokens", string.format("%d turns", stats.turns or 0)),
			row("Total", compact(t.total) .. " tok"),
			row("Input", compact(t.input) .. " tok"),
			row("Output", compact(t.output) .. " tok"),
		}
		if type(t.reasoning) == "number" and t.reasoning > 0 then
			card[#card + 1] = row("Reasoning", compact(t.reasoning) .. " tok", "muted")
		end
		card[#card + 1] = row("Cache read", compact(t.cache_read) .. " tok", "muted")
		if type(t.cache_write) == "number" and t.cache_write > 0 then
			card[#card + 1] = row("Cache write", compact(t.cache_write) .. " tok", "muted")
		end
		if #bars >= 2 then
			card[#card + 1] = {
				label = "Output / turn",
				chart = { kind = "bars", series = bars, min = 0 },
			}
		end
		card[#card + 1] = heading("Last reply", shortModel(stats.model))
		card[#card + 1] = row("Output", compact(last.output) .. " tok")
		card[#card + 1] = row("Total", compact(last.total) .. " tok", "muted")
		return {
			text = compact(t.total),
			card = card,
		}
	end,
})

tern.chrome.widget("cost", {
	name = "omp cost",
	description = "API cost of the omp agent on screen; the main agent's is followed by + all its subagents'",
	icon = "tag",
	styles = { "text" },
	render = function(pane)
		local entry = entryFor(pane)
		if not entry then
			return nil
		end
		local stats = entry.stats
		if not (stats and type(stats.cost) == "table") then
			return BLANK
		end
		local c = stats.cost
		local turns = math.max(stats.turns or 1, 1)
		local avg = (c.total or 0) / turns
		local hist = history(stats)
		local bars = {}
		for _, item in hist do
			if type(item.cost) == "number" then
				bars[#bars + 1] = {
					value = item.cost,
					title = trim(string.format("#%d · %s", item.turn or 0, money(item.cost))),
				}
			end
		end
		-- A subagent shows its own cost only.
		local count = if entry.agent then 0 else c.subagent_count or 0
		local subs = if count > 0 then c.subagents or 0 else 0
		local all = (c.total or 0) + subs
		local tone = if all >= 20 then "error" elseif all >= 5 then "warn" else nil
		local card = { topHeading(entry, "API spend", shortModel(stats.model)) }
		if count > 0 then
			card[#card + 1] = row("Main agent", money(c.total))
			card[#card + 1] = row(string.format("Subagents (%d)", count), money(subs))
			card[#card + 1] = row("Total", money(all), tone)
		else
			card[#card + 1] = row(if entry.agent then "This subagent" else "Session", money(c.total), tone)
		end
		card[#card + 1] = row("Last reply", money(c.last))
		card[#card + 1] = row("Avg / turn", money(avg), "muted")
		if #bars >= 2 then
			card[#card + 1] = {
				label = string.format("Last %d turns", #bars),
				chart = {
					kind = "bars",
					series = bars,
					marks = { { value = avg, title = "Avg " .. money(avg), tone = "muted" } },
					min = 0,
				},
			}
		end
		return {
			text = if subs > 0 then money(c.total) .. " +" .. money(subs) else money(c.total),
			tone = tone,
			card = card,
		}
	end,
})

tern.chrome.widget("cache", {
	name = "omp cache hit",
	description = "Share of prompt tokens served from omp's prompt cache",
	icon = "database",
	styles = { "ring", "bar", "text" },
	render = function(pane)
		local entry = entryFor(pane)
		if not entry then
			return nil
		end
		local stats = entry.stats
		if not (stats and type(stats.cache_hit) == "number") then
			return BLANK
		end
		local t = stats.tokens or {}
		local hit = stats.cache_hit
		local lastHit = stats.last_cache_hit
		local tone = if hit >= 0.8 then "ok" elseif hit < 0.4 then "warn" else nil
		local lastTone = if type(lastHit) == "number" then (if lastHit >= 0.8 then "ok" elseif lastHit < 0.4 then "warn" else nil) else nil
		local hist = history(stats)
		local bars = {}
		for _, item in hist do
			if type(item.cache_hit) == "number" then
				local p = item.cache_hit * 100
				bars[#bars + 1] = {
					value = p,
					title = trim(string.format("#%d · %.0f%% cache hit", item.turn or 0, p)),
					tone = if p >= 80 then "ok" elseif p < 40 then "warn" else nil,
				}
			end
		end
		local card = {
			topHeading(entry, "Prompt cache", string.format("%d turns", stats.turns or 0)),
			row("Session hit", pct(hit), tone, hit),
			row("Last reply", pct(lastHit), lastTone, lastHit),
			row("Cache read", compact(t.cache_read) .. " tok"),
		}
		if type(t.cache_write) == "number" and t.cache_write > 0 then
			card[#card + 1] = row("Cache write", compact(t.cache_write) .. " tok", "muted")
		end
		card[#card + 1] = row("Uncached", compact(t.input) .. " tok", "muted")
		if #bars >= 2 then
			card[#card + 1] = {
				label = "Hit rate",
				chart = { kind = "bars", series = bars, min = 0, max = 100 },
			}
		end
		return {
			text = pct(hit),
			tone = tone,
			value = math.clamp(hit, 0, 1),
			card = card,
		}
	end,
})

tern.chrome.widget("context", {
	name = "omp context",
	description = "Prompt tokens in the context of the latest omp reply",
	icon = "layers",
	styles = { "text" },
	render = function(pane)
		local entry = entryFor(pane)
		if not entry then
			return nil
		end
		local stats = entry.stats
		if not (stats and type(stats.context) == "number") then
			return BLANK
		end
		local ctx = math.max(stats.context, 1)
		local last = stats.last_tokens or {}
		local hist = history(stats)
		local bars = {}
		for _, item in hist do
			if type(item.context) == "number" then
				bars[#bars + 1] = {
					value = item.context,
					title = trim(string.format("#%d · %s ctx", item.turn or 0, compact(item.context))),
				}
			end
		end
		local card = {
			topHeading(entry, "Context window", shortModel(stats.model)),
			row("Prompt size", compact(stats.context) .. " tok"),
			row("Cache read", compact(last.cache_read) .. " tok", "ok", (last.cache_read or 0) / ctx),
		}
		if type(last.cache_write) == "number" and last.cache_write > 0 then
			card[#card + 1] = row("Cache write", compact(last.cache_write) .. " tok", nil, last.cache_write / ctx)
		end
		card[#card + 1] = row("Fresh input", compact(last.input) .. " tok", "muted", (last.input or 0) / ctx)
		card[#card + 1] = row("Reply output", compact(last.output) .. " tok", "muted")
		if #bars >= 2 then
			card[#card + 1] = {
				label = "Growth",
				chart = { kind = "bars", series = bars, min = 0 },
			}
		end
		return {
			text = compact(stats.context),
			card = card,
		}
	end,
})

tern.chrome.widget("adhd", {
	name = "omp ADHD mode",
	description = "Shows while the i-have-adhd extension is on in the omp chat on screen",
	styles = { "text" },
	render = function(pane)
		local entry = entryFor(pane)
		if not (entry and entry.stats and entry.stats.adhd) then
			return nil
		end
		return { text = "● ADHD ON", tone = "ok", title = "Turn off with /i-have-adhd off" }
	end,
})

-- ── Polling the host half ─────────────────────────────────────────────────

-- The node under `node` whose id ends in `suffix`.
local function findNode(node: any, suffix: string): any
	if type(node) ~= "table" then
		return nil
	end
	if type(node.id) == "string" and string.sub(node.id, -#suffix) == suffix then
		return node
	end
	if type(node.c) == "table" then
		for _, child in node.c do
			local found = findNode(child, suffix)
			if found then
				return found
			end
		end
	end
	return nil
end

-- The name of the subagent omp shows in `pane` (`Anna`, nested `Anna.Bob`); nil for the main agent. omp's dock then
-- holds the name (`…focus/agent`) and a way back to the main agent (`…focus/exit`).
local function shownAgent(cx: any, pane: number): string?
	local ok, tree = pcall(function()
		return cx.session:surface(pane, { root = "dock", nodes = 800 })
	end)
	if not ok or type(tree) ~= "table" then
		return nil
	end
	for _, root in { tree.main or false, tree.dock or false } do
		local agent = findNode(root, "focus/agent")
		local name = agent and type(agent.p) == "table" and agent.p.text
		if type(name) == "string" and name ~= "" and findNode(root, "focus/exit") then
			return name
		end
	end
	return nil
end

-- omp keeps a subagent's session in a folder named like its parent's file: `Anna.Bob` of `chat.jsonl` is
-- `chat/Anna/Anna.Bob.jsonl`.
local function agentFile(main: string, name: string): string?
	local path, id = string.match(main, "^(.*)%.jsonl$"), ""
	if not path then
		return nil
	end
	for i, level in string.split(name, ".") do
		if not string.match(level, "^[%w_%-]+$") then
			return nil
		end
		id = if i == 1 then level else id .. "." .. level
		path ..= "/" .. id
	end
	return path .. ".jsonl"
end

-- Points `entry` at the agent omp shows; returns whether that is another one than before.
local function look(cx: any, pane: number, entry: any): boolean
	local agent = shownAgent(cx, pane)
	if agent == entry.view.agent then
		return false
	end
	local key = agent or ""
	entry.views[key] = entry.views[key] or { file = agentFile(entry.file, agent :: string), agent = agent }
	entry.view = entry.views[key]
	return true
end

-- Brings `omp` up to date with the open panes. Tern names the session file each omp writes, so a
-- pane never shows another chat's numbers; a pane that starts another chat begins blank again.
local function track(cx: any)
	local files = {}
	for _, agent in cx.agents:list() do
		if agent.state ~= "exited" then
			files[agent.pane] = agent.omp_session_file
		end
	end
	local now, changed = {}, false
	for _, pane in cx.session:panes() do
		local file = files[pane.pane]
		if file or runsOmp(pane) then
			local entry = omp[pane.pane]
			if not entry or entry.file ~= file then
				local main = { file = file }
				entry = { file = file, view = main, views = { [""] = main } }
				changed = true
			end
			now[pane.pane] = entry
		end
	end
	for id in omp do
		changed = changed or now[id] == nil
	end
	omp = now
	if changed then
		tern.chrome.refresh()
	end
end

local looks = 0

local function poll(cx: any, read: boolean)
	track(cx)
	local id = cx.session:focused()
	local entry = id and omp[id]
	if not entry or not entry.file then
		return
	end
	if look(cx, id, entry) then
		tern.chrome.refresh()
		read = true
	end
	local view = entry.view
	if not read or not view.file or view.busy then
		return
	end
	view.busy = true
	local sent, err = pcall(function()
		cx.hosts:send(nil, { op = "stats", path = view.file }):next(function(answer: any, sendErr: string?)
			view.busy = false
			-- A failed read keeps the last numbers; the next poll tries again.
			if not sendErr and type(answer) == "table" and answer.ok and not answer.none then
				view.stats = answer
				tern.chrome.refresh()
			end
		end)
	end)
	if not sent then
		view.busy = false
		error(err)
	end
end

local function tick(cx: any)
	tern.timer(VIEW_MS, tick) -- first, so an error below does not end the polling
	if cx then
		looks += 1
		poll(cx, looks % READ_EVERY == 1)
	end
end

tern.timer(50, tick)
tern.on("focus", function(_, cx)
	poll(cx, true)
end)
