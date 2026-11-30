import Foundation

/// Per-core CPU load for the panel's cores strip (R-11): each core's type is resolved once, on the first panel open
/// (DD-3); each panel round reads every core's ticks and turns the change since the previous round into the strip's
/// groups through `Metrics`. The previous read is dropped on close.
final class Cores {
    /// The read state that a close drops together: the previous ticks and the R-3a debounce.
    private struct Readings {
        var previous: [[UInt32]]?
        var shown = Debounced<[CoreGroup]>()
    }

    private let types: [CoreType]?
    private let coreCount: Int
    private var readings = Readings()

    init() {
        let entries = System.current.cpuCores()
        types = Metrics.coreTypes(entries)
        coreCount = System.current.sysctlInt("hw.ncpu") ?? entries.count
        let grouping = types == nil ? "one group" : "grouped by type"
        EventLog.write("cores: \(coreCount) CPUs, \(entries.count) in the device tree, \(grouping)")
    }

    /// The groups before any load is known: what the strip shows while measuring, and its shape for the short-screen
    /// check.
    var measuring: CoreLoads {
        .groups(Metrics.coreGroups(Array(repeating: nil, count: coreCount), types: types))
    }

    /// One round: the first read after opening is the baseline ("Measuring…"); a failed read keeps the last groups
    /// until 3 fail in a row.
    func sample() -> CoreLoads {
        guard let now = System.current.coreTicks() else { return debounced(nil) }
        defer { readings.previous = now }
        guard let previous = readings.previous else { return measuring }
        let groups = Metrics.coreLoads(from: previous, to: now).map { loads in Metrics.coreGroups(loads, types: types) }
        return debounced(groups)
    }

    private func debounced(_ groups: [CoreGroup]?) -> CoreLoads {
        guard let shown = readings.shown.update(groups) else { return .unavailable }
        return .groups(shown)
    }

    /// Panel closed: the next open starts with a new baseline.
    func reset() { readings = Readings() }
}
