--!strict
-- What differs on Windows: the readers' shell scripts run as `lib/windows.py` there, which prints the same records,
-- and paths get forward slashes, which Windows takes and every path helper here expects.

local platform = {}

-- The `luau` CLI that runs the tests has no `tern`.
local windows = tern ~= nil and tern.runtime.os == "windows"

platform.windows = windows

local function python(verb: string, args: { string }): { string }
	local argv = { "python3", tern.plugin.dir .. "/lib/windows.py", verb }
	table.move(args, 1, #args, #argv + 1, argv)
	return argv
end

--- The options of a command killed after `timeout_ms`. It runs in the home folder on Windows, which locks a running
--- process's folder: in the default one, the plugin's, it would block an update.
function platform.options(timeout_ms: number): ProcessOptions
	return { timeout_ms = timeout_ms, cwd = if windows then platform.home() else nil }
end

--- The command that runs the shell `script` with `args`; on Windows, `verb` of `windows.py`.
function platform.shell(verb: string, script: string, args: { string }): { string }
	if windows then
		return python(verb, args)
	end
	local argv = { "/bin/sh", "-c", script, "sh" }
	table.move(args, 1, #args, #argv + 1, argv)
	return argv
end

--- The command that runs `sql` on `database`, opened read-only, and prints tab-separated rows.
function platform.sqlite(database: string, sql: string): { string }
	if windows then
		return python("sql", { database, sql })
	end
	return { "/usr/bin/sqlite3", "-readonly", "-separator", "\t", database, sql }
end

--- The command that prints the width in cells of each pane on screen; nil off Windows.
function platform.widths(): { string }?
	return if windows then python("widths", {}) else nil
end

--- The command that prints the first 4096 bytes of `file`.
function platform.head(file: string): { string }
	if windows then
		return python("head", { file })
	end
	return { "/usr/bin/head", "-c", "4096", "--", file }
end

--- `path` as this plugin keeps it: with forward slashes.
function platform.path(path: string?): string?
	return if path and windows then (string.gsub(path, "\\", "/")) else path
end

--- `path` as the user reads it.
function platform.native(path: string): string
	return if windows then (string.gsub(path, "/", "\\")) else path
end

--- The home folder.
function platform.home(): string?
	return platform.path(tern.getenv(if windows then "USERPROFILE" else "HOME"))
end

--- `text` as one word of the shell (PowerShell on Windows).
function platform.quote(text: string): string
	return "'" .. string.gsub(text, "'", if windows then "''" else "'\\''") .. "'"
end

return platform
