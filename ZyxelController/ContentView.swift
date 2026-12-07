import SwiftUI

struct ContentView: View {
    @StateObject private var manager = ZyxelManager()
    @State private var showRebootConfirm = false
    @State private var showAdvancedInfo = false
    
    let columns = [GridItem(.adaptive(minimum: 56), spacing: 8)]
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 15/255, green: 23/255, blue: 42/255).ignoresSafeArea()
                
                if !manager.isLoggedIn {
                    loginView
                } else {
                    dashboardView
                }
            }
            .navigationTitle("Zyxel NR5103EV2")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(Color(red: 15/255, green: 23/255, blue: 42/255), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                if manager.isLoggedIn {
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: 12) {
                            Button {
                                showRebootConfirm = true
                            } label: {
                                Image(systemName: "arrow.clockwise.circle")
                                    .foregroundColor(.orange)
                            }
                            
                            Button {
                                manager.togglePolling()
                            } label: {
                                Image(systemName: manager.isPollingPaused ? "play.circle" : "pause.circle")
                                    .foregroundColor(manager.isPollingPaused ? .green : .gray)
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("خروج") {
                            manager.logout()
                        }
                        .foregroundColor(.red)
                    }
                }
            }
            .alert("إعادة تشغيل الراوتر", isPresented: $showRebootConfirm) {
                Button("إعادة تشغيل", role: .destructive) {
                    Task { await manager.rebootRouter() }
                }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("هل أنت متأكد من رغبتك في إعادة تشغيل راوتر Zyxel؟ سينقطع الاتصال لمدة دقيقتين.")
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
    }
    
    var cardBackground: Color {
        Color(red: 30/255, green: 41/255, blue: 59/255)
    }
    
    var cardBorder: Color {
        Color(red: 51/255, green: 65/255, blue: 85/255)
    }
    
    // MARK: - Login Screen
    var loginView: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(Color.cyan.opacity(0.15))
                    .frame(width: 96, height: 96)
                    .overlay(Circle().stroke(Color.cyan, lineWidth: 2))
                Text("5G")
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundColor(.cyan)
            }
            .padding(.top, 30)
            
            VStack(spacing: 6) {
                Text("التحكم براوتر Zyxel 5G")
                    .font(.title2.bold())
                    .foregroundColor(.white)
                Text("إصدار NR5103EV2")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
            
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("عنوان الراوتر (IP)")
                        .font(.caption)
                        .foregroundColor(.gray)
                    TextField("192.168.1.1", text: $manager.routerIP)
                        .padding(11)
                        .background(Color(red: 15/255, green: 23/255, blue: 42/255))
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(cardBorder, lineWidth: 1))
                        .keyboardType(.numbersAndPunctuation)
                        .autocapitalization(.none)
                        .multilineTextAlignment(.leading)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("اسم المستخدم")
                        .font(.caption)
                        .foregroundColor(.gray)
                    TextField("admin", text: $manager.username)
                        .padding(11)
                        .background(Color(red: 15/255, green: 23/255, blue: 42/255))
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(cardBorder, lineWidth: 1))
                        .autocapitalization(.none)
                        .multilineTextAlignment(.leading)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("كلمة المرور")
                        .font(.caption)
                        .foregroundColor(.gray)
                    SecureField("أدخل كلمة مرور الراوتر", text: $manager.password)
                        .padding(11)
                        .background(Color(red: 15/255, green: 23/255, blue: 42/255))
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(cardBorder, lineWidth: 1))
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(18)
            .background(cardBackground)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(cardBorder, lineWidth: 1))
            .padding(.horizontal, 20)
            
            if !manager.statusMessage.isEmpty {
                Text(manager.statusMessage)
                    .font(.footnote.bold())
                    .foregroundColor(manager.isSuccessAlert ? .green : .red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            
            Button {
                Task { await manager.login() }
            } label: {
                HStack {
                    if manager.isLoading {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "bolt.horizontal.fill")
                        Text("اتصال بالراوتر")
                            .bold()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.cyan)
                .foregroundColor(.black)
                .cornerRadius(12)
            }
            .padding(.horizontal, 20)
            .disabled(manager.isLoading)
            
            Spacer()
        }
    }
    
    // MARK: - Main Dashboard
    var dashboardView: some View {
        ScrollView {
            VStack(spacing: 14) {
                // 1. Active Status Card
                VStack(spacing: 10) {
                    HStack {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(manager.isPollingPaused ? Color.orange : Color.green)
                                .frame(width: 9, height: 9)
                            Text(manager.signal.INTF_Current_Access_Technology ?? "جاري القراءة...")
                                .font(.headline.bold())
                                .foregroundColor(.white)
                        }
                        Spacer()
                        Text(manager.signal.antennaText)
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.cyan.opacity(0.18))
                            .foregroundColor(.cyan)
                            .cornerRadius(8)
                    }
                    
                    Divider().background(cardBorder)
                    
                    HStack {
                        Text("الترددات المدمجة:")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                        Spacer()
                        let baseBand = manager.signal.INTF_Current_Band ?? "-"
                        let nrBand = (manager.signal.NSA_Band?.isEmpty == false) ? " + \(manager.signal.NSA_Band!)" : ""
                        Text(baseBand + nrBand)
                            .font(.headline.bold())
                            .foregroundColor(.yellow)
                    }
                }
                .padding()
                .background(cardBackground)
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 1))
                
                // 2. 4G & 5G Signal Cards
                HStack(spacing: 10) {
                    signalCard(
                        title: "إشارة 4G LTE",
                        rsrp: manager.signal.INTF_RSRP ?? "-",
                        rsrq: manager.signal.INTF_RSRQ ?? "-",
                        sinr: manager.signal.INTF_SINR ?? "-",
                        accent: .cyan
                    )
                    
                    signalCard(
                        title: "إشارة 5G NR",
                        rsrp: manager.signal.NSA_RSRP ?? "-",
                        rsrq: manager.signal.NSA_RSRQ ?? "-",
                        sinr: manager.signal.NSA_SINR ?? "-",
                        accent: .purple
                    )
                }
                
                // 3. Tower Details Card
                VStack(spacing: 10) {
                    HStack {
                        towerStat(label: "eNB ID", value: manager.signal.enbID)
                        Spacer()
                        towerStat(label: "Cell ID", value: manager.signal.INTF_Cell_ID ?? "-")
                        Spacer()
                        towerStat(label: "PCI", value: manager.signal.INTF_PhyCell_ID ?? "-")
                        Spacer()
                        towerStat(label: "EARFCN", value: manager.signal.primaryEarfcn)
                    }
                    
                    Divider().background(cardBorder)
                    
                    Button {
                        withAnimation { showAdvancedInfo.toggle() }
                    } label: {
                        Text(showAdvancedInfo ? "إخفاء التفاصيل الإضافية ▲" : "تفاصيل إضافية (5G PCI / RSSI) ▼")
                            .font(.caption.bold())
                            .foregroundColor(.cyan)
                    }
                    
                    if showAdvancedInfo {
                        VStack(spacing: 4) {
                            Text("4G RSSI: \(manager.signal.INTF_RSSI ?? "-") dBm  |  5G RSSI: \(manager.signal.NSA_RSSI ?? "-") dBm")
                            Text("5G PCI: \(manager.signal.NSA_PhyCellID ?? "-")  |  5G RFCN: \(manager.signal.NSA_RFCN ?? "-")")
                            Text("Network: \(manager.signal.INTF_Network_In_Use ?? "-")")
                        }
                        .font(.caption2)
                        .foregroundColor(.gray)
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(Color(red: 15/255, green: 23/255, blue: 42/255))
                        .cornerRadius(8)
                    }
                }
                .padding()
                .background(cardBackground)
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 1))
                
                // 4. Quick Presets for Saudi Networks
                VStack(alignment: .leading, spacing: 8) {
                    Text("اختصارات دمج سريعة (5G / 4G):")
                        .font(.caption.bold())
                        .foregroundColor(.gray)
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            presetButton(title: "B1 + B3 + n78", mode: "Auto", bands: ["B1", "B3", "n78"])
                            presetButton(title: "B3 + n78", mode: "Auto", bands: ["B3", "n78"])
                            presetButton(title: "B1 + n78", mode: "Auto", bands: ["B1", "n78"])
                            presetButton(title: "B28 + n78", mode: "Auto", bands: ["B28", "n78"])
                            presetButton(title: "B3 + B28 + n78", mode: "Auto", bands: ["B3", "B28", "n78"])
                            presetButton(title: "4G (B1+B3)", mode: "LTE", bands: ["B1", "B3"])
                        }
                    }
                }
                .padding()
                .background(cardBackground)
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 1))
                
                // 5. Band Selection Grid
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("ترددات الجيل الرابع (4G)")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                        Spacer()
                        Button("مسح الكل") {
                            manager.selectedBands.removeAll()
                        }
                        .font(.caption.bold())
                        .foregroundColor(.red)
                    }
                    
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(manager.lteBands, id: \.self) { band in
                            bandButton(band: band)
                        }
                    }
                    
                    Text("ترددات الجيل الخامس (5G)")
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                        .padding(.top, 4)
                    
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(manager.nrBands, id: \.self) { band in
                            bandButton(band: band)
                        }
                    }
                    
                    Divider().background(cardBorder).padding(.vertical, 4)
                    
                    HStack {
                        Text("وضع الشبكة:")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                        Spacer()
                        Picker("وضع الشبكة", selection: $manager.selectedMode) {
                            ForEach(manager.modes, id: \.0) { mode in
                                Text(mode.1).tag(mode.0)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(.cyan)
                    }
                    
                    if !manager.statusMessage.isEmpty {
                        Text(manager.statusMessage)
                            .font(.footnote.bold())
                            .foregroundColor(manager.isSuccessAlert ? .green : .red)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 4)
                    }
                    
                    HStack(spacing: 10) {
                        Button {
                            Task { await manager.applyBands(resetAll: false) }
                        } label: {
                            HStack {
                                if manager.isLoading {
                                    ProgressView().tint(.black)
                                } else {
                                    Text("تطبيق الترددات")
                                        .bold()
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Color.cyan)
                            .foregroundColor(.black)
                            .cornerRadius(10)
                        }
                        .disabled(manager.isLoading)
                        
                        Button {
                            Task { await manager.applyBands(resetAll: true) }
                        } label: {
                            Text("تلقائي")
                                .bold()
                                .padding(.vertical, 13)
                                .padding(.horizontal, 16)
                                .background(cardBorder)
                                .foregroundColor(.white)
                                .cornerRadius(10)
                        }
                        .disabled(manager.isLoading)
                    }
                }
                .padding()
                .background(cardBackground)
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 1))
            }
            .padding()
        }
    }
    
    // MARK: - Helper Views
    func signalCard(title: String, rsrp: String, rsrq: String, sinr: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.bold())
                .foregroundColor(accent)
            Divider().background(cardBorder)
            
            VStack(spacing: 4) {
                HStack {
                    Text("RSRP:").foregroundColor(.gray)
                    Spacer()
                    Text("\(rsrp) dBm")
                        .bold()
                        .foregroundColor(rsrpColor(rsrp))
                }.font(.caption)
                
                ProgressView(value: progressRatio(rsrp, min: -130, max: -60))
                    .tint(rsrpColor(rsrp))
            }
            
            HStack {
                Text("RSRQ:").foregroundColor(.gray)
                Spacer()
                Text("\(rsrq) dB")
                    .bold()
                    .foregroundColor(.white)
            }.font(.caption)
            
            VStack(spacing: 4) {
                HStack {
                    Text("SINR:").foregroundColor(.gray)
                    Spacer()
                    Text("\(sinr) dB")
                        .bold()
                        .foregroundColor(sinrColor(sinr))
                }.font(.caption)
                
                ProgressView(value: progressRatio(sinr, min: 0, max: 25))
                    .tint(sinrColor(sinr))
            }
        }
        .padding(12)
        .background(cardBackground)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 1))
    }
    
    func progressRatio(_ val: String, min: Double, max: Double) -> Double {
        guard let num = Double(val) else { return 0 }
        let clamped = Swift.max(min, Swift.min(max, num))
        return (clamped - min) / (max - min)
    }
    
    func rsrpColor(_ val: String) -> Color {
        guard let num = Int(val) else { return .gray }
        if num >= -85 { return .green }
        if num >= -100 { return .orange }
        return .red
    }
    
    func sinrColor(_ val: String) -> Color {
        guard let num = Int(val) else { return .gray }
        if num >= 15 { return .green }
        if num >= 5 { return .orange }
        return .red
    }
    
    func towerStat(label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption2)
                .foregroundColor(.gray)
            Text(value)
                .font(.caption.bold())
                .foregroundColor(.white)
        }
    }
    
    func presetButton(title: String, mode: String, bands: [String]) -> some View {
        Button {
            manager.selectedBands = Set(bands)
            manager.selectedMode = mode
        } label: {
            Text(title)
                .font(.caption.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.cyan.opacity(0.15))
                .foregroundColor(.cyan)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.cyan.opacity(0.5), lineWidth: 1))
        }
    }
    
    func bandButton(band: String) -> some View {
        let isSelected = manager.selectedBands.contains(band)
        return Button {
            if isSelected {
                manager.selectedBands.remove(band)
            } else {
                manager.selectedBands.insert(band)
            }
        } label: {
            Text(band)
                .font(.caption.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(isSelected ? Color.green : Color(red: 15/255, green: 23/255, blue: 42/255))
                .foregroundColor(isSelected ? .white : .gray)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.green : cardBorder, lineWidth: 1))
        }
    }
}
