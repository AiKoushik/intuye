import SwiftUI

/// "Pendant" in Capture settings: connect a Bluetooth pendant microphone such as Omi (H10).
struct PendantSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pendant = model.pendant
        Section {
            switch pendant.state {
            case .streaming(let name):
                LabeledContent(name, value: pendant.battery.map { "\($0)% battery" } ?? "Connected")
                Text(model.capture.isUsingPendant ? "Capture is listening through it." : "Capture will use it the next time it listens.")
                    .font(.lcCaption).foregroundStyle(LC.Color.textSecondary)
                Button("Disconnect", role: .destructive) { pendant.forget() }
            case .connecting(let name):
                LabeledContent(name) { ProgressView() }
                Button("Forget this pendant", role: .destructive) { pendant.forget() }
            case .scanning:
                if pendant.found.isEmpty {
                    LabeledContent("Looking for pendants") { ProgressView() }
                }
                ForEach(pendant.found) { p in
                    Button { pendant.connect(p.id) } label: {
                        LabeledContent(p.name, value: p.rssi > -70 ? "Close" : "Further away")
                    }
                }
                Button("Stop looking") { pendant.stopScan() }
            case .bluetoothOff:
                Text("Bluetooth is off. Turn it on in Control Center to use your pendant.").foregroundStyle(LC.Color.textSecondary)
            case .failed(let message):
                Text(message).foregroundStyle(LC.Color.danger)
                Button("Try again") { pendant.scan() }
            case .off:
                Button("Connect a pendant") { pendant.scan() }
            }
        } header: {
            Text("Pendant")
        } footer: {
            Text("Works with Omi and pendants that use the same Bluetooth audio service. Its audio is turned into text on this iPhone, like the iPhone's own microphone.")
        }
    }
}
