import OjitoCore
import SwiftUI

struct TerminalSplit<Content: View>: View {
    let server: ServerConfig
    let pool: SSHConnectionPool?
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VSplitView {
            content
                .frame(minHeight: 200)
            if isOpen {
                TerminalPanel(server: server, pool: pool) { isOpen = false }
                    .padding([.horizontal, .bottom], Theme.Metrics.windowPadding)
                    .padding(.top, 8)
                    .frame(minHeight: 180, idealHeight: 340)
            }
        }
    }
}

struct TerminalToggleButton: View {
    @Binding var isOpen: Bool

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            Label(isOpen ? "Ocultar terminal" : "Terminal", systemImage: "terminal")
        }
        .keyboardShortcut("t", modifiers: .command)
        .help(isOpen ? "Ocultar la terminal (⌘T)" : "Abrir una terminal junto a las estadísticas (⌘T)")
    }
}
