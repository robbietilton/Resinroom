import SwiftUI
import ResinroomCore
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    @State private var importUnit: ImportUnit = .millimeters
    private let accent = Color(red: 0.47, green: 0.87, blue: 0.71)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "cube.transparent.fill").font(.title2).foregroundStyle(accent)
                Text("Resinroom").font(.system(size: 18, weight: .semibold))
                Divider().frame(height: 22)
                Text(workspace.title).foregroundStyle(.secondary)
                Spacer()
                Label("Offline workspace", systemImage: "wifi.slash").font(.callout).foregroundStyle(.secondary)
                Button(action: workspace.arrange) { Label("Arrange", systemImage: "square.grid.3x3") }
                    .help("Arrange all parts with 5 mm spacing and a 3 mm edge margin; preserve orientations and drop to plate.")
                    .disabled(workspace.objects.isEmpty || workspace.busyMessage != nil)
                Button(action: workspace.chooseImport) { Label("Import model", systemImage: "plus") }
                    .buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black)
                    .disabled(workspace.busyMessage != nil)
            }.padding(.horizontal, 22).padding(.vertical, 16)
            Divider()
            HStack(spacing: 0) {
                sidebar.frame(width: 220)
                Divider()
                ZStack(alignment: .topLeading) {
                    MetalViewport(workspace: workspace)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("PREPARE").font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(2).foregroundStyle(accent)
                        Text("Photon P1 · Single vat").font(.headline)
                        Text("223 × 126 × 230 mm · nominal volume").font(.caption).foregroundStyle(.secondary)
                    }.padding(20).allowsHitTesting(false)
                    VStack {
                        HStack {
                            Spacer()
                            Button { workspace.cameraCommand = .init(action: .home) } label: { Image(systemName: "house") }.help("Frame build plate")
                            Button(action: workspace.frameSelection) { Image(systemName: "viewfinder") }.help("Frame selected (.)")
                            Button { workspace.cameraCommand = .init(action: .top) } label: { Text("Top") }
                            Button { workspace.cameraCommand = .init(action: .front) } label: { Text("Front") }
                            Button { workspace.cameraCommand = .init(action: .toggleProjection) } label: { Image(systemName: "cube") }.help("Perspective / orthographic")
                        }.buttonStyle(.bordered).padding(18)
                        Spacer()
                    }
                    if workspace.objects.isEmpty && workspace.busyMessage == nil {
                        VStack(spacing: 14) {
                            Image(systemName: "square.stack.3d.up").font(.system(size: 38, weight: .light)).foregroundStyle(accent)
                            Text("Start with a model").font(.system(size: 25, weight: .medium))
                            Text("Drop an STL or OBJ onto the plate").foregroundStyle(.secondary)
                            HStack {
                                Button("Choose file…", action: workspace.chooseImport).buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black)
                                Button("Try a sample", action: workspace.sample).buttonStyle(.bordered)
                            }
                        }.padding(32).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if let message = workspace.busyMessage {
                        HStack(spacing: 12) {
                            ProgressView().controlSize(.small)
                            Text(message)
                            if message.hasPrefix("Importing") { Button("Cancel", action: workspace.cancelJob) }
                        }.padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 50)
                    }
                }
                .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                    guard workspace.busyMessage == nil, workspace.pendingImport == nil, let provider = providers.first else { return false }
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in
                            guard workspace.busyMessage == nil else { return }
                            if ["stl","obj"].contains(url.pathExtension.lowercased()) { workspace.pendingImport = url }
                            else { workspace.errorMessage = "Drop an STL or OBJ model. Other import formats are planned." }
                        }
                    }
                    return true
                }
                Divider()
                inspector.frame(width: 280)
            }
            Divider()
            HStack {
                Circle().fill(accent).frame(width: 6, height: 6)
                Text("\(workspace.objects.count) parts · \(workspace.objects.reduce(0) { $0 + $1.mesh.triangleCount }.formatted()) triangles")
                Spacer()
                Text("MMB orbit   ·   Shift MMB pan   ·   Scroll zoom   ·   . frame")
            }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 10)
        }
        .background(Color(red: 0.075, green: 0.085, blue: 0.10))
        .sheet(isPresented: Binding(get: { workspace.pendingImport != nil }, set: { if !$0 { workspace.pendingImport = nil } })) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Choose model units").font(.title2.bold())
                Text(workspace.pendingImport?.lastPathComponent ?? "").foregroundStyle(.secondary)
                Text("STL and OBJ don’t reliably specify units. Choose the units used when this file was exported.").fixedSize(horizontal: false, vertical: true)
                Picker("Source units", selection: $importUnit) { ForEach(ImportUnit.allCases) { Text($0.rawValue).tag($0) } }
                HStack {
                    Spacer()
                    Button("Cancel") { workspace.pendingImport = nil }.keyboardShortcut(.cancelAction)
                    Button("Import") { if let url = workspace.pendingImport { workspace.importModel(url: url, unit: importUnit) } }
                        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }
            }.padding(28).frame(width: 400)
        }
        .alert("Resinroom", isPresented: Binding(get: { workspace.errorMessage != nil }, set: { if !$0 { workspace.errorMessage = nil } })) {
            Button("OK") { workspace.errorMessage = nil }
        } message: { Text(workspace.errorMessage ?? "") }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("OBJECTS").font(.caption.bold()).tracking(1.5); Spacer(); Text("\(workspace.objects.count)").foregroundStyle(.secondary) }.padding(.horizontal, 16).padding(.top, 20)
            List(selection: $workspace.selection) {
                ForEach(workspace.objects) { object in
                    HStack(spacing: 10) {
                        Image(systemName: "cube").foregroundStyle(object.id == workspace.selection ? accent : .secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(object.name).lineLimit(1)
                            Text("\(object.mesh.triangleCount.formatted()) triangles").font(.caption2).foregroundStyle(.secondary)
                        }
                        if !BuildPlate.contains(object.worldBounds) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("Outside build volume") }
                    }.padding(.vertical, 5).tag(object.id)
                }
            }.listStyle(.sidebar).scrollContentBackground(.hidden)
            HStack {
                Button(action: workspace.duplicate) { Image(systemName: "plus.square.on.square") }.help("Duplicate selected")
                Button(action: workspace.deleteSelection) { Image(systemName: "trash") }.help("Delete selected")
                Spacer()
            }.disabled(workspace.selection == nil || workspace.busyMessage != nil).padding(.horizontal, 16)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("WORKSPACE PREVIEW").font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(accent)
                Text("Supports, slicing, and printer delivery are coming next.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Add sample block", action: workspace.sample).disabled(workspace.busyMessage != nil)
            }.padding(16)
        }
    }

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("INSPECTOR").font(.caption.bold()).tracking(1.5)
                if let object = workspace.selected {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(object.name).font(.title3.bold())
                        Text("\(object.worldBounds.size.x.formatted(.number.precision(.fractionLength(2)))) × \(object.worldBounds.size.y.formatted(.number.precision(.fractionLength(2)))) × \(object.worldBounds.size.z.formatted(.number.precision(.fractionLength(2)))) mm")
                            .font(.caption).foregroundStyle(.secondary)
                        if !BuildPlate.contains(object.worldBounds) {
                            Label("Outside build volume", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Divider()
                    TransformEditor(object: object, apply: workspace.apply).id(object.id)
                    HStack {
                        Button("Center", action: workspace.center)
                        Button("Drop to plate", action: workspace.drop)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Mesh checks").font(.headline)
                            Spacer()
                            Button("Check", action: workspace.inspectSelected)
                        }
                        if let report = workspace.inspections[object.mesh.id] {
                            Label(report.hasEdgeIssues ? "Edge issues found" : "No edge issues found",
                                  systemImage: report.hasEdgeIssues ? "exclamationmark.triangle" : "checkmark.circle")
                                .foregroundStyle(report.hasEdgeIssues ? Color.orange : accent).font(.caption)
                            LabeledContent("Open edges", value: report.boundaryEdges.formatted())
                            LabeledContent("Non-manifold edges", value: report.nonManifoldEdges.formatted())
                            LabeledContent("Winding conflicts", value: report.inconsistentEdges.formatted())
                            LabeledContent("Connected shells", value: report.shells.formatted())
                        } else { Text("Not checked yet").foregroundStyle(.secondary) }
                        Text("Checks exact-coordinate edge connectivity. Self-intersections, resin traps, and support needs are not checked yet.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.font(.caption)
                } else {
                    Label("Select a part to edit its dimensions and placement.", systemImage: "cursorarrow").foregroundStyle(.secondary).font(.callout)
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Material").font(.headline)
                    Button(workspace.materials.isEmpty ? "Load Workshop profiles" : "Reload Workshop profiles", action: workspace.loadMaterials)
                    if !workspace.materials.isEmpty || workspace.material != nil {
                        Picker("Preset", selection: Binding(get: { workspace.material?.id ?? "" }, set: workspace.selectMaterial)) {
                            Text("No material selected").tag("")
                            if let saved = workspace.material, !workspace.materials.contains(where: { $0.id == saved.id }) {
                                Text(saved.label + " (saved)").tag(saved.id)
                            }
                            ForEach(workspace.materials) { profile in Text(profile.label).tag(profile.id) }
                        }.labelsHidden()
                    }
                    if let profile = workspace.material {
                        Text(profile.resin).font(.subheadline.bold())
                        LabeledContent("Layer height", value: "\(profile.layerHeight.formatted()) mm")
                        LabeledContent("Normal exposure", value: "\(profile.exposure.formatted()) s")
                        LabeledContent("Bottom exposure", value: "\(profile.bottomExposure.formatted()) s")
                        LabeledContent("Bottom layers", value: "\(profile.bottomLayers)")
                        LabeledContent("Temperature", value: "\(profile.temperature.formatted()) °C")
                        LabeledContent("Film", value: profile.film)
                        Text("Workshop \(profile.sourceVersion) · \(profile.sourceHash.prefix(10))").foregroundStyle(.secondary)
                        Text("Imported baseline, not calibrated. Preserved with this project; not applied to a printer.")
                            .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Read presets from your local Workshop installation. No printer connection is made.").foregroundStyle(.secondary)
                    }
                }.font(.caption)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Label("Photon P1", systemImage: "printer").font(.headline)
                    Text("Single vat · 14K").font(.caption).foregroundStyle(.secondary)
                    Text("Offline preparation only. Export calibration has not been verified.").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(20).disabled(workspace.busyMessage != nil)
        }
    }
}

struct TransformEditor: View {
    let object: SceneObject
    let apply: (Transform) -> Void
    @State private var draft = Transform()
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            vector("Position · mm", value: $draft.position)
            vector("Rotation · degrees", value: $draft.rotation)
            HStack {
                Text("Scale").font(.caption).foregroundStyle(.secondary)
                Spacer()
                TextField("Scale", value: $draft.scale, format: .number).frame(width: 80).textFieldStyle(.roundedBorder)
            }
            Button("Apply transform") { apply(draft) }.frame(maxWidth: .infinity)
        }.onAppear { draft = object.transform }.onChange(of: object.transform) { _, value in draft = value }
    }
    private func vector(_ title: String, value: Binding<SIMD3<Float>>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 7) {
                ForEach(0..<3) { axis in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(["X","Y","Z"][axis]).font(.system(size: 10, weight: .bold)).foregroundStyle([Color.red,.green,.blue][axis])
                        TextField("", value: Binding(get: { value.wrappedValue[axis] }, set: { value.wrappedValue[axis] = $0 }), format: .number)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
        }
    }
}
