import CasePaths
import Foundation
import MedisModels
import Observation
import SwiftNavigation

/// One window: the connection picker, then the browser of the server that was chosen.
@Observable
public final class AppWindowModel {
    @CasePathable
    @dynamicMemberLookup
    public enum Phase {
        case connections(ConnectionsModel)
        case browser(BrowserModel)
    }

    public private(set) var phase: Phase

    public init() {
        phase = .connections(ConnectionsModel())
        bind()
    }

    public var title: String {
        switch phase {
        case .connections: "Medis"
        case let .browser(browser): browser.profile.title
        }
    }

    public func disconnectButtonTapped() async {
        guard case let .browser(browser) = phase else { return }
        let connections = ConnectionsModel(selection: browser.profile.id)
        phase = .connections(connections)
        bind()
        await browser.session.close()
    }

    public func windowClosed() async {
        guard case let .browser(browser) = phase else { return }
        await browser.session.close()
    }

    private func bind() {
        guard case let .connections(connections) = phase else { return }
        connections.onConnected = { [weak self] profile, session in
            self?.phase = .browser(BrowserModel(profile: profile, session: session))
        }
    }
}
