//! NSKPC: разбор малых дампов ядра x64 (C:\Windows\Minidump) без сторонних программ.

pub struct Crash {
    pub file: String,
    pub time: u64, // unix, секунды
    pub code: u32,
    pub params: [u64; 4],
    pub suspect: String, // пусто, если по дампу не определить
    pub by_address: bool, // true: адрес сбоя внутри драйвера; false: только след в стеке
    pub stack: Vec<String>,
}

fn u32_at(d: &[u8], o: usize) -> Option<u32> {
    Some(u32::from_le_bytes(d.get(o..o.checked_add(4)?)?.try_into().ok()?))
}

fn u64_at(d: &[u8], o: usize) -> Option<u64> {
    Some(u64::from_le_bytes(d.get(o..o.checked_add(8)?)?.try_into().ok()?))
}

/// Системные модули есть почти в любом стеке и виновниками обычно не бывают.
fn is_core(name: &str) -> bool {
    let n = name.to_ascii_lowercase();
    ["ntoskrnl.exe", "ntkrnlmp.exe", "hal.dll", "wdf01000.sys", "ci.dll", "clfs.sys", "pshed.dll"]
        .contains(&n.as_str())
}

pub fn parse(file: &str, d: &[u8]) -> Option<Crash> {
    // Только 64-битный малый дамп (DumpType 4).
    if d.get(..8)? != b"PAGEDU64" || u32_at(d, 0xF98)? != 4 {
        return None;
    }
    let code = u32_at(d, 0x38)?;
    let mut params = [0u64; 4];
    for (i, p) in params.iter_mut().enumerate() {
        *p = u64_at(d, 0x40 + i * 8)?;
    }
    let time = (u64_at(d, 0xFA8)? / 10_000_000).saturating_sub(11_644_473_600);

    // TRIAGE_DUMP64 начинается с 0x2000.
    let head = |i: usize| u32_at(d, 0x2000 + i * 4).map(|v| v as usize);
    let (stack_off, stack_len) = (head(10)?, head(11)?);
    let (list, count, pool) = (head(12)?, head(13)?, head(14)?);

    let mut drivers: Vec<(u64, u64, String)> = Vec::new();
    if count > 0 && count < 2000 && pool > list {
        // Список модулей идёт прямо перед пулом строк, отсюда размер записи.
        let stride = ((pool - list) / count) & !7;
        for i in 0..count {
            if stride < 0x50 {
                break;
            }
            let e = list + i * stride;
            let name_off = u32_at(d, e)? as usize;
            let base = u64_at(d, e + 0x38)?;
            let size = u32_at(d, e + 0x48)? as u64;
            let len = (u32_at(d, name_off)? as usize).min(260);
            let raw = d.get(name_off + 4..name_off + 4 + len * 2)?;
            let wide: Vec<u16> = raw
                .chunks_exact(2)
                .map(|c| u16::from_le_bytes([c[0], c[1]]))
                .collect();
            let full = String::from_utf16_lossy(&wide);
            let name = full.rsplit('\\').next().unwrap_or("").to_owned();
            drivers.push((base, base.saturating_add(size), name));
        }
    }
    let owner = |a: u64| {
        drivers
            .iter()
            .find(|m| a >= m.0 && a < m.1)
            .map(|m| m.2.clone())
    };

    // У этих кодов один из параметров является адресом сбойной инструкции.
    let fault = match code {
        0xD1 | 0x0A => Some(params[3]),
        0x3B | 0x7E | 0x1E | 0x8E | 0x1000007E | 0x1000008E => Some(params[1]),
        0x50 => Some(params[2]),
        _ => None,
    };

    let mut stack: Vec<String> = Vec::new();
    let end = stack_off.saturating_add(stack_len).min(d.len());
    let mut o = stack_off;
    while o + 8 <= end {
        if let Some(name) = owner(u64_at(d, o)?) {
            if !stack.contains(&name) {
                stack.push(name);
            }
        }
        o += 8;
    }

    let direct = fault.and_then(owner).filter(|n| !is_core(n));
    let by_address = direct.is_some();
    let suspect = direct
        .or_else(|| stack.iter().find(|n| !is_core(n)).cloned())
        .unwrap_or_default();
    stack.truncate(8);

    Some(Crash { file: file.to_owned(), time, code, params, suspect, by_address, stack })
}

/// Расшифровка кода: (имя, что это значит, что проверить).
pub fn describe(code: u32) -> (&'static str, &'static str, &'static str) {
    match code {
        0x0A => ("IRQL_NOT_LESS_OR_EQUAL", "Драйвер обратился к недопустимому адресу памяти", "Обновить или откатить драйверы, проверить ОЗУ"),
        0x1A => ("MEMORY_MANAGEMENT", "Повреждены структуры управления памятью", "Тест ОЗУ (MemTest86), снять разгон"),
        0x1E | 0x1000007E | 0x7E => ("SYSTEM_THREAD_EXCEPTION", "Необработанная ошибка в системном коде или драйвере", "Обновить драйвер-виновник"),
        0x8E | 0x1000008E => ("KERNEL_MODE_EXCEPTION", "Необработанное исключение в режиме ядра", "Проверить ОЗУ и драйверы"),
        0x19 => ("BAD_POOL_HEADER", "Повреждён пул памяти ядра", "Драйверы, антивирус, ОЗУ"),
        0x24 => ("NTFS_FILE_SYSTEM", "Сбой файловой системы NTFS", "chkdsk /f и SMART диска"),
        0x3B => ("SYSTEM_SERVICE_EXCEPTION", "Ошибка при выполнении системного вызова", "Драйверы видеокарты и антивируса, sfc /scannow"),
        0x50 => ("PAGE_FAULT_IN_NONPAGED_AREA", "Обращение к несуществующей странице памяти", "ОЗУ, недавно установленные драйверы"),
        0x7A => ("KERNEL_DATA_INPAGE_ERROR", "Не удалось прочитать данные из файла подкачки", "Диск: SMART, кабель, контроллер"),
        0x7B => ("INACCESSIBLE_BOOT_DEVICE", "Нет доступа к загрузочному диску", "Режим SATA в BIOS, драйвер контроллера"),
        0x9F => ("DRIVER_POWER_STATE_FAILURE", "Драйвер завис при смене режима питания", "Драйверы сети и видео, отключить сон устройства"),
        0xC2 => ("BAD_POOL_CALLER", "Драйвер неверно работает с памятью", "Обновить драйвер, удалить лишние фильтры"),
        0xD1 => ("DRIVER_IRQL_NOT_LESS_OR_EQUAL", "Ошибка драйвера при обращении к памяти", "Обновить драйвер-виновник"),
        0xEF => ("CRITICAL_PROCESS_DIED", "Завершился жизненно важный процесс Windows", "Диск, затем sfc /scannow и DISM"),
        0x101 => ("CLOCK_WATCHDOG_TIMEOUT", "Ядро процессора перестало отвечать", "Перегрев, разгон, обновить BIOS"),
        0x116 => ("VIDEO_TDR_FAILURE", "Видеодрайвер не отвечает", "Переустановить драйвер видеокарты, проверить перегрев"),
        0x124 => ("WHEA_UNCORRECTABLE_ERROR", "Аппаратная ошибка", "Процессор, ОЗУ, питание, температуры"),
        0x133 => ("DPC_WATCHDOG_VIOLATION", "Драйвер слишком долго удерживал процессор", "Драйверы и прошивка дисков, сети"),
        0x139 => ("KERNEL_SECURITY_CHECK_FAILURE", "Нарушена целостность структур ядра", "Драйверы, затем ОЗУ"),
        0x154 => ("UNEXPECTED_STORE_EXCEPTION", "Ошибка хранилища сжатой памяти", "Диск и его SMART"),
        _ => ("", "Нет описания для этого кода", "Искать код в документации Microsoft"),
    }
}
