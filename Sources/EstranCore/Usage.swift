import Foundation
import IOKit

/// Resource use of one process, read from the kernel.
public struct ProcessUsage: Sendable {
    public var footprintMB: Double
    public var cpuSeconds: Double
    public var energyJoules: Double
    public var wakeups: UInt64
    public var at: Date

    public init?(pid: pid_t) {
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
            }
        }
        guard result == 0 else { return nil }
        // CPU times are in Mach ticks, which are not nanoseconds on Apple silicon.
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let ticks = Double(info.ri_user_time + info.ri_system_time)
        footprintMB = Double(info.ri_phys_footprint) / 1_048_576
        cpuSeconds = ticks * Double(timebase.numer) / Double(timebase.denom) / 1e9
        energyJoules = Double(info.ri_energy_nj) / 1e9
        wakeups = info.ri_interrupt_wkups + info.ri_pkg_idle_wkups
        at = .now
    }

    public func cpuPercent(since earlier: ProcessUsage) -> Double {
        100 * (cpuSeconds - earlier.cpuSeconds) / max(at.timeIntervalSince(earlier.at), 0.001)
    }

    /// Zero on Intel, where the kernel does not attribute energy.
    public func milliwatts(since earlier: ProcessUsage) -> Double {
        1000 * (energyJoules - earlier.energyJoules) / max(at.timeIntervalSince(earlier.at), 0.001)
    }
}

/// Whole-GPU load, every app included. macOS has no public per-process figure.
public func systemGPUPercent() -> Double? {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(iterator) }
    var highest: Double?
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        let statistics = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?
            .takeRetainedValue() as? [String: Any]
        if let load = statistics?["Device Utilization %"] as? Double {
            highest = max(highest ?? 0, load)
        }
    }
    return highest
}
