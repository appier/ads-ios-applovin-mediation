import AppierAdsApplovinMediation

// MAX creates the adapter by its class name only, so nothing in an app references it and the
// linker would drop it from the static xcframework. This reference keeps it without -ObjC.
public let appierMaxAdapterClasses: [AnyClass] = [AppierMediationAdapter.self]
