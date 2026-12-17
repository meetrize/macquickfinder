import Darwin
import Foundation

/// 终止本机 Job 关联的 `Process`，尽量连带其子进程（shell 拉起的前后台命令）。
enum JobProcessTermination {
    /// 将已启动的进程放入独立进程组，便于之后按组信号清理子进程。
    static func adoptOwnProcessGroup(_ process: Process) {
        let pid = process.processIdentifier
        guard pid > 0 else { return }
        _ = setpgid(pid, pid)
    }

    static func terminate(_ process: Process) {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        if pid > 0 {
            // 负 PID：向该进程组发 SIGTERM（shell + 同组子进程）。
            _ = kill(-pid, SIGTERM)
        }
        if process.isRunning {
            process.terminate()
        }
    }
}
