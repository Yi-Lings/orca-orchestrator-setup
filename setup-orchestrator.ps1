<#
.SYNOPSIS
    Configure Google Antigravity Orchestrator planner and executor models for agy CLI and Orca sessions.
.DESCRIPTION
    Safely updates ~/.gemini/antigravity-cli/settings.json and every %APPDATA%\orca\agy-sessions\*\settings.json
    while preserving all existing keys, creating timestamped .bak backups, and writing UTF-8 without BOM.
    Compatible with Windows PowerShell 5.1 and PowerShell 7+.
.EXAMPLE
    .\setup-orchestrator.ps1
.EXAMPLE
    .\setup-orchestrator.ps1 -Preset high -DryRun
.EXAMPLE
    .\setup-orchestrator.ps1 -Planner gemini-4-neon-xhigh -Executor gemini-4-hydrogen-xhigh -DefaultModel orchestrator-neon
.EXAMPLE
    .\setup-orchestrator.ps1 -Reset -DefaultModel clear
#>
[CmdletBinding()]
param(
    [ValidateSet('xhigh', 'high', 'medium', 'low', 'carbon', 'custom')]
    [string]$Preset = 'xhigh',

    [string]$Planner = '',

    [string]$Executor = '',

    [ValidateSet('keep', 'orchestrator-neon', 'orchestrator-carbon', 'clear')]
    [string]$DefaultModel = 'keep',

    [switch]$CliOnly,

    [switch]$OrcaOnly,

    [switch]$DryRun,

    [switch]$Reset,

    [switch]$NoBackup,

    [switch]$SkipVerify,

    [string]$CliSettingsPath = '',

    [string]$OrcaSessionsDir = ''
)

$ErrorActionPreference = 'Stop'

if ($CliOnly -and $OrcaOnly) {
    Write-Host '[ERROR] -CliOnly and -OrcaOnly cannot be used together.' -ForegroundColor Red
    throw 'Conflicting flags: -CliOnly and -OrcaOnly.'
}

$presetMap = @{
    'xhigh'  = @{ Planner = 'gemini-4-neon-xhigh';   Executor = 'gemini-helium-xhigh' }
    'high'   = @{ Planner = 'gemini-4-neon-high';    Executor = 'gemini-helium-high' }
    'medium' = @{ Planner = 'gemini-4-neon-medium';  Executor = 'gemini-helium-medium' }
    'low'    = @{ Planner = 'gemini-4-neon-low';     Executor = 'gemini-helium-low' }
    'carbon' = @{ Planner = 'gemini-4-carbon-high';  Executor = 'gemini-helium-high' }
}

$knownModels = @(
    'gemini-4-neon-low',
    'gemini-4-neon-medium',
    'gemini-4-neon-high',
    'gemini-4-neon-xhigh',
    'gemini-4-carbon-low',
    'gemini-4-carbon-medium',
    'gemini-4-carbon-high',
    'gemini-helium-low',
    'gemini-helium-medium',
    'gemini-helium-high',
    'gemini-helium-xhigh',
    'gemini-4-hydrogen-low',
    'gemini-4-hydrogen-medium',
    'gemini-4-hydrogen-high',
    'gemini-4-hydrogen-xhigh',
    'claude-opus-5-5-low',
    'claude-opus-5-5-medium',
    'claude-opus-5-5-high',
    'claude-sonnet-5-5-low',
    'claude-sonnet-5-5-medium',
    'claude-sonnet-5-5-high'
)

$targetPlanner = ''
$targetExecutor = ''

if (-not $Reset) {
    if ($Preset -eq 'custom') {
        if ([string]::IsNullOrWhiteSpace($Planner) -or [string]::IsNullOrWhiteSpace($Executor)) {
            Write-Host '[ERROR] -Preset custom requires both -Planner and -Executor.' -ForegroundColor Red
            throw 'Missing -Planner or -Executor for -Preset custom.'
        }
        $targetPlanner = $Planner.Trim()
        $targetExecutor = $Executor.Trim()
    } else {
        $base = $presetMap[$Preset]
        $targetPlanner = if ([string]::IsNullOrWhiteSpace($Planner)) { $base.Planner } else { $Planner.Trim() }
        $targetExecutor = if ([string]::IsNullOrWhiteSpace($Executor)) { $base.Executor } else { $Executor.Trim() }
    }

    if ($knownModels -notcontains $targetPlanner) {
        Write-Host "[WARN] Planner model '$targetPlanner' is not in the known agy 1.6.1 list; proceeding anyway." -ForegroundColor Yellow
    }
    if ($knownModels -notcontains $targetExecutor) {
        Write-Host "[WARN] Executor model '$targetExecutor' is not in the known agy 1.6.1 list; proceeding anyway." -ForegroundColor Yellow
    }
}

$defaultModelMap = @{
    'orchestrator-neon'   = 'gemini-pro-orchestrator-neon'
    'orchestrator-carbon' = 'gemini-pro-orchestrator'
}

if ([string]::IsNullOrWhiteSpace($CliSettingsPath)) {
    $CliSettingsPath = Join-Path $HOME '.gemini\antigravity-cli\settings.json'
}
if ([string]::IsNullOrWhiteSpace($OrcaSessionsDir) -and -not [string]::IsNullOrWhiteSpace($env:APPDATA)) {
    $OrcaSessionsDir = Join-Path $env:APPDATA 'orca\agy-sessions'
}

$targets = New-Object System.Collections.Generic.List[string]
if (-not $OrcaOnly) {
    $targets.Add($CliSettingsPath)
}
if (-not $CliOnly) {
    if ([string]::IsNullOrWhiteSpace($OrcaSessionsDir)) {
        Write-Host '[INFO] APPDATA is not set and -OrcaSessionsDir was omitted; skipping Orca sessions.'
    } elseif (-not (Test-Path -LiteralPath $OrcaSessionsDir -PathType Container)) {
        Write-Host "[INFO] Orca agy-sessions directory not found, skipping: $OrcaSessionsDir"
    } else {
        $sessionDirs = Get-ChildItem -LiteralPath $OrcaSessionsDir -Directory | Sort-Object Name
        if ($sessionDirs.Count -eq 0) {
            Write-Host "[INFO] No session subdirectories found under: $OrcaSessionsDir"
        }
        foreach ($dir in $sessionDirs) {
            $targets.Add((Join-Path $dir.FullName 'settings.json'))
        }
    }
}

if ($targets.Count -eq 0) {
    Write-Host '[INFO] No target settings.json files selected.'
    return
}

$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

Write-Host '=== Antigravity Orchestrator Setup ==='
if ($Reset) {
    Write-Host "Mode         : RESET (remove 'orchestrator' block)"
} else {
    Write-Host "Mode         : APPLY (preset=$Preset)"
    Write-Host "Planner      : $targetPlanner"
    Write-Host "Executor     : $targetExecutor"
}
Write-Host "DefaultModel : $DefaultModel"
Write-Host "DryRun       : $DryRun"
Write-Host "Targets      : $($targets.Count)"
Write-Host ''

$updatedCount = 0
$skippedCount = 0
$errorCount = 0

function Update-SettingsFile {
    param(
        [string]$Path
    )

    $exists = Test-Path -LiteralPath $Path -PathType Leaf
    $obj = $null

    if ($exists) {
        $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
        if ($raw.Length -gt 0 -and $raw[0] -eq [char]0xFEFF) {
            $raw = $raw.Substring(1)
        }
        if ([string]::IsNullOrWhiteSpace($raw)) {
            $obj = New-Object PSObject
        } else {
            try {
                $parsed = $raw | ConvertFrom-Json -ErrorAction Stop
            } catch {
                Write-Host "[ERROR] Failed to parse existing JSON (file left untouched): $Path" -ForegroundColor Red
                Write-Host "        $($_.Exception.Message)" -ForegroundColor Red
                return 'error'
            }
            if ($null -eq $parsed -or $parsed -isnot [System.Management.Automation.PSCustomObject]) {
                Write-Host "[ERROR] Root JSON value is not an object (file left untouched): $Path" -ForegroundColor Red
                return 'error'
            }
            $obj = $parsed
        }
    } else {
        if ($Reset) {
            Write-Host "[SKIP] File does not exist: $Path"
            return 'skip'
        }
        $obj = New-Object PSObject
    }

    $changed = $false

    if ($Reset) {
        if ($null -ne $obj.PSObject.Properties['orchestrator']) {
            $obj.PSObject.Properties.Remove('orchestrator')
            $changed = $true
        }
    } else {
        $orchValue = New-Object PSObject
        $orchValue | Add-Member -MemberType NoteProperty -Name 'planner' -Value $targetPlanner
        $orchValue | Add-Member -MemberType NoteProperty -Name 'executor' -Value $targetExecutor
        $obj | Add-Member -MemberType NoteProperty -Name 'orchestrator' -Value $orchValue -Force
        $changed = $true
    }

    if ($DefaultModel -eq 'clear') {
        if ($null -ne $obj.PSObject.Properties['model']) {
            $obj.PSObject.Properties.Remove('model')
            $changed = $true
        }
    } elseif ($DefaultModel -ne 'keep') {
        $modelSlug = $defaultModelMap[$DefaultModel]
        $obj | Add-Member -MemberType NoteProperty -Name 'model' -Value $modelSlug -Force
        $changed = $true
    }

    if (-not $changed) {
        Write-Host "[SKIP] No changes needed: $Path"
        return 'skip'
    }

    $jsonText = ConvertTo-Json -InputObject $obj -Depth 20
    try {
        $null = $jsonText | ConvertFrom-Json -ErrorAction Stop
    } catch {
        Write-Host "[ERROR] Self-validation failed for serialized JSON (file left untouched): $Path" -ForegroundColor Red
        return 'error'
    }

    if ($DryRun) {
        $verb = if ($exists) { 'update' } else { 'create' }
        Write-Host "[DRY-RUN] Would $verb : $Path" -ForegroundColor Cyan
        return 'updated'
    }

    $parentDir = Split-Path -Path $Path -Parent
    if (-not [string]::IsNullOrWhiteSpace($parentDir) -and -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }

    if ($exists -and -not $NoBackup) {
        $backupPath = "$Path.bak.$timestamp"
        Copy-Item -LiteralPath $Path -Destination $backupPath -Force
        Write-Host "[BACKUP] $backupPath"
    }

    [System.IO.File]::WriteAllText($Path, $jsonText + "`n", $utf8NoBom)
    Write-Host "[OK] Updated: $Path" -ForegroundColor Green
    return 'updated'
}

foreach ($target in $targets) {
    $result = Update-SettingsFile -Path $target
    switch ($result) {
        'updated' { $updatedCount++ }
        'skip'    { $skippedCount++ }
        'error'   { $errorCount++ }
    }
}

Write-Host ''
Write-Host "Summary: updated=$updatedCount, skipped=$skippedCount, errors=$errorCount"

if ($errorCount -gt 0) {
    throw "Completed with $errorCount error(s)."
}

if (-not $DryRun -and -not $SkipVerify) {
    $agyCmd = Get-Command agy -ErrorAction SilentlyContinue
    if ($null -ne $agyCmd) {
        Write-Host ''
        Write-Host '[VERIFY] Running agy startup check...'
        try {
            $verifyOutput = & $agyCmd.Source -p '/effort' --model gemini-pro-orchestrator-neon --output-format json 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Host '[VERIFY] agy accepted settings.json (exit 0).' -ForegroundColor Green
            } else {
                Write-Host "[WARN] agy check exited with code $LASTEXITCODE." -ForegroundColor Yellow
                if ($verifyOutput) {
                    Write-Host ($verifyOutput | Out-String).Trim()
                }
            }
        } catch {
            Write-Host "[WARN] agy check could not complete: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    } else {
        Write-Host ''
        Write-Host '[INFO] agy CLI not found in PATH; skipping runtime verification.'
    }
}

Write-Host ''
Write-Host 'Notes:'
Write-Host '  - Standalone agy CLI reads settings.json orchestrator planner/executor directly.'
Write-Host '  - Antigravity Desktop App stores its own values via Settings -> Models -> Orchestrator Settings.'
Write-Host '  - On agy 1.6.1 / Orca 1.4.314, Orca Chat (agy acp) uses fixed Orchestrator preset slots and ignores xhigh overrides; select standalone Gemini Neon / Helium + Extra or run agy in a terminal when true Extra High is required.'
