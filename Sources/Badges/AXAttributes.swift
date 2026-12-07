import ApplicationServices

enum AXAttributes {
    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func elements(_ value: CFTypeRef?) -> [AXUIElement]? {
        guard let value, CFGetTypeID(value) == CFArrayGetTypeID(),
              let values = value as? [CFTypeRef] else { return nil }
        let elements = values.compactMap(element)
        return !values.isEmpty && elements.isEmpty ? nil : elements
    }

    static func element(_ value: CFTypeRef?) -> AXUIElement? {
        // Swift's conditional cast does not check the dynamic type of this CF object.
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
}
