// Portions adapted from the Muse Gadget SDK (linux/src/musegadget/ble_setup.py, commit 6a1630e; and
// linux/src/musegadget/data/ble_helper.swift from the unmerged pull request #702),
// Copyright (c) Meta Platforms, Inc. and affiliates. Licensed under the Apache License, Version 2.0.
// Modified for MuseDive for iPhone. See NOTICE and THIRD_PARTY_NOTICES.md.

import AppKit
import CoreBluetooth
import CryptoKit
import Foundation

/// One-time macOS BLE pairing helper for Adv Pilot -> Muse Gadget.
/// Advertises the Muse Link BLE setup service (`7fdd3d1c-38ea-46cf-8b46-314ecf5f240c`)
/// as `MuseGadgetXXXXXX`, completes Community Pairing v5 with the iPhone's Muse app,
/// verifies the credentials against `/fetch_vms`, and writes a 0600 pairing JSON file.
final class MuseBLEPairer: NSObject, CBPeripheralManagerDelegate {
    private let serviceUUID = CBUUID(string: MuseBLEConstants.serviceUUID)
    private let rxUUID = CBUUID(string: MuseBLEConstants.rxUUID)
    private let txUUID = CBUUID(string: MuseBLEConstants.txUUID)

    private var manager: CBPeripheralManager!
    private var txChar: CBMutableCharacteristic!
    private var subscribedCentral: CBCentral?
    private let assembler = MuseBLEChunkAssembler()
    private let session: MusePairingSession
    private let localName: String
    private let advertisementMode: String
    private let outPath: String
    private let sdkToken: String
    private var plaintextBlocked = false
    private var txQueue = [Data]()
    private var txTimerScheduled = false
    private var lastTXValue = Data()
    private var completed = false
    private var didEverSubscribe = false
    private var connectionGeneration: UInt64 = 0
    private var activeVerifyTask: URLSessionDataTask?
    private let startedAt = Date()
    private let chunkStaggerSeconds: TimeInterval = 0.05

    private func logEvent(_ msg: String) {
        let ms = Int(Date().timeIntervalSince(startedAt) * 1000)
        print("[\(ms)ms] \(msg)")
        fflush(stdout)
    }

    init(sdkToken: String, outPath: String, advertisementMode: String = "name-only", pairingPolicy: String = MusePairingSession.policyApp) {
        self.sdkToken = sdkToken
        self.outPath = outPath
        self.advertisementMode = advertisementMode
        // Deterministic-format locally-administered MAC & gadget-xxxxxx node id
        let hex6 = String(format: "%06x", UInt32.random(in: 0...0xFFFFFF))
        let b1 = hex6.prefix(2), b2 = hex6.dropFirst(2).prefix(2), b3 = hex6.suffix(2)
        let mac = "02:ad:70:\(b1):\(b2):\(b3)"
        let nodeId = "gadget-\(hex6)"
        let deviceId = "hatch-link:\(mac)"
        // In `name-only` mode (default, per rjohnt/muse-gadget-macos), advertise the full `MuseGadgetXXXXXX`
        // name without the 128-bit UUID in the advert packet so macOS never drops the name; the GATT service
        // remains published normally. In `name-and-service` mode, use the 6-byte `MG-mac` name beside the UUID.
        self.localName = advertisementMode == "name-and-service" ? "MG-mac" : "MuseGadget\(hex6.uppercased())"
        self.session = MusePairingSession(
            nodeId: nodeId,
            deviceId: deviceId,
            mac: mac,
            firmwareVersion: "1.0.0",
            sdkToken: sdkToken,
            pairingPolicy: pairingPolicy
        )
        super.init()
        manager = CBPeripheralManager(
            delegate: self,
            queue: .main,
            options: [CBPeripheralManagerOptionShowPowerAlertKey: true]
        )
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            peripheral.removeAllServices()
            let rx = CBMutableCharacteristic(
                type: rxUUID,
                properties: [.write, .writeWithoutResponse],
                value: nil,
                permissions: [.writeable]
            )
            let tx = CBMutableCharacteristic(
                type: txUUID,
                properties: [.read, .notify],
                value: nil,
                permissions: [.readable]
            )
            txChar = tx
            let service = CBMutableService(type: serviceUUID, primary: true)
            service.characteristics = [rx, tx]
            peripheral.add(service)
        case .poweredOff:
            fputs("Bluetooth is powered off on this Mac. Please turn Bluetooth on.\n", stderr)
            exit(1)
        case .unauthorized:
            fputs("Bluetooth permission denied for this terminal/process.\n", stderr)
            exit(1)
        default:
            break
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            fputs("Failed to add BLE service: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
        var payload: [String: Any] = [CBAdvertisementDataLocalNameKey: localName]
        if advertisementMode == "name-and-service" {
            payload[CBAdvertisementDataServiceUUIDsKey] = [serviceUUID]
        }
        peripheral.startAdvertising(payload)
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            fputs("Failed to start BLE advertising: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
        print("READY name=\(localName) node_id=\(session.nodeId)")
        print("In the iPhone Muse app: Settings > Devices > Developer mode > Allow community devices -> Add Device -> select \(localName)")
        print("When prompted to choose Wi-Fi, tap \"Use current connection\" (no Wi-Fi password needed).")
        print("（Wi-Fi選択画面が出たら「Use current connection」をそのままタップしてください・パスワード不要）")
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, !self.didEverSubscribe, !self.completed else { return }
            print("""
            HINT: Still waiting for the Muse app to subscribe.
            If your iPhone shows "Could not connect" on the same Apple ID as this Mac (iCloud CloudPaired Bluetooth key desync):
              1) Toggle Bluetooth off/on on Mac & iPhone (or restart Mac) and retry
              2) Run this helper from a Mac Guest / non-iCloud user account (no extra hardware needed)
              3) Or add \(self.localName) from the Muse app on an Android phone / another Apple ID device
            If \(self.localName) did not appear in the scan list at all, retry with: --advertisement name-and-service
            （同じApple IDのMac⇔iPhoneで「Could not connect」になる場合は、iCloudのBluetooth鍵ズレの可能性があります：①Bluetoothオンオフ／Mac再起動 ②iCloud未サインインのMac別ユーザーで実行 ③別端末のMuseアプリから追加）
            """)
            fflush(stdout)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        if let existing = subscribedCentral, existing.identifier != central.identifier {
            logEvent("Rejected second central subscription")
            return
        }
        didEverSubscribe = true
        subscribedCentral = central
        connectionGeneration &+= 1
        logEvent("BLE central subscribed (gen=\(connectionGeneration) maxUpdateValueLength=\(central.maximumUpdateValueLength))")
        drainTX()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        if subscribedCentral?.identifier == central.identifier {
            let gen = connectionGeneration
            connectionGeneration &+= 1
            subscribedCentral = nil
            txQueue.removeAll()
            txTimerScheduled = false
            lastTXValue = Data()
            activeVerifyTask?.cancel()
            activeVerifyTask = nil
            if !completed {
                assembler.reset()
                plaintextBlocked = false
                session.reset()
                logEvent("BLE central disconnected before completion (gen=\(gen)); still advertising...")
            }
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard request.characteristic.uuid == txUUID else {
            peripheral.respond(to: request, withResult: .readNotPermitted)
            return
        }
        if let sub = subscribedCentral, request.central.identifier != sub.identifier {
            peripheral.respond(to: request, withResult: .insufficientAuthorization)
            return
        }
        logEvent("BLE central read TX offset=\(request.offset)")
        if request.offset > lastTXValue.count {
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = lastTXValue.subdata(in: request.offset..<lastTXValue.count)
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard !requests.isEmpty else { return }
        guard let sub = subscribedCentral else {
            logEvent("Rejected write before subscribe")
            peripheral.respond(to: requests[0], withResult: .insufficientAuthorization)
            return
        }
        var writes: [Data] = []
        for req in requests {
            let value = req.value ?? Data()
            if req.central.identifier != sub.identifier || req.characteristic.uuid != rxUUID {
                peripheral.respond(to: requests[0], withResult: .writeNotPermitted)
                return
            } else if req.offset == 0 {
                writes.append(value)
            } else if req.offset == writes.last?.count {
                writes[writes.count - 1].append(value)
            } else {
                peripheral.respond(to: requests[0], withResult: .invalidOffset)
                return
            }
        }
        peripheral.respond(to: requests[0], withResult: .success)
        let gen = connectionGeneration
        for value in writes {
            logEvent("RX write bytes=\(value.count)")
            if let message = assembler.feed(value) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                    guard let self, self.connectionGeneration == gen else { return }
                    self.handleMessage(message, decrypted: false)
                }
            }
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        logEvent("BLE peripheralManagerIsReady")
        drainTX()
    }

    // MARK: - Protocol handling

    private func handleMessage(_ raw: Data, decrypted: Bool) {
        guard let obj = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else {
            sendStatus("error_invalid_command")
            return
        }
        let action = (obj["action"] as? String) ?? ""
        print("RX action=\(action) decrypted=\(decrypted)")
        fflush(stdout)

        let sensitive: Set<String> = ["provision", "provision_v2", "wifi_scan", "ota", "device.ota", "unpair", "set_wifi", "set_auth"]

        if !decrypted && action == "pairing_client_hello" {
            do {
                let ready = try session.handleHello(obj)
                plaintextBlocked = true
                sendJSON(ready)
            } catch MusePairingError.status(let st) {
                sendStatus(st)
            } catch {
                sendStatus("error_pairing_invalid_hello")
            }
        } else if !decrypted && action == "pairing_encrypted" {
            do {
                let plain = try session.decrypt(obj)
                handleMessage(Data(plain.utf8), decrypted: true)
            } catch MusePairingError.status(let st) {
                sendStatus(st)
            } catch {
                sendStatus("error_pairing_decrypt")
            }
        } else if action == "get_device_info" {
            sendJSON(session.deviceInfo(networkReady: true))
        } else if !decrypted && plaintextBlocked {
            // ignore plaintext after pairing started
        } else if !decrypted && sensitive.contains(action) {
            sendStatus("error_encryption_required")
        } else if decrypted && action == "pairing_client_finished" {
            if session.handleClientFinished(obj) {
                print("Pairing confirmed by Muse app!")
                fflush(stdout)
                if session.pairingPolicy == MusePairingSession.policyButton {
                    sendStatus("pairing_confirm_required")
                    let gen = connectionGeneration
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                        guard let self, self.connectionGeneration == gen else { return }
                        self.sendStatus("pairing_confirmed")
                    }
                } else {
                    sendStatus("pairing_confirmed")
                }
            } else {
                sendStatus("error_pairing_decrypt")
            }
        } else if decrypted && sensitive.contains(action) && !session.isConfirmed {
            sendStatus("error_pairing_confirm_required")
        } else if decrypted && action == "wifi_scan" {
            sendEncryptedJSON([
                "type": "wifi_scan_result",
                "networks": [["ssid": "Use current connection", "rssi": -40, "secure": false]],
            ])
        } else if decrypted && action == "provision_v2" {
            handleProvision(obj)
        } else {
            sendStatus("error_unknown_action")
        }
    }

    private func handleProvision(_ cmd: [String: Any]) {
        func str(_ k: String) -> String { (cmd[k] as? String) ?? "" }
        guard cmd["ssid"] is String, cmd["password"] is String,
              !str("access_token").isEmpty, !str("refresh_token").isEmpty,
              str("token_type") == "device" else {
            sendStatus("error_missing_credentials")
            return
        }
        let apiURL = str("api_url")
        let apiURLv2 = str("api_url_v2")
        let noiseHost = str("noise_host")
        guard MuseServerHosts.apiAllowed(apiURL),
              MuseServerHosts.apiAllowed(apiURLv2),
              MuseServerHosts.noiseAllowed(noiseHost) else {
            sendStatus("error_invalid_host")
            return
        }
        guard activeVerifyTask == nil else {
            sendStatus("error_operation_in_progress")
            return
        }
        guard session.markProvisioning() else {
            sendStatus("error_pairing_confirm_required")
            return
        }
        let record = MusePairingRecord(
            node_id: session.nodeId,
            access_token: str("access_token"),
            refresh_token: str("refresh_token"),
            username: str("username"),
            api_url: apiURL,
            api_url_v2: apiURLv2.isEmpty ? MuseBLEConstants.defaultAPIBase : apiURLv2,
            noise_host: noiseHost.isEmpty ? MuseBLEConstants.defaultNoiseHost : noiseHost,
            preferred_vm_id: MuseVMSelector.sanitizePreferredVM(cmd["preferred_vm_id"]),
            sdk_token: sdkToken
        )

        sendStatus("wifi_connecting")
        sendStatus("wifi_connected")

        // Verify token against /fetch_vms before saving
        let root = MuseServerHosts.apiRoot(record.api_url_v2)
        guard let url = URL(string: root + "/fetch_vms") else {
            sendStatus("error_invalid_host")
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(record.access_token)", forHTTPHeaderField: "Authorization")
        req.setValue("1.0.0", forHTTPHeaderField: "X-API-Version")
        req.setValue("advpilot-ios/0.2.0", forHTTPHeaderField: "User-Agent")

        let gen = connectionGeneration
        activeVerifyTask?.cancel()
        let task = URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self, self.connectionGeneration == gen, self.session.currentState == .provisioning else { return }
                self.activeVerifyTask = nil
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if let err {
                    fputs("VM verify failed: \(err.localizedDescription)\n", stderr)
                    self.sendStatus("error_auth_failed")
                    return
                }
                guard code == 200, let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      json["vm_list"] is [Any] else {
                    fputs("VM verify rejected: HTTP \(code)\n", stderr)
                    self.sendStatus("error_auth_failed")
                    return
                }
                do {
                    let encoded = try JSONEncoder().encode(record)
                    let outURL = URL(fileURLWithPath: self.outPath)
                    try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    guard FileManager.default.createFile(atPath: outURL.path, contents: encoded, attributes: [.posixPermissions: 0o600]) else {
                        fputs("Failed to create pairing file at \(outURL.path)\n", stderr)
                        self.sendStatus("error_storage")
                        return
                    }
                    self.completed = true
                    self.sendStatus("auth_ok")
                    print("PAIRED_OK saved=\(outURL.path) node_id=\(record.node_id)")
                    fflush(stdout)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        self.manager.stopAdvertising()
                        exit(0)
                    }
                } catch {
                    fputs("Failed to save pairing: \(error.localizedDescription)\n", stderr)
                    self.sendStatus("error_storage")
                }
            }
        }
        activeVerifyTask = task
        task.resume()
    }

    // MARK: - TX helpers

    private func sendJSON(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        enqueueChunked(data)
    }

    private func sendEncryptedJSON(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8),
              let env = session.encryptJSON(text) else { return }
        sendJSON(env)
    }

    private static let plaintextStatuses: Set<String> = [
        "error_encryption_required",
        "error_pairing_invalid_hello",
        "error_pairing_unavailable",
        "error_pairing_decrypt",
    ]

    private func sendStatus(_ status: String) {
        if let env = session.encryptStatus(status) {
            sendJSON(env)
        } else if !plaintextBlocked, Self.plaintextStatuses.contains(status) {
            enqueueRaw([Data(status.utf8)])
        } else {
            logEvent("TX status suppressed: \(status)")
        }
    }

    private func enqueueChunked(_ data: Data) {
        let maxPayload = subscribedCentral?.maximumUpdateValueLength ?? 157
        let mtu = max(23, min(maxPayload, 160) + 3)
        guard let chunks = try? MuseBLEFraming.encodeChunks(data, mtu: mtu) else { return }
        logEvent("TX \(data.count)B -> \(chunks.count) chunk(s) (mtu=\(mtu))")
        enqueueRaw(chunks)
    }

    private func enqueueRaw(_ packets: [Data]) {
        txQueue.append(contentsOf: packets)
        drainTX()
    }

    private func drainTX() {
        guard !txTimerScheduled, !txQueue.isEmpty, let central = subscribedCentral else { return }
        let next = txQueue[0]
        lastTXValue = next
        if manager.updateValue(next, for: txChar, onSubscribedCentrals: [central]) {
            txQueue.removeFirst()
            let idx = next.count >= 3 && next[0] == 0xFE ? "\(next[1])/\(next[2])" : "raw"
            logEvent("TX sent \(next.count)B (chunk=\(idx) remaining=\(txQueue.count))")
            let gen = connectionGeneration
            txTimerScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + chunkStaggerSeconds) { [weak self] in
                guard let self, self.connectionGeneration == gen else { return }
                self.txTimerScheduled = false
                self.drainTX()
            }
        } else {
            logEvent("TX backpressure (remaining=\(txQueue.count))")
        }
    }
}

// MARK: - CLI entry point

@main
enum MusePairCLI {
    static func main() {
        var tokenFile = ""
        var outPath = "Config/muse-pairing.json"
        var advertisementMode = "name-only"
        var pairingPolicy = MusePairingSession.policyApp
        var timeoutSeconds: Double = 600
        var args = Array(CommandLine.arguments.dropFirst())
        while !args.isEmpty {
            let flag = args.removeFirst()
            switch flag {
            case "--token-file":
                if !args.isEmpty { tokenFile = args.removeFirst() }
            case "--out":
                if !args.isEmpty { outPath = args.removeFirst() }
            case "--advertisement":
                if !args.isEmpty { advertisementMode = args.removeFirst() }
            case "--policy":
                if !args.isEmpty { pairingPolicy = args.removeFirst() }
            case "--timeout":
                if !args.isEmpty, let v = Double(args.removeFirst()) { timeoutSeconds = v }
            default:
                break
            }
        }

        guard ["name-only", "name-and-service"].contains(advertisementMode) else {
            fputs("--advertisement must be name-only or name-and-service\n", stderr)
            exit(2)
        }

        guard !tokenFile.isEmpty,
              let rawToken = try? String(contentsOfFile: tokenFile, encoding: .utf8) else {
            fputs("Usage: muse-pair --token-file <path-to-mgst-token> [--out Config/muse-pairing.json] [--advertisement name-only|name-and-service]\n", stderr)
            exit(2)
        }
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.hasPrefix("mgst_"), token.count >= 12 else {
            fputs("SDK token must start with mgst_\n", stderr)
            exit(2)
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let pairer = MuseBLEPairer(sdkToken: token, outPath: outPath, advertisementMode: advertisementMode, pairingPolicy: pairingPolicy)
        withExtendedLifetime(pairer) {
            DispatchQueue.main.asyncAfter(deadline: .now() + timeoutSeconds) {
                fputs("Pairing timed out after \(Int(timeoutSeconds))s\n", stderr)
                exit(1)
            }
            app.run()
        }
    }
}
