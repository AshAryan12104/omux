import OmuxSessions
import SwiftUI
import WebKit

enum BrowserTestError: LocalizedError {
    case invalidSelector, localPageRequired, missingElement, invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidSelector: "Enter a CSS selector up to 4,096 bytes."
        case .localPageRequired: "CLI page actions require an open browser tab on localhost."
        case .missingElement: "No matching element was available for that action."
        case .invalidResponse: "The browser didn’t return usable page information."
        }
    }
}

extension BrowserSession {
    func testPage(_ action: LocalBrowserCommand.Action, selector: String, text: String? = nil,
                  localOnly: Bool = true) async throws -> LocalPageInspection {
        guard !selector.isEmpty, selector.utf8.count <= 4096, (text?.utf8.count ?? 0) <= 32_768 else {
            throw BrowserTestError.invalidSelector
        }
        if localOnly, !Self.isLocalDevelopmentURL(view.url) { throw BrowserTestError.localPageRequired }
        let script = """
        if (localOnly) {
            const host = location.hostname.toLowerCase();
            if (host !== 'localhost' && host !== '[::1]' && !/^127(?:\\.\\d{1,3}){3}$/.test(host))
                throw new Error('The page changed before the test ran.');
        }
        const matches = document.querySelectorAll(selector);
        const element = matches[0];
        const result = {count: matches.length};
        if (!element) return result;
        if (action === 'click') {
            if (typeof element.click !== 'function' || element.disabled) return result;
            element.click();
            result.applied = true;
        } else if (action === 'fill') {
            const isTextArea = element instanceof HTMLTextAreaElement;
            const isInput = element instanceof HTMLInputElement
                && ['text','search','email','url','tel','number'].includes(element.type);
            if ((!isTextArea && !isInput) || element.disabled || element.readOnly) return result;
            const prototype = isTextArea ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
            Object.getOwnPropertyDescriptor(prototype, 'value').set.call(element, input);
            element.dispatchEvent(new Event('input', {bubbles: true}));
            element.dispatchEvent(new Event('change', {bubbles: true}));
            result.applied = true;
        }
        result.tag = element.tagName.toLowerCase();
        result.role = (element.getAttribute('role') || '').slice(0, 128);
        if (action === 'inspect') {
            result.text = (element.innerText || element.textContent || '').trim().slice(0, 8192);
            result.html = element.outerHTML.slice(0, 16384);
        }
        return result;
        """
        let value = try await view.callAsyncJavaScript(script, arguments: [
            "selector": selector, "action": action.rawValue, "input": text ?? "", "localOnly": localOnly,
        ], in: nil, contentWorld: .defaultClient)
        guard let fields = value as? [String: Any], let count = fields["count"] as? Int else {
            throw BrowserTestError.invalidResponse
        }
        if action != .inspect, fields["applied"] as? Bool != true { throw BrowserTestError.missingElement }
        return LocalPageInspection(count: count, tag: fields["tag"] as? String, role: fields["role"] as? String,
                                   text: fields["text"] as? String, html: fields["html"] as? String)
    }

    nonisolated static func isLocalDevelopmentURL(_ url: URL?) -> Bool {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host?.lowercased() else { return false }
        if ["localhost", "::1", "[::1]"].contains(host) { return true }
        let fields = host.split(separator: ".", omittingEmptySubsequences: false)
        return fields.count == 4 && fields.first == "127" && fields.allSatisfy { UInt8($0) != nil }
    }
}

struct BrowserPageTester: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss
    @ViewState private var selector = ""
    @ViewState private var inspection: LocalPageInspection?
    @ViewState private var error: String?
    @ViewState private var running = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Inspect Page").font(.headline)
            HStack {
                TextField("CSS selector", text: $selector).onSubmit(inspect)
                Button("Inspect", action: inspect).disabled(running)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            if let inspection {
                Text("\(inspection.count) matching elements").foregroundStyle(Palette.muted)
                ScrollView {
                    Text(verbatim: inspection.html ?? "")
                        .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 340)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 540)
    }

    private func inspect() {
        let value = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !running else { return }
        running = true
        Task {
            defer { running = false }
            do { inspection = try await session.testPage(.inspect, selector: value, localOnly: false); error = nil }
            catch { inspection = nil; self.error = error.localizedDescription }
        }
    }
}
