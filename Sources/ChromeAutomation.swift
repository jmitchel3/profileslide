import Foundation

// Chrome's scripting.sdef exposes IDs for both windows and tabs. Address the
// chosen process directly. A bundle ID can also resolve to a test browser.
nonisolated struct ChromeEvents: TabSelector {
    let pid: pid_t
    private typealias Descriptor = NSAppleEventDescriptor

    private func code(_ key: String) -> OSType {
        key.utf8.reduce(0) { ($0 << 8) | OSType($1) }
    }

    private func object(_ kind: String, _ form: String, _ selector: Descriptor,
                        in parent: Descriptor = .null()) throws -> Descriptor {
        let spec = Descriptor.record()
        spec.setDescriptor(Descriptor(typeCode: code(kind)), forKeyword: code("want"))
        spec.setDescriptor(Descriptor(enumCode: code(form)), forKeyword: code("form"))
        spec.setDescriptor(selector, forKeyword: code("seld"))
        spec.setDescriptor(parent, forKeyword: code("from"))
        guard let result = spec.coerce(toDescriptorType: code("obj ")) else { throw TabError.unavailable }
        return result
    }

    private func properties(of kind: String, in parent: Descriptor = .null()) throws -> [Descriptor] {
        guard let every = Descriptor(descriptorType: code("abso"), data: Descriptor(typeCode: code("all ")).data)
        else { throw TabError.unavailable }
        let elements = try object(kind, "indx", every, in: parent)
        let props = try object("prop", "prop", Descriptor(typeCode: code("pALL")), in: elements)
        guard let list = try send("getd", to: props), list.descriptorType == code("list") else {
            throw TabError.unavailable
        }
        return try (0..<list.numberOfItems).map { i in
            guard let item = list.atIndex(i + 1) else { throw TabError.unavailable }
            return item
        }
    }

    @discardableResult
    private func send(_ action: String, to ref: Descriptor, value: Descriptor? = nil) throws -> Descriptor? {
        var parameters = ["----": ref]
        if let value { parameters["data"] = value }
        return try send(action, parameters)
    }

    @discardableResult
    private func send(_ action: String, _ parameters: [String: Descriptor]) throws -> Descriptor? {
        let event = Descriptor(eventClass: code("core"), eventID: code(action),
                               targetDescriptor: Descriptor(processIdentifier: pid), returnID: -1, transactionID: 0)
        for (key, value) in parameters { event.setParam(value, forKeyword: code(key)) }
        let reply: Descriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 5)
        } catch {
            throw (error as NSError).code == -1743 ? TabError.permission : TabError.unavailable
        }
        if let status = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, status != 0 {
            throw status == -1743 ? TabError.permission : TabError.unavailable
        }
        return reply.paramDescriptor(forKeyword: code("----"))
    }

    func windows() throws -> [ScriptWindowDescriptor] {
        try properties(of: "cwin").compactMap { item in
            guard let mode = item.forKeyword(code("mode"))?.stringValue else { throw TabError.unavailable }
            guard mode == "normal" else { return nil }
            guard let id = item.forKeyword(code("ID  "))?.stringValue, !id.isEmpty,
                  let active = item.forKeyword(code("acTa"))?.forKeyword(code("seld"))?.stringValue, !active.isEmpty,
                  let name = item.forKeyword(code("pnam"))?.stringValue,
                  let bounds = item.forKeyword(code("pbnd")), bounds.descriptorType == code("qdrt"),
                  bounds.data.count == 8 else { throw TabError.unavailable }
            // A QuickDraw rectangle is four native 16-bit values: top, left, bottom, right.
            let p = bounds.data.withUnsafeBytes { data in
                (0..<4).map { CGFloat(data.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) }
            }
            let rect = CGRect(x: p[1], y: p[0], width: p[3] - p[1], height: p[2] - p[0])
            return ScriptWindowDescriptor(id: id, frame: rect, activeTitle: name, activeTabID: active)
        }
    }

    private func window(_ id: String) throws -> Descriptor {
        try object("cwin", "ID  ", Descriptor(string: id))
    }

    func tabs(in windowID: String) throws -> [ChromeTab] {
        try properties(of: "CrTb", in: window(windowID)).map { item in
            guard let id = item.forKeyword(code("ID  "))?.stringValue, !id.isEmpty,
                  let url = item.forKeyword(code("URL "))?.stringValue, !url.isEmpty else {
                throw TabError.incomplete
            }
            return ChromeTab(id: id, url: url, title: item.forKeyword(code("pnam"))?.stringValue ?? "")
        }
    }

    func selectTab(at index: Int, in windowID: String) throws {
        // The scripting dictionary exposes a writable, one-based active tab index.
        let property = try object("prop", "prop", Descriptor(typeCode: code("acTI")), in: window(windowID))
        try send("setd", to: property, value: Descriptor(int32: Int32(index + 1)))
    }

    /// Chrome refuses its own chrome:// pages on the command line, but opens them for a script.
    func openTab(_ url: String, in windowID: String) throws {
        let end = Descriptor.record()
        end.setDescriptor(try window(windowID), forKeyword: code("kobj"))
        end.setDescriptor(Descriptor(enumCode: code("end ")), forKeyword: code("kpos"))
        guard let location = end.coerce(toDescriptorType: code("insl")) else { throw TabError.unavailable }
        let properties = Descriptor.record()
        properties.setDescriptor(Descriptor(string: url), forKeyword: code("URL "))
        try send("crel", ["kocl": Descriptor(typeCode: code("CrTb")), "insh": location, "prdt": properties])
    }

    func closeWindow(id: String) throws {
        try send("clos", to: window(id))
    }

    func closeTab(id: String, in windowID: String) throws {
        try send("clos", to: object("CrTb", "ID  ", Descriptor(string: id), in: window(windowID)))
    }
}

// Apple events are synchronous. Only immutable values cross to the UI.
actor ChromeAutomation {
    static let shared = ChromeAutomation()

    func run<T: Sendable>(pid: pid_t, _ work: @Sendable (ChromeEvents) throws -> T) rethrows -> T {
        try work(ChromeEvents(pid: pid))
    }
}
