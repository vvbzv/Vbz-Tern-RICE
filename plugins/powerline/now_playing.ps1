# Prints the song Spotify or YouTube Music reports to Windows (the list behind the media pop-up) as JSON.
# With playpause, next or previous it first sends that to the app. Other apps' songs are never read.
# For Windows PowerShell 5.1: PowerShell 7 cannot load these Windows types.
param([ValidateSet('', 'playpause', 'next', 'previous')][string]$Action = '')

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
Add-Type -AssemblyName System.Runtime.WindowsRuntime

# The long id is YouTube Music installed as an app from Chrome or Edge.
$apps = [ordered]@{
    'Spotify'       = 'spotify'
    'YouTube Music' = 'ytm|youtube.?music|cinhimbnkkaeohfgghhklpknlkffjgod'
}
$managerType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$songType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties, Windows.Media.Control, ContentType = WindowsRuntime]
$asTask = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1

function Wait-Result($operation, [type]$type) {
    $task = $asTask.MakeGenericMethod($type).Invoke($null, @($operation))
    if (-not $task.Wait(1500)) { throw 'Windows did not answer about the playing song' }
    $task.Result
}

function Get-AppName($session) {
    foreach ($name in $apps.Keys) { if ($session.SourceAppUserModelId -match $apps[$name]) { return $name } }
}

function Get-Song($session) {
    $info = $session.GetPlaybackInfo()
    $song = Wait-Result $session.TryGetMediaPropertiesAsync() $songType
    [ordered]@{
        state    = "$($info.PlaybackStatus)".ToLowerInvariant()
        app      = Get-AppName $session
        artist   = $song.Artist
        title    = $song.Title
        album    = $song.AlbumTitle
        next     = $info.Controls.IsNextEnabled
        previous = $info.Controls.IsPreviousEnabled
    }
}

$manager = Wait-Result $managerType::RequestAsync() $managerType
# The playing one first, then the one Windows used last.
$current = $manager.GetCurrentSession()
$session = @($current) + @($manager.GetSessions()) | Where-Object { $_ -and (Get-AppName $_) } |
    Sort-Object { "$($_.GetPlaybackInfo().PlaybackStatus)" -ne 'Playing' }, { $_.SourceAppUserModelId -ne $current.SourceAppUserModelId } |
    Select-Object -First 1
if (-not $session) { '{"state":"stopped"}'; exit }

$song = Get-Song $session
if ($Action) {
    $operation = switch ($Action) {
        'playpause' { $session.TryTogglePlayPauseAsync() }
        'next' { $session.TrySkipNextAsync() }
        'previous' { $session.TrySkipPreviousAsync() }
    }
    $null = Wait-Result $operation ([bool])
    # The app reports the change a moment later.
    $before = "$($song.state) $($song.artist) $($song.title)"
    for ($i = 0; $i -lt 8 -and "$($song.state) $($song.artist) $($song.title)" -eq $before; $i++) {
        Start-Sleep -Milliseconds 150
        $song = Get-Song $session
    }
}
$song | ConvertTo-Json -Compress
