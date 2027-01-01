-- Recent tabs: the tab you are working in moves to the top of its session, so the side list
-- reads most recently used first and ⌘1–⌘9 reach the tabs you used last.
--
-- Pinned tabs come before those and never move on their own: the first tab pinned in a session
-- is its ⌘1, the second its ⌘2, and the most recently used tab follows the last pin. "Pin or
-- unpin tab" (⌥⌘T, or the palette) pins the focused tab; where Tern lets plugins add to a tab's
-- right-click menu, "Pin tab" there pins the tab pressed. Dragging pinned tabs among themselves
-- reorders the pins.
--
-- An unpinned tab moves only after it has held the focus for DWELL: stepping through tabs with
-- Next tab would otherwise never get past the first unpinned one, since each step would reorder
-- the list.

local DWELL = 2000 -- ms
local GONE = 1500 -- ms a closed tab's pin outlives it: a closing window reports every tab closed
local visit = 0 -- counts tab changes; a timer acts only if no later change superseded it
local current = nil -- the focused tab
local home = {} -- pinned tab id → the session it was last seen in

-- pins.css marks the pinned rows of the current session; PINS stands for how many there are.
local mark = tern.fs.read(tern.plugin.dir .. "/pins.css")
local marked = 0 -- how many rows the loaded sheet marks

-- Pinned tab ids, oldest pin first, in every session together: a session's pins are the ones
-- among its tabs, in this order. Kept in the plugin's store, which every window shares.
local function pins(): { number }
	local ok, kept = pcall(tern.kv.get, "pins")
	return if ok and type(kept) == "table" then kept else {}
end

local function keep(list: { number })
	tern.kv.set("pins", if #list > 0 then list else nil)
end

-- Puts each session's pinned tabs first, in pin order, and marks the current session's.
-- Returns each session's tab order afterwards and how many of its tabs are pinned.
local function settle(cx): { [number]: { order: { number }, pinned: number } }
	local list = pins()
	local rank = {}
	for i, id in list do
		rank[id] = i
	end
	local sessions, reordered, shown = {}, false, 0
	for _, session in cx.session:sessions() do
		local order = table.clone(session.tabs)
		local mine = {}
		for _, id in order do
			if rank[id] then
				table.insert(mine, id)
				home[id] = session.id
			end
		end
		local leading = true -- whether the pinned tabs already are the first ones, in any order
		for i = 1, #mine do
			leading = leading and rank[order[i]] ~= nil
		end
		if leading then
			-- Only the user's drag reorders pinned tabs among themselves: the pins follow it.
			local slots = {}
			for _, id in mine do
				table.insert(slots, rank[id])
			end
			table.sort(slots)
			for i, id in mine do
				reordered = reordered or list[slots[i]] ~= id
				list[slots[i]] = id
			end
		else
			table.sort(mine, function(a, b)
				return rank[a] < rank[b]
			end)
			for i, id in mine do
				local at = table.find(order, id)
				if at ~= i then
					cx.layout:order_tab(id, i)
					table.remove(order, at)
					table.insert(order, i, id)
				end
			end
		end
		sessions[session.id] = { order = order, pinned = #mine }
		if session.current then
			shown = #mine
		end
	end
	if reordered then
		keep(list)
	end
	if shown ~= marked then
		marked = shown
		tern.css("pins", if shown > 0 then (mark:gsub("PINS", tostring(shown))) else "")
	end
	return sessions
end

local function tab_info(cx, tab_id: number)
	for _, tab in cx.session:tabs() do
		if tab.id == tab_id then
			return tab
		end
	end
	return nil
end

-- Moves an unpinned tab that still holds the focus to the first place after its session's pins.
local function promote(tab_id: number, cx)
	local sessions = settle(cx)
	local tab = tab_info(cx, tab_id)
	if not tab or tab.pane ~= cx.session:focused() or table.find(pins(), tab_id) then
		return
	end
	local session = sessions[tab.session]
	if session and (table.find(session.order, tab_id) or 0) > session.pinned + 1 then
		cx.layout:order_tab(tab_id, session.pinned + 1)
	end
end

-- Pins the tab, or unpins it when it is pinned.
local function toggle(tab_id: number, cx)
	local list = pins()
	local at = table.find(list, tab_id)
	if at then
		table.remove(list, at)
	else
		table.insert(list, tab_id)
	end
	keep(list)
	local sessions = settle(cx)
	if at then
		cx:toast("info", "Unpinned")
		return
	end
	local tab = tab_info(cx, tab_id)
	local place = tab and sessions[tab.session] and table.find(sessions[tab.session].order, tab_id)
	cx:toast("info", if place then `Pinned as tab {place}` else "Pinned")
end

tern.command({
	id = "pin",
	title = "Pin or unpin tab",
	description = "A pinned tab stays at the top of its session and keeps its number",
	icon = "tabs-v",
	-- Off macOS, cmd is the Windows key, and Win+Alt+T belongs to the Game Bar. Tern itself
	-- binds Ctrl+Alt+T.
	keys = { if tern.runtime.os == "macos" then "cmd+alt+t" else "ctrl+alt+p" },
	run = function(cx)
		local pane = cx.session:focused()
		local tab_id = pane and cx.session:tab_of(pane)
		if tab_id then
			toggle(tab_id, cx)
		end
	end,
})

-- The tab's right-click menu, in Tern builds that have the hook (after 1.0.8). The first of
-- those builds may take only a fixed title, so the computed one is tried first.
if tern.chrome.tab_item then
	local function item(title)
		tern.chrome.tab_item({
			id = "pin",
			title = title,
			icon = "tabs-v",
			run = function(info, cx)
				toggle(info.tab.id, cx)
			end,
		})
	end
	local computed = pcall(item, function(info)
		return if table.find(pins(), info.tab.id) then "Unpin tab" else "Pin tab"
	end)
	if not computed then
		item("Pin or unpin tab")
	end
end

tern.on("window_start", function(cx)
	settle(cx)
end)

tern.on("focus", function(ev, cx)
	settle(cx) -- a tab dragged above the pins, or a session switch: seen at the next focus
	if ev.tab == current then
		return -- moving between a tab's panes neither moves it nor restarts its wait
	end
	current = ev.tab
	visit += 1
	local mine = visit
	tern.timer(DWELL, function(cx)
		if mine == visit and cx then
			promote(ev.tab, cx)
		end
	end)
end)

tern.on("tab_created", function(_, cx)
	settle(cx) -- a tab opened beside a pinned one would push the later pins down
end)

-- A pinned tab that closed loses its pin. One whose whole session went (a remote host dropping
-- its connection takes its sessions out of the window) keeps it for when the session is back.
tern.on("tab_closed", function(ev, _)
	tern.timer(GONE, function(cx)
		if not cx or tab_info(cx, ev.tab) then
			return
		end
		local list = pins()
		local at = table.find(list, ev.tab)
		if not at then
			return
		end
		for _, session in cx.session:sessions() do
			if session.id == home[ev.tab] then
				table.remove(list, at)
				keep(list)
				home[ev.tab] = nil
				settle(cx)
				return
			end
		end
	end)
end)
