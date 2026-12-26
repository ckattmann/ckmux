import Darwin

/// Reads detailed topology, falling back to public kernel identity when libproc denies it.
struct DarwinProcessInfoReader {
    func readBSDInfo(_ pid: pid_t) -> proc_bsdinfo? {
        readBSDInfo(pid, bulkTopology: nil)
    }

    func readBSDInfo(_ pid: pid_t, bulkTopology: DarwinProcessBulkTopology?) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = MemoryLayout<proc_bsdinfo>.stride
        if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(size)) == size { return info }
        if let table = bulkTopology?.table {
            return table[pid].flatMap { Self.bsdInfo(pid, from: $0) }
        }
        // libproc denies detailed records for other users, even though the
        // public process topology is readable. Keep those parent edges so an
        // unrelated protected process does not disable descendant accounting.
        // Its memory remains unavailable unless the resource APIs can read it.
        return fallbackBSDInfo(pid)
    }
    /// Whether no process with this PID exists anymore. A PID that exited
    /// after it was listed holds nothing, so it is absent rather than unreadable.
    func processHasExited(_ pid: pid_t) -> Bool {
        errno = 0
        return kill(pid, 0) != 0 && errno == ESRCH
    }
    /// Reads only the public topology and generation fields needed by the index.
    func fallbackBSDInfo(_ pid: pid_t) -> proc_bsdinfo? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, u_int(mib.count), &process, &size, nil, 0) == 0,
              size == MemoryLayout<kinfo_proc>.stride,
              process.kp_proc.p_pid == pid else { return nil }
        return Self.bsdInfo(pid, from: process)
    }

    static func bsdInfo(_ pid: pid_t, from process: kinfo_proc) -> proc_bsdinfo? {
        let start = process.kp_proc.p_un.__p_starttime
        guard start.tv_sec >= 0, start.tv_usec >= 0 else { return nil }
        var info = proc_bsdinfo()
        info.pbi_pid = UInt32(pid)
        info.pbi_ppid = UInt32(max(0, process.kp_eproc.e_ppid))
        info.pbi_pgid = UInt32(max(0, process.kp_eproc.e_pgid))
        info.e_tpgid = UInt32(max(0, process.kp_eproc.e_tpgid))
        info.e_tdev = UInt32(bitPattern: process.kp_eproc.e_tdev)
        info.pbi_start_tvsec = UInt64(start.tv_sec)
        info.pbi_start_tvusec = UInt64(start.tv_usec)
        withUnsafeMutableBytes(of: &info.pbi_comm) { destination in
            withUnsafeBytes(of: process.kp_proc.p_comm) { source in
                destination.copyBytes(from: source.prefix(destination.count - 1))
            }
        }
        return info
    }
}

/// One whole-table kernel read shared by the denied processes of a single enumeration.
final class DarwinProcessBulkTopology {
    /// Nil when the table could not be read; callers then read each PID separately.
    private(set) lazy var table: [pid_t: kinfo_proc]? = Self.load()

    private static func load() -> [pid_t: kinfo_proc]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        let stride = MemoryLayout<kinfo_proc>.stride
        for _ in 0..<3 {
            var size = 0
            guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return nil }
            size += 64 * stride
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<kinfo_proc>.alignment)
            defer { buffer.deallocate() }
            guard sysctl(&mib, u_int(mib.count), buffer, &size, nil, 0) == 0 else {
                if errno == ENOMEM { continue }
                return nil
            }
            let records = UnsafeBufferPointer(
                start: buffer.assumingMemoryBound(to: kinfo_proc.self), count: size / stride
            )
            var table: [pid_t: kinfo_proc] = [:]
            table.reserveCapacity(records.count)
            for record in records { table[record.kp_proc.p_pid] = record }
            return table
        }
        return nil
    }
}
