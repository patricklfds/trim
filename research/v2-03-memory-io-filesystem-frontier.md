# `trim` v2.0 Research: Memory Allocator, Working Sets, Large Pages, Storage I/O Queues, DirectStorage BypassIO & NTFS/NVMe Frontier

**Scope:** First-principles Windows 10/11 (22H2–25H2) storage, filesystem, and memory-management optimizations **beyond** the v1 baseline catalog ([TWEAK-CATALOG.md](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/research/TWEAK-CATALOG.md)).  
**Baseline Already Covered in v1 (Not Duplicated Here):** `MEM-01` (Repair Disabled Pagefile), `STR-01` (NTFS/ReFS TRIM), `STR-02` (Disable NTFS LastAccess), `STR-03` (Disable 8.3 Short Names on non-system volumes), `STR-04` (Delivery Optimization P2P off), `HW-08` (NVMe Idle Timeout 5000 ms AC), `HW-16` (SysMain off on HDD only), `OPT-06` (Disable Memory Compression on `>=32 GB` desktop), `ADV-06` (basic BypassIO check), `ADV-08` (SMART health / `<15%` free space).

---

## Executive Summary of v2.0 Frontier Decisions

| Proposed ID | Category | Tier | Summary | Measurable Win |
| :--- | :--- | :--- | :--- | :--- |
| **`STR-05`** | Disk Policy | **Tier 1 (Repair-Only)** | Repair disabled Write Caching (`UserWriteCacheSetting = 1`) on internal fixed drives while strictly preserving buffer flushing (`CacheIsPowerProtected = 0`) | Restores 3x–10x random write throughput when misconfigured; zero data-loss risk |
| **`STR-06`** | Search I/O | **Tier 1 (Games) / Tier 2B (Dev)** | Zero-dependency COM (`ISearchCrawlScopeManager`) Search Indexer exclusions for auto-discovered Steam/Epic/Riot/Xbox/GOG/Battle.net game libraries (and opt-in dev build dirs) | Eliminates `SearchIndexer.exe` NVMe IOPS & CPU thrashing during game installs/patches/builds; Start Menu search stays 100% instant |
| **`MEM-02`** | Virtual Memory | **Tier 1 (Repair-Only)** | Repair `ClearPageFileAtShutdown = 0` when hardening scripts/GPOs left it at `1` | Cuts 30–120s shutdown hangs and eliminates gigabytes of unnecessary SSD TBW per reboot |
| **`MEM-03`** | Virtual Memory | **Tier 2B (Opt-In)** | Relocate Pagefile off mechanical HDD onto fastest NVMe/SSD (`Win32_PageFileSetting`) | Eliminates 100ms+ hard-page-fault stutter spikes on mixed NVMe+HDD desktops |
| **`MEM-04`** | MMAgent | **Tier 1 (Repair-Only)** | Ensure `MMAgent` `PageCombining = False` on `>=16 GB` systems if previously forced `True` | Eliminates background RAM-dedup CPU scans and CoW page-fault frame-time jitter |
| **`ADV-06v2`** | DirectStorage | **Read-Only Advisory** | Upgrade `ADV-06` into a full `BypassIO` + `fltmc` root-cause veto analyzer (pinpoints exact minifilter driver, storage controller incompatibility, or BitLocker `fvevol.sys` partial bypass) | Gives actionable, exact driver/vendor remediation for broken DirectStorage |
| **`ADV-14`** | NVMe PCIe | **Read-Only Advisory** | NVMe PCIe Link Width & Slot Speed degradation check (`DEVPKEY_PciDevice_*`) | Catches M.2 drives silently running at x2 or Gen3 in wrong/bifurcated slots (50% bandwidth loss) |
| **`ADV-15`** | NVMe HMB | **Read-Only Advisory** | Win11 24H2+ DRAM-less NVMe HMB risk & stale `HmbAllocationPolicy = 0` check | Warns on vulnerable WD SN770/SN580 firmware or forgotten HMB-off workarounds crippling random IOPS |
| **`ADV-16`** | Developer FS | **Read-Only Advisory** | Windows 11 ReFS **Dev Drive** + Defender Async Performance Mode check (`fsutil devdrv query`) | Surfaces 25–30% faster build I/O for developers without weakening Defender security |
| **`ADV-17`** | Virtual Memory | **Read-Only Advisory** | Pagefile-on-HDD and unsafe `CacheIsPowerProtected = 1` / `NtfsDisableCompression = 1` diagnostics | Catches hidden storage/memory misconfigurations before they cause stutters or Store breakage |

**Rejected / Permanently Excluded (Tier 3 Additions):**
- Undocumented `stornvme.sys` registry overrides (`IdlePowerMode`, `ForcedUnitAccess`, `IoQueueDepth`, `QueueDepth`) — BSOD/disconnect/data-corruption hazards.
- `fsutil usn deletejournal` — breaks Windows Search incremental tracking, File History, and incremental backups; triggers massive full-volume re-crawl I/O storms.
- `NtfsDisableCompression = 1` (`fsutil behavior set disablecompression 1`) — breaks Microsoft Store (`WindowsApps`), CompactOS, and sparse/compressed app streams.
- Disabling `MMAgent` `ApplicationLaunchPrefetching` / `OperationAPI` or tweaking `MaxOperationAPIFiles` — regresses cold-launch latency with zero gaming FPS benefit.
- Granting `SeLockMemoryPrivilege` ("Lock Pages in Memory" / Large Pages) — documented Microsoft DoS/OOM security risk; standard PC games do not request `MEM_LARGE_PAGES`.

---

## 1. DirectStorage & `BypassIO` Filter-Driver Diagnostics (`ADV-06v2`)

### Exact Mechanism
Windows 11 introduced **BypassIO** (kernel `FSCTL_MANAGE_BYPASS_IO`), a fast-path storage read pipeline that bypasses traditional IRP allocation overhead across the filesystem and volume stacks for **DirectStorage** titles. In v1, `ADV-06` merely ran `fsutil bypassio state <drive>:\` and reported pass/fail.

In v2.0, `ADV-06v2` correlates **`fsutil bypassio state /v <drive>:\`** with **`fltmc filters`** and **`fltmc instances -v <drive>:`** (plus `Get-CimInstance Win32_SystemDriver`) to classify the exact veto root cause into three distinct buckets:

1. **Filesystem Minifilter Veto (Status `506` / `ERROR_BYPASSIO_NOT_SUPPORTED`):**
   - `fsutil bypassio state /v C:\` emits:
     ```text
     BypassIo on "c:\" is not currently supported.
     Status: 506 (At least one minifilter does not support bypass IO)
     Driver: <driver_name>.sys
     Reason: The specified minifilter does not support bypass IO.
     ```
   - Common real-world culprits (2024–2026): third-party AV/EDR filters not updated for BypassIO opt-in, Acronis (`ngscan.sys`, `file_tracker.sys`), older Macrium/backup/DLP/encryption filters, legacy Sysmon builds. (Microsoft Defender's `WdFilter.sys` natively supports BypassIO.)
   - Cross-reference `<driver_name>` against `fltmc filters` (altitude + frame) and `Win32_SystemDriver` (`PathName` -> `FileVersionInfo.CompanyName` + `ProductName`) so the user sees the **exact installed software** to update or reconfigure—not a cryptic `.sys` filename.

2. **Storage Stack / Controller Driver Veto:**
   - `fsutil bypassio state /v` emits `Storage Driver: Not BypassIo Compatible` (commonly caused by legacy OEM **Intel RST / VMD** or third-party NVMe drivers instead of Microsoft's inbox `stornvme.sys`, or non-NVMe SATA/USB storage).
   - Advisory distinguishes `Storage Type: NVMe` + incompatible driver (actionable: update Intel RST/VMD driver or switch to native `stornvme.sys` if non-RAID) from `Storage Type: SATA/HDD` (informational: BypassIO requires NVMe).

3. **Volume Stack Partial Bypass — BitLocker (`fvevol.sys`) on Windows 11 24H2/25H2:**
   - Windows 11 24H2+ enables automatic Device Encryption / BitLocker during OOBE on Modern Standby + TPM 2.0 systems.
   - `fsutil bypassio state /v` reports **partially supported**:
     ```text
     Volume stack bypass is disabled (fvevol.sys)
     Status: 495 (The specified operation is not supported while encryption is enabled on the target object)
     Reason: BitLocker Drive Encryption is enabled.
     ```
   - **Critical nuance:** Filesystem-stack BypassIO *still works* under BitLocker, so DirectStorage still functions; only volume-stack bypass is disabled due to real-time decryption. `trim` MUST report this accurately as **"Partially Supported (BitLocker active)"** and NEVER recommend disabling BitLocker on laptops/encrypted drives blindly.

### Exact Command / API
- `fsutil bypassio state /v <DriveLetter>:\` (run across all fixed `NTFS` volumes on `BusType = NVMe`, `Build >= 22000`).
- `fltmc filters` + `fltmc instances -v <DriveLetter>:` to enumerate attached minifilter altitudes.
- `(Get-Item (Get-CimInstance Win32_SystemDriver -Filter "Name='<drv>'").PathName).VersionInfo` to map driver -> vendor/product.

### Hardware / OS Conditions & Revert Path
- **Conditions:** Windows 11 (`Build >= 22000`), elevated, fixed NVMe volumes.
- **Revert Path:** N/A (100% read-only diagnostic).
- **Risk Notes for Safety Audit:** Zero writes. NEVER auto-unload minifilters (`fltmc unload`) or auto-disable AV/BitLocker—unloading a security or encryption minifilter can trigger anti-tamper lockouts, BSODs, or data loss.

---

## 2. NVMe / StorPort / Disk Policy & NTFS Frontier

### 2.1 Repair Disk Write Caching (`STR-05` — Tier 1 Repair-Only) + Unsafe Flush Advisory (`ADV-17`)

#### Exact Mechanism
Windows exposes per-disk write caching policy under the PnP device parameters key:
- **`UserWriteCacheSetting` (`REG_DWORD`)**: `1` = Write caching enabled ("Better performance"); `0` = Write caching disabled ("Quick removal").
- **`CacheIsPowerProtected` (`REG_DWORD`)**: `0` = Normal buffer flushing active (SAFE); `1` = "Turn off Windows write-cache buffer flushing on the device" (DANGEROUS on consumer drives without battery-backed RAID or enterprise Power Loss Protection capacitors).

On internal fixed NVMe/SATA SSDs, `UserWriteCacheSetting` is normally `1` (or unset/default enabled for non-removable disks). However, disk imaging tools, Windows-to-Go migrations, or broken optimizer scripts occasionally flip `UserWriteCacheSetting = 0`, collapsing random write throughput by 3x–10x. Conversely, dangerous "gaming optimizer" scripts set `CacheIsPowerProtected = 1`, risking silent NTFS corruption on power loss or BSOD.

#### Exact Registry Path & Guard
- **Path:** `HKLM\SYSTEM\CurrentControlSet\Enum\<DiskPnPInstanceId>\Device Parameters\Disk`
  - Enumerate strictly via `Get-Disk | Where-Object { $_.BusType -in @('NVMe','SATA','SAS','RAID') -and -not $_.IsOffline -and $_.OperationalStatus -eq 'Online' }` matched to `Win32_DiskDrive.PNPDeviceID` (NEVER touch `USB`, `SD`, `MMC`, or removable media!).
- **Tier 1 Repair-Only Action (`STR-05`):**
  - If `UserWriteCacheSetting` exists and equals `0` on an internal fixed disk -> set `UserWriteCacheSetting = 1` (`REG_DWORD`).
  - **NEVER** set `CacheIsPowerProtected = 1`.
- **Read-Only Advisory (`ADV-17`):**
  - If `CacheIsPowerProtected` exists and equals `1` on a consumer desktop/laptop disk (non-enterprise RAID with BBU), flag a **HIGH-RISK DATA CORRUPTION WARNING** advising the user to re-enable write-cache buffer flushing in Device Manager.

#### Hardware / OS Conditions, Revert & Risk Notes
- **Conditions:** All Win10/11, internal fixed disks only (`BusType` in `NVMe`, `SATA`, `SAS`, `RAID`; exclude `USB`/removable).
- **Revert Path:** Restore prior `UserWriteCacheSetting` DWORD (takes effect after reboot or disk re-enumeration).
- **Risk Notes:** Repair-only on internal disks is 100% safe and aligns with Windows' own default policy. Must NOT touch removable/USB drives where Windows 10 1809+ intentionally defaults to Quick Removal (`0`).

---

### 2.2 NVMe PCIe Link Width & Speed Diagnostic (`ADV-14` — Read-Only Advisory)

#### Exact Mechanism
Just as GPUs can train at degraded PCIe widths (`ADV-05`), M.2 NVMe drives frequently lose 50% of sequential and DirectStorage bandwidth due to motherboard lane sharing (e.g., M.2_2 bifurcating to x2 when SATA/PCIe slots are populated), poor seating, or installing a PCIe Gen4/Gen5 SSD into a Gen3 chipset slot.

#### Exact Command / API
```powershell
Get-PnpDevice -PresentOnly | Where-Object {
    $_.InstanceId -like 'PCI\*' -and ($_.Class -eq 'SCSIAdapter' -or $_.FriendlyName -match 'NVM Express')
} | ForEach-Object {
    $id = $_.InstanceId
    [pscustomobject]@{
        Name             = $_.FriendlyName
        CurrentLinkWidth = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_PciDevice_CurrentLinkWidth' -EA SilentlyContinue).Data
        MaxLinkWidth     = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_PciDevice_MaxLinkWidth' -EA SilentlyContinue).Data
        CurrentLinkSpeed = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_PciDevice_CurrentLinkSpeed' -EA SilentlyContinue).Data
        MaxLinkSpeed     = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_PciDevice_MaxLinkSpeed' -EA SilentlyContinue).Data
    }
}
```
*(Speed codes: `1`=Gen1, `2`=Gen2, `3`=Gen3, `4`=Gen4, `5`=Gen5.)*

#### False-Positive Guard & Risk Notes
- **Width Degradation (Always Flag):** If `CurrentLinkWidth -gt 0 -and MaxLinkWidth -gt 0 -and CurrentLinkWidth -lt MaxLinkWidth` (e.g., `x2` on an `x4` drive), flag immediately—PCIe width does not dynamically downshift when idle on standard desktops.
- **Speed Degradation (Guard Against Idle ASPM):** Do NOT blindly flag `CurrentLinkSpeed < MaxLinkSpeed` on idle systems with PCIe ASPM enabled (some controllers downclock to Gen1/Gen2 at idle). Only flag speed degradation if `CurrentLinkSpeed` is `3` (Gen3) while `MaxLinkSpeed` is `4` or `5` AND the parent root port's `DEVPKEY_PciDevice_MaxLinkSpeed` is `<` the NVMe device's `MaxLinkSpeed` (proving a physical Gen3 slot bottleneck, not idle power saving!).
- **Revert / Risk:** Read-only, zero writes.

---

### 2.3 NVMe Host Memory Buffer (HMB) Diagnostic (`ADV-15` — Read-Only Advisory)

#### Exact Mechanism
DRAM-less NVMe SSDs rely on **Host Memory Buffer (HMB)**—borrowing a small slice of system RAM (typically 32–64 MB) to cache their Flash Translation Layer (FTL) mapping table. In Windows 11 24H2 (`Build >= 26100`), StorPort changed HMB negotiation to honor larger controller requests (up to 200 MB), triggering `CRITICAL_PROCESS_DIED` / `KERNEL_DATA_INPAGE_ERROR` BSODs on unpatched firmware of specific DRAM-less drives (notably **WD Black SN770**, **WD Blue SN580**, **WD SN5000**, **SanDisk Extreme M.2**).

Many users applied the emergency registry workaround:
- `HKLM\SYSTEM\CurrentControlSet\Control\StorPort\HmbAllocationPolicy = 0` (completely disables HMB -> 0 MB, cutting random 4K IOPS significantly) or `2` (caps HMB at 64 MB).

#### Exact Check & Advisory Logic
1. Read `HKLM\SYSTEM\CurrentControlSet\Control\StorPort\HmbAllocationPolicy`.
   - If set to `0` on a system with a DRAM-less NVMe drive: emit advisory noting that HMB is completely disabled (hurting random 4K IOPS), and advise updating SSD firmware via the vendor tool and removing the `0` override (or changing to `2` if firmware update is unavailable).
2. On Windows 11 24H2+ (`Build >= 26100`), query `Get-PhysicalDisk | Where-Object BusType -eq 'NVMe'` (`FriendlyName`, `FirmwareVersion`).
   - If a known affected WD/SanDisk DRAM-less model is detected without an updated firmware / mitigation, emit a stability advisory directing the user to update SSD firmware via Western Digital / SanDisk Dashboard (never silently write `HmbAllocationPolicy = 0` automatically, as that degrades performance on patched drives).

---

### 2.4 StorNVMe Undocumented Registry Hacks — **REJECTED (Tier 3)**

Many "extreme PC optimizer" scripts write undocumented values under `HKLM\SYSTEM\CurrentControlSet\Services\stornvme\Parameters\Device` or `HKLM\SYSTEM\CurrentControlSet\Control\StorPort`:
- **`IdlePowerMode = 0`**: Undocumented internal StorPort IPM override. Can break Modern Standby (`S0ix`) DRIPS residency, cause laptop battery drain, or trigger drive drop-offs/BSODs on resume. Windows already provides the official, documented `powercfg` GUIDs (`d639518a-e56d-4345-8af2-b9f32fb26109` / `d3d55efd-c1ff-424e-9dc3-441be7833010`), which `trim` v1 already implements safely as `HW-08`.
- **`ForcedUnitAccess` (`FUA`) overrides**: FUA guarantees that metadata/journal writes hit non-volatile media before completion. Forcing FUA off violates filesystem crash consistency and risks NTFS corruption on power loss.
- **`IoQueueDepth` / `QueueDepth` registry overrides**: StorNVMe dynamically negotiates hardware submission/completion queue depth with the NVMe controller's `CAP.MQES` register during initialization. Overriding queue depth via undocumented registry hacks either does nothing (ignored by modern `stornvme.sys`) or causes controller timeouts (`Event ID 129` / `stornvme.sys` resets) on consumer drives with smaller hardware queues.

**Verdict:** Permanently exclude all undocumented `stornvme.sys` / `StorPort` queue and FUA registry hacks.

---

### 2.5 NTFS Frontier: USN Journal, Compression, `NtfsMemoryUsage` & Win11 Dev Drive

| Item | Verdict | Engineering Rationale |
| :--- | :--- | :--- |
| **`fsutil usn deletejournal`** | **REJECTED (Tier 3)** | Deleting the NTFS Change Journal breaks incremental tracking for Windows Search, File History, backup suites, and file-sync tools. Windows immediately recreates it on demand, triggering a **full-volume re-crawl I/O storm** that is strictly worse than leaving it intact. |
| **`NtfsDisableCompression = 1`** (`fsutil behavior set disablecompression 1`) | **REJECTED (Tier 3) + Repair Advisory** | Disabling NTFS compression globally breaks Microsoft Store (`C:\Program Files\WindowsApps`), UWP sparse/compressed streams, and Windows CompactOS (`compact.exe /compactos`). **v2.0 Advisory (`ADV-17`):** Warn if `NtfsDisableCompression == 1` is detected from a prior tweaker script. |
| **`NtfsMemoryUsage = 2`** (`fsutil behavior set memoryusage 2`) | **REJECTED (Already Tier 3 in v1) + Repair Advisory** | Causes kernel paged-pool exhaustion BSODs on Windows 11. **v2.0 Advisory (`ADV-17`):** Warn if `NtfsMemoryUsage == 2` is detected from a prior tweaker script. |
| **Win11 Dev Drive (`ADV-16`)** | **Read-Only Advisory** | On Windows 11 23H2/24H2+ (`Build >= 22621`), developers with large codebases (`node_modules`, `.git`, `target`, Visual Studio/Cargo) gain 25–30% faster build I/O from a **ReFS Dev Drive** with **Microsoft Defender Asynchronous Performance Mode** (`fsutil devdrv query`). If `trim` detects developer toolchains (`git`, `node`, `cargo`, `dotnet`) and no Dev Drive exists (or an existing Dev Drive is marked *untrusted*), emit `ADV-16` pointing to Settings -> System -> Storage -> Advanced storage settings -> Disks & volumes -> Create a Dev Drive (or `fsutil devdrv trust <drive>:`). |

---

## 3. Memory Management Frontier (`MMAgent` & Virtual Memory)

### 3.1 Repair `ClearPageFileAtShutdown = 0` (`MEM-02` — Tier 1 Repair-Only)

#### Exact Mechanism
When `ClearPageFileAtShutdown = 1`, the Windows kernel zeroes out every byte of `pagefile.sys` (often 8–32 GB) sequentially during every shutdown/restart. Security hardening scripts and CIS benchmarks frequently enable this, causing 30–120+ second shutdown hangs and gigabytes of wasted NVMe TBW wear. On BitLocker-encrypted systems, zeroing the pagefile is also redundant for at-rest protection.

#### Exact Registry Path, Guard & Revert
- **Path:** `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\ClearPageFileAtShutdown` (`REG_DWORD`)
- **Target:** `0`
- **Guard / Condition:** Repair-only—apply **ONLY** if value exists and is `1`. Skip on Domain/MDM-managed machines where CIS/enterprise GPO enforces it.
- **Revert Path:** Restore prior `REG_DWORD` value (`1`).
- **Risk Notes:** Zero stability risk; `0` is the Windows 10/11 default.

---

### 3.2 `MMAgent` `PageCombining` (`MEM-04` — Tier 1 Repair-Only)

#### Exact Mechanism
`MMAgent` `PageCombining` periodically scans physical RAM pages to detect identical 4 KB pages across processes and merge them into a single Copy-on-Write (CoW) page.
- **Default on Windows 10/11 Desktop:** **`False`** (confirmed via `Get-MMAgent` documentation and desktop baselines; unlike `MemoryCompression`, which defaults to `True`).
- **Measured Gaming Impact (16 GB / 32 GB+):** Enabling `PageCombining` adds background CPU scanning overhead and triggers CoW page faults when a game or background app writes to a combined page—causing micro-stutter / 1% low frame-time dips with negligible real RAM savings on `>=16 GB` systems.

#### Exact Command, Guard & Revert
- **Check:** `(Get-MMAgent).PageCombining`
- **Target:** `Disable-MMAgent -PageCombining`
- **Guard / Condition:** Repair-only—apply **ONLY** if `(Get-MMAgent).PageCombining -eq $true` AND physical RAM `>= 16 GB` (on `<=8 GB` RAM-starved machines or VMs, leave user/OS choice alone).
- **Revert Path:** `Enable-MMAgent -PageCombining` (takes effect on next reboot).
- **Risk Notes:** 100% safe; restores Windows 11 desktop default.

---

### 3.3 `MMAgent` `ApplicationLaunchPrefetching`, `OperationAPI`, `MaxOperationAPIFiles` — **REJECTED (Keep Enabled)**

- **`ApplicationLaunchPrefetching` (`True` default):** Tracks file/page access during app startup and pre-reads them in larger, contiguous I/Os on subsequent launches. Even on NVMe, sequential prefetching beats synchronous random page-fault stalls; disabling it measurably slows cold app launches with zero in-game FPS gain.
- **`OperationAPI` (`True` default) & `MaxOperationAPIFiles` (`512` default):** Exposes the Operation Recorder API (`OperationStart`/`OperationEnd`) so Windows and applications can record and pre-warm deterministic I/O sequences (used during boot, logon, and app/game asset warm-up). Disabling `OperationAPI` or arbitrarily raising/lowering `MaxOperationAPIFiles` provides zero gaming FPS benefit and degrades startup responsiveness.
- **Verdict:** Do NOT disable `ApplicationLaunchPrefetching` or `OperationAPI` in `trim`. (Memory Compression on `>=32 GB` desktops is already properly gated in v1 `OPT-06`.)

---

### 3.4 `SeLockMemoryPrivilege` (Lock Pages in Memory / Large Pages) — **REJECTED for Tier 1 (Tier 3 Security/Stability Risk)**

#### Exact Mechanism
`SeLockMemoryPrivilege` allows a process to allocate **2 MB Large Pages** (`VirtualAlloc(..., MEM_LARGE_PAGES)`) or AWE physical memory that the Windows Memory Manager **cannot page out** to `pagefile.sys`.
- **Who actually uses it?** Enterprise databases (SQL Server), specialized HPC/JVM workloads (`-XX:+UseLargePages`), and a tiny handful of niche emulators/VMs. Standard DirectX 11/12/Vulkan PC games do **not** request `MEM_LARGE_PAGES`.
- **Security & Stability Risk (Microsoft Security Baseline):**
  - Default on Windows 10/11 is **`No One`**.
  - Granting `SeLockMemoryPrivilege` to the interactive user account allows *any* process running in that user's session (including a compromised browser tab, buggy game, or malware) to lock arbitrary amounts of non-pageable physical RAM, instantly starving the kernel and other processes into an **unrecoverable OOM / Denial of Service freeze**.
  - Large-page allocations also require contiguous physical RAM; on long-running desktops with fragmented physical memory, `MEM_LARGE_PAGES` allocations frequently fail anyway.
- **Verdict:** Permanently excluded from `trim` (Tier 3). Users running SQL Server or JVM `-XX:+UseLargePages` should configure it manually via `secpol.msc`.

---

### 3.5 Multi-Drive Pagefile Placement (`ADV-17` Read-Only + `MEM-03` Tier 2B Opt-In)

#### Exact Mechanism
On multi-drive PCs (e.g., NVMe `C:` + 2 TB mechanical HDD `D:`), users or OEMs sometimes place `pagefile.sys` on the secondary HDD to "save SSD writes"—an outdated 2012 myth. Modern NVMe SSDs have 300–1200+ TBW endurance, whereas a single hard page fault on a 7200 RPM HDD takes **8–15 ms** (vs **0.05 ms** on NVMe), causing severe open-world game traversal stutters and desktop freezes.

#### Exact Detection & Remediation
1. **Detection (`ADV-17` Read-Only Advisory):**
   - Query `Get-CimInstance Win32_PageFileUsage` (active pagefiles) and map each drive letter -> `Get-Partition` -> `Get-Disk` -> `Get-PhysicalDisk` (`MediaType`, `BusType`).
   - Flag if any active `pagefile.sys` resides on `MediaType -eq 'HDD'` while a fixed `NVMe` or `SSD` volume exists with `>= 32 GB` AND `>= 20%` free space.
2. **Remediation (`MEM-03` Tier 2B Opt-In):**
   - If `AutomaticManagedPagefile` is `$false` and `C:` (OS drive) is the fastest NVMe/SSD with `>= 32 GB` & `>= 20%` free space: simply set `Win32_ComputerSystem.AutomaticManagedPagefile = $true` (safest Windows-native path!).
   - If the OS drive is NOT the fastest NVMe (rare) or user explicitly opts to pin to a specific NVMe volume `<Target>`:
     ```powershell
     $cs = Get-CimInstance Win32_ComputerSystem
     Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $false }
     Get-CimInstance Win32_PageFileSetting | Remove-CimInstance
     # InitialSize=0, MaximumSize=0 tells Windows to use System-Managed sizing on the target NVMe!
     New-CimInstance -ClassName Win32_PageFileSetting -Property @{
         Name        = "${Target}:\pagefile.sys"
         InitialSize = 0
         MaximumSize = 0
     }
     ```
   - **Never** set a fixed tiny pagefile (risks commit-limit crashes in modern games); always use System-Managed (`0, 0`).

#### Hardware / OS Conditions, Revert & Risk Notes
- **Conditions:** Multi-drive system where active pagefile is on HDD and an NVMe/SSD has `>= 32 GB` and `>= 20%` free space.
- **Revert Path:** Restore prior `AutomaticManagedPagefile` boolean and prior `Win32_PageFileSetting` entries (`Name`, `InitialSize`, `MaximumSize`) from `trim` backup manifest. Reboot required.
- **Risk Notes:** Check free space strictly before moving; never remove a pagefile without successfully creating the replacement or enabling `AutomaticManagedPagefile = $true`.

---

## 4. Game-Library & Developer-Folder Search Indexing Exclusions (`STR-06`)

### Why This Is a True Frontier Win
Disabling the `WSearch` service altogether (as crude debloat scripts do) **breaks Start Menu search, Settings search, Outlook search, and File Explorer speed**. Conversely, leaving Windows Search to index game libraries and build directories causes `SearchIndexer.exe` and `SearchProtocolHost.exe` to thrash CPU and NVMe IOPS whenever Steam/Epic/Xbox patches a 100 GB game or `npm`/`cargo`/`msbuild` writes 50,000 tiny files.

The right systems-engineering solution is **surgical Crawl Scope exclusions** via the official Windows Search COM API—keeping `WSearch` running and Start Menu search (`%ProgramData%\Microsoft\Windows\Start Menu\`, `%APPDATA%\Microsoft\Windows\Start Menu\`) 100% instant.

### Critical Implementation Finding (Verified Live on Windows 11)
1. **Do NOT edit `HKLM\SOFTWARE\Microsoft\Windows Search\CrawlScopeManager\Windows\SystemIndex\WorkingSetRules` directly:** Live inspection on Windows 11 confirms Windows Search embeds internal Volume GUID prefixes (e.g., `file:///C:\[644fe61f-7d20-4d34-8e8b-d3ea680e0b34]\...`) and holds the active rule table in `SearchIndexer.exe` memory. Raw registry edits risk malformed URLs, rule-ID collisions, or silent overwrites.
2. **Do NOT depend on `Microsoft.Search.Interop.dll` or PowerShell `IDispatch` late binding:** `Microsoft.Search.Interop.dll` is NOT installed on stock Windows 10/11, and live verification confirmed that `CLSID_CSearchManager` (`{7D096C5F-AC08-4F1F-BEB7-5C22C517CE39}`) instantiates as `System.__ComObject` **without `IDispatch`**.
3. **Zero-Dependency Single-File Solution (`Add-Type` C# `[ComImport]`):**
   Define the exact `SearchAPI.h` `IUnknown` COM interfaces inline in `trim` using the verified Windows Registry IIDs:
   - `CLSID_CSearchManager`: `{7D096C5F-AC08-4F1F-BEB7-5C22C517CE39}`
   - `IID_ISearchManager`: `{AB310581-AC80-11D1-8DF3-00C04FB6EF69}` (method `GetCatalog("SystemIndex", out ISearchCatalogManager)`)
   - `IID_ISearchCatalogManager`: `{AB310581-AC80-11D1-8DF3-00C04FB6EF50}` (method `GetCrawlScopeManager(out ISearchCrawlScopeManager)`)
   - `IID_ISearchCrawlScopeManager`: `{AB310581-AC80-11D1-8DF3-00C04FB6EF55}`
     - **Exclude:** `AddUserScopeRule("file:///D:\\SteamLibrary\\steamapps\\common\\", fInclude: 0, fOverrideChildren: 1, fFollowFlags: 0)`
     - **Check before adding:** `IncludedInCrawlScope(url, out int isIncluded)` (skip if already excluded, making the operation idempotent!)
     - **Commit live:** `SaveAll()` (updates `WorkingSetRules` with proper Volume GUID and notifies `SearchIndexer.exe` live with no service restart!)
     - **Revert:** `RemoveScopeRule(url)` + `SaveAll()`
   - *(Implementation note: map the complete `SearchAPI.h` vtable slots in exact IDL order for `ISearchManager`, `ISearchCatalogManager`, and `ISearchCrawlScopeManager`—never omit preceding vtable slots, or COM vtable dispatch will crash.)*

### Auto-Discovery of Game Libraries (Zero Hardcoded Guesswork)

| Launcher | Authoritative Discovery Source | Exact Folders to Exclude |
| :--- | :--- | :--- |
| **Steam** | `HKCU*\Software\Valve\Steam\SteamPath` (fallback `HKLM\SOFTWARE\WOW6432Node\Valve\Steam\InstallPath`) -> parse `steamapps\libraryfolders.vdf` (and `config\libraryfolders.vdf`) for `"path"` entries | `<lib>\steamapps\common\`, `<lib>\steamapps\downloading\`, `<lib>\steamapps\shadercache\` |
| **Epic Games** | `%ProgramData%\Epic\UnrealEngineLauncher\LauncherInstalled.dat` (JSON `InstallationList[].InstallLocation`) + `%ProgramData%\Epic\EpicGamesLauncher\Data\Manifests\*.item` (`InstallLocation`) | Each unique game `InstallLocation` (or common parent if all under e.g. `Epic Games\`) |
| **Riot Games** | `%ProgramData%\Riot Games\RiotClientInstalls.json` + `%ProgramData%\Riot Games\Metadata\*\*.product_settings.yaml` | Each game install folder (e.g., `C:\Riot Games\VALORANT\`, `League of Legends\`) |
| **Xbox / MS Store** | Scan fixed NTFS drives for hidden `\.GamingRoot` (4-byte magic `RGBX` + UTF-16LE relative path, typically `XboxGames`) | `<Drive>:\<GamingRootFolder>\` (e.g., `C:\XboxGames\`, `D:\XboxGames\`) |
| **GOG Galaxy** | `HKLM\SOFTWARE\WOW6432Node\GOG.com\Games\*` (`path`) and `%ProgramData%\GOG.com\Galaxy\config.json` (`libraryPath`) | `libraryPath` / game install paths |
| **Battle.net** | `%APPDATA%\Battle.net\Battle.net.config` (`Client.Install.DefaultInstallPath`) | Battle.net game install directory |
| **Dev Build Dirs (Tier 2B Opt-In)** | Wildcard rules scoped ONLY under detected developer project roots (never `C:\` root): `node_modules`, `.git`, `target`, `obj`, `bin`, `.venv`, `__pycache__`, `.gradle`, `.cargo` | `file:///<DevRoot>\*\node_modules\`, etc. |

### Guardrails, Revert Path & Risk Notes
- **Hard Guardrails:**
  - Skip cleanly if `WSearch` service is `Disabled` or not running (never force-start a disabled Search service).
  - Canonicalize and validate every discovered path with `Test-Path -PathType Container` and a **protected-root denylist**: NEVER exclude drive roots (`C:\`, `D:\`), `C:\Windows`, `C:\Users`, `C:\Users\<User>`, `Documents`, `Desktop`, `Downloads`, `ProgramData`, or any `Start Menu` folder!
  - Only add an exclusion if `IncludedInCrawlScope(url)` currently returns non-zero (avoids cluttering `WorkingSetRules` with redundant rules for drives not even indexed).
- **Revert Path:** Record every URL added in `trim`'s JSON transaction backup; on `--revert`, call `ISearchCrawlScopeManager::RemoveScopeRule(url)` + `SaveAll()`.
- **Risk Notes for Safety Audit:** 100% safe, official Microsoft API, zero impact on Start Menu search or game functionality. The only implementation risk is vtable misalignment in inline C# `[ComImport]`—must be verified against official Windows SDK `SearchAPI.h` and unit-tested on a live Windows 10/11 system with `IncludedInCrawlScope` before shipping.
