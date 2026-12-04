# Eza (modern ls alternative)
Function l { eza --icons --group-directories-first --git @args }
Function la { l -Ah @args }
Function ll { l -lAg @args }
Function lA { l -lbA @args }
Function tree { eza --tree --icons --git --group-directories-first @args }
Remove-Item Alias:\ls -Force -ErrorAction SilentlyContinue
Set-Alias -Name ls -Value l

# Bat (modern cat alternative)
Function cat { bat --paging=never @args }

# Neovim
function nvim {
    & "$HOME\scoop\shims\nvim.exe" @args
}
Set-Alias -Name vim -Value nvim
Set-Alias -Name vi -Value nvim
Set-Alias -Name v -Value nvim
Set-Alias -Name edit -Value nvim

# Yazi
function y {
	$tmp = (New-TemporaryFile).FullName
	& "$HOME\scoop\shims\yazi.exe" @args --cwd-file="$tmp"
	$cwd = Get-Content -Path $tmp -Encoding UTF8
	if ($cwd -and $cwd -ne $PWD.Path -and (Test-Path -LiteralPath $cwd -PathType Container)) {
		Set-Location -LiteralPath (Resolve-Path -LiteralPath $cwd).Path
	}
	Remove-Item -Path $tmp
}

# Environment viewer helper
Function env { Get-ChildItem Env: }

# Dotfiles Symlink Synchronizer
Function Sync-Dotfiles {
    # Resolve the repository path locally (safe from OneDrive sync conflicts)
    $RepoDir = "$HOME\dotfiles"
    $ConfigDir = $env:XDG_CONFIG_HOME

    if (-not (Test-Path -Path $ConfigDir)) { 
        New-Item -ItemType Directory -Path $ConfigDir | Out-Null 
    }

    # Shared folders to symlink from dotfiles/common to ~/.config
    $commonFolders = @("nvim", "ohmyposh", "yazi")

    foreach ($folder in $commonFolders) {
        $destination = "$ConfigDir\$folder"
        $source = "$RepoDir\common\$folder"

        if (Test-Path -Path $destination) { 
            Remove-Item -Recurse -Force $destination 
        }

        Write-Host "Enlazando (common): $destination -> $source" -ForegroundColor Cyan
        New-Item -ItemType Junction -Path $destination -Target $source | Out-Null
    }

    # Windows-exclusive folders to symlink from dotfiles/windows to ~/.config
    $windowsFolders = @("powershell", "wezterm", "winfetch")

    foreach ($folder in $windowsFolders) {
        $destination = "$ConfigDir\$folder"
        $source = "$RepoDir\windows\$folder"

        if (Test-Path -Path $destination) { 
            Remove-Item -Recurse -Force $destination 
        }

        Write-Host "Enlazando (windows): $destination -> $source" -ForegroundColor Cyan
        New-Item -ItemType Junction -Path $destination -Target $source | Out-Null
    }


    # Also link yazi config in AppData for global Windows support outside PowerShell
    $AppDataYaziConfig = "$env:APPDATA\yazi\config"
    $AppDataYaziParent = "$env:APPDATA\yazi"
    if (-not (Test-Path -Path $AppDataYaziParent)) {
        New-Item -ItemType Directory -Path $AppDataYaziParent | Out-Null
    }
    if (Test-Path -Path $AppDataYaziConfig) {
        Remove-Item -Recurse -Force $AppDataYaziConfig
    }
    Write-Host "Enlazando AppData Yazi: $AppDataYaziConfig -> $ConfigDir\yazi" -ForegroundColor Cyan
    New-Item -ItemType Junction -Path $AppDataYaziConfig -Target "$ConfigDir\yazi" | Out-Null


    # Copy the profile loader script from dotfiles/config/powershell/Microsoft.PowerShell_profile.ps1 to the OneDrive $PROFILE path
    if ($PROFILE) {
        $profileDir = Split-Path -Parent $PROFILE
        if (-not (Test-Path -Path $profileDir)) { 
            New-Item -ItemType Directory -Path $profileDir | Out-Null 
        }

        $repoProfilePath = "$RepoDir\windows\powershell\Microsoft.PowerShell_profile.ps1"
        if (Test-Path -Path $repoProfilePath) {
            Copy-Item -Path $repoProfilePath -Destination $PROFILE -Force
            Write-Host "Perfil copiado de: $repoProfilePath a: $PROFILE" -ForegroundColor Green
        }
        else {
            Write-Warning "No se encontró el archivo de perfil del repositorio: $repoProfilePath"
        }
    }

    Write-Host "¡Sincronización local XDG completada!" -ForegroundColor Green
}

# Auto-wake WSL2 Debian (for on-demand systemd docker.socket on 127.0.0.1:2376) before invoking docker.exe
function docker {
    $dockerExe = (Get-Command docker.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if ($args.Count -eq 0 -or $args[0] -notin @('context', 'desktop', '--version', '-v', 'help', '--help')) {
        $up = $false
        try {
            $tcp = [System.Net.Sockets.TcpClient]::new()
            $iar = $tcp.BeginConnect('127.0.0.1', 2376, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(100)) {
                $tcp.EndConnect($iar)
                $up = $true
            }
            $tcp.Close()
        } catch {}
        if (-not $up) {
            & wsl.exe -d Debian -- true 2>$null
        }
    }
    & $dockerExe @args
}
