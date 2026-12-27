import AppKit
import Darwin
import IOKit

struct ProcUse: Identifiable {
    let id: String      // caminho do app, ou nome do processo
    let name: String
    var cpu: Double     // % de um núcleo, como no Monitor de Atividade
    var memory: UInt64
}

struct Reading {
    var cpu = 0.0
    var ram = 0.0
    var down = 0.0
    var up = 0.0
    var gpu: Double?
    var temp: Double?
    var procs: [ProcUse] = []
}

/// Lê os contadores do sistema. Usado sempre na mesma fila serial.
final class Sampler: @unchecked Sendable {
    private let host = mach_host_self()
    private var lastTicks: [UInt32]?
    private var lastNet: [String: (UInt32, UInt32)] = [:]
    private var lastNetTime: Double?
    private var lastProc: [pid_t: UInt64] = [:]
    private var lastProcTime: Double?
    private let thermal = ThermalSensors()
    private let nanosPerTick: Double = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return Double(t.numer) / Double(t.denom)
    }()

    private var clock: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    func read() -> Reading {
        var r = Reading()
        r.cpu = cpu()
        r.ram = ram()
        (r.down, r.up) = network()
        r.gpu = gpu()
        r.temp = thermal.average()
        r.procs = processes()
        return r
    }

    var sensorNames: [String] { thermal.names }

    private func cpu() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let size = Int(count)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: size) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks // usuário, sistema, ocioso, nice
        let now = [t.0, t.1, t.2, t.3]
        defer { lastTicks = now }
        guard let last = lastTicks else { return 0 }
        let d = zip(now, last).map { Double($0 &- $1) }
        let total = d.reduce(0, +)
        return total > 0 ? (total - d[2]) / total * 100 : 0
    }

    /// Mesma conta do Monitor de Atividade: apps + residente + comprimida.
    private func ram() -> Double {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let size = Int(count)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: size) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let apps = Double(info.internal_page_count) - Double(info.purgeable_count)
        let pages = apps + Double(info.wire_count) + Double(info.compressor_page_count)
        return pages * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory) * 100
    }

    /// Só interfaces físicas (en*): assim uma VPN não conta o tráfego em dobro.
    private func network() -> (Double, Double) {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return (0, 0) }
        defer { freeifaddrs(list) }
        var now: [String: (UInt32, UInt32)] = [:]
        var p = list
        while let i = p {
            let name = String(cString: i.pointee.ifa_name)
            if name.hasPrefix("en"), let addr = i.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               let raw = i.pointee.ifa_data {
                let d = raw.assumingMemoryBound(to: if_data.self).pointee
                now[name] = (d.ifi_ibytes, d.ifi_obytes)
            }
            p = i.pointee.ifa_next
        }
        let time = clock
        defer { lastNet = now; lastNetTime = time }
        guard let before = lastNetTime, time > before else { return (0, 0) }
        var down = 0.0, up = 0.0
        for (name, v) in now {
            guard let old = lastNet[name] else { continue }
            down += Double(v.0 &- old.0)
            up += Double(v.1 &- old.1)
        }
        return (down / (time - before), up / (time - before))
    }

    private func gpu() -> Double? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(it) }
        var best: Double?
        while true {
            let service = IOIteratorNext(it)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            guard let raw = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString,
                                                            kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let stats = raw as? [String: Any],
                  let use = stats["Device Utilization %"] as? NSNumber else { continue }
            best = max(best ?? 0, use.doubleValue)
        }
        return best
    }

    private func processes() -> [ProcUse] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        guard n > 0 else { return [] }
        let time = clock
        let elapsed = lastProcTime.map { time - $0 } ?? 0
        var times: [pid_t: UInt64] = [:]
        var groups: [String: ProcUse] = [:]
        var buffer = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(n) where pid > 0 {
            var usage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard ok == 0, proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let spent = usage.ri_user_time &+ usage.ri_system_time
            times[pid] = spent
            var cpu = 0.0
            if let old = lastProc[pid], spent >= old, elapsed > 0 {
                cpu = Double(spent - old) * nanosPerTick / 1e9 / elapsed * 100
            }
            // Processos auxiliares entram na conta do app que os contém.
            let path = String(cString: buffer)
            var id = path
            if let r = path.range(of: ".app/") { id = String(path[..<r.lowerBound]) + ".app" }
            let name = ((id as NSString).lastPathComponent as NSString).deletingPathExtension
            var g = groups[id] ?? ProcUse(id: id, name: name, cpu: 0, memory: 0)
            g.cpu += cpu
            g.memory += usage.ri_phys_footprint
            groups[id] = g
        }
        lastProc = times
        lastProcTime = time
        return Array(groups.values)
    }
}

/// Sensores internos do chip. A Apple não oferece API pública para graus,
/// então as funções são procuradas em tempo de execução e podem faltar.
final class ThermalSensors {
    private typealias Create = @convention(c) (UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    private typealias SetMatching = @convention(c) (UnsafeRawPointer, UnsafeRawPointer) -> Int32
    private typealias CopyServices = @convention(c) (UnsafeRawPointer) -> UnsafeMutableRawPointer?
    private typealias CopyProperty = @convention(c) (UnsafeRawPointer, UnsafeRawPointer) -> UnsafeMutableRawPointer?
    private typealias CopyEvent = @convention(c) (UnsafeRawPointer, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias FloatValue = @convention(c) (UnsafeRawPointer, Int32) -> Double

    private var client: UnsafeMutableRawPointer?
    private var services: [AnyObject] = []
    private var copyEvent: CopyEvent?
    private var floatValue: FloatValue?
    private(set) var names: [String] = []

    init() {
        guard let lib = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let create = dlsym(lib, "IOHIDEventSystemClientCreate"),
              let match = dlsym(lib, "IOHIDEventSystemClientSetMatching"),
              let copy = dlsym(lib, "IOHIDEventSystemClientCopyServices"),
              let prop = dlsym(lib, "IOHIDServiceClientCopyProperty"),
              let event = dlsym(lib, "IOHIDServiceClientCopyEvent"),
              let value = dlsym(lib, "IOHIDEventGetFloatValue"),
              let c = unsafeBitCast(create, to: Create.self)(nil) else { return }
        client = c
        copyEvent = unsafeBitCast(event, to: CopyEvent.self)
        floatValue = unsafeBitCast(value, to: FloatValue.self)

        let filter = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as NSDictionary
        _ = unsafeBitCast(match, to: SetMatching.self)(c, Unmanaged.passUnretained(filter).toOpaque())
        guard let raw = unsafeBitCast(copy, to: CopyServices.self)(c) else { return }
        let found = Unmanaged<NSArray>.fromOpaque(raw).takeRetainedValue() as [AnyObject]
        let key = "Product" as NSString
        let named: [(String, AnyObject)] = found.compactMap { s in
            guard let p = unsafeBitCast(prop, to: CopyProperty.self)(
                Unmanaged.passUnretained(s).toOpaque(), Unmanaged.passUnretained(key).toOpaque()) else { return nil }
            let name = Unmanaged<AnyObject>.fromOpaque(p).takeRetainedValue() as? String
            return name.map { ($0, s) }
        }
        names = named.map { $0.0 }
        // "tdie" são os sensores dentro do chip; sem eles, usa todos.
        let die = named.filter { $0.0.lowercased().contains("tdie") }
        services = (die.isEmpty ? named : die).map { $0.1 }
    }

    func average() -> Double? {
        guard let copyEvent, let floatValue else { return nil }
        let temperature: Int64 = 15
        var values: [Double] = []
        for s in services {
            guard let e = copyEvent(Unmanaged.passUnretained(s).toOpaque(), temperature, 0, 0) else { continue }
            let v = floatValue(e, Int32(temperature << 16))
            Unmanaged<AnyObject>.fromOpaque(e).release()
            if v > 5, v < 130 { values.append(v) }
        }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

/// Uma leitura a cada 2 segundos, compartilhada por todos os widgets de sistema.
@MainActor
final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()

    @Published private(set) var now = Reading()
    @Published private(set) var history: [String: [Double]] = [:]
    let sampler = Sampler()
    private let queue = DispatchQueue(label: "baseline.leituras", qos: .utility)
    private var timer: Timer?

    private init() {
        if Demo.on {
            now = Demo.reading
            history = ["cpu": Demo.curve(18, swing: 14, phase: 1), "ram": Demo.curve(62, swing: 3, phase: 0),
                       "gpu": Demo.curve(27, swing: 9, phase: 2), "temp": Demo.curve(46, swing: 5, phase: 3),
                       "down": Demo.curve(2_400_000, swing: 1_100_000, phase: 0.5),
                       "up": Demo.curve(180_000, swing: 160_000, phase: 2)]
            return
        }
        tick()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let sampler = self.sampler
        queue.async {
            let r = sampler.read()
            DispatchQueue.main.async { SystemMonitor.shared.apply(r) }
        }
    }

    private func apply(_ r: Reading) {
        now = r
        push("cpu", r.cpu); push("ram", r.ram); push("down", r.down); push("up", r.up)
        if let g = r.gpu { push("gpu", g) }
        if let t = r.temp { push("temp", t) }
    }

    private func push(_ key: String, _ value: Double) {
        history[key] = Array(((history[key] ?? []) + [value]).suffix(150))
    }
}
