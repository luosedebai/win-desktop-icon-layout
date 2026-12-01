<#
  桌面布局快照 — 记录 / 恢复桌面图标布局（最多 3 个版本）
  双击入口: 桌面布局快照.bat
  依赖: 同目录 DesktopLayout.ps1（全部 Win32 调用在那里）、layout_rules.json
  用法: -Action interactive(默认) | record | restore | list   -Slot <1..3>
#>
[CmdletBinding()]
param(
    [ValidateSet('interactive','record','restore','list')]
    [string]$Action = 'interactive',
    [int]$Slot = 0
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }

$Root      = $PSScriptRoot
$DeskPs1   = Join-Path $Root 'DesktopLayout.ps1'
$RulesFile = Join-Path $Root 'layout_rules.json'
$SlotDir   = Join-Path $Root 'snapshot\slots'
$MaxSlots  = 3

function Fail([string]$Message, [int]$Code = 1) {
    Write-Host ('[错误] ' + $Message) -ForegroundColor Red
    exit $Code
}

function Ask([string]$Prompt) {
    try {
        $a = Read-Host $Prompt
    } catch {
        Fail '当前环境不支持交互输入（非交互式会话）。请改用 -Action restore -Slot 1..3'
    }
    if ($null -eq $a) { return '' }
    return ([string]$a).Trim()
}

function IsSlotNumber([string]$Text, [int]$Max) {
    if ($Text -notmatch '^[0-9]+$') { return $false }
    $n = [int]$Text
    return (($n -ge 1) -and ($n -le $Max))
}

foreach ($need in @($DeskPs1, $RulesFile)) {
    if (-not (Test-Path -LiteralPath $need -PathType Leaf)) { Fail ('缺少依赖文件: ' + $need) }
}
if (-not (Test-Path -LiteralPath $SlotDir -PathType Container)) {
    New-Item -ItemType Directory -Path $SlotDir -Force | Out-Null
}

function Get-Slots {
    $list = @()
    Get-ChildItem -LiteralPath $SlotDir -Filter '布局-*.json' -File -ErrorAction SilentlyContinue | ForEach-Object {
        $mt = $_.LastWriteTime
        $savedAt = $mt
        $cnt = 0; $cw = 0; $ch = 0
        try {
            $o = [IO.File]::ReadAllText($_.FullName, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($o.savedAt) { $savedAt = [datetime]::ParseExact([string]$o.savedAt, 'yyyy-MM-dd HH:mm:ss', $null) }
            $cnt = [int]$o.count
            $cw = [int]$o.clientW
            $ch = [int]$o.clientH
        } catch {
            $savedAt = $mt
        }
        $list += [pscustomobject]@{
            Path = $_.FullName; Name = $_.Name; SavedAt = $savedAt
            Count = $cnt; W = $cw; H = $ch
        }
    }
    return @($list | Sort-Object -Property SavedAt -Descending)
}

function Show-Slots($slots) {
    $arr = @($slots)
    if ($arr.Count -eq 0) { Write-Host '还没有任何存档。' -ForegroundColor Yellow; return }
    Write-Host ''
    Write-Host '已存版本（新的在前）:' -ForegroundColor Cyan
    $i = 0
    foreach ($s in $arr) {
        $i++
        Write-Host ('  [' + $i + '] ' + $s.SavedAt.ToString('yyyy-MM-dd HH:mm:ss') + '   图标 ' + $s.Count + ' 个   屏幕 ' + $s.W + 'x' + $s.H)
    }
}

function Invoke-Record {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('desk-dump-' + [guid]::NewGuid().ToString('N') + '.json')
    try {
        & $DeskPs1 -Mode dump -Out $tmp | Out-Null
    } catch {
        Fail ('捕获失败: ' + $_.Exception.Message)
    }
    if (-not (Test-Path -LiteralPath $tmp -PathType Leaf)) { Fail '捕获失败: _desk.ps1 没有产出快照文件' }
    $raw = [IO.File]::ReadAllText($tmp)
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue

    $o = $null
    try { $o = $raw | ConvertFrom-Json } catch { Fail '捕获失败: 快照 JSON 无法解析' }
    if (@($o.PSObject.Properties.Name) -contains 'error') {
        Fail ('捕获失败: ' + $o.error + ' —— 把桌面露出来再试（Win+D）')
    }
    if ([int]$o.count -le 0) { Fail '捕获失败: 读到 0 个桌面图标，拒绝保存空快照' }

    $items = @()
    foreach ($it in @($o.items)) {
        $items += [ordered]@{ name = [string]$it.name; x = [int]$it.x; y = [int]$it.y }
    }

    $now = Get-Date
    $rec = [ordered]@{
        savedAt     = $now.ToString('yyyy-MM-dd HH:mm:ss')
        count       = [int]$o.count
        clientW     = [int]$o.clientW
        clientH     = [int]$o.clientH
        autoArrange = [bool]$o.autoArrange
        items       = $items
    }

    $ts = $now.ToString('yyyyMMdd-HHmmss')
    $path = Join-Path $SlotDir ('布局-' + $ts + '.json')
    $n = 2
    while (Test-Path -LiteralPath $path) {
        $path = Join-Path $SlotDir ('布局-' + $ts + '-' + $n + '.json')
        $n++
    }
    $enc = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($path, ($rec | ConvertTo-Json -Depth 5), $enc)

    Write-Host ''
    Write-Host ('已记录当前布局 —— ' + $rec.savedAt + ' | 图标 ' + $rec.count + ' 个 | 屏幕 ' + $rec.clientW + 'x' + $rec.clientH) -ForegroundColor Green
    Write-Host ('存档文件: ' + (Split-Path -Path $path -Leaf)) -ForegroundColor DarkGray

    $slots = @(Get-Slots)
    if ($slots.Count -gt $MaxSlots) {
        $drop = @($slots | Select-Object -Skip $MaxSlots)
        foreach ($d in $drop) { Remove-Item -LiteralPath $d.Path -Force -ErrorAction SilentlyContinue }
        Write-Host ('只保留最新 ' + $MaxSlots + ' 个版本，已删除最旧的: ' + (($drop | ForEach-Object { $_.Name }) -join ', ')) -ForegroundColor DarkGray
    }
    Write-Host ('当前共 ' + @(Get-Slots).Count + '/' + $MaxSlots + ' 个版本。') -ForegroundColor DarkGray
    return $path
}

function Invoke-Restore([int]$index) {
    $slots = @(Get-Slots)
    if ($slots.Count -eq 0) { Fail '还没有任何存档，先记录一次' }
    if ($index -lt 1 -or $index -gt $slots.Count) { Fail ('版本号超出范围: ' + $index) }
    $snap = $slots[$index - 1]

    $stamp  = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $report = Join-Path $Root ('snapshot\restore_result_' + $stamp + '.json')
    Write-Host ''
    Write-Host ('正在恢复 ' + $snap.SavedAt.ToString('yyyy-MM-dd HH:mm:ss') + ' 的布局（' + $snap.Count + ' 个图标）...') -ForegroundColor Cyan

    try {
        & $DeskPs1 -Mode restore -Plan $snap.Path -Rules $RulesFile -Out $report | Out-Null
    } catch {
        Write-Host ('恢复调用报错: ' + $_.Exception.Message) -ForegroundColor Yellow
    }
    if (-not (Test-Path -LiteralPath $report -PathType Leaf)) { Fail '恢复失败: 没有拿到结果文件' 2 }

    $r = [IO.File]::ReadAllText($report, [Text.Encoding]::UTF8) | ConvertFrom-Json
    Write-Host ('结果: verified=' + $r.verified + '  归位=' + $r.restored + '/' + $r.totalOnDesktop + '  轮次=' + $r.rounds + '  未归位=' + $r.remaining)
    if (@($r.parked).Count -gt 0)  { Write-Host ('快照里没有的新图标（已放到右侧空位）: ' + (@($r.parked) -join ', ')) -ForegroundColor DarkGray }
    if (@($r.missing).Count -gt 0) { Write-Host ('快照里有、现在已不存在的图标: ' + (@($r.missing) -join ', ')) -ForegroundColor DarkGray }
    foreach ($w in @($r.warnings)) { Write-Host ('提示: ' + $w) -ForegroundColor Yellow }

    if ($r.verified -ne $true) {
        Write-Host '有图标没回到原位：先把桌面露出来（Win+D）再跑一次；仍不行把 snapshot 里的 restore_result_*.json 发我。' -ForegroundColor Yellow
        exit 2
    }
    Write-Host '恢复完成，已逐个核对到位。' -ForegroundColor Green
}

switch ($Action) {
    'record' {
        Invoke-Record | Out-Null
    }
    'list' {
        Show-Slots @(Get-Slots)
    }
    'restore' {
        $slots = @(Get-Slots)
        Show-Slots $slots
        if ($slots.Count -eq 0) { Fail '还没有任何存档，先记录一次' }
        $idx = $Slot
        if ($idx -le 0) {
            $ans = Ask ('输入要恢复的版本号 1-' + $slots.Count + '（直接回车 = 不恢复，退出）')
            if (-not (IsSlotNumber $ans $slots.Count)) { Write-Host '已取消，桌面未改动。' -ForegroundColor DarkGray; exit 0 }
            $idx = [int]$ans
        }
        Invoke-Restore $idx
    }
    default {
        Invoke-Record | Out-Null
        $slots = @(Get-Slots)
        Show-Slots $slots
        $ans = Ask ('要恢复到哪个版本？输入编号 1-' + $slots.Count + '（直接回车 = 不恢复，退出）')
        if (IsSlotNumber $ans $slots.Count) {
            Invoke-Restore ([int]$ans)
        } else {
            Write-Host '桌面保持现状，未做恢复。' -ForegroundColor DarkGray
        }
    }
}
