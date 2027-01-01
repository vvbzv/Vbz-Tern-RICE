--!strict
-- The session reader: finds the omp sessions for the Recent view. One `tern.process.run` call scans
-- `~/.omp/agent/sessions` off the UI thread; its callback parses the output (`lib/sessions.luau`, about 3 ms for 357
-- files) and keeps the result. The scan runs at most once a minute, and again when an agent finishes a turn.
-- It also reads the session file each pane's omp reported to Tern, from `tern inspect --json` (about 30 ms, off the
-- UI thread too): the session of a live agent. With each such read it reads the models of those sessions, and the
-- cost reader (`lib/cost_reader.luau`) reads what they cost.

local costReader = require("./cost_reader")
local platform = require("./platform")
local sessions = require("./sessions")
local viewModel = require("./view_model")

local reader = {}

-- How many of the newest files of each folder the scan reads: a folder's sessions sort by the `<ISO time>_` prefix
-- of their names, and the sidebar shows at most 5 of a repo, some of them live.
local PER_FOLDER = 10
-- The scan runs again only once this many milliseconds passed, unless forced.
local EVERY = 60 * 1000
-- A scan that takes longer is killed, and the last result stays.
local TIMEOUT = 15 * 1000

-- A `tern inspect` that takes longer is killed, and the last answer stays.
local INSPECT_TIMEOUT = 5 * 1000

-- The sessions of the last scan; nil before the first one ends.
local found: { viewModel.Session }? = nil
local running = false
-- A forced scan asked for while one ran: it runs when that one ends.
local again = false
-- `tern.now()` when the last scan started.
local startedAt: number? = nil

-- The session file each pane's omp reported, by pane, from the last `tern inspect`.
local reported: { [number]: string } = {}
local inspecting = false
-- A read asked for while one ran: it runs when that one ends.
local inspectAgain = false

-- The main agent's model (`provider/model`) of each reported session file, from its last default-role
-- `model_change` entry, by file.
local models: { [string]: string } = {}
-- Counts the model reads, so that only the newest one's answer is kept.
local modelRead = 0
-- A model read that takes longer is killed, and the last answer stays.
local MODEL_TIMEOUT = 5 * 1000

local function same(a: { viewModel.Session }?, b: { viewModel.Session }): boolean
	if a == nil or #a ~= #b then
		return false
	end
	for i, x in a do
		local y = b[i]
		if x.file ~= y.file or x.at ~= y.at or x.title ~= y.title or x.cwd ~= y.cwd or x.repo ~= y.repo
			or x.open ~= y.open
		then
			return false
		end
	end
	return true
end

--- The sessions of the last scan, with their repos; nil before the first scan ends.
function reader.sessions(): { viewModel.Session }?
	return found
end

--- The session whose file is `file`, from the last scan.
function reader.find(file: string): viewModel.Session?
	if found then
		for _, session in found do
			if session.file == file then
				return session
			end
		end
	end
	return nil
end

--- What the reader asks about a session's working directory: whether the folder is still there (a session in a
--- folder that is gone cannot resume there, and temporary folders would fill the Recent view), and its main repo.
export type Places = {
	exists: (path: string) -> boolean,
	repoOf: (cwd: string?) -> string?,
}

--- Scans the sessions folder of `home` unless a scan ran in the last minute (`force` scans anyway, after the one that
--- runs ends). Keeps the sessions whose folder is still there, with their repos. `changed` runs, with a fresh `cx`,
--- when a scan found other sessions than the last one.
function reader.scan(home: string?, force: boolean, places: Places, changed: (cx: WindowCx) -> ())
	if not home then
		return
	end
	if running then
		again = again or force
		return
	end
	local now = tern.now()
	if not force and startedAt and now - startedAt < EVERY then
		return
	end
	running, startedAt = true, now
	local dir = home .. "/.omp/agent/sessions"
	local ok, err = pcall(function()
		tern.process.run(platform.reader("scan", { dir, tostring(PER_FOLDER) }), platform.options(TIMEOUT), function(result: ProcessResult, cx: WindowCx?)
			running = false
			if not result.timed_out then
				local list: { viewModel.Session } = {}
				local there: { [string]: boolean } = {}
				for _, session in sessions.parse(result.stdout, dir) do
					local cwd = session.cwd
					if there[cwd] == nil then
						there[cwd] = places.exists(cwd)
					end
					if there[cwd] then
						session.repo = places.repoOf(cwd)
						table.insert(list, session)
					end
				end
				table.sort(list, function(a, b)
					return a.file < b.file
				end)
				if not same(found, list) then
					found = list
					if cx then
						changed(cx)
					end
				end
			end
			if again then
				again = false
				reader.scan(home, true, places, changed)
			end
		end)
	end)
	if not ok then
		running = false
		print("agents: the session scan did not start: " .. tostring(err))
	end
end

local function sameFiles(a: { [number]: string }, b: { [number]: string }): boolean
	for pane, file in a do
		if b[pane] ~= file then
			return false
		end
	end
	for pane in b do
		if a[pane] == nil then
			return false
		end
	end
	return true
end

local function sameModels(a: { [string]: string }, b: { [string]: string }): boolean
	for file, model in a do
		if b[file] ~= model then
			return false
		end
	end
	for file in b do
		if a[file] == nil then
			return false
		end
	end
	return true
end

--- The session file each pane's omp reported to Tern, by pane, from the last read; empty before the first one.
function reader.reported(): { [number]: string }
	return reported
end

--- The model of the session in `file` as omp's session file names it (`provider/model`); nil when the file was not
--- read yet or names none.
function reader.model(file: string): string?
	return models[file]
end

--- The model of every session file read, by file: the main agents' and the watched subagents'.
function reader.models(): { [string]: string }
	return models
end

-- The subagent session files whose models are read with the reported ones (`reader.watch`).
local watched: { [string]: boolean } = {}

-- Reads the model of each reported session file and each watched one, off the UI thread. `changed` runs, with a
-- fresh `cx`, when the answer differs from the last one.
local function readModels(files: { [number]: string }, changed: (cx: WindowCx) -> ())
	local args: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, file in files do
		if not seen[file] then
			seen[file] = true
			table.insert(args, file)
		end
	end
	for file in watched do
		if not seen[file] then
			seen[file] = true
			table.insert(args, file)
		end
	end
	modelRead += 1
	local this = modelRead
	if #args == 0 then
		models = {}
		return
	end
	local ok, err = pcall(function()
		tern.process.run(platform.reader("models", args), platform.options(MODEL_TIMEOUT), function(result: ProcessResult, cx: WindowCx?)
			if this ~= modelRead or result.timed_out then
				return
			end
			local found = sessions.models(result.stdout)
			if not sameModels(models, found) then
				models = found
				if cx then
					changed(cx)
				end
			end
		end)
	end)
	if not ok then
		print("agents: the session model read did not start: " .. tostring(err))
	end
end

--- Reads, with the reported session files, the models of the subagent session files `files` (the subagents that
--- show now); reads at once when one of them is new. `changed` runs, with a fresh `cx`, when the models changed.
function reader.watch(files: { string }, changed: (cx: WindowCx) -> ())
	local now: { [string]: boolean } = {}
	local fresh = false
	for _, file in files do
		now[file] = true
		if not watched[file] then
			fresh = true
		end
	end
	watched = now
	if fresh then
		readModels(reported, changed)
	end
end

--- Reads which session file each pane's omp reported (`omp_session_file` in `tern inspect --json`), then the model
--- each of those sessions names. `changed` runs, with a fresh `cx`, when either answer differs from the last one.
function reader.readReported(changed: (cx: WindowCx) -> ())
	if inspecting then
		inspectAgain = true
		return
	end
	inspecting = true
	local ok, err = pcall(function()
		tern.process.run(platform.reader("inspect", {}), platform.options(INSPECT_TIMEOUT), function(result: ProcessResult, cx: WindowCx?)
			inspecting = false
			if result.status == 0 and not result.timed_out then
				local decoded, data = pcall(tern.json.decode, result.stdout)
				if decoded then
					local files = sessions.reported(data)
					if not sameFiles(reported, files) then
						reported = files
						if cx then
							changed(cx)
						end
					end
					-- The user may have switched the model with the same session file; the agents' costs grew.
					readModels(reported, changed)
					costReader.read(reported, changed)
				end
			end
			if inspectAgain then
				inspectAgain = false
				reader.readReported(changed)
			end
		end)
	end)
	if not ok then
		inspecting = false
		print("agents: the session file read did not start: " .. tostring(err))
	end
end

return reader
