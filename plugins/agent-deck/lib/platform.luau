--!strict
-- What the readers run, and paths. `lib/readers.py` does the reading on every system; on Windows, paths get forward
-- slashes, which Windows takes and every path helper here expects.

local platform = {}

-- The `luau` CLI that runs the tests has no `tern`.
local windows = tern ~= nil and tern.runtime.os == "windows"

--- The options of a command killed after `timeout_ms`. It runs in the home folder: Windows locks a running process's
--- folder, and in the default one, the plugin's, that would block an update.
function platform.options(timeout_ms: number): ProcessOptions
	return { timeout_ms = timeout_ms, cwd = platform.home() }
end

--- The command that runs `verb` of `readers.py` with `args`.
function platform.reader(verb: string, args: { string }): { string }
	local dir = if tern then tern.plugin.dir else "."
	local argv = { "python3", dir .. "/lib/readers.py", verb }
	table.move(args, 1, #args, #argv + 1, argv)
	return argv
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
