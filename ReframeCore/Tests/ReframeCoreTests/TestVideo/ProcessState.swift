// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Darwin

/// What this process uses right now, for the message of a test that ran out of something.
struct ProcessState: CustomStringConvertible {
    /// In megabytes, as the system counts it when it looks for somebody to end.
    let memory: Int
    let mostMemory: Int
    let threads: Int
    let files: Int
    let mostFiles: Int

    init() {
        var usage = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        (memory, mostMemory) = (Int(usage.ri_phys_footprint >> 20), Int(usage.ri_lifetime_max_phys_footprint >> 20))
        var task = proc_taskinfo()
        proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &task, Int32(MemoryLayout<proc_taskinfo>.size))
        threads = Int(task.pti_threadnum)
        var limit = rlimit()
        getrlimit(RLIMIT_NOFILE, &limit)
        mostFiles = Int(clamping: limit.rlim_cur)
        files = (0 ..< Int32(clamping: min(limit.rlim_cur, 10000))).count { fcntl($0, F_GETFD) != -1 }
    }

    var description: String { "process with \(memory) MB, \(mostMemory) at most, \(threads) threads, \(files) of \(mostFiles) files" }
}
