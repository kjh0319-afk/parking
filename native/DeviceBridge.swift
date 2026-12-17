import Foundation
import Flutter
import CoreMotion
import UserNotifications

final class DeviceBridge: NSObject {
    private let altimeter = CMAltimeter()
    private var pressurePending: FlutterResult?
    private var measurementID = UUID()
    func register(_ messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "com.parking.parking/device", binaryMessenger: messenger)
        channel.setMethodCallHandler { [self] call, result in
            switch call.method {
            case "pressure":
                if pressurePending != nil { result(FlutterError(code: "BUSY", message: "Sensor busy", details: nil)); return }
                guard CMAltimeter.isRelativeAltitudeAvailable() else { result(nil); return }
                pressurePending = result
                let requestID = UUID(); measurementID = requestID
                altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, error in
                    self?.finishPressure(error == nil ? data.map { $0.pressure.doubleValue * 10.0 } : nil)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if self?.measurementID == requestID { self?.finishPressure(nil) } }
            case "notify":
                let args = call.arguments as? [String: Any]
                let text = args?["text"] as? String ?? "주차 위치"
                let center = UNUserNotificationCenter.current()
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
                    guard granted && error == nil else { DispatchQueue.main.async { result(false) }; return }
                    let content = UNMutableNotificationContent()
                    content.title = "내 차 주차 위치"; content.body = text; content.sound = .default
                    let request = UNNotificationRequest(identifier: "parking", content: content, trigger: nil)
                    center.add(request) { error in DispatchQueue.main.async { result(error == nil) } }
                }
            case "cancelNotification":
                let center = UNUserNotificationCenter.current()
                center.removePendingNotificationRequests(withIdentifiers: ["parking"])
                center.removeDeliveredNotifications(withIdentifiers: ["parking"])
                result(nil)
            default: result(FlutterMethodNotImplemented)
            }
        }
    }
    private func finishPressure(_ value: Double?) {
        guard let callback = pressurePending else { return }
        pressurePending = nil; altimeter.stopRelativeAltitudeUpdates(); callback(value)
    }
}
