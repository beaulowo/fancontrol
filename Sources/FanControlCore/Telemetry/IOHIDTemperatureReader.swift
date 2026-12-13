import Foundation

public final class IOHIDTemperatureReader {
    private typealias Owned = Unmanaged<AnyObject>?
    private typealias Create = @convention(c) (CFAllocator?) -> Owned
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Void
    private typealias Services = @convention(c) (AnyObject) -> Owned
    private typealias Property = @convention(c) (AnyObject, CFString) -> Owned
    private typealias Event = @convention(c) (AnyObject, Int32, Int64, Int32) -> Owned
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double
    private let client: AnyObject
    private let services: Services
    private let property: Property
    private let event: Event
    private let value: Value

    public init?() {
        // Keep IOKit loaded for the lifetime of the function pointers.
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else {
            return nil
        }
        func symbol<T>(_ name: String, _: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let create = symbol("IOHIDEventSystemClientCreate", Create.self),
            let match = symbol("IOHIDEventSystemClientSetMatching", Match.self),
            let services = symbol("IOHIDEventSystemClientCopyServices", Services.self),
            let property = symbol("IOHIDServiceClientCopyProperty", Property.self),
            let event = symbol("IOHIDServiceClientCopyEvent", Event.self),
            let value = symbol("IOHIDEventGetFloatValue", Value.self),
            let client = create(nil)?.takeRetainedValue()
        else { return nil }
        self.client = client
        self.services = services
        self.property = property
        self.event = event
        self.value = value
        match(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
    }

    public func readings() -> [String: Double] {
        guard let list = services(client)?.takeRetainedValue() as? [AnyObject] else { return [:] }
        var readings = [String: Double]()
        for service in list {
            guard let product = property(service, "Product" as CFString)?.takeRetainedValue() as? String,
                let sample = event(service, 15, 0, 0)?.takeRetainedValue()
            else { continue }
            let name = product.trimmingCharacters(in: .whitespacesAndNewlines)
            let temperature = value(sample, 15 << 16)
            guard !name.isEmpty, temperature > 0, temperature < 130 else { continue }
            readings[name] = max(readings[name] ?? 0, temperature)
        }
        return readings
    }
}
