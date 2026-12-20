// Test vectors copied from the Muse Gadget SDK (link_pairing_v5.json, vm-select-v1.json, commit 6a1630e),
// Copyright (c) Meta Platforms, Inc. and affiliates. Licensed under the Apache License, Version 2.0.

import CryptoKit
import Foundation

func hexData(_ hex: String) -> Data {
    var out = Data()
    var i = hex.startIndex
    while i < hex.endIndex {
        let next = hex.index(i, offsetBy: 2)
        out.append(UInt8(hex[i..<next], radix: 16)!)
        i = next
    }
    return out
}

func dataHex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
}

// 1. Official link_pairing_v5.json `community_app_v5` test vector
do {
    let devicePriv = try P256.KeyAgreement.PrivateKey(
        rawRepresentation: hexData("0000000000000000000000000000000000000000000000000000000000000002")
    )
    let session = MusePairingSession(
        nodeId: "homelink-000001",
        deviceId: "hatch-link:02:00:00:00:00:01",
        mac: "02:00:00:00:00:01",
        firmwareVersion: "1.0.0",
        sdkToken: "mgst_testtoken"
    )
    let mobilePub = "BGsX0fLhLEJH-Lzm5WOkQPJ3A32BLeszoPShOUXYmMKWT-NC4v4af5uO5-tKfA-eFivOM1drMV7Oy7ZAaDe_UfU"
    let mobileNonce = "AAECAwQFBgcICQoLDA0ODw"
    let deviceNonce = try MuseBase64URL.decode("EBESExQVFhcYGRobHB0eHw")

    let ready = try session.handleHello([
        "action": "pairing_client_hello",
        "version": 5,
        "pairing_auth": "none",
        "pairing_policy": "confirm_app",
        "mobile_pub": mobilePub,
        "mobile_nonce": mobileNonce,
    ], devicePrivateKey: devicePriv, deviceNonce: deviceNonce)

    expectEqual(ready["device_pub"] as? String, "BHzyexiNA09-ilI4AwS1GsPAiWnid_IbNaYLSPxHZpl4B3dVENuO0EApPZrGn3Qw27p9reY86YIpngS3nSJ4c9E", "v5 device_pub")
    expectEqual(ready["transcript_hash"] as? String, "18Rs196tzddPGuj18pZ8rWObWYpwoDUIwocjnUASj_0", "v5 transcript_hash")
    expectEqual(ready["session_id"] as? String, "z0eNLGw5mczvD4a1F2ubSQ", "v5 session_id")

    // Verify exact session keys against vector
    let keys = MusePairingSession.deriveSessionKeys(
        ecdhSecret: hexData("7cf27b188d034f7e8a52380304b51ac3c08969e277f21b35a60b48fc47669978"),
        mobileNonce: try MuseBase64URL.decode(mobileNonce),
        deviceNonce: deviceNonce,
        transcriptHash: try MuseBase64URL.decode("18Rs196tzddPGuj18pZ8rWObWYpwoDUIwocjnUASj_0")
    )
    expectEqual(dataHex(keys.mobileTx), "ee25e7f1eb3c05cc8465634e5f634deed858862b1c4c35fa434dc926f7facaeb", "v5 mobile_tx_key")
    expectEqual(dataHex(keys.mobileRx), "9abb2954b05e2f5f7112e9bfd41fd970602e27ed07453c1cff51f575de5d0b4e", "v5 mobile_rx_key")

    // Decrypt exact client_finished vector
    let decrypted = try session.decrypt([
        "type": "pairing_encrypted",
        "session_id": "z0eNLGw5mczvD4a1F2ubSQ",
        "counter": "0",
        "ciphertext": "uwNX3KEkix5T6nWce3s2SKPPh-5E31x-UIHFSK6MpMUg562B",
        "tag": "zT4kU6XK-rM7rvt3VEITLg",
    ])
    expectEqual(decrypted, "{\"action\":\"pairing_client_finished\"}", "v5 client_finished decrypt")
    let parsedCmd = try JSONSerialization.jsonObject(with: Data(decrypted.utf8)) as! [String: Any]
    expect(session.handleClientFinished(parsedCmd), "v5 client_finished confirm")
    expect(session.isConfirmed, "v5 confirmed")

    // Encrypt pairing_confirmed with sdk_token and verify mobile can decrypt with mobile_rx_key
    let confirmed = session.encryptStatus("pairing_confirmed")
    expect(confirmed != nil, "encrypt pairing_confirmed")
    if let confirmed {
        let ct = try MuseBase64URL.decode(confirmed["ciphertext"])
        let tag = try MuseBase64URL.decode(confirmed["tag"])
        let nonce = try AES.GCM.Nonce(data: MusePairingSession.recordNonce(direction: 1, counter: 0))
        let aad = MusePairingSession.recordAAD(sessionIdB64: "z0eNLGw5mczvD4a1F2ubSQ", direction: 1, counter: 0)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: tag)
        let plain = try AES.GCM.open(box, using: SymmetricKey(data: keys.mobileRx), authenticating: aad)
        let obj = try JSONSerialization.jsonObject(with: plain) as! [String: Any]
        expectEqual(obj["status"] as? String, "pairing_confirmed", "confirmed status")
        expectEqual(obj["sdk_token"] as? String, "mgst_testtoken", "confirmed sdk_token")
    }
} catch {
    expect(false, "pairing v5 vector threw: \(error)")
}

// 2. BLE Chunk Framing round-trip
do {
    let payload = Data((0..<400).map { UInt8($0 & 0xFF) })
    let chunks = try MuseBLEFraming.encodeChunks(payload, mtu: 23)
    expect(chunks.count > 10, "multiple chunks at mtu 23")
    let asm = MuseBLEChunkAssembler()
    var result: Data?
    for pkt in chunks { result = asm.feed(pkt) }
    expectEqual(result, payload, "BLE chunk reassembly")
} catch {
    expect(false, "BLE framing threw: \(error)")
}

// 3. VM selection vectors (from vm-select-v1.json)
do {
    let vms1 = [
        MuseVM(vmId: "default", vmName: "Primary", vmURL: "wss://default.example/", vmAuthToken: "t1", isDefault: true),
        MuseVM(vmId: "", vmName: "Kitchen", vmURL: "wss://vm-two.example/", vmAuthToken: "t2", isDefault: false),
    ]
    let sel1 = MuseVMSelector.select(from: vms1, preferred: "vm-two")
    expectEqual(sel1?.vm.vmName, "Kitchen", "vm-select url label match")
    expectEqual(sel1?.sessionId, "vm-two", "vm-select sessionId")

    let sel2 = MuseVMSelector.select(from: vms1, preferred: "Kitchen")
    expectEqual(sel2?.vm.vmName, "Primary", "vm name is not id")
    expectEqual(sel2?.sessionId, "default", "vm fallback to default")

    let sel3 = MuseVMSelector.select(from: vms1, preferred: "gone")
    expectEqual(sel3?.vm.vmName, "Primary", "missing preferred falls back to default")
}

// 4. Noise XX handshake + Transport + Control Framing round-trip
do {
    let initiator = MuseNoiseXXInitiator()
    let responder = MuseNoiseXXResponder(payload: Data("hi-gadget".utf8))
    try initiator.initialize()
    try responder.initialize()
    let msg1 = try initiator.writeMessage1()
    let msg2 = try responder.readMessage1AndWriteMessage2(msg1)
    let serverPayload = try initiator.readMessage2(msg2)
    expectEqual(serverPayload, Data("hi-gadget".utf8), "noise msg2 payload")
    let msg3 = try initiator.writeMessage3()
    try responder.readMessage3(msg3)
    expectEqual(initiator.handshakeHash, responder.handshakeHash, "noise handshake hash match")

    let (iSend, iRecv) = try initiator.split()
    let (rSend, rRecv) = try responder.split()
    let client = MuseNoiseTransport(send: iSend, recv: iRecv)

    // Client starts control stream on SERVICE_GADGET
    let (sid, reqFrames) = try client.startStreamRequest(method: "POST", path: "/api/gadget/control", service: .gadget)
    expectEqual(sid, 1, "first stream id is 1")
    expectEqual(reqFrames.count, 1, "small request fits 1 frame")

    // Responder decrypts client's request
    let plainReq = try rRecv.decrypt(ad: Data(), ciphertext: reqFrames[0])
    let rDec = MuseNoiseFrameDecoder()
    let assembledReq = try rDec.decode(plainReq)!
    let svcReq = try MuseServiceRequest.decode(assembledReq)
    expectEqual(svcReq.service, .gadget, "service type gadget")
    let sf = try MuseServiceFrame.decode(svcReq.payload)
    expectEqual(sf.streamId, 1, "frame streamId")
    if case .request(let appReq) = sf.payload {
        expectEqual(appReq.verb, "POST", "req verb")
        expectEqual(appReq.path, "/api/gadget/control", "req path")
        expectEqual(appReq.endBody, false, "stream open")
    } else {
        expect(false, "expected request frame")
    }

    // Large control body spanning multiple Noise chunks (> 65489 bytes)
    let bigText = String(repeating: "A", count: 80_000)
    let bigMsg = try MuseControlFraming.encode(["method": "link.result", "id": "inv1", "ok": true, "payload": ["data": bigText]])
    let bodyFrames = try client.encryptBodyChunk(streamId: sid, data: bigMsg, service: .gadget)
    expect(bodyFrames.count == 2, "80KB message splits into 2 Noise chunks")

    // Server sends a response + length-prefixed link.invoke back to client
    let invokeData = try MuseControlFraming.encode(["method": "link.invoke", "id": "inv-9", "command": "phone.screen", "params": [:]])
    let respFrame = MuseServiceFrame(streamId: sid, payload: .response(MuseApplicationResponse(status: 200, body: invokeData, endBody: false)))
    let svcResp = MuseServiceResponse(payload: respFrame.encode()).encode()
    let respWire = try MuseNoiseFrame.split(svcResp).map { try rSend.encrypt(ad: Data(), plaintext: $0) }
    var decodedFrame: MuseServiceFrame?
    for w in respWire { decodedFrame = try client.decryptFrame(w) }
    if case .response(let appResp) = decodedFrame?.payload {
        expectEqual(appResp.status, 200, "resp status 200")
        let ctrlDec = MuseControlDecoder()
        let msgs = try ctrlDec.feed(appResp.body)
        expectEqual(msgs.count, 1, "1 control message")
        expectEqual(msgs.first?["method"] as? String, "link.invoke", "link.invoke method")
        expectEqual(msgs.first?["command"] as? String, "phone.screen", "link.invoke command")
    } else {
        expect(false, "expected response frame")
    }
} catch {
    expect(false, "Noise XX round-trip threw: \(error)")
}

// 5. macOS BLE advertisement defaults & device_info contract for current iOS Muse builds
do {
    let defaultAdv = MuseBLEAdvertisement(suffixHex6: "a1b2c3")
    expectEqual(MuseBLEAdvertisement.defaultMode, .nameAndService, "default advertisement mode includes service UUID")
    expectEqual(defaultAdv.mode, .nameAndService, "default advertisement is name-and-service")
    expectEqual(defaultAdv.localName, "MG-mac", "macOS default BLE local name is MG-mac")
    expectEqual(defaultAdv.serviceUUIDs, [MuseBLEConstants.serviceUUID], "default advertisement includes Link setup service UUID")
    expect(defaultAdv.fitsMacOSAdvertisementWithServiceUUID, "MG-mac fits within macOS 8-byte name budget beside 128-bit UUID")
    expect(defaultAdv.localName.utf8.count <= 8, "macOS short name is at most 8 UTF-8 bytes")

    let nameOnlyAdv = MuseBLEAdvertisement(mode: .nameOnly, suffixHex6: "a1b2c3")
    expectEqual(nameOnlyAdv.localName, "MuseGadgetA1B2C3", "name-only mode keeps full MuseGadgetXXXXXX name")
    expectEqual(nameOnlyAdv.serviceUUIDs, [], "name-only mode omits service UUIDs")
    expect(!nameOnlyAdv.fitsMacOSAdvertisementWithServiceUUID, "MuseGadgetXXXXXX exceeds macOS 8-byte name budget beside 128-bit UUID")

    expect(MuseBLEAdvertisement.isSemanticFirmwareVersion(MuseBLEAdvertisement.defaultFirmwareVersion), "default firmware version is semantic")
    expect(MuseBLEAdvertisement.isSemanticFirmwareVersion("2.0.2"), "3-part semver accepted")
    expect(MuseBLEAdvertisement.isSemanticFirmwareVersion("1.0"), "2-part semver accepted")
    expect(!MuseBLEAdvertisement.isSemanticFirmwareVersion("unknown"), "unknown rejected as semver")
    expect(!MuseBLEAdvertisement.isSemanticFirmwareVersion("ios-2.0.2"), "prefixed version rejected as semver")
    expect(!MuseBLEAdvertisement.isSemanticFirmwareVersion("1.0.0-beta"), "prerelease suffix rejected as semver")
    expect(!MuseBLEAdvertisement.isSemanticFirmwareVersion(""), "empty version rejected as semver")

    let session = MusePairingSession(
        nodeId: "gadget-a1b2c3",
        deviceId: "hatch-link:02:ad:70:a1:b2:c3",
        mac: "02:ad:70:a1:b2:c3",
        firmwareVersion: MuseBLEAdvertisement.defaultFirmwareVersion,
        sdkToken: "mgst_testtoken"
    )
    let info = session.deviceInfo(networkReady: true)
    expectEqual(info["type"] as? String, "device_info", "device_info type")
    expectEqual(info["node_id"] as? String, "gadget-a1b2c3", "device_info node_id")
    expectEqual(info["version"] as? String, "1.0.0", "device_info semantic version")
    expectEqual(info["firmware_version"] as? String, "1.0.0", "device_info semantic firmware_version")
    expectEqual(info["model"] as? String, "hatch_link", "device_info model")
    expectEqual(info["pairing_protocol"] as? Int, 5, "device_info pairing_protocol")
    expectEqual(info["pairing_auth"] as? String, "none", "device_info pairing_auth")
    expectEqual(info["pairing_auth_epoch"] as? Int, 0, "device_info pairing_auth_epoch")
    expectEqual(info["pairing_policy"] as? String, "confirm_app", "device_info pairing_policy")
    expectEqual(info["network_ready"] as? Bool, true, "device_info network_ready")
}

finish("MuseProtocolTests")
