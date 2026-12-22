// Compiled into ShareExtensionContext (filegroup //Princegram/GGHooks:ShareExtensionHookSources):
// launch of Princegram in the share extension. Accounts opened there go through `Account.init`,
// whose Core point loads their Princegram settings (GGAccountHooks).

import Foundation
import GGCore
import GGFeaturesShared

private var ggShareExtensionStarted = false

/// GHOST hook target: on the main thread, before `initializeAccountManagement()` and before any
/// account is opened. The first call starts Princegram in the process; a later one (iOS may keep the
/// process for the next share) reads the settings files again.
func ggShareExtensionDidStart(appGroupPath: String) {
    assert(Thread.isMainThread)
    if ggShareExtensionStarted {
        GGCore.reloadSettings()
        return
    }
    ggShareExtensionStarted = true
    GGCore.bootstrap(GGCoreEnvironment(appGroupPath: appGroupPath, process: .share))
    GGFeaturesShared.registerForExtension()
    ggShareExtensionRegisterPhotoHandlers()
    GGHookRegistry.freeze()
}
