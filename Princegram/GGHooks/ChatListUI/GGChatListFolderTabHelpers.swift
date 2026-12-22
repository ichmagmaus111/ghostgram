// Compiled into ChatListUI (filegroup //Princegram/GGHooks:ChatListUIHookSources). Helpers of the GHOST
// lines in `ChatListController.reloadFilters` that keep the folder pages in step with the tabs a
// `GGChatListHooks.filterTabs` handler left (OWN1108-B, item 7).

import Foundation
import ChatListFilterTabContainerNode

/// GHOST hook target: the folder pages without «All chats» when a `filterTabs` handler hid its tab, nil
/// when it is shown (or no handler hid anything). The caller applies it only once the list no longer
/// stands on «All chats»: `ChatListContainerNode.updateAvailableFilters` falls back to «All chats» for a
/// selected page its new list lacks, and `switchToFilter` ignores a page outside the current list — on a
/// cold start the list then never left «All chats» and the chat list never became ready (black screen).
func ggChatListFiltersWithoutHiddenAll(_ filters: [ChatListContainerNodeFilter], tabs: [ChatListFilterTabEntry]) -> [ChatListContainerNodeFilter]? {
    if GGChatListHooks.filterTabs.isEmpty {
        return nil
    }
    if tabs.isEmpty || tabs.contains(where: { $0.id == .all }) {
        return nil
    }
    let result = filters.filter { filter in
        if case .all = filter {
            return false
        }
        return true
    }
    // Never leave the container without a page.
    return result.isEmpty ? nil : result
}
