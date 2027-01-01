-- Files width: one width for the Files panel in every tab.
--
-- Tern keeps the panel's width per tab and offers plugins no call for it, so this reads and sets the
-- front tab's with `tern ctl`. The shared width is Tern's own `file_tree.width` setting, which new
-- tabs start with. No event tells of a drag, so the front tab is also read every POLL_MS.
--
-- Windows only: `tern ctl` needs the session daemon's address, which Tern blanks for a plugin's
-- processes (so that they don't reach another window; TERN_WINDOW_KEY names this one). On Windows
-- the address is a named pipe that can be looked up.

if tern.runtime.os ~= "windows" then
	return
end

local POLL_MS = 3000
local SHARED = "file_tree.width"
local PIPES = "\\\\.\\pipe\\"

local seen = {} -- tab id → the width this plugin last saw or set there; another one is the user's drag
local busy = false
local again = false -- a tab switch came while a read ran
local pipe: string? = nil -- the daemon this window belongs to
local tried = {} -- pipes that turned out to belong to another daemon

-- An elevated Tern and a normal one each have a daemon; `sync` checks that the answer is ours.
local function find_pipe(): string?
	for _, name in tern.fs.list(PIPES) do
		if string.find(name, "^tern%-") and not tried[name] then
			return name
		end
	end
	tried = {}
	return nil
end

local function ctl(args: { string }, done)
	local argv = { "tern", "ctl" }
	table.move(args, 1, #args, #argv + 1, argv)
	tern.process.run(argv, {
		timeout_ms = 5000,
		-- Not the default, this plugin's folder: Windows locks a running process's folder.
		cwd = tern.getenv("USERPROFILE"),
		env = { TERN_PANE_SOCKET = PIPES .. pipe },
	}, done)
end

-- The window's state when `result` is this window's answer; another daemon's has other panes.
local function ours(result, cx): any
	if result.status ~= 0 then
		return nil
	end
	local state = tern.json.decode(result.stdout)
	for _, pane in state.panes do
		if pane.id == cx.session:focused() then
			return state
		end
	end
	return nil
end

local function front(cx): number?
	local pane = cx.session:focused()
	return pane and cx.session:tab_of(pane)
end

local function settle(cx, tab: number, width: number)
	local shared = cx.settings:get(SHARED)
	local dragged = seen[tab] ~= nil and seen[tab] ~= width
	-- The first width found that isn't Tern's default is one you chose before this plugin came.
	if dragged or (width ~= shared and not tern.kv.get("started")) then
		tern.kv.set("started", true)
		seen[tab] = cx.settings:set(SHARED, width)
		return
	end
	seen[tab] = shared
	if width ~= shared then
		ctl({ "files", "width", tostring(shared) }, function(result)
			if result.status ~= 0 then
				print("files-width: could not set the width: " .. result.stderr)
			end
		end)
	end
end

local function sync(cx)
	if busy then
		again = true
		return
	end
	local tab = front(cx)
	pipe = pipe or find_pipe()
	if not tab or not pipe then
		return
	end
	busy = true
	ctl({ "state" }, function(result, later)
		busy = false
		if not later then
			return
		end
		if front(later) == tab then
			local state = ours(result, later)
			if not state then
				tried[pipe] = true
				pipe = nil
			elseif state.files and state.files.shown then
				settle(later, tab, state.files.width)
			end
		end
		if again then
			again = false
			sync(later)
		end
	end)
end

local function tick(cx)
	tern.timer(POLL_MS, tick) -- first, so an error below does not end the polling
	if cx then
		sync(cx)
	end
end

tern.timer(0, tick)
tern.on("focus", function(_, cx)
	sync(cx)
end)
