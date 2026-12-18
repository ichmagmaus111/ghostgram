// Compiled into ChatListUI (filegroup //Ghostgram/GGHooks:ChatListUIHookSources).
// A folder that hides read chats keeps a chat the user reads in it (opening it, or reading it elsewhere) until the
// user switches to another folder, instead of dropping the row as soon as its unread count reaches zero.
//
// `ChatListNode` owns one set per folder page and hands it to `chatListViewForLocation`, which wraps the folder's
// predicate (`wrap`). `ChatListContainerNode` empties the sets of the pages it leaves (`ChatListNode.resetKeptReadChats`).

import Foundation
import Postbox
import SwiftSignalKit

public final class GGChatListKeptReadPeers {
    private let peerIds = Atomic<Set<PeerId>>(value: Set())

    public init() {
    }

    /// Forgets every kept chat; true when there was one.
    func removeAll() -> Bool {
        var hadPeers = false
        let _ = self.peerIds.modify { value in
            hadPeers = !value.isEmpty
            return Set()
        }
        return hadPeers
    }

    /// The predicate of a folder that hides read chats, keeping the chats it took while they were unread. Postbox runs
    /// it again for a chat whose read state changes, on its own queue (hence the guarded set).
    /// Unchanged while no feature asks for it (`GGChatListHooks.keepsReadChatsInFolders`); the setting applies to a
    /// folder's next list, such as after switching folders.
    func wrap(_ predicate: ChatListFilterPredicate) -> ChatListFilterPredicate {
        if !GGChatListHooks.keepsReadChatsInFolders.handlers.contains(where: { $0() }) {
            return predicate
        }
        var result = predicate
        let include = predicate.include
        result.include = { [self] peer, isMuted, isUnread, isContact, messageCounterResult in
            if include(peer, isMuted, isUnread, isContact, messageCounterResult) {
                // The folder hides read chats, so a chat it takes is unread.
                let _ = self.peerIds.modify { value in
                    if value.contains(peer.id) {
                        return value
                    }
                    var value = value
                    value.insert(peer.id)
                    return value
                }
                return true
            }
            if self.peerIds.with({ $0.contains(peer.id) }) {
                // Read since: the folder's other rules still apply (muted, chat types).
                return include(peer, isMuted, true, isContact, messageCounterResult)
            }
            return false
        }
        return result
    }
}
