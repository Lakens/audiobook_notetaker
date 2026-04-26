param(
  [string]$AiTaskFolder = (Join-Path $env:USERPROFILE 'obsidian\09_audio_video_notes\AI_task'),
  [string]$TodoFile = (Join-Path $env:USERPROFILE 'obsidian\01 - Tasks\To-Do.md'),
  [string]$StatePath = (Join-Path $env:USERPROFILE 'obsidian\99 - System\ai_task_to_todo_state.json'),
  [string]$ClaudeModel = '',
  [switch]$ReprocessAll
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Log {
  param(
    [Parameter(Mandatory = $true)][string]$Level,
    [Parameter(Mandatory = $true)][string]$Message
  )

  $line = "[$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))] [$Level] $Message"
  Write-Host $line
}

function Ensure-Dir {
  param([Parameter(Mandatory = $true)][string]$Path)

  if (-not (Test-Path -LiteralPath $Path)) {
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
  }
}

function Load-State {
  param([Parameter(Mandatory = $true)][string]$Path)

  if (-not (Test-Path -LiteralPath $Path)) {
    return [pscustomobject]@{ processed = @() }
  }

  $raw = Get-Content -LiteralPath $Path -Raw -ErrorAction SilentlyContinue
  if ([string]::IsNullOrWhiteSpace($raw)) {
    return [pscustomobject]@{ processed = @() }
  }

  $parsed = $raw | ConvertFrom-Json
  if ($null -eq $parsed.processed) {
    $parsed | Add-Member -MemberType NoteProperty -Name processed -Value @()
  }

  return $parsed
}

function Save-State {
  param(
    [Parameter(Mandatory = $true)]$State,
    [Parameter(Mandatory = $true)][string]$Path
  )

  $dir = Split-Path -Parent $Path
  if (-not [string]::IsNullOrWhiteSpace($dir)) {
    Ensure-Dir -Path $dir
  }

  $json = $State | ConvertTo-Json -Depth 5
  Set-Content -LiteralPath $Path -Value $json -Encoding utf8
}

function Invoke-ClaudeForTaskLine {
  param(
    [Parameter(Mandatory = $true)][string]$SourcePath,
    [Parameter(Mandatory = $true)][string]$SourceText,
    [Parameter(Mandatory = $false)][string]$Model
  )

  # Strip YAML frontmatter from source text
  $transcriptBody = $SourceText -replace '(?s)^---.*?---\s*', ''
  $transcriptBody = $transcriptBody.Trim()

  $today = (Get-Date).ToString('yyyy-MM-dd')
  $taskPrompt = @"
You are converting a spoken transcript into a single Obsidian task line.
Today's date is $today.

Output EXACTLY ONE line in this format (Tasks plugin syntax):
- [ ] <task name> [hours:: <N>] PRIORITY:<level> SCHEDULED:<YYYY-MM-DD> DUE:<YYYY-MM-DD>

Use these ASCII placeholders (the script replaces them with the real emoji):
  PRIORITY:highest   → will become ⏫
  PRIORITY:high      → will become 🔼
  PRIORITY:medium    → (omit entirely — medium is the default, no emoji needed)
  PRIORITY:low       → will become 🔽
  PRIORITY:lowest    → will become ⏬
  SCHEDULED:YYYY-MM-DD  → will become ⏳ YYYY-MM-DD
  DUE:YYYY-MM-DD        → will become 📅 YYYY-MM-DD

Rules:
- Use the task name from the transcript (make it concise and actionable).
- Add [hours:: N] only if a duration is mentioned.
- Add PRIORITY:<level> only if urgency is clearly stated; omit if not mentioned.
- Add SCHEDULED:YYYY-MM-DD only if a scheduled/start date is mentioned.
- Add DUE:YYYY-MM-DD only if a deadline is mentioned (compute relative dates from today $today).
- Omit any placeholder that does not apply.
- Output nothing else — no explanation, no extra lines, no code fences.

TRANSCRIPT:
$transcriptBody
"@

  $tmpFile = [System.IO.Path]::GetTempFileName()
  try {
    [System.IO.File]::WriteAllText($tmpFile, $taskPrompt, [System.Text.Encoding]::UTF8)
    $claudeArgs = @('--print', '--input-format', 'text')
    if (-not [string]::IsNullOrWhiteSpace($Model)) {
      $claudeArgs = @('--model', $Model) + $claudeArgs
    }
    $output = Get-Content -LiteralPath $tmpFile -Raw | & claude @claudeArgs
  } finally {
    Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue
  }

  if ($LASTEXITCODE -ne 0) {
    throw "Claude CLI failed for '$SourcePath'."
  }

  if ([string]::IsNullOrWhiteSpace($output)) {
    throw "Claude CLI returned empty output for '$SourcePath'."
  }

  # Emoji map — built in PowerShell so the pipe never mangles them
  $emojiDue       = [char]::ConvertFromUtf32(0x1F4C5)  # 📅
  $emojiScheduled = [char]::ConvertFromUtf32(0x23F3)   # ⏳
  $emojiHighest   = [char]::ConvertFromUtf32(0x23EB)   # ⏫
  $emojiHigh      = [char]::ConvertFromUtf32(0x1F53C)  # 🔼
  $emojiLow       = [char]::ConvertFromUtf32(0x1F53D)  # 🔽
  $emojiLowest    = [char]::ConvertFromUtf32(0x23EC)   # ⏬

  # Extract the task line (first line starting with "- [ ]")
  $lines = $output -split "`n"
  foreach ($line in $lines) {
    $trimmed = $line.Trim()
    if ($trimmed.StartsWith('- [ ]')) {
      $trimmed = $trimmed -replace 'PRIORITY:highest',  $emojiHighest
      $trimmed = $trimmed -replace 'PRIORITY:high',     $emojiHigh
      $trimmed = $trimmed -replace 'PRIORITY:medium',   ''
      $trimmed = $trimmed -replace 'PRIORITY:low',      $emojiLow
      $trimmed = $trimmed -replace 'PRIORITY:lowest',   $emojiLowest
      $trimmed = $trimmed -replace 'SCHEDULED:',        "$emojiScheduled "
      $trimmed = $trimmed -replace 'DUE:',              "$emojiDue "
      return $trimmed.Trim()
    }
  }

  throw "Claude did not return a valid task line for '$SourcePath'. Output was: $output"
}

if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
  throw 'Claude CLI not found in PATH.'
}

Ensure-Dir -Path $AiTaskFolder
if (-not (Test-Path -LiteralPath $TodoFile)) {
  throw "To-Do file not found: $TodoFile"
}

$state = Load-State -Path $StatePath
$processedSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($p in @($state.processed)) {
  if (-not [string]::IsNullOrWhiteSpace([string]$p)) {
    [void]$processedSet.Add([string]$p)
  }
}

$sourceFiles = Get-ChildItem -LiteralPath $AiTaskFolder -File -Filter 'audio_note_*.md' |
  Sort-Object LastWriteTime

if (-not $sourceFiles) {
  Write-Log -Level 'INFO' -Message 'No AI_task transcript notes found.'
  exit 0
}

$created = 0
$skipped = 0
$failed = 0

foreach ($file in $sourceFiles) {
  $sourcePath = $file.FullName

  if ((-not $ReprocessAll) -and $processedSet.Contains($sourcePath)) {
    $skipped++
    Write-Log -Level 'INFO' -Message "Skipping already processed: $sourcePath"
    continue
  }

  try {
    $sourceText = Get-Content -LiteralPath $sourcePath -Raw -ErrorAction Stop
    if ([string]::IsNullOrWhiteSpace($sourceText)) {
      throw "Source file is empty: $sourcePath"
    }

    $taskLine = Invoke-ClaudeForTaskLine -SourcePath $sourcePath -SourceText $sourceText -Model $ClaudeModel

    # Append the task line to To-Do.md (explicit UTF-8 to preserve emoji)
    $appendText = "`n" + $taskLine
    [System.IO.File]::AppendAllText($TodoFile, $appendText, [System.Text.Encoding]::UTF8)

    [void]$processedSet.Add($sourcePath)
    $state.processed = @($processedSet)
    Save-State -State $state -Path $StatePath

    # Delete the source AI_task note now that the task is in To-Do.md
    Remove-Item -LiteralPath $sourcePath -Force
    Write-Log -Level 'INFO' -Message "Deleted source note: $sourcePath"

    $created++
    Write-Log -Level 'INFO' -Message "Appended task to To-Do.md: $taskLine"
  } catch {
    $failed++
    $msg = $_.Exception.Message
    if ([string]::IsNullOrWhiteSpace($msg)) {
      $msg = ($_ | Out-String).Trim()
    }
    Write-Log -Level 'ERROR' -Message "Failed for '$sourcePath': $msg"
  }
}

Write-Log -Level 'INFO' -Message "Done. Created=$created Skipped=$skipped Failed=$failed"
