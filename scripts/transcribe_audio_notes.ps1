param(
  [string[]]$AudioFolders = @(
    (Join-Path $env:USERPROFILE 'obsidian\09_audio_video_notes\audio_notes'),
    (Join-Path $env:USERPROFILE 'obsidian\09_audio_video_notes\AI_task')
  ),
  [string]$WhisperModel = 'base',
  [int]$OllamaStartupTimeoutSeconds = 60,
  [string]$LogPath = '',
  [switch]$ReprocessAll
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (Get-Variable -Name PSNativeCommandUseErrorActionPreference -ErrorAction SilentlyContinue) {
  $PSNativeCommandUseErrorActionPreference = $false
}

function Write-Log {
  param(
    [Parameter(Mandatory = $true)][string]$Level,
    [Parameter(Mandatory = $true)][string]$Message
  )

  $line = "[$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))] [$Level] $Message"
  Write-Host $line

  if (-not [string]::IsNullOrWhiteSpace($script:ResolvedLogPath)) {
    Add-Content -LiteralPath $script:ResolvedLogPath -Value $line -Encoding utf8
  }
}

function Test-OllamaReady {
  try {
    $null = Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/tags' -Method Get -TimeoutSec 2
    return $true
  } catch {
    return $false
  }
}

function Start-OllamaIfNeeded {
  if (Test-OllamaReady) {
    Write-Log -Level 'INFO' -Message 'Ollama is already running.'
    return
  }

  Write-Log -Level 'INFO' -Message 'Ollama is not running. Starting ollama serve...'
  Start-Process -FilePath 'ollama' -ArgumentList 'serve' -WindowStyle Hidden | Out-Null

  $deadline = (Get-Date).AddSeconds($OllamaStartupTimeoutSeconds)
  do {
    Start-Sleep -Seconds 2
    if (Test-OllamaReady) {
      Write-Log -Level 'INFO' -Message 'Ollama is ready.'
      return
    }
  } while ((Get-Date) -lt $deadline)

  throw "Ollama did not become ready within $OllamaStartupTimeoutSeconds seconds."
}

function Get-TranscriptFromOllama {
  param(
    [Parameter(Mandatory = $true)][string]$AudioPath,
    [Parameter(Mandatory = $true)][string]$Model
  )

  $prompt = @"
Transcribe the speech in this audio file.
Audio file path: $AudioPath

Return only the plain transcript text. No headings, no commentary.
"@

  $result = & ollama run $Model $prompt 2>&1 | Out-String
  if ($LASTEXITCODE -ne 0) {
    throw "ollama run failed for '$AudioPath'. Output: $result"
  }

  $trimmed = $result.Trim()
  if ([string]::IsNullOrWhiteSpace($trimmed)) {
    throw "Empty transcript returned for '$AudioPath'."
  }

  return $trimmed
}

function Get-TranscriptFromWhisperCli {
  param(
    [Parameter(Mandatory = $true)][string]$AudioPath,
    [Parameter(Mandatory = $true)][string]$Model
  )

  $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("audio_note_transcribe_" + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

  $succeeded = $false
  try {
    $stderrPath = Join-Path $tmpDir 'whisper_stderr.txt'
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
      & whisper $AudioPath --model $Model --task transcribe --fp16 False --output_dir $tmpDir --output_format txt --verbose False 2> $stderrPath | Out-Null
    } finally {
      $ErrorActionPreference = $prevEap
    }

    $stem = [System.IO.Path]::GetFileNameWithoutExtension($AudioPath)
    $txtPath = Join-Path $tmpDir ($stem + '.txt')
    if (-not (Test-Path -LiteralPath $txtPath)) {
      $fallbackTxt = Get-ChildItem -LiteralPath $tmpDir -Filter '*.txt' -File -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($fallbackTxt) {
        $txtPath = $fallbackTxt.FullName
      } else {
        $tmpFiles = (Get-ChildItem -LiteralPath $tmpDir -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name) -join ', '
        $stderr = ''
        if (Test-Path -LiteralPath $stderrPath) {
          $stderr = (Get-Content -LiteralPath $stderrPath -Raw -ErrorAction SilentlyContinue)
        }
        throw "whisper CLI did not produce a transcript file for '$AudioPath'. TempDir='$tmpDir'. Files='$tmpFiles'. Stderr: $stderr"
      }
    }

    $rawTranscript = Get-Content -LiteralPath $txtPath -Raw -ErrorAction SilentlyContinue
    if ($null -eq $rawTranscript) {
      $transcript = '(No speech detected.)'
    } else {
      $transcript = $rawTranscript.Trim()
      if ([string]::IsNullOrWhiteSpace($transcript)) {
        $transcript = '(No speech detected.)'
      }
    }

    $succeeded = $true

    return $transcript
  } finally {
    if ($succeeded -and (Test-Path -LiteralPath $tmpDir)) {
      Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
}

function Write-TranscriptMarkdown {
  param(
    [Parameter(Mandatory = $true)][string]$AudioPath,
    [Parameter(Mandatory = $true)][string]$Transcript,
    [Parameter(Mandatory = $true)][string]$DestinationPath,
    [Parameter(Mandatory = $true)][string]$Model
  )

  $audioName = [System.IO.Path]::GetFileName($AudioPath)
  $stem = [System.IO.Path]::GetFileNameWithoutExtension($AudioPath)
  $timestamp = (Get-Date).ToString('o')

  $content = @"
---
source_audio: "$audioName"
transcribed_at: "$timestamp"
model: "$Model"
---

# $stem

$Transcript
"@

  Set-Content -Path $DestinationPath -Value $content -Encoding utf8
}

if (-not $AudioFolders -or $AudioFolders.Count -eq 0) {
  throw 'At least one audio folder must be provided via -AudioFolders.'
}

$normalizedFolders = @()
foreach ($folder in $AudioFolders) {
  if ([string]::IsNullOrWhiteSpace($folder)) {
    continue
  }

  if (-not (Test-Path -LiteralPath $folder)) {
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
  }

  $normalizedFolders += (Resolve-Path -LiteralPath $folder).Path
}

if ($normalizedFolders.Count -eq 0) {
  throw 'No valid audio folders were found or created.'
}

if ([string]::IsNullOrWhiteSpace($LogPath)) {
  $script:ResolvedLogPath = Join-Path $normalizedFolders[0] 'transcribe_audio_notes.log'
} else {
  $script:ResolvedLogPath = $LogPath
}

$logDir = Split-Path -Parent $script:ResolvedLogPath
if ($logDir -and -not (Test-Path -LiteralPath $logDir)) {
  New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}

Write-Log -Level 'INFO' -Message "Audio folders: $($normalizedFolders -join '; ')"
Write-Log -Level 'INFO' -Message "Model: $WhisperModel"
Write-Log -Level 'INFO' -Message "Log path: $script:ResolvedLogPath"

$script:Backend = ''
if (Get-Command whisper -ErrorAction SilentlyContinue) {
  $script:Backend = 'whisper-cli'
  Write-Log -Level 'INFO' -Message 'Backend: whisper CLI'
} elseif (Get-Command ollama -ErrorAction SilentlyContinue) {
  $script:Backend = 'ollama'
  Write-Log -Level 'INFO' -Message 'Backend: ollama'
  Start-OllamaIfNeeded

  try {
    $null = & ollama show $WhisperModel 2>$null
    if ($LASTEXITCODE -ne 0) {
      Write-Log -Level 'WARN' -Message "Model '$WhisperModel' was not found locally. Run: ollama pull $WhisperModel"
    }
  } catch {
    Write-Log -Level 'WARN' -Message "Could not verify model '$WhisperModel'."
  }
} else {
  throw 'No transcription backend found. Install Python whisper CLI or Ollama.'
}

$audioFiles = foreach ($folder in $normalizedFolders) {
  Get-ChildItem -LiteralPath $folder -File |
    Where-Object {
      $_.Name -like 'audio_note_*' -and
      $_.Extension -match '^\.(m4a|mp3|wav|aac|ogg|opus|flac)$'
    }
}

$audioFiles = $audioFiles | Sort-Object LastWriteTime

if (-not $audioFiles) {
  Write-Log -Level 'INFO' -Message 'No audio note files found.'
  exit 0
}

$processed = 0
$skipped = 0
$failed = 0

foreach ($file in $audioFiles) {
  $stem = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
  $mdPath = Join-Path $file.DirectoryName ($stem + '.md')

  if ((-not $ReprocessAll) -and (Test-Path -LiteralPath $mdPath)) {
    $skipped++
    Write-Log -Level 'INFO' -Message "Skipping existing transcript: $mdPath"
    continue
  }

  try {
    Write-Log -Level 'INFO' -Message "Transcribing: $($file.FullName)"
    if ($script:Backend -eq 'whisper-cli') {
      $transcript = Get-TranscriptFromWhisperCli -AudioPath $file.FullName -Model $WhisperModel
    } else {
      $transcript = Get-TranscriptFromOllama -AudioPath $file.FullName -Model $WhisperModel
    }
    Write-TranscriptMarkdown -AudioPath $file.FullName -Transcript $transcript -DestinationPath $mdPath -Model $WhisperModel

    # Delete source audio only after transcript has been saved successfully.
    try {
      Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
      Write-Log -Level 'INFO' -Message "Deleted source audio: $($file.FullName)"
    } catch {
      Write-Log -Level 'WARN' -Message "Transcript saved but could not delete source audio '$($file.FullName)': $($_.Exception.Message)"
    }

    $processed++
    Write-Log -Level 'INFO' -Message "Saved: $mdPath"
  } catch {
    $failed++
    $msg = $_.Exception.Message
    if ([string]::IsNullOrWhiteSpace($msg)) {
      $msg = ($_ | Out-String).Trim()
    }
    Write-Log -Level 'ERROR' -Message "Failed for '$($file.FullName)': $msg"
  }
}

Write-Log -Level 'INFO' -Message "Done. Processed=$processed Skipped=$skipped Failed=$failed"
