import MedisFeatures
import MedisModels
import SwiftUI

struct ConnectionForm: View {
    @Bindable var model: ConnectionsModel

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $model.draft.name, prompt: Text(model.draft.title))
                TextField("Host", text: $model.draft.host, prompt: Text("localhost or a redis:// address"))
                    .onChange(of: model.draft.host) { oldHost, _ in model.hostChanged(from: oldHost) }
                TextField("Port", value: $model.draft.port, format: .number.grouping(.never), prompt: Text("6379"))
                TextField("User", text: $model.draft.username, prompt: Text("default"))
                SecureField("Password", text: $model.secrets.password)
                TextField("Database", value: $model.draft.database, format: .number.grouping(.never))
            }
            Section {
                Toggle(isOn: $model.draft.isReadOnly) {
                    Text("Read-only")
                    Text("Medis refuses every command that can change data.")
                }
                LabeledContent("Color") { TintPicker(selection: $model.draft.tint) }
            }
            Section {
                Toggle("Use TLS", isOn: $model.draft.usesTLS)
                if model.draft.tls != nil {
                    FilePathField(title: "Certificate authority", path: $model.draft.tlsSettings.authorityPath)
                    FilePathField(title: "Client certificate", path: $model.draft.tlsSettings.certificatePath)
                    FilePathField(title: "Client private key", path: $model.draft.tlsSettings.privateKeyPath)
                    Toggle(isOn: $model.draft.tlsSettings.allowsUntrustedCertificates) {
                        Text("Allow untrusted certificates")
                        Text("Someone on the network could read or change your traffic.")
                    }
                }
            }
            Section {
                Toggle("Use an SSH tunnel", isOn: $model.draft.usesSSH)
                if model.draft.ssh != nil {
                    TextField("SSH host", text: $model.draft.sshSettings.host, prompt: Text("Host name or alias from ~/.ssh/config"))
                    TextField("SSH port", value: $model.draft.sshSettings.port, format: .number.grouping(.never), prompt: Text("22"))
                    TextField("SSH user", text: $model.draft.sshSettings.user, prompt: Text(NSUserName()))
                    FilePathField(title: "SSH key", path: $model.draft.sshSettings.keyPath, prompt: "From the SSH agent")
                    SecureField(model.draft.sshSettings.keyPath.isEmpty ? "SSH password" : "Key passphrase", text: $model.secrets.sshSecret)
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaBar(edge: .bottom) { footer.padding() }
        .onSubmit { Task { await model.connectButtonTapped() } }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            switch model.status {
            case .idle:
                EmptyView()
            case .connecting:
                ProgressView().controlSize(.small)
                Text("Connecting…").foregroundStyle(.secondary)
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            Spacer()
            Button("Connect") { Task { await model.connectButtonTapped() } }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(model.isConnecting)
        }
    }
}

private extension ServerProfile {
    var usesTLS: Bool {
        get { tls != nil }
        set { tls = newValue ? tls ?? TLS() : nil }
    }

    var tlsSettings: TLS {
        get { tls ?? TLS() }
        set { tls = newValue }
    }

    var usesSSH: Bool {
        get { ssh != nil }
        set { ssh = newValue ? ssh ?? SSH() : nil }
    }

    var sshSettings: SSH {
        get { ssh ?? SSH() }
        set { ssh = newValue }
    }
}
