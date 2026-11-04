import SwiftUI
import ResinroomCore

struct DeviceView: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var printer: PrinterLink
    @StateObject private var camera = PrinterCamera()
    @State private var confirmingStop = false
    @AppStorage("propertiesPanelWidth") private var sidebarWidth = 280.0
    @AppStorage("monitorSidebarVisible") private var sidebarVisible = true
    @State private var stopJobIdentity: String?
    private var connected: Bool { printer.phase == .online }
    private var job: PrinterJob { printer.job }
    var body: some View {
        HStack(alignment:.top,spacing:0) {
            if sidebarVisible {
            ScrollView {
                VStack(spacing:16) {
                    printerCard
                    alertsCard
                }.padding(12)
            }.frame(width: min(360, max(240, sidebarWidth))).frame(maxHeight:.infinity)
            SidebarResizeHandle(width: $sidebarWidth, range: 240...360, trailing: false, label: "Resize printer details") { sidebarVisible = false }
            } else {
                CollapsedSidebarRail(trailing: false, title: "printer details") { sidebarVisible = true }
            }
            VStack(spacing:0) {
                cameraCard.frame(maxWidth:.infinity,maxHeight:.infinity)
                    .padding(.horizontal,16).padding(.top,12).padding(.bottom,16)
                Divider().overlay(AppTheme.propertySeparator)
                // Pinned within the right workspace; the sidebar continues down beside it.
                progressCard.fixedSize(horizontal:false,vertical:true)
                    .padding(.horizontal,16).padding(.top,12).padding(.bottom,16)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background(AppTheme.background)
            .onAppear { printer.refreshPrint(); camera.start(printer.cameraURL) }
            .onChange(of:printer.cameraURL) { _,url in camera.start(url) }
            .onChange(of:camera.error) { _,message in if let message { printer.notice(message,warning:true) } }
            .onDisappear { camera.stop(); printer.setCameraEnabled(false) }
            .confirmationDialog("Stop this print?",isPresented:$confirmingStop,titleVisibility:.visible) {
                Button("Stop print",role:.destructive) {
                    guard printer.job.identity == stopJobIdentity else { printer.notice("The print changed; no stop request was sent.",warning:true); return }
                    printer.control(.stop)
                }
                Button("Keep printing",role:.cancel) {}
            } message: { Text("The current print will end. This cannot be undone.") }
    }
    private var cameraCard: some View {
        VStack(spacing:0) {
            HStack {
                Label("Camera",systemImage:"video").font(.system(size:13,weight:.semibold))
                Spacer()
            }.padding(14)
            ZStack {
                Color.black
                PrinterCameraView(camera:camera)
                if !camera.hasFrame {
                    VStack(spacing:10) {
                        Image(systemName:printer.cameraRequested ? "video" : "video.slash").font(.system(size:28,weight:.light))
                        Text(camera.error ?? printer.cameraError ?? (printer.cameraRequested ? "Connecting to camera…" : "Camera is off"))
                            .font(.system(size:13,weight:.medium)).multilineTextAlignment(.center)
                        if !connected { Text("Connect your printer to view its camera.").font(.caption).foregroundStyle(.secondary) }
                    }.foregroundStyle(.secondary).padding(24)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .environment(\.colorScheme, .dark)
        }.background(AppTheme.panelBackground).clipShape(RoundedRectangle(cornerRadius:12))
    }
    private var progressCard: some View {
        card("Print progress") {
            HStack(alignment:.firstTextBaseline) {
                VStack(alignment:.leading,spacing:5) {
                    Text(connected ? (job.name ?? (job.isPrinting || job.isPaused ? "Current print" : "No active print")) : "Printer offline")
                        .font(.system(size:15,weight:.semibold)).lineLimit(2)
                    Text(connected ? job.state.capitalized : "Connect to see live progress")
                        .font(.system(size:12)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(connected ? job.progress.map { "\(($0*100).formatted(.number.precision(.fractionLength(0))))%" } ?? "—" : "—")
                    .font(.system(size:28,weight:.semibold)).monospacedDigit()
            }
            ProgressView(value:connected ? job.progress ?? 0 : 0).tint(AppTheme.accent)
            if connected,let layer = job.currentLayer,let total = job.totalLayers {
                Text("Layer \(layer.formatted()) / \(total.formatted())").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing:12) {
                metric("Remaining",seconds:connected ? job.remaining : nil)
                metric("Elapsed",seconds:connected ? job.elapsed : nil)
                metric("Total estimate",seconds:connected ? job.total : nil)
            }.padding(.vertical,6)
            HStack {
                if connected,job.isPrinting,let remaining = job.remaining {
                    Text("Estimated finish \(Date().addingTimeInterval(remaining).formatted(date:.omitted,time:.shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let pending = printer.pendingControl { ProgressView().controlSize(.small); Text("\(pending.capitalized) requested…").font(.caption) }
                Button { printer.control(job.isPaused ? .resume : .pause) } label: {
                    Label(job.isPaused ? "Resume" : "Pause",systemImage:job.isPaused ? "play" : "pause")
                        .font(.system(size:14,weight:.semibold)).padding(.horizontal,20)
                        .frame(minWidth:112,minHeight:44)
                        .contentShape(RoundedRectangle(cornerRadius:12))
                }.buttonStyle(SurfaceButtonStyle(background:AppTheme.controlBackground,cornerRadius:12))
                    .disabled(!(job.isPaused ? printer.canResume : printer.canPause))
                Button { stopJobIdentity = job.identity; confirmingStop = true } label: {
                    Label("Stop",systemImage:"stop")
                        .font(.system(size:14,weight:.semibold)).padding(.horizontal,20)
                        .frame(minWidth:112,minHeight:44)
                        .contentShape(RoundedRectangle(cornerRadius:12))
                }.buttonStyle(SurfaceButtonStyle(background:AppTheme.controlBackground,cornerRadius:12))
                    .disabled(!printer.canStop)
            }
        }
    }
    private var printerCard: some View {
        card("Printer") {
            Image("PhotonP1").resizable().aspectRatio(contentMode:.fit).frame(maxWidth:.infinity)
                .clipShape(RoundedRectangle(cornerRadius:4,style:.continuous))
                .accessibilityLabel("Anycubic Photon P1 printer")
            HStack {
                Text(store.selected?.name ?? "Photon P1").font(.system(size:14,weight:.semibold))
                Spacer(); PrinterStatusBadge(printer:printer)
            }
            Text("Single Vat · 223 × 126 × 230 mm").font(.caption).foregroundStyle(.secondary)
            if let temperature = printer.resinTemperature,connected {
                LabeledContent("Resin temperature",value:"\(temperature.formatted(.number.precision(.fractionLength(1)))) °C").font(.system(size:12))
            }
            if let host = store.selected?.host { Text(host).font(.caption).foregroundStyle(.secondary) }
            if printer.isOffline {
                Text("Checking automatically every minute").font(.caption).foregroundStyle(.secondary)
            }
            Divider().overlay(AppTheme.propertySeparator)
            HStack {
                Text(printer.lastUpdate.map { "Updated \($0.formatted(date:.omitted,time:.standard))" } ?? "No live update yet")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if connected {
                    Button("Refresh",action:printer.refreshPrint)
                } else if store.selected != nil {
                    if printer.connectionMenuCanDisconnect { Button("Disconnect",action:store.disconnect) }
                    else { Button("Connect",action:store.connect) }
                }
            }
            if store.selected == nil {
                Text("Use the printer selector above to add your printer.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var alertsCard: some View {
        card("Notifications & alerts") {
            if printer.notices.isEmpty {
                Label("No alerts received",systemImage:"bell").font(.system(size:12)).foregroundStyle(.secondary)
            } else {
                ForEach(Array(printer.notices.prefix(12))) { notice in
                    HStack(alignment:.top,spacing:8) {
                        Image(systemName:notice.warning ? "exclamationmark.triangle" : "info.circle")
                            .foregroundStyle(notice.warning ? AppTheme.warning : Color.secondary)
                        VStack(alignment:.leading,spacing:4) {
                            Text(notice.message).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                            Text(notice.date.formatted(date:.omitted,time:.shortened)).font(.system(size:10)).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical,4)
                    if notice.id != printer.notices.prefix(12).last?.id { Divider().overlay(AppTheme.propertySeparator) }
                }
            }
        }
    }
    private func metric(_ title: String,seconds: Double?) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.system(size:11)).foregroundStyle(.secondary)
            Text(seconds.map { Duration.seconds($0).formatted(.units(allowed:[.hours,.minutes],width:.abbreviated)) } ?? "—")
                .font(.system(size:16,weight:.medium)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func card<Content: View>(_ title: String,@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.system(size:13,weight:.semibold)).padding(.bottom,4)
            content()
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
    }
}
