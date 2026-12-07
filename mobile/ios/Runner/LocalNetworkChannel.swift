import Flutter
import Foundation
import Network

/// Channel `luckydrink/local_network` (Wi-Fi mode, iOS only).
///
/// Apple has no API that reports the Local Network permission (TN3179), so:
///  * `prompt(host)` makes iOS show the permission dialog right away by
///    connecting a UDP socket to a LAN address. Connecting a datagram socket
///    sends no packet, it only asks the system for a route.
///  * `probe(host, port)` opens an `NWConnection` to the host and reports why it
///    could not connect: `"denied"` when the path is unsatisfied with
///    `.localNetworkDenied`, `"ok"` when it connected, otherwise `"unreachable"`.
final class LocalNetworkChannel {
  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "luckydrink.local_network")

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "luckydrink/local_network", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self,
        let args = call.arguments as? [String: Any],
        let host = args["host"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "host is required", details: nil))
        return
      }
      switch call.method {
      case "prompt":
        self.prompt(host: host)
        result(nil)
      case "probe":
        let port = (args["port"] as? Int) ?? 47391
        self.probe(host: host, port: port, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func prompt(host: String) {
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = UInt16(9).bigEndian  // discard; nothing is sent
    guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return }
    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    guard fd >= 0 else { return }
    defer { close(fd) }
    withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        _ = connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
  }

  private func probe(host: String, port: Int, result: @escaping FlutterResult) {
    guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
      result("unreachable")
      return
    }
    let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
    var finished = false
    func finish(_ value: String) {
      if finished { return }
      finished = true
      connection.cancel()
      DispatchQueue.main.async { result(value) }
    }
    connection.stateUpdateHandler = { state in
      switch state {
      case .ready:
        finish("ok")
      case .waiting:
        if #available(iOS 14.2, *),
          connection.currentPath?.unsatisfiedReason == .localNetworkDenied
        {
          finish("denied")
        }
      case .failed:
        finish("unreachable")
      default:
        break
      }
    }
    connection.start(queue: queue)
    queue.asyncAfter(deadline: .now() + 3) { finish("unreachable") }
  }
}
