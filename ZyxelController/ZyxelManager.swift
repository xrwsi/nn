import Foundation
import Combine
import CommonCrypto
import Security

struct SignalStatus: Codable {
    var Antenna_Status: String?
    var INTF_Current_Access_Technology: String?
    var INTF_Network_In_Use: String?
    var INTF_Current_Band: String?
    var INTF_Cell_ID: String?
    var INTF_PhyCell_ID: String?
    var INTF_RFCN: String?
    var INTF_RSRP: String?
    var INTF_RSRQ: String?
    var INTF_SINR: String?
    var INTF_RSSI: String?
    var INTF_Uplink_Bandwidth: String?
    var INTF_Downlink_Bandwidth: String?
    var NSA_Band: String?
    var NSA_PhyCellID: String?
    var NSA_RFCN: String?
    var NSA_RSRP: String?
    var NSA_RSRQ: String?
    var NSA_SINR: String?
    var NSA_RSSI: String?
    
    var enbID: String {
        guard let cidStr = INTF_Cell_ID, let cid = Int(cidStr) else { return "-" }
        return String(cid / 256)
    }
    
    var primaryEarfcn: String {
        guard let rfcn = INTF_RFCN else { return "-" }
        return rfcn.components(separatedBy: ",").first ?? "-"
    }
    
    var antennaText: String {
        if Antenna_Status == "1" { return "داخلية (INT)" }
        if Antenna_Status != nil { return "خارجية (EXT)" }
        return "-"
    }
}

struct DalStatusResponse: Codable {
    let result: String?
    let content: String?
    let iv: String?
    let Object: [SignalStatus]?
}

struct RSAKeyResponse: Codable {
    let RSAPublickKey: String?
    let RSAPublicKey: String?
}

struct EncryptedLoginPayload: Codable {
    let content: String
    let key: String
    let iv: String
}

struct LoginRequest: Codable {
    let Input_Account: String
    let Input_Passwd: String
    let currLang: String
    let RememberPassword: Int
}

struct LoginResponse: Codable {
    let result: String?
    let sessionkey: String?
    let AesKey: String?
}

@MainActor
class ZyxelManager: ObservableObject {
    @Published var routerIP: String = UserDefaults.standard.string(forKey: "routerIP") ?? "192.168.1.1"
    @Published var username: String = UserDefaults.standard.string(forKey: "username") ?? "admin"
    @Published var password: String = UserDefaults.standard.string(forKey: "password") ?? ""
    
    @Published var isLoggedIn: Bool = false
    @Published var isLoading: Bool = false
    @Published var isSuccessAlert: Bool = false
    @Published var isPollingPaused: Bool = false
    @Published var statusMessage: String = ""
    @Published var signal: SignalStatus = SignalStatus()
    
    @Published var selectedBands: Set<String> = ["B1", "B3", "n78"]
    @Published var selectedMode: String = "Auto"
    
    private var sessionKey: String = ""
    private var aesKey: String = ""
    private var timer: Timer?
    private let session: URLSession
    
    let lteBands = ["B1", "B3", "B5", "B7", "B8", "B20", "B28", "B32", "B38", "B40", "B41", "B42", "B43"]
    let nrBands = ["n1", "n3", "n5", "n7", "n8", "n20", "n28", "n38", "n40", "n41", "n77", "n78"]
    let modes = [
        ("Auto", "تلقائي (5G / 4G)"),
        ("NR5G-NSA", "5G NSA فقط"),
        ("NR5G-SA", "5G SA فقط"),
        ("LTE", "4G LTE فقط")
    ]
    
    init() {
        let config = URLSessionConfiguration.default
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 8
        self.session = URLSession(configuration: config)
    }
    
    private var baseURL: String {
        let cleaned = routerIP
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "http://", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "https://", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "http://\(cleaned)"
    }
    
    // MARK: - Hybrid RSA + AES-256-CBC Encryption for Zyxel Login
    private func stripASN1SubjectPublicKeyInfoHeader(_ spkiData: Data) -> Data {
        // Standard 2048-bit RSA SPKI DER header is 24 bytes starting with 0x30 0x82
        let bytes = [UInt8](spkiData)
        guard bytes.count > 24, bytes[0] == 0x30, bytes[1] == 0x82 else { return spkiData }
        if let bitStringIdx = bytes.firstIndex(of: 0x03), bitStringIdx + 4 < bytes.count {
            if bytes[bitStringIdx + 1] == 0x82 && bytes[bitStringIdx + 4] == 0x00 {
                return Data(bytes[(bitStringIdx + 5)...])
            } else if bytes[bitStringIdx + 1] == 0x81 && bytes[bitStringIdx + 3] == 0x00 {
                return Data(bytes[(bitStringIdx + 4)...])
            }
        }
        return spkiData
    }
    
    private func encryptRSA(data: Data, pemPublicKey: String) -> Data? {
        let cleanBase64 = pemPublicKey
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: " ", with: "")
        
        guard let derData = Data(base64Encoded: cleanBase64) else { return nil }
        let pkcs1Data = stripASN1SubjectPublicKeyInfoHeader(derData)
        
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 2048
        ]
        
        var error: Unmanaged<CFError>?
        guard let secKey = SecKeyCreateWithData(pkcs1Data as CFData, attributes as CFDictionary, &error) ??
                           SecKeyCreateWithData(derData as CFData, attributes as CFDictionary, &error) else {
            return nil
        }
        
        guard let cipherData = SecKeyCreateEncryptedData(secKey, .rsaEncryptionPKCS1, data as CFData, &error) else {
            return nil
        }
        return cipherData as Data
    }
    
    private func decryptAES(base64Content: String, base64Key: String, base64IV: String) -> String? {
        guard let data = Data(base64Encoded: base64Content),
              let keyData = Data(base64Encoded: base64Key),
              let ivData = Data(base64Encoded: base64IV) else { return nil }
        
        let bufferSize = data.count + kCCBlockSizeAES128
        var buffer = Data(count: bufferSize)
        var numBytesDecrypted: size_t = 0
        
        let status = buffer.withUnsafeMutableBytes { bufferBytes in
            data.withUnsafeBytes { dataBytes in
                ivData.withUnsafeBytes { ivBytes in
                    keyData.withUnsafeBytes { keyBytes in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, keyData.count,
                            ivBytes.baseAddress,
                            dataBytes.baseAddress, data.count,
                            bufferBytes.baseAddress, bufferSize,
                            &numBytesDecrypted
                        )
                    }
                }
            }
        }
        
        guard status == kCCSuccess else { return nil }
        buffer.removeSubrange(numBytesDecrypted..<buffer.count)
        return String(data: buffer, encoding: .utf8)
    }
    
    private func encryptAES(jsonString: String, base64Key: String) -> [String: String]? {
        guard let data = jsonString.data(using: .utf8),
              let keyData = Data(base64Encoded: base64Key) else { return nil }
        
        var ivBytes = [UInt8](repeating: 0, count: kCCBlockSizeAES128)
        _ = SecRandomCopyBytes(kSecRandomDefault, kCCBlockSizeAES128, &ivBytes)
        let ivData = Data(ivBytes)
        
        let bufferSize = data.count + kCCBlockSizeAES128
        var buffer = Data(count: bufferSize)
        var numBytesEncrypted: size_t = 0
        
        let status = buffer.withUnsafeMutableBytes { bufferBytes in
            data.withUnsafeBytes { dataBytes in
                ivData.withUnsafeBytes { ivPtr in
                    keyData.withUnsafeBytes { keyPtr in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress, keyData.count,
                            ivPtr.baseAddress,
                            dataBytes.baseAddress, data.count,
                            bufferBytes.baseAddress, bufferSize,
                            &numBytesEncrypted
                        )
                    }
                }
            }
        }
        
        guard status == kCCSuccess else { return nil }
        buffer.removeSubrange(numBytesEncrypted..<buffer.count)
        return [
            "content": buffer.base64EncodedString(),
            "iv": ivData.base64EncodedString()
        ]
    }
    
    private func fetchRSAPublicKey() async -> String? {
        guard let url = URL(string: "\(baseURL)/getRSAPublickKey") else { return nil }
        guard let (data, response) = try? await session.data(from: url),
              let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200,
              let keyObj = try? JSONDecoder().decode(RSAKeyResponse.self, from: data) else {
            return nil
        }
        return keyObj.RSAPublickKey ?? keyObj.RSAPublicKey
    }
    
    // MARK: - Authentication
    func login() async {
        guard !password.isEmpty else {
            isSuccessAlert = false
            statusMessage = "أدخل كلمة مرور الراوتر أولاً"
            return
        }
        
        isLoading = true
        statusMessage = ""
        
        UserDefaults.standard.set(routerIP.trimmingCharacters(in: .whitespaces), forKey: "routerIP")
        UserDefaults.standard.set(username.trimmingCharacters(in: .whitespaces), forKey: "username")
        UserDefaults.standard.set(password, forKey: "password")
        
        guard let url = URL(string: "\(baseURL)/UserLogin") else {
            isLoading = false
            isSuccessAlert = false
            statusMessage = "عنوان IP غير صحيح"
            return
        }
        
        let encodedPassword = Data(password.utf8).base64EncodedString()
        let rawLoginPayload = LoginRequest(
            Input_Account: username.trimmingCharacters(in: .whitespaces),
            Input_Passwd: encodedPassword,
            currLang: "en",
            RememberPassword: 1
        )
        
        guard let rawLoginData = try? JSONEncoder().encode(rawLoginPayload),
              let rawLoginString = String(data: rawLoginData, encoding: .utf8) else {
            isLoading = false
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // Fetch RSA Public Key and encrypt login payload using Hybrid AES-256-CBC + RSA
        if let rsaPem = await fetchRSAPublicKey() {
            var randomKeyBytes = [UInt8](repeating: 0, count: 32) // AES-256
            _ = SecRandomCopyBytes(kSecRandomDefault, 32, &randomKeyBytes)
            let sessionAesKeyBase64 = Data(randomKeyBytes).base64EncodedString()
            
            if let aesEncrypted = encryptAES(jsonString: rawLoginString, base64Key: sessionAesKeyBase64),
               let contentB64 = aesEncrypted["content"],
               let ivB64 = aesEncrypted["iv"],
               let keyUtf8Data = sessionAesKeyBase64.data(using: .utf8),
               let rsaEncryptedKey = encryptRSA(data: keyUtf8Data, pemPublicKey: rsaPem) {
                
                self.aesKey = sessionAesKeyBase64
                let encPayload = EncryptedLoginPayload(
                    content: contentB64,
                    key: rsaEncryptedKey.base64EncodedString(),
                    iv: ivB64
                )
                request.httpBody = try? JSONEncoder().encode(encPayload)
            } else {
                request.httpBody = rawLoginData
            }
        } else {
            request.httpBody = rawLoginData
        }
        
        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResp = response as? HTTPURLResponse else {
                isLoading = false
                isSuccessAlert = false
                statusMessage = "تعذر الاتصال بالراوتر"
                return
            }
            
            // Parse response (handle both plain JSON and AES-encrypted JSON)
            var finalData = data
            if let wrapper = try? JSONDecoder().decode(DalStatusResponse.self, from: data),
               let c = wrapper.content, let i = wrapper.iv, !self.aesKey.isEmpty,
               let decStr = decryptAES(base64Content: c, base64Key: self.aesKey, base64IV: i),
               let decData = decStr.data(using: .utf8) {
                finalData = decData
            }
            
            if let loginRes = try? JSONDecoder().decode(LoginResponse.self, from: finalData) {
                if loginRes.result == "ZCFG_SUCCESS" {
                    self.sessionKey = loginRes.sessionkey ?? ""
                    if let serverAes = loginRes.AesKey, !serverAes.isEmpty {
                        self.aesKey = serverAes
                    }
                    if self.sessionKey.isEmpty {
                        await fetchSessionKeyFallback()
                    }
                    await fetchCurrentBands()
                    self.isLoggedIn = true
                    self.isPollingPaused = false
                    self.isSuccessAlert = true
                    self.statusMessage = ""
                    startMonitoring()
                } else if loginRes.result == "Decrypt Fail" {
                    isSuccessAlert = false
                    statusMessage = "فشل فك تشفير الدخول (Decrypt Fail)"
                } else {
                    isSuccessAlert = false
                    statusMessage = "اسم المستخدم أو كلمة المرور غير صحيحة"
                }
            } else if httpResp.statusCode != 200 {
                isSuccessAlert = false
                statusMessage = "فشل تسجيل الدخول (رمز \(httpResp.statusCode))! تأكد من كلمة المرور."
            } else {
                isSuccessAlert = false
                statusMessage = "استجابة غير متوقعة من الراوتر"
            }
        } catch {
            isSuccessAlert = false
            statusMessage = "تعذر الوصول للراوتر: \(error.localizedDescription)"
        }
        
        isLoading = false
    }
    
    private func fetchSessionKeyFallback() async {
        guard let url = URL(string: "\(baseURL)/cgi-bin/DAL?oid=session_key") else { return }
        if let (data, _) = try? await session.data(from: url) {
            var targetData = data
            if let wrapper = try? JSONDecoder().decode(DalStatusResponse.self, from: data),
               let c = wrapper.content, let i = wrapper.iv, !aesKey.isEmpty,
               let decStr = decryptAES(base64Content: c, base64Key: aesKey, base64IV: i),
               let decData = decStr.data(using: .utf8) {
                targetData = decData
            }
            if let json = try? JSONSerialization.jsonObject(with: targetData) as? [String: Any],
               let obj = (json["Object"] as? [[String: Any]])?.first,
               let key = (obj["sessionkey"] as? String) ?? (obj["zySessionKey"] as? String) {
                self.sessionKey = key
            }
        }
    }
    
    private func fetchCurrentBands() async {
        guard let url = URL(string: "\(baseURL)/cgi-bin/DAL?oid=cellwan_band") else { return }
        if let (data, _) = try? await session.data(from: url) {
            var targetData = data
            if let wrapper = try? JSONDecoder().decode(DalStatusResponse.self, from: data),
               let c = wrapper.content, let i = wrapper.iv, !aesKey.isEmpty,
               let decStr = decryptAES(base64Content: c, base64Key: aesKey, base64IV: i),
               let decData = decStr.data(using: .utf8) {
                targetData = decData
            }
            if let json = try? JSONSerialization.jsonObject(with: targetData) as? [String: Any],
               let obj = (json["Object"] as? [[String: Any]])?.first {
                if let prefBands = obj["INTF_Preferred_Bands"] as? String, !prefBands.isEmpty {
                    let list = prefBands.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    if list.count < 18 {
                        self.selectedBands = Set(list)
                    }
                }
                if let prefTech = obj["INTF_Preferred_Access_Technology"] as? String, !prefTech.isEmpty {
                    self.selectedMode = prefTech
                }
            }
        }
    }
    
    // MARK: - Live Monitoring
    func togglePolling() {
        isPollingPaused.toggle()
        if isPollingPaused {
            stopMonitoring()
        } else {
            startMonitoring()
        }
    }
    
    func startMonitoring() {
        stopMonitoring()
        guard !isPollingPaused else { return }
        Task { await fetchStatus() }
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { await self?.fetchStatus() }
        }
    }
    
    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }
    
    func fetchStatus() async {
        guard let url = URL(string: "\(baseURL)/cgi-bin/DAL?oid=cellwan_status") else { return }
        do {
            let (data, response) = try await session.data(from: url)
            if let httpResp = response as? HTTPURLResponse, (httpResp.statusCode == 403 || httpResp.statusCode == 401) {
                stopMonitoring()
                isLoggedIn = false
                isSuccessAlert = false
                statusMessage = "انتهت الجلسة، يرجى إعادة الاتصال"
                return
            }
            
            let decoded = try JSONDecoder().decode(DalStatusResponse.self, from: data)
            if let currentSignal = decoded.Object?.first {
                self.signal = currentSignal
            } else if let content = decoded.content, let iv = decoded.iv, !aesKey.isEmpty,
                      let decryptedStr = decryptAES(base64Content: content, base64Key: aesKey, base64IV: iv),
                      let decryptedData = decryptedStr.data(using: .utf8),
                      let decryptedObj = try? JSONDecoder().decode(DalStatusResponse.self, from: decryptedData),
                      let currentSignal = decryptedObj.Object?.first {
                self.signal = currentSignal
            }
        } catch {
            // Ignore transient polling errors
        }
    }
    
    // MARK: - Generic PUT Sender
    private func sendPut(oid: String, payloadDict: [String: Any], successMsg: String) async {
        isLoading = true
        let keyParam = sessionKey.isEmpty ? "" : "&sessionkey=\(sessionKey)"
        guard let url = URL(string: "\(baseURL)/cgi-bin/DAL?oid=\(oid)\(keyParam)") else {
            isLoading = false
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !sessionKey.isEmpty {
            request.setValue(sessionKey, forHTTPHeaderField: "CSRFToken")
            request.setValue(sessionKey, forHTTPHeaderField: "X-CSRF-Token")
            request.setValue(sessionKey, forHTTPHeaderField: "zySessionKey")
        }
        
        if !aesKey.isEmpty,
           let rawData = try? JSONSerialization.data(withJSONObject: payloadDict),
           let rawString = String(data: rawData, encoding: .utf8),
           let encryptedDict = encryptAES(jsonString: rawString, base64Key: aesKey) {
            request.httpBody = try? JSONSerialization.data(withJSONObject: encryptedDict)
        } else {
            request.httpBody = try? JSONSerialization.data(withJSONObject: payloadDict)
        }
        
        do {
            let (data, response) = try await session.data(for: request)
            if let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200 {
                var targetData = data
                if let wrapper = try? JSONDecoder().decode(DalStatusResponse.self, from: data),
                   let c = wrapper.content, let i = wrapper.iv, !aesKey.isEmpty,
                   let decStr = decryptAES(base64Content: c, base64Key: aesKey, base64IV: i),
                   let decData = decStr.data(using: .utf8) {
                    targetData = decData
                }
                if let json = try? JSONSerialization.jsonObject(with: targetData) as? [String: Any],
                   let res = json["result"] as? String {
                    if res == "ZCFG_SUCCESS" {
                        isSuccessAlert = true
                        statusMessage = successMsg
                    } else {
                        isSuccessAlert = false
                        statusMessage = "خطأ من الراوتر: \(res)"
                    }
                } else {
                    isSuccessAlert = true
                    statusMessage = successMsg
                }
            } else {
                isSuccessAlert = false
                statusMessage = "رفض الراوتر الأمر (رمز الخطأ \((response as? HTTPURLResponse)?.statusCode ?? 0))"
            }
        } catch {
            isSuccessAlert = false
            statusMessage = "فشل الإرسال: \(error.localizedDescription)"
        }
        
        isLoading = false
    }
    
    // MARK: - Controls
    func applyBands(resetAll: Bool = false) async {
        let bandsToApply: String
        let modeToApply: String
        
        if resetAll {
            bandsToApply = (lteBands + nrBands).joined(separator: ",")
            modeToApply = "Auto"
            selectedBands.removeAll()
            selectedMode = "Auto"
        } else {
            guard !selectedBands.isEmpty else {
                isSuccessAlert = false
                statusMessage = "اختر تردداً واحداً على الأقل!"
                return
            }
            bandsToApply = Array(selectedBands).sorted().joined(separator: ",")
            modeToApply = selectedMode
        }
        
        let payload: [String: Any] = [
            "INTF_Preferred_Access_Technology": modeToApply,
            "INTF_Preferred_Bands": bandsToApply
        ]
        
        let msg = resetAll ? "تمت إعادة الترددات للوضع التلقائي (Auto)" : "تم تطبيق (\(bandsToApply)) بنجاح! انتظر 10 ثوانٍ."
        await sendPut(oid: "cellwan_band", payloadDict: payload, successMsg: msg)
    }
    
    func rebootRouter() async {
        isLoading = true
        let keyParam = sessionKey.isEmpty ? "" : "?sessionkey=\(sessionKey)"
        guard let url = URL(string: "\(baseURL)/cgi-bin/Reboot\(keyParam)") else {
            isLoading = false
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        if !sessionKey.isEmpty {
            request.setValue(sessionKey, forHTTPHeaderField: "CSRFToken")
            request.setValue(sessionKey, forHTTPHeaderField: "zySessionKey")
        }
        _ = try? await session.data(for: request)
        isSuccessAlert = true
        statusMessage = "تم إرسال أمر إعادة تشغيل الراوتر..."
        isLoading = false
    }
    
    func logout() {
        stopMonitoring()
        isLoggedIn = false
        sessionKey = ""
        aesKey = ""
        statusMessage = ""
        signal = SignalStatus()
    }
}
