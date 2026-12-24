import Carbon
import Foundation
import TaskbarCore

/// Keyboard layouts through the Text Input Sources (TIS) API.
enum InputSources {
    static let selectedChanged = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
    static let enabledChanged = Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String)

    private static func property<T>(_ source: TISInputSource, _ key: CFString) -> T? {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(ptr).takeUnretainedValue() as? T
    }

    static func descriptor(_ source: TISInputSource) -> InputSourceDescriptor {
        InputSourceDescriptor(id: property(source, kTISPropertyInputSourceID) ?? "",
                              name: property(source, kTISPropertyLocalizedName) ?? "",
                              languages: property(source, kTISPropertyInputSourceLanguages) ?? [])
    }

    static func current() -> InputSourceDescriptor? {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        return descriptor(src)
    }

    /// Enabled, selectable keyboard layouts and input methods, in system order.
    static func enabledSources() -> [TISInputSource] {
        let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
                      kTISPropertyInputSourceIsSelectCapable as String: true] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else { return [] }
        return list.filter { src in
            let type: String? = property(src, kTISPropertyInputSourceType)
            return type == (kTISTypeKeyboardLayout as String) || type == (kTISTypeKeyboardInputMode as String)
        }
    }

    static func enabled() -> [InputSourceDescriptor] { enabledSources().map(descriptor) }

    @discardableResult
    static func select(id: String) -> Bool {
        guard let src = enabledSources().first(where: { descriptor($0).id == id }) else { return false }
        return TISSelectInputSource(src) == noErr
    }
}
