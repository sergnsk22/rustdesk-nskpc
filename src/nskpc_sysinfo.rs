//! NSKPC-Remote: сбор характеристик ПК, SMART дисков и живой телеметрии (CPU/RAM/HDD).
//!
//! Работает без добавления новых крейтов в Cargo.toml (сохраняя сборку `--locked`):
//! - Живая телеметрия на Windows: прямые WinAPI (GetSystemTimes, GlobalMemoryStatusEx) и
//!   динамически загружаемый pdh.dll (`\PhysicalDisk(_Total)\% Disk Time`), без подпроцессов.
//! - Подробные характеристики и SMART на Windows: единичный запуск скрытого PowerShell
//!   (CREATE_NO_WINDOW + -EncodedCommand) с таймаутом 15 сек и чистым WinAPI/реестр фолбэком.

use std::time::{SystemTime, UNIX_EPOCH};

pub const KEY_SYSINFO_REQ: &str = "nskpc:sysinfo_req";
pub const KEY_SYSINFO_RESP: &str = "nskpc:sysinfo";
pub const KEY_TELEMETRY_REQ: &str = "nskpc:telemetry_req";
pub const KEY_TELEMETRY_RESP: &str = "nskpc:telemetry";

fn unix_now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

pub fn collect_telemetry_json() -> String {
    #[cfg(target_os = "windows")]
    {
        win_impl::collect_telemetry_json()
    }
    #[cfg(target_os = "linux")]
    {
        linux_impl::collect_telemetry_json()
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux")))]
    {
        serde_json::json!({
            "cpu": 0,
            "ram": 0,
            "ram_used_mb": 0,
            "ram_total_mb": 0,
            "hdd": 0,
            "ts": unix_now_secs(),
        })
        .to_string()
    }
}

pub fn collect_sysinfo_json() -> String {
    #[cfg(target_os = "windows")]
    {
        win_impl::collect_sysinfo_json()
    }
    #[cfg(not(target_os = "windows"))]
    {
        other_impl::collect_sysinfo_json()
    }
}

#[cfg(target_os = "windows")]
mod win_impl {
    use super::unix_now_secs;
    use hbb_common::base64::{engine::general_purpose::STANDARD, Engine as _};
    use serde_json::{json, Map, Value};
    use std::{
        ffi::c_void,
        mem::size_of,
        os::windows::process::CommandExt,
        process::{Command, Stdio},
        ptr::{null, null_mut},
        sync::{Mutex, OnceLock},
        thread,
        time::{Duration, Instant},
    };
    use winapi::um::libloaderapi::{GetProcAddress, LoadLibraryA};
    use winreg::{enums::HKEY_LOCAL_MACHINE, RegKey};

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const DRIVE_FIXED: u32 = 3;
    const PDH_FMT_DOUBLE: u32 = 0x0000_0200;

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct FileTime {
        low: u32,
        high: u32,
    }

    impl FileTime {
        #[inline]
        fn to_u64(self) -> u64 {
            ((self.high as u64) << 32) | (self.low as u64)
        }
    }

    #[repr(C)]
    struct MemoryStatusEx {
        dw_length: u32,
        dw_memory_load: u32,
        ull_total_phys: u64,
        ull_avail_phys: u64,
        ull_total_page_file: u64,
        ull_avail_page_file: u64,
        ull_total_virtual: u64,
        ull_avail_virtual: u64,
        ull_avail_extended_virtual: u64,
    }

    #[repr(C)]
    struct PdhFmtCounterValueDouble {
        c_status: u32,
        double_value: f64,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn GetSystemTimes(
            lp_idle_time: *mut FileTime,
            lp_kernel_time: *mut FileTime,
            lp_user_time: *mut FileTime,
        ) -> i32;
        fn GlobalMemoryStatusEx(lp_buffer: *mut MemoryStatusEx) -> i32;
        fn GetTickCount64() -> u64;
        fn GetLogicalDrives() -> u32;
        fn GetDriveTypeW(lp_root_path_name: *const u16) -> u32;
        fn GetDiskFreeSpaceExW(
            lp_directory_name: *const u16,
            lp_free_bytes_available_to_caller: *mut u64,
            lp_total_number_of_bytes: *mut u64,
            lp_total_number_of_free_bytes: *mut u64,
        ) -> i32;
    }

    type FnPdhOpenQueryW =
        unsafe extern "system" fn(*const u16, usize, *mut *mut c_void) -> u32;
    type FnPdhAddEnglishCounterW =
        unsafe extern "system" fn(*mut c_void, *const u16, usize, *mut *mut c_void) -> u32;
    type FnPdhCollectQueryData = unsafe extern "system" fn(*mut c_void) -> u32;
    type FnPdhGetFormattedCounterValue = unsafe extern "system" fn(
        *mut c_void,
        u32,
        *mut u32,
        *mut PdhFmtCounterValueDouble,
    ) -> u32;

    struct PdhState {
        query: usize,
        counter: usize,
        collect: FnPdhCollectQueryData,
        get_value: FnPdhGetFormattedCounterValue,
        primed: bool,
    }

    #[derive(Default)]
    struct TelemetryState {
        prev_cpu: Option<(u64, u64, u64)>,
        pdh_init_attempted: bool,
        pdh: Option<PdhState>,
    }

    static TELEMETRY_STATE: OnceLock<Mutex<TelemetryState>> = OnceLock::new();

    fn to_wide_null(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    fn read_cpu_times() -> Option<(u64, u64, u64)> {
        let mut idle = FileTime::default();
        let mut kernel = FileTime::default();
        let mut user = FileTime::default();
        let ok = unsafe { GetSystemTimes(&mut idle, &mut kernel, &mut user) };
        if ok != 0 {
            Some((idle.to_u64(), kernel.to_u64(), user.to_u64()))
        } else {
            None
        }
    }

    fn read_memory() -> (u32, u64, u64) {
        let mut ms = MemoryStatusEx {
            dw_length: size_of::<MemoryStatusEx>() as u32,
            dw_memory_load: 0,
            ull_total_phys: 0,
            ull_avail_phys: 0,
            ull_total_page_file: 0,
            ull_avail_page_file: 0,
            ull_total_virtual: 0,
            ull_avail_virtual: 0,
            ull_avail_extended_virtual: 0,
        };
        let ok = unsafe { GlobalMemoryStatusEx(&mut ms) };
        if ok == 0 || ms.ull_total_phys == 0 {
            return (0, 0, 0);
        }
        let used = ms.ull_total_phys.saturating_sub(ms.ull_avail_phys);
        let used_mb = used / (1024 * 1024);
        let total_mb = ms.ull_total_phys / (1024 * 1024);
        let pct = if ms.dw_memory_load <= 100 {
            ms.dw_memory_load
        } else {
            ((used as f64 * 100.0) / (ms.ull_total_phys as f64)).round() as u32
        };
        (pct.min(100), used_mb, total_mb)
    }

    fn init_pdh_disk() -> Option<PdhState> {
        unsafe {
            let hmod = LoadLibraryA(b"pdh.dll\0".as_ptr() as *const i8);
            if hmod.is_null() {
                return None;
            }
            let p_open = GetProcAddress(hmod, b"PdhOpenQueryW\0".as_ptr() as *const i8);
            let p_add = GetProcAddress(hmod, b"PdhAddEnglishCounterW\0".as_ptr() as *const i8);
            let p_collect =
                GetProcAddress(hmod, b"PdhCollectQueryData\0".as_ptr() as *const i8);
            let p_get = GetProcAddress(
                hmod,
                b"PdhGetFormattedCounterValue\0".as_ptr() as *const i8,
            );
            if p_open.is_null() || p_add.is_null() || p_collect.is_null() || p_get.is_null() {
                return None;
            }
            let open_fn: FnPdhOpenQueryW = std::mem::transmute(p_open);
            let add_fn: FnPdhAddEnglishCounterW = std::mem::transmute(p_add);
            let collect_fn: FnPdhCollectQueryData = std::mem::transmute(p_collect);
            let get_fn: FnPdhGetFormattedCounterValue = std::mem::transmute(p_get);

            let mut query: *mut c_void = null_mut();
            if open_fn(null(), 0, &mut query) != 0 || query.is_null() {
                return None;
            }
            let mut counter: *mut c_void = null_mut();
            let path = to_wide_null("\\PhysicalDisk(_Total)\\% Disk Time");
            if add_fn(query, path.as_ptr(), 0, &mut counter) != 0 || counter.is_null() {
                return None;
            }
            let _ = collect_fn(query);
            Some(PdhState {
                query: query as usize,
                counter: counter as usize,
                collect: collect_fn,
                get_value: get_fn,
                primed: true,
            })
        }
    }

    pub fn collect_telemetry_json() -> String {
        let lock = TELEMETRY_STATE.get_or_init(|| Mutex::new(TelemetryState::default()));
        let mut st = match lock.lock() {
            Ok(g) => g,
            Err(poisoned) => poisoned.into_inner(),
        };

        let mut need_sleep = false;
        if st.prev_cpu.is_none() {
            st.prev_cpu = read_cpu_times();
            need_sleep = true;
        }
        if !st.pdh_init_attempted {
            st.pdh_init_attempted = true;
            st.pdh = init_pdh_disk();
            if st.pdh.is_some() {
                need_sleep = true;
            }
        }
        if need_sleep {
            thread::sleep(Duration::from_millis(140));
        }

        // CPU %
        let mut cpu_pct: u32 = 0;
        if let Some(cur) = read_cpu_times() {
            if let Some(prev) = st.prev_cpu {
                let d_idle = cur.0.saturating_sub(prev.0);
                let d_kernel = cur.1.saturating_sub(prev.1);
                let d_user = cur.2.saturating_sub(prev.2);
                let total = d_kernel.saturating_add(d_user);
                if total > 0 {
                    let busy = total.saturating_sub(d_idle);
                    cpu_pct = ((busy as f64 * 100.0) / (total as f64))
                        .round()
                        .clamp(0.0, 100.0) as u32;
                }
            }
            st.prev_cpu = Some(cur);
        }

        // RAM %
        let (ram_pct, ram_used_mb, ram_total_mb) = read_memory();

        // HDD %
        let mut hdd_pct: u32 = 0;
        if let Some(pdh) = st.pdh.as_mut() {
            if pdh.primed {
                unsafe {
                    if (pdh.collect)(pdh.query as *mut c_void) == 0 {
                        let mut val = PdhFmtCounterValueDouble {
                            c_status: 0,
                            double_value: 0.0,
                        };
                        if (pdh.get_value)(
                            pdh.counter as *mut c_void,
                            PDH_FMT_DOUBLE,
                            null_mut(),
                            &mut val,
                        ) == 0
                            && val.c_status == 0
                            && val.double_value.is_finite()
                        {
                            hdd_pct = val.double_value.round().clamp(0.0, 100.0) as u32;
                        }
                    }
                }
            }
        }

        json!({
            "cpu": cpu_pct,
            "ram": ram_pct,
            "ram_used_mb": ram_used_mb,
            "ram_total_mb": ram_total_mb,
            "hdd": hdd_pct,
            "ts": unix_now_secs(),
        })
        .to_string()
    }

    const PS_SYSINFO_SCRIPT: &str = r#"
$ErrorActionPreference = 'SilentlyContinue'
try {
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  [Console]::OutputEncoding = $utf8
  $OutputEncoding = $utf8
} catch {}

$res = [ordered]@{
  hostname = $env:COMPUTERNAME
  os_name = ''
  os_arch = ''
  uptime_sec = 0
  cpu_name = ''
  cpu_cores = 0
  cpu_threads = 0
  cpu_mhz = 0
  ram_total_gb = 0.0
  ram_modules = @()
  board = ''
  bios = ''
  gpus = @()
  chassis = 'desktop'
  volumes = @()
  disks = @()
}

$isServerOs = $false
try {
  $os = Get-CimInstance Win32_OperatingSystem
  if ($os) {
    $cap = ($os.Caption -replace '^Microsoft\s+', '').Trim()
    $res.os_name = "$cap ($($os.Version))".Trim()
    $res.os_arch = [string]$os.OSArchitecture
    if ($os.LastBootUpTime) {
      $res.uptime_sec = [int64][Math]::Max(0, ((Get-Date) - $os.LastBootUpTime).TotalSeconds)
    }
    if ($os.ProductType -in @(2, 3)) { $isServerOs = $true }
  }
} catch {}

try {
  $cpus = @(Get-CimInstance Win32_Processor)
  if ($cpus.Count -gt 0) {
    $res.cpu_name = ([string]$cpus[0].Name -replace '\s+', ' ').Trim()
    $res.cpu_cores = [int](($cpus | Measure-Object -Property NumberOfCores -Sum).Sum)
    $res.cpu_threads = [int](($cpus | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum)
    $res.cpu_mhz = [int]$cpus[0].MaxClockSpeed
  }
} catch {}

try {
  $cs = Get-CimInstance Win32_ComputerSystem
  if ($cs -and $cs.TotalPhysicalMemory) {
    $res.ram_total_gb = [Math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
  }
} catch {}

try {
  $memTypeMap = @{ 20='DDR'; 21='DDR2'; 24='DDR3'; 26='DDR4'; 34='DDR5'; 27='LPDDR'; 28='LPDDR2'; 29='LPDDR3'; 30='LPDDR4'; 35='LPDDR5' }
  $mods = @()
  foreach ($m in @(Get-CimInstance Win32_PhysicalMemory)) {
    if ($m.Capacity -gt 0) {
      $gb = [Math]::Round($m.Capacity / 1GB, 0)
      $mt = $memTypeMap[[int]$m.SMBIOSMemoryType]
      $spd = if ($m.ConfiguredClockSpeed -gt 0) { $m.ConfiguredClockSpeed } else { $m.Speed }
      $mfg = ([string]$m.Manufacturer).Trim()
      if ($mfg -match '^(Unknown|Undefined|0000|04CB|000000)$') { $mfg = '' }
      $parts = @("$gb ГБ")
      if ($mt) { $parts += $mt }
      if ($spd -gt 0) { $parts += "$spd МГц" }
      if ($mfg) { $parts += $mfg }
      $mods += ($parts -join ' ')
    }
  }
  $res.ram_modules = $mods
} catch {}

try {
  $bb = Get-CimInstance Win32_BaseBoard
  if ($bb) {
    $bParts = @(([string]$bb.Manufacturer).Trim(), ([string]$bb.Product).Trim()) | Where-Object { $_ -and $_ -notmatch 'To be filled|Default string' }
    $res.board = ($bParts -join ' ').Trim()
  }
} catch {}

try {
  $bios = Get-CimInstance Win32_BIOS
  if ($bios -and $bios.SMBIOSBIOSVersion) {
    $res.bios = ([string]$bios.SMBIOSBIOSVersion).Trim()
  }
} catch {}

try {
  $gpus = @()
  foreach ($g in @(Get-CimInstance Win32_VideoController)) {
    $gn = ([string]$g.Name).Trim()
    if ($gn -and $gn -notmatch 'RustDesk|IddSample|Virtual Display') {
      $gpus += $gn
    }
  }
  $res.gpus = @($gpus | Select-Object -Unique)
} catch {}

try {
  if ($isServerOs) {
    $res.chassis = 'server'
  } else {
    $enc = Get-CimInstance Win32_SystemEnclosure
    $ct = @()
    if ($enc -and $enc.ChassisTypes) { $ct = @($enc.ChassisTypes) }
    if ($ct | Where-Object { $_ -in @(17, 23, 28, 29) }) { $res.chassis = 'server' }
    elseif ($ct | Where-Object { $_ -in @(8, 9, 10, 11, 14, 31, 32) }) { $res.chassis = 'laptop' }
    elseif ($ct | Where-Object { $_ -eq 13 }) { $res.chassis = 'monoblock' }
    elseif ($ct | Where-Object { $_ -in @(34, 35, 36) }) { $res.chassis = 'minipc' }
    else { $res.chassis = 'desktop' }
  }
} catch {}

try {
  $vols = @()
  foreach ($v in @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3')) {
    if ($v.Size -gt 0) {
      $tot = [Math]::Round($v.Size / 1GB, 1)
      $free = [Math]::Round($v.FreeSpace / 1GB, 1)
      $used = [Math]::Round(($v.Size - $v.FreeSpace) / 1GB, 1)
      $pct = [Math]::Round(($v.FreeSpace * 100.0) / $v.Size, 1)
      $vols += [ordered]@{
        drive = [string]$v.DeviceID
        label = [string]$v.VolumeName
        fs = [string]$v.FileSystem
        total_gb = $tot
        free_gb = $free
        used_gb = $used
        free_pct = $pct
      }
    }
  }
  $res.volumes = $vols
} catch {}

function Clean-DiskMfg([string]$s) {
  if (-not $s) { return '' }
  $v = ($s -replace '\s+', ' ').Trim()
  if ($v -match '^(?i)(Unknown|Undefined|Generic|ATA|NVMe|SCSI|IDE|0000|To be filled.*|Default string|\(.*disk drives.*\)|\(.*дисковые.*\))$') {
    return ''
  }
  return $v
}

function Clean-DiskModel([string]$s) {
  if (-not $s) { return '' }
  $v = ($s -replace '\s+', ' ').Trim()
  $v = ($v -replace '(?i)\s+ATA\s+Device$', '').Trim()
  $v = ($v -replace '(?i)\s+SCSI\s+Disk\s+Device$', '').Trim()
  if ($v -match '^(?i)(PhysicalDisk\d*|Disk\s*\d*|Unknown|Undefined)$') {
    return ''
  }
  return $v
}

function Clean-DiskSerial([string]$s) {
  if (-not $s) { return '' }
  $v = ($s -replace '\x00', '' -replace '\s+', ' ').Trim()
  if ($v.Length -ge 16 -and ($v.Length % 2 -eq 0) -and $v -match '^[0-9A-Fa-f]+$' -and ($v.StartsWith('2020') -or $v.EndsWith('2020'))) {
    try {
      $chars = New-Object System.Text.StringBuilder
      for ($i = 0; $i -lt $v.Length; $i += 2) {
        $b = [Convert]::ToByte($v.Substring($i, 2), 16)
        if ($b -ge 32 -and $b -le 126) { [void]$chars.Append([char]$b) }
      }
      $decoded = ($chars.ToString() -replace '\s+', ' ').Trim()
      if ($decoded.Length -ge 4) { $v = $decoded }
    } catch {}
  }
  if ($v -match '^(?i)(0+|Unknown|Undefined|To be filled.*|Default string|None)$') {
    return ''
  }
  return $v
}

function Infer-MediaType([string]$mt, [string]$bus, [string]$model, $spindle) {
  if ($mt -match '^(?i)SSD$') { return 'SSD' }
  if ($mt -match '^(?i)HDD$') { return 'HDD' }
  if ($bus -match '(?i)NVMe' -or $model -match '(?i)(SSD|NVMe|Solid\s*State|M\.2|EVO|QVO|MX500|BX500|SA400|A400|KC\d{3,4}|SN\d{3})') {
    return 'SSD'
  }
  if ($null -ne $spindle -and [int]$spindle -gt 0) {
    return 'HDD'
  }
  if ($mt -and $mt -notmatch '^(?i)Unspecified$') {
    return $mt
  }
  return 'Unspecified'
}

$ddMap = @{}
$ddList = @()
try {
  $ddList = @(Get-CimInstance Win32_DiskDrive)
  if ($ddList.Count -eq 0) { $ddList = @(Get-WmiObject Win32_DiskDrive) }
  foreach ($dd in $ddList) {
    $idx = [string]$dd.Index
    if ($idx -ne '') { $ddMap[$idx] = $dd }
  }
} catch {}

$disks = @()
try {
  $pds = @(Get-PhysicalDisk | Sort-Object { if ($_.DeviceId -match '^\d+$') { [int]$_.DeviceId } else { 999 } })
  foreach ($d in $pds) {
    $rc = $null
    try { $rc = $d | Get-StorageReliabilityCounter } catch {}
    $temp = $null; $wear = $null; $rErr = 0; $wErr = 0; $poh = $null
    if ($rc) {
      if ($null -ne $rc.Temperature -and [int]$rc.Temperature -gt 0 -and [int]$rc.Temperature -lt 130) { $temp = [int]$rc.Temperature }
      if ($null -ne $rc.Wear -and [int]$rc.Wear -ge 0 -and [int]$rc.Wear -le 100) { $wear = [int]$rc.Wear }
      if ($null -ne $rc.ReadErrorsUncorrected) { $rErr = [int64]$rc.ReadErrorsUncorrected }
      elseif ($null -ne $rc.ReadErrorsTotal) { $rErr = [int64]$rc.ReadErrorsTotal }
      if ($null -ne $rc.WriteErrorsUncorrected) { $wErr = [int64]$rc.WriteErrorsUncorrected }
      elseif ($null -ne $rc.WriteErrorsTotal) { $wErr = [int64]$rc.WriteErrorsTotal }
      if ($null -ne $rc.PowerOnHours -and [int64]$rc.PowerOnHours -gt 0) { $poh = [int64]$rc.PowerOnHours }
    }

    $dd = $ddMap[[string]$d.DeviceId]
    $mfg = Clean-DiskMfg ([string]$d.Manufacturer)
    if (-not $mfg -and $dd) { $mfg = Clean-DiskMfg ([string]$dd.Manufacturer) }

    $mdl = Clean-DiskModel ([string]$d.Model)
    if (-not $mdl -and $dd) { $mdl = Clean-DiskModel ([string]$dd.Model) }
    if (-not $mdl) { $mdl = Clean-DiskModel ([string]$d.FriendlyName) }
    if (-not $mdl -and $dd) { $mdl = Clean-DiskModel ([string]$dd.Caption) }
    if (-not $mdl) { $mdl = ([string]$d.FriendlyName).Trim() }

    $displayModel = $mdl
    if ($mfg -and $displayModel -and ($displayModel -notmatch [regex]::Escape($mfg))) {
      $displayModel = "$mfg $displayModel".Trim()
    } elseif ($mfg -and -not $displayModel) {
      $displayModel = $mfg
    }

    $serial = Clean-DiskSerial ([string]$d.SerialNumber)
    if (-not $serial -and $dd) { $serial = Clean-DiskSerial ([string]$dd.SerialNumber) }

    $busType = ([string]$d.BusType).Trim()
    if ((-not $busType -or $busType -eq 'Unknown') -and $dd) { $busType = ([string]$dd.InterfaceType).Trim() }
    $mediaType = Infer-MediaType ([string]$d.MediaType) $busType $displayModel $d.SpindleSpeed

    $disks += [ordered]@{
      model = $displayModel
      manufacturer = $mfg
      serial = $serial
      media_type = $mediaType
      bus_type = $busType
      size_gb = [Math]::Round($d.Size / 1GB, 1)
      health = [string]$d.HealthStatus
      temp_c = $temp
      wear_pct = $wear
      read_errors = $rErr
      write_errors = $wErr
      power_on_hours = $poh
    }
  }
} catch {}

if ($disks.Count -eq 0 -and $ddList.Count -gt 0) {
  try {
    foreach ($dd in @($ddList | Sort-Object Index)) {
      $mfg = Clean-DiskMfg ([string]$dd.Manufacturer)
      $mdl = Clean-DiskModel ([string]$dd.Model)
      if (-not $mdl) { $mdl = ([string]$dd.Model).Trim() }
      $displayModel = if ($mfg -and $mdl -and ($mdl -notmatch [regex]::Escape($mfg))) { "$mfg $mdl".Trim() } else { $mdl }
      $serial = Clean-DiskSerial ([string]$dd.SerialNumber)
      $busType = ([string]$dd.InterfaceType).Trim()
      $mediaType = Infer-MediaType ([string]$dd.MediaType) $busType $displayModel $null
      $disks += [ordered]@{
        model = $displayModel
        manufacturer = $mfg
        serial = $serial
        media_type = $mediaType
        bus_type = $busType
        size_gb = [Math]::Round($dd.Size / 1GB, 1)
        health = [string]$dd.Status
        temp_c = $null
        wear_pct = $null
        read_errors = 0
        write_errors = 0
        power_on_hours = $null
      }
    }
  } catch {}
}
$res.disks = $disks

$res.ram_modules = @($res.ram_modules)
$res.gpus = @($res.gpus)
$res.volumes = @($res.volumes)
$res.disks = @($res.disks)
$json = $res | ConvertTo-Json -Depth 5 -Compress
'NSKPC_B64:' + [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
"#;

    fn run_powershell_sysinfo() -> Option<Value> {
        let utf16: Vec<u8> = PS_SYSINFO_SCRIPT
            .encode_utf16()
            .flat_map(|u| u.to_le_bytes())
            .collect();
        let encoded = STANDARD.encode(utf16);

        let ps_path = std::env::var("SystemRoot")
            .map(|r| {
                std::path::PathBuf::from(r)
                    .join(r"System32\WindowsPowerShell\v1.0\powershell.exe")
            })
            .ok()
            .filter(|p| p.exists())
            .unwrap_or_else(|| std::path::PathBuf::from("powershell.exe"));

        let mut child = Command::new(&ps_path)
            .args([
                "-NoProfile",
                "-NonInteractive",
                "-ExecutionPolicy",
                "Bypass",
                "-EncodedCommand",
                &encoded,
            ])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .creation_flags(CREATE_NO_WINDOW)
            .spawn()
            .ok()?;

        // Read stdout in helper thread so the pipe buffer can never deadlock on wait
        let stdout = child.stdout.take()?;
        let reader = thread::spawn(move || {
            use std::io::Read;
            let mut buf = Vec::new();
            let mut s = stdout;
            let _ = s.read_to_end(&mut buf);
            buf
        });

        let deadline = Instant::now() + Duration::from_secs(15);
        loop {
            match child.try_wait() {
                Ok(Some(_)) => break,
                Ok(None) => {
                    if Instant::now() >= deadline {
                        let _ = child.kill();
                        let _ = child.wait();
                        return None;
                    }
                    thread::sleep(Duration::from_millis(80));
                }
                Err(_) => {
                    let _ = child.kill();
                    return None;
                }
            }
        }

        let raw = reader.join().ok()?;
        let text = String::from_utf8_lossy(&raw);
        let trimmed = text.trim().trim_start_matches('\u{feff}');
        if let Some(pos) = trimmed.find("NSKPC_B64:") {
            let b64_clean: String = trimmed[pos + "NSKPC_B64:".len()..]
                .chars()
                .filter(|c| c.is_ascii_alphanumeric() || *c == '+' || *c == '/' || *c == '=')
                .collect();
            if let Ok(bytes) = STANDARD.decode(&b64_clean) {
                if let Ok(json_str) = String::from_utf8(bytes) {
                    let clean_json = json_str.trim().trim_start_matches('\u{feff}');
                    if let Ok(val) = serde_json::from_str::<Value>(clean_json) {
                        return Some(val);
                    }
                }
            }
        }
        let start = trimmed.find('{')?;
        let end = trimmed.rfind('}')?;
        if end <= start {
            return None;
        }
        serde_json::from_str::<Value>(&trimmed[start..=end]).ok()
    }

    fn fallback_winapi_sysinfo() -> Value {
        let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
        let cpu_name = hklm
            .open_subkey("HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0")
            .and_then(|k| k.get_value::<String, _>("ProcessorNameString"))
            .unwrap_or_default()
            .trim()
            .to_owned();

        let board = hklm
            .open_subkey("HARDWARE\\DESCRIPTION\\System\\BIOS")
            .map(|k| {
                let mfg: String = k.get_value("BaseBoardManufacturer").unwrap_or_default();
                let prod: String = k.get_value("BaseBoardProduct").unwrap_or_default();
                format!("{} {}", mfg.trim(), prod.trim()).trim().to_owned()
            })
            .unwrap_or_default();

        let os_name = hklm
            .open_subkey("SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion")
            .map(|k| {
                let prod: String = k.get_value("ProductName").unwrap_or_default();
                let ver: String = k.get_value("DisplayVersion").unwrap_or_default();
                let build: String = k.get_value("CurrentBuildNumber").unwrap_or_default();
                format!("{} {} ({})", prod.trim(), ver.trim(), build.trim())
                    .trim()
                    .to_owned()
            })
            .unwrap_or_else(|_| "Windows".to_owned());

        let (_, _, ram_total_mb) = read_memory();
        let ram_total_gb = ((ram_total_mb as f64) / 1024.0 * 10.0).round() / 10.0;
        let uptime_sec = unsafe { GetTickCount64() } / 1000;
        let threads = thread::available_parallelism()
            .map(|n| n.get() as u64)
            .unwrap_or(0);

        let mut volumes = Vec::new();
        let mask = unsafe { GetLogicalDrives() };
        for i in 0..26u32 {
            if (mask & (1 << i)) == 0 {
                continue;
            }
            let letter = (b'A' + i as u8) as char;
            let root = format!("{letter}:\\");
            let wide = to_wide_null(&root);
            if unsafe { GetDriveTypeW(wide.as_ptr()) } != DRIVE_FIXED {
                continue;
            }
            let mut avail: u64 = 0;
            let mut total: u64 = 0;
            let mut free: u64 = 0;
            if unsafe { GetDiskFreeSpaceExW(wide.as_ptr(), &mut avail, &mut total, &mut free) }
                != 0
                && total > 0
            {
                let tot_gb = ((total as f64) / 1_073_741_824.0 * 10.0).round() / 10.0;
                let free_gb = ((free as f64) / 1_073_741_824.0 * 10.0).round() / 10.0;
                let used_gb = ((total.saturating_sub(free) as f64) / 1_073_741_824.0 * 10.0)
                    .round()
                    / 10.0;
                let free_pct = ((free as f64 * 100.0) / (total as f64) * 10.0).round() / 10.0;
                volumes.push(json!({
                    "drive": format!("{letter}:"),
                    "label": "",
                    "fs": "",
                    "total_gb": tot_gb,
                    "free_gb": free_gb,
                    "used_gb": used_gb,
                    "free_pct": free_pct,
                }));
            }
        }

        json!({
            "hostname": crate::whoami_hostname(),
            "os_name": os_name,
            "os_arch": std::env::consts::ARCH,
            "uptime_sec": uptime_sec,
            "cpu_name": cpu_name,
            "cpu_cores": threads,
            "cpu_threads": threads,
            "cpu_mhz": 0,
            "ram_total_gb": ram_total_gb,
            "ram_modules": [],
            "board": board,
            "bios": "",
            "gpus": [],
            "chassis": "desktop",
            "volumes": volumes,
            "disks": [],
        })
    }

    fn read_crashes() -> (Vec<crate::nskpc_bsod::Crash>, String) {
        let root = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
        let dir = std::path::Path::new(&root).join("Minidump");
        let entries = match std::fs::read_dir(&dir) {
            Ok(e) => e,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return (vec![], String::new()),
            Err(e) => return (vec![], format!("Нет доступа к папке дампов: {e}")),
        };
        let mut files: Vec<_> = entries
            .filter_map(|e| e.ok())
            .filter_map(|e| {
                let m = e.metadata().ok()?;
                let is_dmp = e.path().extension()?.eq_ignore_ascii_case("dmp");
                (is_dmp && m.len() < 16 * 1024 * 1024).then(|| (m.modified().ok(), e.path()))
            })
            .collect();
        files.sort_by(|a, b| b.0.cmp(&a.0));
        let total = files.len().min(10);
        let crashes: Vec<_> = files
            .iter()
            .take(10)
            .filter_map(|(_, p)| {
                let data = std::fs::read(p).ok()?;
                crate::nskpc_bsod::parse(&p.file_name()?.to_string_lossy(), &data)
            })
            .collect();
        let error = if crashes.len() < total {
            format!("Не удалось разобрать дампов: {}", total - crashes.len())
        } else {
            String::new()
        };
        (crashes, error)
    }

    fn enrich_alerts(mut obj: Map<String, Value>) -> Value {
        let mut alert_rank: u8 = 0; // 0=ok, 1=warning, 2=critical
        let mut issues: Vec<String> = Vec::new();

        if let Some(vols) = obj.get_mut("volumes").and_then(|v| v.as_array_mut()) {
            for vol in vols.iter_mut() {
                if let Some(m) = vol.as_object_mut() {
                    let drive = m
                        .get("drive")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_owned();
                    let free_gb = m.get("free_gb").and_then(|v| v.as_f64()).unwrap_or(999.0);
                    let free_pct = m.get("free_pct").and_then(|v| v.as_f64()).unwrap_or(100.0);

                    let alert = if free_gb < 5.0 || free_pct < 5.0 {
                        alert_rank = alert_rank.max(2);
                        issues.push(format!(
                            "Критически мало места на {drive} ({free_gb:.1} ГБ / {free_pct:.0}%)"
                        ));
                        "critical"
                    } else if free_gb < 10.0 || free_pct < 10.0 {
                        alert_rank = alert_rank.max(1);
                        issues.push(format!(
                            "Мало места на {drive} ({free_gb:.1} ГБ / {free_pct:.0}%)"
                        ));
                        "warning"
                    } else {
                        "ok"
                    };
                    m.insert("alert".to_owned(), json!(alert));
                }
            }
        }

        if let Some(disks) = obj.get_mut("disks").and_then(|v| v.as_array_mut()) {
            for disk in disks.iter_mut() {
                if let Some(m) = disk.as_object_mut() {
                    let model = m
                        .get("model")
                        .and_then(|v| v.as_str())
                        .unwrap_or("Диск")
                        .to_owned();
                    let health = m
                        .get("health")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_lowercase();
                    let temp = m.get("temp_c").and_then(|v| v.as_i64());
                    let wear = m.get("wear_pct").and_then(|v| v.as_i64());
                    let r_err = m.get("read_errors").and_then(|v| v.as_i64()).unwrap_or(0);
                    let w_err = m.get("write_errors").and_then(|v| v.as_i64()).unwrap_or(0);

                    let mut disk_rank: u8 = 0;
                    if health.contains("unhealthy")
                        || health.contains("error")
                        || health.contains("pred fail")
                        || health.contains("fail")
                    {
                        disk_rank = disk_rank.max(2);
                        issues.push(format!("SMART: критическое состояние {model}"));
                    } else if health.contains("warning") || health.contains("degraded") {
                        disk_rank = disk_rank.max(1);
                        issues.push(format!("SMART: предупреждение на {model}"));
                    }
                    if r_err > 0 || w_err > 0 {
                        disk_rank = disk_rank.max(2);
                        issues.push(format!(
                            "Ошибки диска {model} (чтение: {r_err}, запись: {w_err})"
                        ));
                    }
                    if let Some(t) = temp {
                        if t >= 65 {
                            disk_rank = disk_rank.max(2);
                            issues.push(format!("Перегрев диска {model}: {t} °C"));
                        } else if t >= 55 {
                            disk_rank = disk_rank.max(1);
                            issues.push(format!("Высокая температура диска {model}: {t} °C"));
                        }
                    }
                    if let Some(w) = wear {
                        if w >= 95 {
                            disk_rank = disk_rank.max(2);
                            issues.push(format!("Критический износ SSD {model}: {w}%"));
                        } else if w >= 85 {
                            disk_rank = disk_rank.max(1);
                            issues.push(format!("Высокий износ SSD {model}: {w}%"));
                        }
                    }

                    alert_rank = alert_rank.max(disk_rank);
                    let d_alert = match disk_rank {
                        2 => "critical",
                        1 => "warning",
                        _ => "ok",
                    };
                    m.insert("alert".to_owned(), json!(d_alert));
                }
            }
        }

        // Синие экраны: 10 последних малых дампов.
        let (crashes, bsod_error) = read_crashes();
        let month_ago = unix_now_secs().saturating_sub(30 * 24 * 3600);
        let recent = crashes.iter().filter(|c| c.time >= month_ago).count();
        if recent > 0 {
            alert_rank = alert_rank.max(1);
            issues.push(format!("Синие экраны за 30 дней: {recent}"));
        }
        let list: Vec<Value> = crashes
            .iter()
            .map(|c| {
                let (name, meaning, advice) = crate::nskpc_bsod::describe(c.code);
                json!({
                    "file": c.file, "time": c.time,
                    "code": format!("0x{:08X}", c.code), "name": name,
                    "meaning": meaning, "advice": advice,
                    "params": c.params.iter().map(|p| format!("0x{p:X}")).collect::<Vec<_>>(),
                    "suspect": c.suspect, "by_address": c.by_address, "stack": c.stack,
                })
            })
            .collect();
        obj.insert("bsod".to_owned(), json!(list));
        obj.insert("bsod_error".to_owned(), json!(bsod_error));

        let level = match alert_rank {
            2 => "critical",
            1 => "warning",
            _ => "ok",
        };
        obj.insert("alert_level".to_owned(), json!(level));
        obj.insert("issues".to_owned(), json!(issues));
        obj.insert("collected_at".to_owned(), json!(unix_now_secs()));
        Value::Object(obj)
    }

    pub fn collect_sysinfo_json() -> String {
        let base = run_powershell_sysinfo().unwrap_or_else(fallback_winapi_sysinfo);
        let enriched = match base {
            Value::Object(map) => enrich_alerts(map),
            other => other,
        };
        enriched.to_string()
    }
}

#[cfg(target_os = "linux")]
mod linux_impl {
    use super::unix_now_secs;
    use serde_json::json;
    use std::{
        fs,
        sync::{Mutex, OnceLock},
        thread,
        time::Duration,
    };

    static PREV_CPU: OnceLock<Mutex<Option<(u64, u64)>>> = OnceLock::new();

    fn read_cpu_stat() -> Option<(u64, u64)> {
        let txt = fs::read_to_string("/proc/stat").ok()?;
        let line = txt.lines().next()?;
        let nums: Vec<u64> = line
            .split_whitespace()
            .skip(1)
            .filter_map(|s| s.parse::<u64>().ok())
            .collect();
        if nums.len() < 4 {
            return None;
        }
        let idle = nums[3] + nums.get(4).copied().unwrap_or(0);
        let total: u64 = nums.iter().sum();
        Some((idle, total))
    }

    fn read_mem() -> (u32, u64, u64) {
        let Ok(txt) = fs::read_to_string("/proc/meminfo") else {
            return (0, 0, 0);
        };
        let mut total_kb = 0u64;
        let mut avail_kb = 0u64;
        for line in txt.lines() {
            if let Some(rest) = line.strip_prefix("MemTotal:") {
                total_kb = rest
                    .split_whitespace()
                    .next()
                    .and_then(|s| s.parse().ok())
                    .unwrap_or(0);
            } else if let Some(rest) = line.strip_prefix("MemAvailable:") {
                avail_kb = rest
                    .split_whitespace()
                    .next()
                    .and_then(|s| s.parse().ok())
                    .unwrap_or(0);
            }
        }
        if total_kb == 0 {
            return (0, 0, 0);
        }
        let used_kb = total_kb.saturating_sub(avail_kb);
        let pct = ((used_kb as f64 * 100.0) / (total_kb as f64)).round() as u32;
        (pct.min(100), used_kb / 1024, total_kb / 1024)
    }

    pub fn collect_telemetry_json() -> String {
        let lock = PREV_CPU.get_or_init(|| Mutex::new(None));
        let mut prev = lock.lock().unwrap_or_else(|p| p.into_inner());
        if prev.is_none() {
            *prev = read_cpu_stat();
            thread::sleep(Duration::from_millis(120));
        }
        let mut cpu_pct = 0u32;
        if let Some((idle, total)) = read_cpu_stat() {
            if let Some((p_idle, p_total)) = *prev {
                let d_total = total.saturating_sub(p_total);
                let d_idle = idle.saturating_sub(p_idle);
                if d_total > 0 {
                    cpu_pct = (((d_total.saturating_sub(d_idle)) as f64 * 100.0)
                        / (d_total as f64))
                        .round()
                        .clamp(0.0, 100.0) as u32;
                }
            }
            *prev = Some((idle, total));
        }
        let (ram_pct, ram_used_mb, ram_total_mb) = read_mem();
        json!({
            "cpu": cpu_pct,
            "ram": ram_pct,
            "ram_used_mb": ram_used_mb,
            "ram_total_mb": ram_total_mb,
            "hdd": 0,
            "ts": unix_now_secs(),
        })
        .to_string()
    }
}

#[cfg(not(target_os = "windows"))]
mod other_impl {
    use super::unix_now_secs;
    use serde_json::json;

    pub fn collect_sysinfo_json() -> String {
        let threads = std::thread::available_parallelism()
            .map(|n| n.get() as u64)
            .unwrap_or(0);
        let chassis = if cfg!(target_os = "macos") {
            "macbook"
        } else {
            "linux"
        };
        json!({
            "hostname": crate::whoami_hostname(),
            "os_name": hbb_common::whoami::platform().to_string(),
            "os_arch": std::env::consts::ARCH,
            "uptime_sec": 0,
            "cpu_name": "",
            "cpu_cores": threads,
            "cpu_threads": threads,
            "cpu_mhz": 0,
            "ram_total_gb": 0.0,
            "ram_modules": [],
            "board": "",
            "bios": "",
            "gpus": [],
            "chassis": chassis,
            "volumes": [],
            "disks": [],
            "alert_level": "ok",
            "issues": [],
            "collected_at": unix_now_secs(),
        })
        .to_string()
    }
}
