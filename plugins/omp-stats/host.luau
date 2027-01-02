-- host.luau — reads the omp session JSONL file the plugin's window half names
-- and answers with its stats. Runs on the plugin worker thread.

local HISTORY = 24
local cache = {} -- path -> { len = number, sum = table }

local function num(v: any): number?
	return if type(v) == "number" then v else nil
end

local function decodeLine(line: string): any
	local ok, value = pcall(tern.json.decode, line)
	if ok and type(value) == "table" then
		return value
	end
	return nil
end

local function cacheHit(input: number, cacheRead: number, cacheWrite: number): number?
	local denom = input + cacheRead + cacheWrite
	if denom <= 0 then
		return nil
	end
	return cacheRead / denom
end

local function summarize(content: string, path: string)
	local s = {
		path = path,
		title = nil :: string?,
		turns = 0,
		input = 0,
		output = 0,
		cacheRead = 0,
		cacheWrite = 0,
		reasoning = 0,
		total = 0,
		cost = 0,
		lastTs = 0,
		adhd = false, -- the i-have-adhd extension is on: its newest entry decides
		last = nil :: any,
		timed = nil :: any, -- the latest reply with a speed: an interrupted one has none
		history = {} :: { any },
	}
	for line in content:gmatch("[^\r\n]+") do
		if not s.title and line:find('{"type":"title",', 1, true) == 1 then
			local entry = decodeLine(line)
			if entry and type(entry.title) == "string" then
				s.title = entry.title
			end
		elseif not s.title and line:find('{"type":"title_change",', 1, true) == 1 then
			local entry = decodeLine(line)
			if entry and type(entry.title) == "string" then
				s.title = entry.title
			end
		elseif line:find('{"type":"custom","customType":"i-have-adhd-state"', 1, true) == 1 then
			s.adhd = line:find('"enabled":true', 1, true) ~= nil
		elseif line:find('{"type":"custom_message","customType":"i-have-adhd-rules"', 1, true) == 1 then
			s.adhd = true -- on by default writes no state entry, only the rules
		elseif line:find('{"type":"message",', 1, true) == 1 and line:find('"role":"assistant"', 1, true) then
			local entry = decodeLine(line)
			local m = entry and entry.message
			if type(m) == "table" and m.role == "assistant" and type(m.usage) == "table" then
				local u = m.usage
				local input = num(u.input) or 0
				local output = num(u.output) or 0
				local cacheRead = num(u.cacheRead) or 0
				local cacheWrite = num(u.cacheWrite) or 0
				local total = num(u.totalTokens) or (input + output + cacheRead + cacheWrite)
				local reasoning = num(u.reasoningTokens) or 0
				local cost = (type(u.cost) == "table" and num(u.cost.total)) or 0
				local context = input + cacheRead + cacheWrite
				local dur = num(m.duration)
				local ttft = num(m.ttft)
				local rate = if dur and dur > 0 then output / (dur / 1000) else nil
				local decodeRate = if dur and ttft and dur > ttft then output / ((dur - ttft) / 1000) else nil

				s.turns += 1
				s.input += input
				s.output += output
				s.cacheRead += cacheRead
				s.cacheWrite += cacheWrite
				s.reasoning += reasoning
				s.total += total
				s.cost += cost

				s.history[#s.history + 1] = {
					turn = s.turns,
					rate = rate,
					output = output,
					cost = cost,
					context = context,
					cache_hit = cacheHit(input, cacheRead, cacheWrite),
				}
				if #s.history > HISTORY then
					table.remove(s.history, 1)
				end

				local ts = num(m.completedAt) or num(m.timestamp)
				if ts and ts > s.lastTs then
					s.lastTs = ts
				end
				if ts and (not s.last or ts >= s.last.ts) then
					s.last = {
						ts = ts,
						model = if type(m.model) == "string" then m.model else nil,
						provider = if type(m.provider) == "string" then m.provider else nil,
						stop = if type(m.stopReason) == "string" then m.stopReason else nil,
						input = input,
						output = output,
						cacheRead = cacheRead,
						cacheWrite = cacheWrite,
						total = total,
						reasoning = reasoning,
						cost = cost,
						context = context,
						duration = dur,
						ttft = ttft,
						rate = rate,
						decodeRate = decodeRate,
					}
					if rate and rate > 0 then
						s.timed = s.last
					end
				end
			end
		end
	end
	return s
end

local function readSummary(path: string)
	local ok, content = pcall(tern.fs.read, path)
	if not ok or type(content) ~= "string" then
		return nil
	end
	local len = #content
	local hit = cache[path]
	if hit and hit.len == len then
		return hit.sum
	end
	local sum = summarize(content, path)
	cache[path] = { len = len, sum = sum }
	return sum
end

-- A subagent's file is read again after 1 request, then 2, 4 and so on while it stays the same: most are
-- finished, and a read takes the whole file.
local MAX_WAIT = 16
local subs = {} -- path -> { cost = number, len = number, wait = number, left = number }

local function subCost(path: string): number
	local known = subs[path]
	if known and known.left > 0 then
		known.left -= 1
		return known.cost
	end
	local sum = readSummary(path)
	if not sum then
		return if known then known.cost else 0
	end
	local len = cache[path].len
	local wait = if known and known.len == len then math.min(known.wait * 2, MAX_WAIT) else 1
	subs[path] = { cost = sum.cost, len = len, wait = wait, left = wait - 1 }
	return sum.cost
end

-- What the subagents of the session in `path` cost, theirs included, and how many there are. omp keeps them in a
-- folder named like the session's file.
local function subagents(path: string): (number, number)
	local folder = string.match(path, "^(.*)%.jsonl$")
	if not folder or not tern.fs.exists(folder) then
		return 0, 0
	end
	local cost, count = 0, 0
	for _, name in tern.fs.list(folder) do
		if string.sub(name, -6) == ".jsonl" and name ~= "changes.jsonl" then
			local file = folder .. "/" .. name
			local innerCost, innerCount = subagents(file)
			cost += subCost(file) + innerCost
			count += 1 + innerCount
		end
	end
	return cost, count
end

local function collect(data: any)
	local sum = readSummary(data.path)
	if not sum or sum.turns == 0 then
		return nil
	end
	local subsCost, subsCount = subagents(data.path)
	local last = sum.last or {}
	local timed = sum.timed or {}
	return {
		ok = true,
		title = sum.title,
		adhd = sum.adhd,
		model = last.model,
		provider = last.provider,
		turns = sum.turns,
		rate = timed.rate,
		decode_rate = timed.decodeRate,
		last_duration_ms = timed.duration,
		last_ttft_ms = timed.ttft,
		last_stop = last.stop,
		last_ts = sum.lastTs,
		history = sum.history,
		tokens = {
			total = sum.total,
			input = sum.input,
			output = sum.output,
			cache_read = sum.cacheRead,
			cache_write = sum.cacheWrite,
			reasoning = sum.reasoning,
		},
		last_tokens = {
			total = last.total or 0,
			input = last.input or 0,
			output = last.output or 0,
			cache_read = last.cacheRead or 0,
			cache_write = last.cacheWrite or 0,
			reasoning = last.reasoning or 0,
		},
		cost = { total = sum.cost, last = last.cost or 0, subagents = subsCost, subagent_count = subsCount },
		cache_hit = cacheHit(sum.input, sum.cacheRead, sum.cacheWrite),
		last_cache_hit = cacheHit(last.input or 0, last.cacheRead or 0, last.cacheWrite or 0),
		context = last.context,
	}
end

tern.on("message", function(ev)
	local data = ev.data
	if type(data) == "table" and data.op == "stats" then
		local ok, result = pcall(collect, data)
		if not ok then
			return { ok = false, error = tostring(result) }
		end
		return result or { ok = true, none = true }
	end
	return { ok = false, error = "unknown op" }
end)
