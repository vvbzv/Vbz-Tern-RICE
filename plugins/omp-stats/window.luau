-- window.luau — theme-agnostic widget bar stats read from the focused pane's
-- omp session by the host half (host.luau).

local POLL_MS = 3000
local CARD_MAX = 200

local stats: any = nil
local statsPane: number? = nil
local inFlight = false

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

local function matches(pane: any): boolean
	return stats ~= nil and type(pane) == "table" and pane.pane == statsPane
end

local function sessionPathFromPane(pane: any): string?
	if type(pane) ~= "table" then
		return nil
	end
	local lines = {
		type(pane.running) == "table" and pane.running.line or nil,
		type(pane.last) == "table" and pane.last.line or nil,
	}
	for _, line in lines do
		if type(line) == "string" and line:find("omp", 1, true) then
			local path = line:match("'([^']+%.jsonl)'") or line:match('"([^"]+%.jsonl)"')
			if not path then
				path = line:match("([%w_%.%-/\\:]+%.jsonl)")
			end
			if path and path ~= "" then
				return path
			end
		end
	end
	return nil
end

local function history(): { any }
	return if stats and type(stats.history) == "table" then stats.history else {}
end

-- ── Widgets ───────────────────────────────────────────────────────────────

tern.chrome.widget("stream", {
	name = "omp tok/s",
	description = "Generation speed of the latest completed omp reply",
	icon = "bolt",
	styles = { "graph", "text" },
	render = function(pane)
		if not (matches(pane) and type(stats.rate) == "number" and stats.rate > 0) then
			return nil
		end
		local hist = history()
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
			heading("Throughput", shortModel(stats.model)),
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
		if not (matches(pane) and type(stats.tokens) == "table") then
			return nil
		end
		local t = stats.tokens
		local last = stats.last_tokens or {}
		local hist = history()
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
			heading("Session tokens", string.format("%d turns", stats.turns or 0)),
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
	description = "API cost of the focused omp session",
	icon = "tag",
	styles = { "text" },
	render = function(pane)
		if not (matches(pane) and type(stats.cost) == "table") then
			return nil
		end
		local c = stats.cost
		local turns = math.max(stats.turns or 1, 1)
		local avg = (c.total or 0) / turns
		local hist = history()
		local bars = {}
		for _, item in hist do
			if type(item.cost) == "number" then
				bars[#bars + 1] = {
					value = item.cost,
					title = trim(string.format("#%d · %s", item.turn or 0, money(item.cost))),
				}
			end
		end
		local tone = if (c.total or 0) >= 20 then "error" elseif (c.total or 0) >= 5 then "warn" else nil
		local card = {
			heading("API spend", shortModel(stats.model)),
			row("Session", money(c.total), tone),
			row("Last reply", money(c.last)),
			row("Avg / turn", money(avg), "muted"),
		}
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
			text = money(c.total),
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
		if not (matches(pane) and type(stats.cache_hit) == "number") then
			return nil
		end
		local t = stats.tokens or {}
		local hit = stats.cache_hit
		local lastHit = stats.last_cache_hit
		local tone = if hit >= 0.8 then "ok" elseif hit < 0.4 then "warn" else nil
		local lastTone = if type(lastHit) == "number" then (if lastHit >= 0.8 then "ok" elseif lastHit < 0.4 then "warn" else nil) else nil
		local hist = history()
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
			heading("Prompt cache", string.format("%d turns", stats.turns or 0)),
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
		if not (matches(pane) and type(stats.context) == "number") then
			return nil
		end
		local ctx = math.max(stats.context, 1)
		local last = stats.last_tokens or {}
		local hist = history()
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
			heading("Context window", shortModel(stats.model)),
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

-- ── Polling the host half ─────────────────────────────────────────────────

local function apply(answer: any)
	if type(answer) ~= "table" or not answer.ok or answer.none then
		local had = stats ~= nil
		stats = nil
		statsPane = nil
		return had
	end
	stats = answer
	return true
end

local function pollOnce(cx: any)
	if inFlight then
		return
	end
	local cwd, path, paneId = "", nil, nil
	local okPane = pcall(function()
		local id = cx.session:focused()
		local pane = id and cx.session:pane(id)
		if type(pane) == "table" then
			paneId = pane.pane or id
			cwd = pane.cwd or ""
			path = sessionPathFromPane(pane)
		end
	end)
	if not okPane or paneId == nil then
		if stats ~= nil then
			stats = nil
			statsPane = nil
			tern.chrome.refresh()
		end
		return
	end
	inFlight = true
	local sent = pcall(function()
		cx.hosts:send(nil, { op = "stats", cwd = cwd, path = path }):next(function(answer: any, sendErr: string?)
			inFlight = false
			if sendErr then
				if stats ~= nil then
					stats = nil
					statsPane = nil
					tern.chrome.refresh()
				end
				return
			end
			apply(answer)
			statsPane = if stats then paneId else nil
			tern.chrome.refresh()
		end)
	end)
	if not sent then
		inFlight = false
	end
end

local function tick(cx: any)
	pollOnce(cx)
	tern.timer(POLL_MS, tick)
end

tern.timer(50, tick)
