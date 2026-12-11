import SwiftUI
import AppKit
enum ToneKeys {
    enum Action { case load, favorite }
    struct Scope: Equatable {
        let typing: Bool
        let controlFocused: Bool
        let pointerInside: Bool
        let nothingFocused: Bool
        init(typing: Bool = false, controlFocused: Bool = false, pointerInside: Bool = false, nothingFocused: Bool = false) {
            self.typing = typing
            self.controlFocused = controlFocused
            self.pointerInside = pointerInside
            self.nothingFocused = nothingFocused
        }
        var arrows: Bool { !typing && (pointerInside || nothingFocused) }
        var returnAndSpace: Bool { !typing && !controlFocused && (pointerInside || nothingFocused) }
    }
    static let down = "\u{F701}"
    static let up = "\u{F702}"
    static func moved(current: String?, over ids: [String], downward: Bool) -> String? {
        guard !ids.isEmpty else { return nil }
        guard let current, let idx = ids.firstIndex(of: current) else { return ids.first }
        let next = idx + (downward ? 1 : -1)
        let clamped = min(max(next, 0), ids.count - 1)
        return ids[clamped]
    }
    static func target(current: String?, over ids: [String]) -> String? {
        if let current, ids.contains(current) { return current }
        return nil
    }
    static func action(for characters: String?) -> Action? {
        guard let characters else { return nil }
        if characters == "\r" || characters == "\n" || characters == "\u{3}" { return .load }
        if characters == " " { return .favorite }
        return nil
    }
}
struct ToneKeyMonitor: NSViewRepresentable {
    let action: (NSEvent, ToneKeys.Scope) -> Bool
    func makeNSView(context: Context) -> KeyMonitorView { KeyMonitorView(action: action) }
    func updateNSView(_ nsView: KeyMonitorView, context: Context) { nsView.action = action }
    static func dismantleNSView(_ nsView: KeyMonitorView, coordinator: ()) { nsView.stop() }
    final class KeyMonitorView: NSView {
        var action: (NSEvent, ToneKeys.Scope) -> Bool
        private var monitor: Any?
        init(action: @escaping (NSEvent, ToneKeys.Scope) -> Bool) {
            self.action = action
            super.init(frame: .zero)
            start()
        }
        @available(*, unavailable) required init?(coder: NSCoder) { nil }
        func start() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                let window = NSApp.keyWindow
                let responder = window?.firstResponder
                let typing = responder is NSText
                let controlFocused = (responder is NSControl) && !typing
                let nothingFocused = responder == nil || responder is NSWindow
                let pointerInside: Bool = {
                    guard let superview = self.superview, let window else { return false }
                    let mouse = window.mouseLocationOutsideOfEventStream
                    let rect = superview.convert(superview.bounds, to: nil)
                    return rect.contains(mouse)
                }()
                let scope = ToneKeys.Scope(typing: typing, controlFocused: controlFocused, pointerInside: pointerInside, nothingFocused: nothingFocused)
                return self.action(event, scope) ? nil : event
            }
        }
        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
        deinit { stop() }
    }
}
