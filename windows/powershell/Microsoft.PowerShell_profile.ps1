# Skip interactive profile when invoked with non-interactive command flags (unless -NoExit is set)
$__cliArgs = [Environment]::GetCommandLineArgs()
if (-not ($__cliArgs -match '^(?i)-noexit$') -and [bool]($__cliArgs -match '^(?i)(-[ce]|/c|-command|-encodedcommand|-noninteractive|-file)$')) {
    return
}

# Prefer direct dotfiles path (works under OpenSSH RedirectionGuard), fallback to XDG junction
$LocalProfile = "$HOME\dotfiles\windows\powershell\entry.ps1"
if (-not (Test-Path -Path $LocalProfile)) {
    $LocalProfile = "$HOME\.config\powershell\entry.ps1"
}
if (Test-Path -Path $LocalProfile) {
    . $LocalProfile
}
