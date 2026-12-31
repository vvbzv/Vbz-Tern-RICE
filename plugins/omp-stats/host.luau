-- host.luau — reads omp session JSONL files on this host and answers stats
-- requests from the plugin's window half. Runs on the plugin worker thread.

local MAX_SESSIONS = 400
local HISTORY = 24
local cache = {} -- path -> { len = number, sum = table }

local function num(v: any): number?
	return if type(v) == "number" then v else nil
end

local function homeDir(): string?
	local h = tern.getenv("USERPROFILE") or tern.getenv("HOME")
	if h and h ~= "" then
		return h
	end
	local drive, tail = tern.getenv("HOMEDRIVE"), tern.getenv("HOMEPATH")
	if drive and tail then
		return drive .. tail
	end
	return nil
end

local function addFrom(dir: string, files: { string })
	local ok, items = pcall(tern.fs.list, dir)
	if not ok then
		return
	end
	for _, item in items do
		if #files >= MAX_SESSIONS then
			return
		end
		if item:sub(-6) == ".jsonl" then
			files[#files + 1] = dir .. "/" .. item
		end
	end
end

local function sessionFiles(): { string }
	local files = {}
	local home = homeDir()
	if not home then
		return files
	end
	local roots = { home .. "/.omp/agent/sessions" }
	local okProfiles, profiles = pcall(tern.fs.list, home .. "/.omp/profiles")
	if okProfiles then
		for _, name in profiles do
			roots[#roots + 1] = home .. "/.omp/profiles/" .. name .. "/agent/sessions"
		end
	end
	for _, root in roots do
		local ok, dirs = pcall(tern.fs.list, root)
		if ok then
			for _, entry in dirs do
				if #files >= MAX_SESSIONS then
					break
				end
				local full = root .. "/" .. entry
				if entry:sub(-6) == ".jsonl" then
					files[#files + 1] = full
				else
					addFrom(full, files)
				end
			end
		end
	end
	return files
end

local function normPath(p: any): string
	local s = tostring(p or ""):gsub("\\", "/"):gsub("/+$", "")
	return string.lower(s)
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
		cwd = nil :: string?,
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
		last = nil :: any,
		history = {} :: { any },
	}
	for line in content:gmatch("[^\r\n]+") do
		if line:find('{"type":"session",', 1, true) == 1 then
			local entry = decodeLine(line)
			if entry and type(entry.cwd) == "string" then
				s.cwd = entry.cwd
			end
		elseif not s.title and line:find('{"type":"title",', 1, true) == 1 then
			local entry = decodeLine(line)
			if entry and type(entry.title) == "string" then
				s.title = entry.title
			end
		elseif not s.title and line:find('{"type":"title_change",', 1, true) == 1 then
			local entry = decodeLine(line)
			if entry and type(entry.title) == "string" then
				s.title = entry.title
			end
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

local function collect(data: any)
	local bestSum = nil
	if type(data.path) == "string" and data.path ~= "" then
		bestSum = readSummary(data.path)
	else
		local wanted = normPath(data.cwd)
		if wanted ~= "" then
			for _, path in sessionFiles() do
				local sum = readSummary(path)
				if sum and sum.turns > 0 and sum.cwd and normPath(sum.cwd) == wanted then
					if not bestSum or (sum.lastTs or 0) > (bestSum.lastTs or 0) then
						bestSum = sum
					end
				end
			end
		end
	end
	if not bestSum or bestSum.turns == 0 then
		return nil
	end
	local last = bestSum.last or {}
	return {
		ok = true,
		cwd = bestSum.cwd or "",
		title = bestSum.title,
		model = last.model,
		provider = last.provider,
		turns = bestSum.turns,
		rate = last.rate,
		decode_rate = last.decodeRate,
		last_duration_ms = last.duration,
		last_ttft_ms = last.ttft,
		last_stop = last.stop,
		last_ts = bestSum.lastTs,
		history = bestSum.history,
		tokens = {
			total = bestSum.total,
			input = bestSum.input,
			output = bestSum.output,
			cache_read = bestSum.cacheRead,
			cache_write = bestSum.cacheWrite,
			reasoning = bestSum.reasoning,
		},
		last_tokens = {
			total = last.total or 0,
			input = last.input or 0,
			output = last.output or 0,
			cache_read = last.cacheRead or 0,
			cache_write = last.cacheWrite or 0,
			reasoning = last.reasoning or 0,
		},
		cost = { total = bestSum.cost, last = last.cost or 0 },
		cache_hit = cacheHit(bestSum.input, bestSum.cacheRead, bestSum.cacheWrite),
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
