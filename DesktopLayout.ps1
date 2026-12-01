param([string]$Mode = 'dump', [string]$Plan = '', [string]$Out = '', [string]$Rules = '')
$ErrorActionPreference = 'Stop'
$Utf8 = New-Object Text.UTF8Encoding($false)
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public static class Desk {
  const int LVM_GETITEMCOUNT = 0x1004;
  const int LVM_SETITEMPOSITION = 0x100F;
  const int LVM_GETITEMPOSITION = 0x1010;
  const int LVM_GETITEMTEXTW = 0x1073;

  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct LVITEM {
    public uint mask; public int iItem; public int iSubItem;
    public uint state; public uint stateMask;
    public IntPtr pszText; public int cchTextMax; public int iImage;
    public IntPtr lParam; public int iIndent; public int iGroupId;
    public uint cColumns; public IntPtr puColumns; public IntPtr piColFmt; public int iGroup;
  }

  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string c, string n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr p, IntPtr c, string cls, string n);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint a, bool i, uint pid);
  [DllImport("kernel32.dll")] static extern IntPtr VirtualAllocEx(IntPtr p, IntPtr a, IntPtr s, uint t, uint pr);
  [DllImport("kernel32.dll")] static extern bool VirtualFreeEx(IntPtr p, IntPtr a, IntPtr s, uint t);
  [DllImport("kernel32.dll")] static extern bool WriteProcessMemory(IntPtr p, IntPtr a, byte[] b, IntPtr s, out IntPtr w);
  [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr p, IntPtr a, byte[] b, IntPtr s, out IntPtr r);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

  public static IntPtr FindLV() {
    IntPtr pm = FindWindow("Progman", null);
    IntPtr dv = FindWindowEx(pm, IntPtr.Zero, "SHELLDLL_DefView", null);
    if (dv == IntPtr.Zero) {
      IntPtr found = IntPtr.Zero;
      EnumWindows(delegate(IntPtr h, IntPtr l) {
        IntPtr d = FindWindowEx(h, IntPtr.Zero, "SHELLDLL_DefView", null);
        if (d != IntPtr.Zero) { found = d; return false; }
        return true;
      }, IntPtr.Zero);
      dv = found;
    }
    if (dv == IntPtr.Zero) return IntPtr.Zero;
    return FindWindowEx(dv, IntPtr.Zero, "SysListView32", null);
  }

  static string Esc(string s) {
    return s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", " ").Replace("\n", " ").Replace("\t", " ");
  }

  public static int Style() {
    SetProcessDPIAware();
    IntPtr lv = FindLV();
    if (lv == IntPtr.Zero) return -1;
    return GetWindowLong(lv, -16);
  }

  public static int ClearAutoArrange() {
    SetProcessDPIAware();
    IntPtr lv = FindLV();
    if (lv == IntPtr.Zero) return -1;
    int s = GetWindowLong(lv, -16);
    s = s & ~0x0100;
    SetWindowLong(lv, -16, s);
    return GetWindowLong(lv, -16);
  }

  public static string Dump() {
    SetProcessDPIAware();
    IntPtr lv = FindLV();
    if (lv == IntPtr.Zero) return "{\"error\":\"listview not found\"}";
    int n = (int)SendMessage(lv, LVM_GETITEMCOUNT, IntPtr.Zero, IntPtr.Zero);
    RECT rc; GetClientRect(lv, out rc);
    int style = GetWindowLong(lv, -16);
    uint pid; GetWindowThreadProcessId(lv, out pid);
    IntPtr hp = OpenProcess(0x0438, false, pid);
    int szItem = Marshal.SizeOf(typeof(LVITEM));
    IntPtr remote = VirtualAllocEx(hp, IntPtr.Zero, (IntPtr)8192, 0x3000, 0x04);
    IntPtr textAddr = (IntPtr)(remote.ToInt64() + 2048);
    IntPtr posAddr = (IntPtr)(remote.ToInt64() + 4096);
    StringBuilder sb = new StringBuilder();
    sb.Append("{\"count\":").Append(n);
    sb.Append(",\"clientW\":").Append(rc.Right - rc.Left).Append(",\"clientH\":").Append(rc.Bottom - rc.Top);
    sb.Append(",\"style\":").Append(style);
    sb.Append(",\"autoArrange\":").Append(((style & 0x0100) != 0) ? "true" : "false");
    sb.Append(",\"items\":[");
    for (int i = 0; i < n; i++) {
      LVITEM it = new LVITEM();
      it.iSubItem = 0; it.pszText = textAddr; it.cchTextMax = 260;
      IntPtr lp = Marshal.AllocHGlobal(szItem);
      Marshal.StructureToPtr(it, lp, false);
      byte[] buf = new byte[szItem];
      Marshal.Copy(lp, buf, 0, szItem);
      Marshal.FreeHGlobal(lp);
      IntPtr wrote, rd;
      WriteProcessMemory(hp, remote, buf, (IntPtr)szItem, out wrote);
      SendMessage(lv, LVM_GETITEMTEXTW, (IntPtr)i, remote);
      byte[] tb = new byte[520];
      ReadProcessMemory(hp, textAddr, tb, (IntPtr)520, out rd);
      string name = Encoding.Unicode.GetString(tb);
      int z = name.IndexOf('\0');
      if (z >= 0) name = name.Substring(0, z);
      SendMessage(lv, LVM_GETITEMPOSITION, (IntPtr)i, posAddr);
      byte[] pb = new byte[8];
      ReadProcessMemory(hp, posAddr, pb, (IntPtr)8, out rd);
      int x = BitConverter.ToInt32(pb, 0), y = BitConverter.ToInt32(pb, 4);
      if (i > 0) sb.Append(",");
      sb.Append("{\"i\":").Append(i).Append(",\"name\":\"").Append(Esc(name)).Append("\"");
      sb.Append(",\"x\":").Append(x).Append(",\"y\":").Append(y).Append("}");
    }
    sb.Append("]}");
    VirtualFreeEx(hp, remote, IntPtr.Zero, 0x8000);
    CloseHandle(hp);
    return sb.ToString();
  }

  public static int SetPos(int index, int x, int y) {
    IntPtr lv = FindLV();
    if (lv == IntPtr.Zero) return -1;
    IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
    SendMessage(lv, LVM_SETITEMPOSITION, (IntPtr)index, lp);
    return 0;
  }
}
'@
function Write-Text([string]$p, [string]$s) { [IO.File]::WriteAllText($p, $s, $Utf8) }
$X0 = 25; $Y0 = 2; $COLW = 115; $ROWH = 147; $ROWS = 9
if ($Rules -and (Test-Path -LiteralPath $Rules)) {
  $r = Get-Content -LiteralPath $Rules -Raw -Encoding UTF8 | ConvertFrom-Json
  $X0 = [int]$r.grid.x0; $Y0 = [int]$r.grid.y0; $COLW = [int]$r.grid.colW; $ROWH = [int]$r.grid.rowH; $ROWS = [int]$r.grid.rows
}

# ---------- dump ----------
if ($Mode -eq 'dump') {
  $j = [Desk]::Dump()
  if ($Out) { Write-Text $Out $j } else { $j }
  return
}

# ---------- shared: converge to a desired map ----------
function Converge($desired, [int]$maxRounds = 12) {
  $rounds = 0; $sent = 0
  for ($round = 1; $round -le $maxRounds; $round++) {
    $rounds = $round
    $dump = [Desk]::Dump() | ConvertFrom-Json
    $todo = @()
    foreach ($it in @($dump.items)) {
      $k = [string]$it.name
      if (-not $desired.ContainsKey($k)) { continue }
      $t = $desired[$k]
      if ([int]$it.x -ne [int]$t.x -or [int]$it.y -ne [int]$t.y) { $todo += ,@([int]$it.i, $t) }
    }
    if ($todo.Count -eq 0) { break }
    foreach ($pair in $todo) {
      [void][Desk]::SetPos($pair[0], [int]$pair[1].x, [int]$pair[1].y)
      $sent++
      Start-Sleep -Milliseconds 20
    }
    Start-Sleep -Milliseconds 350
  }
  $final = [Desk]::Dump() | ConvertFrom-Json
  $bad = 0
  foreach ($it in @($final.items)) {
    $k = [string]$it.name
    if (-not $desired.ContainsKey($k)) { continue }
    $t = $desired[$k]
    if ([int]$it.x -ne [int]$t.x -or [int]$it.y -ne [int]$t.y) { $bad++ }
  }
  return [pscustomobject]@{ rounds = $rounds; sent = $sent; remaining = $bad; dump = $final }
}

# ---------- apply (strict: only named targets, no parking) ----------
if ($Mode -eq 'apply') {
  $raw = Get-Content -LiteralPath $Plan -Raw -Encoding UTF8 | ConvertFrom-Json
  if ($raw -is [System.Array]) { $entries = $raw } else { $entries = @($raw.items) }
  $desired = @{}
  foreach ($e in $entries) { $desired[[string]$e.name] = [pscustomobject]@{ x = [int]$e.x; y = [int]$e.y } }
  $r = Converge $desired 12
  $js = ([ordered]@{ applied = $r.sent; rounds = $r.rounds; remaining = $r.remaining; total = $entries.Count } | ConvertTo-Json -Depth 3)
  if ($Out) { Write-Text $Out $js } else { $js }
  return
}

# ---------- restore (robust: any desktop state, any resolution, new/missing icons) ----------
if ($Mode -eq 'restore') {
  $snap = Get-Content -LiteralPath $Plan -Raw -Encoding UTF8 | ConvertFrom-Json
  if ($snap -is [System.Array]) { $snapItems = $snap; $snapW = 0; $snapH = 0 }
  else { $snapItems = @($snap.items); $snapW = [int]$snap.clientW; $snapH = [int]$snap.clientH }

  $warn = @()
  # 1) make sure auto-arrange is off, otherwise every write is undone by the shell
  $st = [Desk]::Style()
  $aaOff = $true
  if ($st -lt 0) { $warn += 'listview not found' }
  elseif (($st -band 0x0100) -ne 0) {
    [void][Desk]::ClearAutoArrange()
    Start-Sleep -Milliseconds 300
    $st2 = [Desk]::Style()
    if (($st2 -band 0x0100) -ne 0) { $aaOff = $false; $warn += 'auto-arrange is ON and could not be cleared (right-click desktop > View > uncheck Auto arrange)' }
  }

  # 2) current state + resolution scaling
  $cur = [Desk]::Dump() | ConvertFrom-Json
  $curW = [int]$cur.clientW; $curH = [int]$cur.clientH
  $scale = 1.0
  if ($snapW -gt 0 -and $snapH -gt 0 -and ($curW -ne $snapW -or $curH -ne $snapH)) {
    $scale = [Math]::Min(($curW / [double]$snapW), ($curH / [double]$snapH))
    if ([Math]::Abs($scale - 1.0) -lt 0.02) { $scale = 1.0 }
    $warn += ('resolution changed {0}x{1} -> {2}x{3}, scaling by {4:N3}' -f $snapW, $snapH, $curW, $curH, $scale)
  }

  # 3) build desired positions for saved icons
  $desired = @{}
  $maxX = 0; $maxY = 0
  foreach ($s in $snapItems) {
    $x = [int][Math]::Round(([double]$s.x) * $scale)
    $y = [int][Math]::Round(([double]$s.y) * $scale)
    if ($x + 100 -gt $curW) { $x = [Math]::Max(0, $curW - 105) }
    if ($y + 130 -gt $curH) { $y = [Math]::Max(0, $curH - 135) }
    if ($x -lt 0) { $x = 0 }
    if ($y -lt 0) { $y = 0 }
    $desired[[string]$s.name] = [pscustomobject]@{ x = $x; y = $y }
    if ($x -gt $maxX) { $maxX = $x }
    if ($y -gt $maxY) { $maxY = $y }
  }

  # 4) unknown (newly added / renamed) icons get parked in free columns AFTER the saved layout
  $curNames = @($cur.items | ForEach-Object { [string]$_.name })
  $extras = @($curNames | Where-Object { -not $desired.ContainsKey($_) } | Sort-Object)
  $missing = @($desired.Keys | Where-Object { $curNames -notcontains $_ } | Sort-Object)
  $parkCol = [int][Math]::Floor(($maxX - $X0) / $COLW) + 2
  $slot = 0
  $parked = @()
  $overflow = @()
  foreach ($n in $extras) {
    $c = $parkCol + [int][Math]::Floor($slot / $ROWS)
    $row = $slot % $ROWS
    $x = $X0 + $c * $COLW
    $y = $Y0 + $row * $ROWH
    if ($x + 100 -gt $curW) { $x = [Math]::Max(0, $curW - 105); $overflow += $n }
    $desired[$n] = [pscustomobject]@{ x = $x; y = $y }
    $parked += $n
    $slot++
  }

  # 5) converge and verify
  $r = Converge $desired 12
  $verified = ($r.remaining -eq 0)
  if (-not $verified) { $warn += ('{0} icons still off target after {1} rounds' -f $r.remaining, $r.rounds) }

  $res = [ordered]@{
    verified = $verified
    restored = ($curNames.Count - $extras.Count)
    totalOnDesktop = $curNames.Count
    parked = $parked
    missing = $missing
    overflow = $overflow
    scale = [Math]::Round($scale, 3)
    autoArrangeOff = $aaOff
    rounds = $r.rounds
    remaining = $r.remaining
    warnings = $warn
  }
  $js = $res | ConvertTo-Json -Depth 4
  if ($Out) { Write-Text $Out $js } else { $js }
  if (-not $verified) { exit 2 }
  return
}

throw ('unknown mode: ' + $Mode)