#if DEBUG
import Darwin
import Foundation

/// DEBUG performance harness, driven by launch arguments so a simulator (or the phone)
/// can run it with nobody touching the screen:
///
/// - `-stressFeed`: the attempt feed pages through every video, one every 250 ms.
/// - `-stressGrid`: the Library grid scrolls from the bottom to the top and back.
/// - `-stressOpenClose`: the feed is opened and closed on a different video, 60 times.
///
/// Every step prints `[Stress] <label> <MB>` — the process's physical footprint, the
/// number jetsam kills on — so a leak reads as a line that only goes up.
enum StressProbe {
    static func on(_ flag: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains(flag)
    }

    static var footprintMB: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Double(info.phys_footprint) / 1_048_576
    }

    static func mark(_ label: String) {
        print(String(format: "[Stress] %@ %.1f", label, footprintMB))
    }
}
#endif
