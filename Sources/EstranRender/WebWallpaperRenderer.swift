import AppKit
import EstranCore
import UniformTypeIdentifiers
import WebKit

/// Runs a local page. WebKit starts with the first `run` and its process ends with `unload`.
public final class WebWallpaperRenderer: NSObject, WallpaperRenderer, WKNavigationDelegate {
    public let view: NSView = NSView()
    public var onProblem: ((String) -> Void)?
    private let request: RenderRequest
    private var web: WKWebView?
    private var pointerMonitor: Any?
    private var lastPointer = 0.0
    private var fps = 30

    init(_ request: RenderRequest) {
        self.request = request
    }

    public func run(_ budget: RenderBudget) {
        fps = budget.fps
        let web = self.web ?? makeWebView()
        self.web = web
        if web.superview == nil {
            web.frame = view.bounds
            web.autoresizingMask = [.width, .height]
            view.addSubview(web)
        }
        web.evaluateJavaScript("window.__estranFrameInterval = \(1000 / Double(budget.fps))")
        watchPointer()
    }

    public func pause() {
        // Out of the window, inactiveSchedulingPolicy stops scripts, timers and animations.
        web?.removeFromSuperview()
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
        pointerMonitor = nil
    }

    public func unload() {
        pause()
        web?.navigationDelegate = nil
        web = nil
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.inactiveSchedulingPolicy = .suspend
        configuration.mediaTypesRequiringUserActionForPlayback = request.volume == nil ? .all : []
        let root = request.wallpaper.rootURL() ?? request.url.deletingLastPathComponent()
        configuration.setURLSchemeHandler(
            FolderHandler(root: root, allowsNetwork: request.wallpaper.allowsNetwork), forURLScheme: FolderHandler.scheme
        )
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.frameLimiter(fps: fps), injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        let web = WKWebView(frame: view.bounds, configuration: configuration)
        web.navigationDelegate = self
        web.underPageBackgroundColor = .black

        var address = URLComponents()
        address.scheme = FolderHandler.scheme
        address.host = "wallpaper"
        address.path = "/" + (request.wallpaper.entry ?? request.url.lastPathComponent)
        if let url = address.url { web.load(URLRequest(url: url)) }
        return web
    }

    /// Skips requestAnimationFrame callbacks that arrive before the frame is due.
    private static func frameLimiter(fps: Int) -> String {
        """
        (() => {
          window.__estranFrameInterval = \(1000 / Double(fps));
          const native = window.requestAnimationFrame.bind(window);
          const waiting = new Map();
          let id = 0, due = 0, armed = false;
          const tick = now => {
            armed = false;
            if (now >= due - 2) {
              due = Math.max(due + window.__estranFrameInterval, now);
              const ready = [...waiting.values()];
              waiting.clear();
              for (const callback of ready) callback(now);
            }
            if (waiting.size) arm();
          };
          const arm = () => { if (!armed) { armed = true; native(tick); } };
          window.requestAnimationFrame = callback => { waiting.set(++id, callback); arm(); return id; };
          window.cancelAnimationFrame = handle => { waiting.delete(handle); };
        })();
        """
    }

    private func watchPointer() {
        guard request.wallpaper.interactive, pointerMonitor == nil else { return }
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.forward(event.type) }
        }
    }

    private func forward(_ type: NSEvent.EventType) {
        guard let web, let window = web.window else { return }
        let now = CACurrentMediaTime()
        if type == .mouseMoved {
            guard now - lastPointer >= 1 / Double(fps) else { return }
            lastPointer = now
        } else {
            guard DesktopWindows.desktopIsFrontmost(at: NSEvent.mouseLocation) else { return }
        }
        let point = web.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        guard web.bounds.contains(point) else { return }
        let y = web.isFlipped ? point.y : web.bounds.height - point.y
        let names = type == .mouseMoved ? "['pointermove','mousemove']" : "['pointerdown','mousedown','pointerup','mouseup','click']"
        web.evaluateJavaScript("""
        (() => {
          const x = \(Int(point.x)), y = \(Int(y));
          const target = document.elementFromPoint(x, y) || document.body;
          for (const name of \(names)) {
            const Type = name.startsWith('pointer') ? PointerEvent : MouseEvent;
            target.dispatchEvent(new Type(name, { clientX: x, clientY: y, bubbles: true }));
          }
        })()
        """)
    }

    // A wallpaper stays on its own pages.
    public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let scheme = action.request.url?.scheme else { return .cancel }
        return [FolderHandler.scheme, "about", "data", "blob"].contains(scheme) ? .allow : .cancel
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        onProblem?(error.localizedDescription)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // Not reloaded automatically: a page that crashes WebKit would do it in a loop.
        onProblem?(String(localized: "The web wallpaper stopped responding"))
        unload()
    }
}

/// Serves the wallpaper's folder and nothing else. Unlike file URLs, modules, fetch and WebGL textures work.
private final class FolderHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "estran"
    private let root: URL
    private let allowsNetwork: Bool

    init(root: URL, allowsNetwork: Bool) {
        self.root = root
        self.allowsNetwork = allowsNetwork
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        let file = root.appending(path: url.path(percentEncoded: false))
        // shortcut: whole file in memory and no byte ranges, add them when a page needs long <video> files
        guard file.isContained(in: root), let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            return task.didFailWithError(URLError(.fileDoesNotExist))
        }
        var headers = [
            "Content-Type": UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream",
            "Content-Length": String(data.count),
        ]
        if !allowsNetwork {
            headers["Content-Security-Policy"] = "default-src 'self' 'unsafe-inline' 'unsafe-eval' data: blob:"
        }
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else {
            return task.didFailWithError(URLError(.badServerResponse))
        }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
