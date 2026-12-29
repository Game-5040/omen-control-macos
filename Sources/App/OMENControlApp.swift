import AppKit
import SwiftUI
import Combine
import IOKit
import IOKit.pwr_mgt

// MARK: - Floating Borderless Keyable NSPanel

final class OMENFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - AppDelegate

@MainActor
final class OMENAppDelegate: NSObject, NSApplicationDelegate {
    let store: AppStore
    private let screenshotDir: String?
    private let showImmediately: Bool

    private let panelShadowInset: CGFloat = 18
    private var statusItem: NSStatusItem?
    private var panel: OMENFloatingPanel?
    private var glassHost: NSGlassEffectView?
    private var hostingView: NSHostingView<MainControlView>?
    private var cancellables = Set<AnyCancellable>()
    private var globalClickMonitor: Any?
    private var sigTermSource: DispatchSourceSignal?
    private var sigIntSource: DispatchSourceSignal?
    private var powerRootPort: io_connect_t = 0
    private var powerNotifyPort: IONotificationPortRef?
    private var powerNotifier: io_object_t = 0

    init(runtimeMode: RuntimeMode, screenshotDir: String?, showImmediately: Bool) {
        self.store = AppStore(runtimeMode: runtimeMode)
        self.screenshotDir = screenshotDir
        self.showImmediately = showImmediately
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Register URL handler for omencontrol:// and cpuctl://
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )

        setupPanel()

        if let dir = screenshotDir {
            store.stopMockSimulation()
            Task { @MainActor in
                await self.runScreenshotSuite(outputDir: dir)
                NSApp.terminate(nil)
            }
            return
        }

        setupLifecycleObserversAndSignals()
        setupStatusItem()
        bindStoreUpdates()

        if showImmediately {
            showPanelCentered()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.performSafeFanAutoResetSync()
        teardownIOKitPowerNotifier()
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func setupLifecycleObserversAndSignals() {
        let wsnc = NSWorkspace.shared.notificationCenter
        wsnc.addObserver(
            self,
            selector: #selector(handleWillPowerOff(_:)),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )
        wsnc.addObserver(
            self,
            selector: #selector(handleWillSleep(_:)),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        wsnc.addObserver(
            self,
            selector: #selector(handleDidWake(_:)),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )

        setupIOKitPowerNotifier()

        // Trap SIGTERM and SIGINT so EC fan is always safely reset to auto on kill/logout
        signal(SIGTERM, SIG_IGN)
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
        term.setEventHandler { [weak self] in
            self?.store.performSafeFanAutoResetSync()
            exit(0)
        }
        term.resume()
        self.sigTermSource = term

        signal(SIGINT, SIG_IGN)
        let intr = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global(qos: .userInitiated))
        intr.setEventHandler { [weak self] in
            self?.store.performSafeFanAutoResetSync()
            exit(0)
        }
        intr.resume()
        self.sigIntSource = intr
    }

    /// Registers IOKit Root Power Domain callback so macOS PM waits until EC fan is verified back to auto before S0ix halt.
    private func setupIOKitPowerNotifier() {
        let refCon = Unmanaged.passUnretained(self).toOpaque()
        var notifyPort: IONotificationPortRef?
        var notifier: io_object_t = 0

        let callback: IOServiceInterestCallback = { refCon, _, messageType, messageArgument in
            guard let refCon else { return }
            let delegate = Unmanaged<OMENAppDelegate>.fromOpaque(refCon).takeUnretainedValue()
            let msgArg = Int(bitPattern: messageArgument)
            let kCanSleep: UInt32 = 0xE0000270      // kIOMessageCanSystemSleep
            let kWillSleep: UInt32 = 0xE0000280     // kIOMessageSystemWillSleep
            let kWillNotSleep: UInt32 = 0xE0000290  // kIOMessageSystemWillNotSleep
            let kHasPoweredOn: UInt32 = 0xE0000300  // kIOMessageSystemHasPoweredOn

            switch messageType {
            case kCanSleep:
                IOAllowPowerChange(delegate.powerRootPort, msgArg)
            case kWillSleep:
                // Synchronously drain hardware queue, suspend fan writes & reset EC to auto BEFORE allowing sleep
                MainActor.assumeIsolated {
                    delegate.store.handleSystemWillSleep(source: "IOKit")
                }
                IOAllowPowerChange(delegate.powerRootPort, msgArg)
            case kWillNotSleep:
                MainActor.assumeIsolated {
                    delegate.store.handleSystemWillNotSleep()
                }
            case kHasPoweredOn:
                MainActor.assumeIsolated {
                    delegate.store.handleSystemWake(source: "IOKit")
                }
            default:
                break
            }
        }

        let rootPort = IORegisterForSystemPower(refCon, &notifyPort, callback, &notifier)
        guard rootPort != 0, let notifyPort else { return }
        self.powerRootPort = rootPort
        self.powerNotifyPort = notifyPort
        self.powerNotifier = notifier
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(), .defaultMode)
    }

    private func teardownIOKitPowerNotifier() {
        if powerNotifier != 0 {
            IODeregisterForSystemPower(&powerNotifier)
            powerNotifier = 0
        }
        if let notifyPort = powerNotifyPort {
            IONotificationPortDestroy(notifyPort)
            powerNotifyPort = nil
        }
        if powerRootPort != 0 {
            IOServiceClose(powerRootPort)
            powerRootPort = 0
        }
    }

    @objc private func handleWillPowerOff(_ note: Notification) {
        store.performSafeFanAutoResetSync(reason: "willPowerOff")
    }

    @objc private func handleWillSleep(_ note: Notification) {
        store.handleSystemWillSleep(source: "NSWorkspace")
    }

    @objc private func handleDidWake(_ note: Notification) {
        store.handleSystemWake(source: "NSWorkspace")
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
        guard let urlStr = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: urlStr) else { return }
        let host = (url.host ?? "").lowercased()
        switch host {
        case "diagnostics", "diag":
            store.push(.diagnostics)
        case "settings":
            store.push(.settings)
        case "curve":
            store.push(.curveEditor)
        case "power", "sleep":
            store.push(.powerSleep)
        default:
            store.popToHome()
        }
        showPanelRelativeToStatusItemOrCenter()
    }

    // MARK: - Panel Setup (Native macOS 26 NSGlassEffectView Shell, Zero Square Rim)

    private func setupPanel() {
        let inset = panelShadowInset
        let cardSize = NSSize(width: MainControlView.panelWidth, height: MainControlView.panelHeight)
        let cardRect = NSRect(origin: .zero, size: cardSize)
        let windowSize = NSSize(width: cardSize.width + inset * 2, height: cardSize.height + inset * 2)
        let windowRect = NSRect(origin: .zero, size: windowSize)

        let p = OMENFloatingPanel(
            contentRect: windowRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        // Disable AppKit rectangular window rim/shadow; render true continuous-corner shadow inside transparent container
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.isMovableByWindowBackground = false
        p.hidesOnDeactivate = false
        p.appearance = store.appearanceMode.nsAppearance

        let rootContainer = NSView(frame: windowRect)
        rootContainer.wantsLayer = true
        rootContainer.layer?.backgroundColor = NSColor.clear.cgColor

        let shadowWrapper = NSView(frame: NSRect(x: inset, y: inset, width: cardSize.width, height: cardSize.height))
        shadowWrapper.wantsLayer = true
        shadowWrapper.layer?.backgroundColor = NSColor.clear.cgColor
        shadowWrapper.layer?.masksToBounds = false
        shadowWrapper.layer?.shadowColor = NSColor.black.cgColor
        shadowWrapper.layer?.shadowOpacity = 0.28
        shadowWrapper.layer?.shadowRadius = 13
        shadowWrapper.layer?.shadowOffset = CGSize(width: 0, height: -5)
        shadowWrapper.layer?.shadowPath = CGPath(
            roundedRect: cardRect,
            cornerWidth: 20,
            cornerHeight: 20,
            transform: nil
        )

        let rootView = MainControlView(store: store)
        let host = NSHostingView(rootView: rootView)
        host.frame = cardRect
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.layer?.cornerRadius = 20
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        host.autoresizingMask = [.width, .height]

        let glass = NSGlassEffectView(frame: cardRect)
        glass.style = .regular
        glass.cornerRadius = 20
        glass.wantsLayer = true
        glass.layer?.cornerRadius = 20
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        glass.contentView = host
        glass.autoresizingMask = [.width, .height]

        shadowWrapper.addSubview(glass)
        rootContainer.addSubview(shadowWrapper)

        p.contentView = rootContainer
        self.glassHost = glass
        self.hostingView = host
        self.panel = p
    }

    // MARK: - MenuBar Status Item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = !store.hideMenuBarIcon
        if let btn = item.button {
            btn.action = #selector(togglePanelFromStatusItem(_:))
            btn.target = self
            btn.image = makeOMENStatusBarIcon(size: 18)
            btn.imagePosition = .imageLeading
            btn.imageHugsTitle = true
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        }
        self.statusItem = item
        updateStatusItemTitle()
    }

    private func bindStoreUpdates() {
        store.$telemetry
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItemTitle() }
            .store(in: &cancellables)

        store.$gpuMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItemTitle() }
            .store(in: &cancellables)

        store.$activeAlert
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItemTitle() }
            .store(in: &cancellables)

        store.$hideMenuBarIcon
            .receive(on: RunLoop.main)
            .sink { [weak self] hidden in
                self?.statusItem?.isVisible = !hidden
            }
            .store(in: &cancellables)

        store.$appearanceMode
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in
                self?.panel?.appearance = mode.nsAppearance
            }
            .store(in: &cancellables)
    }

    private func updateStatusItemTitle() {
        guard let btn = statusItem?.button else { return }
        let temp = Int(store.telemetry.cpuTempC)
        let tempStr = temp > 0 ? "\(temp)°" : "--°"
        let alertMark = store.activeAlert != nil ? "! " : ""
        btn.title = " \(alertMark)\(tempStr)"
    }

    @objc private func togglePanelFromStatusItem(_ sender: Any?) {
        guard let panel else { return }
        if panel.isVisible {
            hidePanel()
        } else {
            showPanelRelativeToStatusItemOrCenter()
        }
    }

    private func showPanelRelativeToStatusItemOrCenter() {
        guard let panel else { return }
        let inset = panelShadowInset
        if let btn = statusItem?.button, let btnWindow = btn.window, statusItem?.isVisible == true {
            let btnRect = btnWindow.convertToScreen(btn.convert(btn.bounds, to: nil))
            let screenFrame = btnWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            var cardX = btnRect.midX - MainControlView.panelWidth / 2
            cardX = max(screenFrame.minX + 8, min(cardX, screenFrame.maxX - MainControlView.panelWidth - 8))
            let cardY = max(screenFrame.minY + 8, btnRect.minY - MainControlView.panelHeight - 8)
            panel.setFrameOrigin(NSPoint(x: cardX - inset, y: cardY - inset))
        } else {
            showPanelCentered()
            return
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        store.setPanelVisible(true)
        installOutsideClickMonitor()
    }

    private func showPanelCentered() {
        guard let panel else { return }
        let inset = panelShadowInset
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let cardX = screenFrame.midX - MainControlView.panelWidth / 2
        let cardY = screenFrame.midY - MainControlView.panelHeight / 2
        panel.setFrameOrigin(NSPoint(x: cardX - inset, y: cardY - inset))
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        store.setPanelVisible(true)
    }

    private func hidePanel() {
        panel?.orderOut(nil)
        store.setPanelVisible(false)
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func installOutsideClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let panel = self.panel, panel.isVisible else { return }
                let loc = NSEvent.mouseLocation
                let visibleCardFrame = panel.frame.insetBy(dx: self.panelShadowInset, dy: self.panelShadowInset)
                if !visibleCardFrame.contains(loc) {
                    self.hidePanel()
                }
            }
        }
    }

    // MARK: - Automated Visual Verification Screenshot Suite

    private func runScreenshotSuite(outputDir: String) async {
        guard let panel, let contentView = panel.contentView else { return }
        try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

        // Place panel on screen so Metal/Glass compositing runs identically to production
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrameOrigin(NSPoint(x: screenFrame.minX + 60, y: screenFrame.maxY - MainControlView.panelHeight - 60))
        panel.orderFrontRegardless()

        struct ShotSpec {
            let name: String
            let setup: @MainActor (AppStore, NSPanel) -> Void
        }

        let shots: [ShotSpec] = [
            ShotSpec(name: "01_home_igpu_light") { s, p in
                s.themeID = .sakura
                s.appearanceMode = .light
                p.appearance = NSAppearance(named: .aqua)
                s.route = .home
                s.pendingGPUSwitch = nil
                s.activeInfoTopic = nil
                s.activeAlert = nil
                s.isAlertModalPresented = false
                s.applyMockScenario(gpuMode: .igpu, onAC: true)
                s.selectPerfProfile(.balanced)
                s.selectFanMode(.curve)
            },
            ShotSpec(name: "02_home_igpu_dark") { s, p in
                s.themeID = .sakura
                s.appearanceMode = .dark
                p.appearance = NSAppearance(named: .darkAqua)
                s.route = .home
                s.pendingGPUSwitch = nil
                s.applyMockScenario(gpuMode: .igpu, onAC: true)
                s.selectFanMode(.curve)
            },
            ShotSpec(name: "03_home_dgpu_light") { s, p in
                s.themeID = .sakura
                s.appearanceMode = .light
                p.appearance = NSAppearance(named: .aqua)
                s.route = .home
                s.pendingGPUSwitch = nil
                s.applyMockScenario(gpuMode: .discrete, onAC: true)
                s.selectPerfProfile(.turbo)
                s.selectFanMode(.auto)
            },
            ShotSpec(name: "04_home_fan_manual") { s, p in
                s.themeID = .sakura
                s.appearanceMode = .light
                p.appearance = NSAppearance(named: .aqua)
                s.route = .home
                s.pendingGPUSwitch = nil
                s.applyMockScenario(gpuMode: .igpu, onAC: false)
                s.selectFanMode(.manual)
                s.setManualFanPct(55)
            },
            ShotSpec(name: "05_home_gpu_confirm") { s, p in
                s.themeID = .sakura
                s.appearanceMode = .light
                p.appearance = NSAppearance(named: .aqua)
                s.route = .home
                s.applyMockScenario(gpuMode: .igpu, onAC: true)
                s.selectFanMode(.curve)
                s.requestGPUSwitch(to: .discrete)
            },
            ShotSpec(name: "06_curve_editor") { s, p in
                s.themeID = .sakura
                s.appearanceMode = .light
                p.appearance = NSAppearance(named: .aqua)
                s.pendingGPUSwitch = nil
                s.push(.curveEditor)
            },
            ShotSpec(name: "07_power_sleep") { s, p in
                s.themeID = .sakura
                s.appearanceMode = .light
                p.appearance = NSAppearance(named: .aqua)
                s.push(.powerSleep)
            },
            ShotSpec(name: "08_settings_mint_dark") { s, p in
                s.themeID = .mint
                s.appearanceMode = .dark
                p.appearance = NSAppearance(named: .darkAqua)
                s.push(.settings)
            },
            ShotSpec(name: "09_alert_hot") { s, p in
                s.themeID = .sakura
                s.appearanceMode = .light
                p.appearance = NSAppearance(named: .aqua)
                s.route = .home
                s.pendingGPUSwitch = nil
                s.triggerAlert(.overheat, presentModal: true)
            }
        ]

        var reportLines: [String] = []
        var capturedPaths: [(String, String)] = []

        for shot in shots {
            shot.setup(store, panel)
            try? await Task.sleep(for: .milliseconds(320))
            contentView.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()

            let f = glassHost?.frame ?? panel.frame
            let sizeOK = abs(f.width - MainControlView.panelWidth) < 0.5 && abs(f.height - MainControlView.panelHeight) < 0.5
            let targetPath = (outputDir as NSString).appendingPathComponent("\(shot.name).png")
            var captureMethod = "none"

            // Method 1: Real WindowServer capture (includes native NSGlassEffectView + SwiftUI .glassEffect)
            let winID = panel.windowNumber
            if winID > 0 {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                proc.arguments = ["-x", "-o", "-l", "\(winID)", targetPath]
                try? proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus == 0,
                   let attrs = try? FileManager.default.attributesOfItem(atPath: targetPath),
                   let sz = attrs[.size] as? NSNumber, sz.intValue > 4096 {
                    captureMethod = "screencapture"
                }
            }

            // Method 2: SwiftUI ImageRenderer fallback (guaranteed full SwiftUI layout @2x)
            if captureMethod == "none" {
                let scheme: ColorScheme = (store.appearanceMode == .dark) ? .dark : .light
                let renderer = ImageRenderer(content: MainControlView(store: store).environment(\.colorScheme, scheme))
                renderer.scale = 2.0
                if let cgImage = renderer.cgImage {
                    let rep = NSBitmapImageRep(cgImage: cgImage)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        try? png.write(to: URL(fileURLWithPath: targetPath))
                        captureMethod = "ImageRenderer"
                    }
                }
            }

            reportLines.append("\(shot.name): frame=\(Int(f.width))x\(Int(f.height)) sizeOK=\(sizeOK) method=\(captureMethod)")
            capturedPaths.append((shot.name, targetPath))
        }

        // Compose a single 3x3 contact sheet for fast visual QA
        composeContactSheet(
            items: capturedPaths,
            outputPath: (outputDir as NSString).appendingPathComponent("contact_sheet.png")
        )

        let summaryPath = (outputDir as NSString).appendingPathComponent("layout_report.txt")
        try? reportLines.joined(separator: "\n").write(toFile: summaryPath, atomically: true, encoding: .utf8)
        for line in reportLines {
            print("[SCREENSHOT] \(line)")
        }
    }

    private func composeContactSheet(items: [(String, String)], outputPath: String) {
        let cols = 3
        let rows = (items.count + cols - 1) / cols
        let cellW: CGFloat = 380
        let cellH: CGFloat = 684
        let pad: CGFloat = 20
        let labelH: CGFloat = 24
        let totalW = CGFloat(cols) * cellW + CGFloat(cols + 1) * pad
        let totalH = CGFloat(rows) * (cellH + labelH) + CGFloat(rows + 1) * pad

        let img = NSImage(size: NSSize(width: totalW, height: totalH))
        img.lockFocus()
        NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: totalW, height: totalH).fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92)
        ]

        for (idx, item) in items.enumerated() {
            let col = idx % cols
            let row = idx / cols
            let x = pad + CGFloat(col) * (cellW + pad)
            let topRow = rows - 1 - row
            let y = pad + CGFloat(topRow) * (cellH + labelH + pad)

            if let shotImg = NSImage(contentsOfFile: item.1) {
                shotImg.draw(in: NSRect(x: x, y: y, width: cellW, height: cellH),
                             from: .zero, operation: .sourceOver, fraction: 1.0)
            }
            NSAttributedString(string: item.0, attributes: attrs)
                .draw(at: NSPoint(x: x + 4, y: y + cellH + 4))
        }

        img.unlockFocus()
        if let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: outputPath))
        }
    }
}

// MARK: - Main Entry

@main
struct OMENControlMain {
    static func main() {
        let args = CommandLine.arguments
        var screenshotDir: String? = nil
        var showImmediately = false
        var runtimeMode: RuntimeMode = .live
        var dumpTelemetry = false

        var i = 1
        while i < args.count {
            switch args[i] {
            case "--screenshot-dir":
                if i + 1 < args.count {
                    screenshotDir = args[i + 1]
                    runtimeMode = .mock
                    i += 1
                }
            case "--show":
                showImmediately = true
            case "--live":
                runtimeMode = .live
            case "--readonly":
                runtimeMode = .readOnly
            case "--mock":
                runtimeMode = .mock
            case "--dump-telemetry":
                dumpTelemetry = true
                runtimeMode = .readOnly
            default:
                break
            }
            i += 1
        }

        if dumpTelemetry {
            MainActor.assumeIsolated {
                let s = AppStore(runtimeMode: .readOnly)
                s.stopMockSimulation()
                print(s.performSingleReadOnlyDump())
            }
            return
        }

        // Single-instance guard in live mode (prevents duplicate menubar icons)
        if runtimeMode == .live && screenshotDir == nil {
            let myPID = ProcessInfo.processInfo.processIdentifier
            let existing = NSRunningApplication.runningApplications(withBundleIdentifier: "com.omen.control")
                .filter { $0.processIdentifier != myPID }
            if let running = existing.first {
                running.activate(options: [])
                if let url = URL(string: "omencontrol://dashboard") {
                    NSWorkspace.shared.open(url)
                }
                return
            }
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = OMENAppDelegate(
            runtimeMode: runtimeMode,
            screenshotDir: screenshotDir,
            showImmediately: showImmediately
        )
        app.delegate = delegate
        app.run()
    }
}
