// Compiled into TelegramCore (filegroup //Princegram/GGHooks:TelegramCoreHookSources).
// What the server shows other people about the account's own "last seen" (OWN1108-B item 8: the «when?»
// badge of Settings in ghost mode). The client never stores its own presence (`updatePeerPresences` drops
// the account's peer), so it is asked for: one `users.getUsers([self])`, which changes nothing on the
// server. The request lives here because the API layer is TelegramCore's own.

import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

public enum GGOwnPresenceRequest {
    /// The account's status as the server keeps it (`was_online` of `userStatusOffline`); nil when the
    /// server did not answer.
    public static func lastSeen(account: Account) -> Signal<EnginePeer.Presence?, NoError> {
        return account.network.request(Api.functions.users.getUsers(id: [Api.InputUser.inputUserSelf]))
        |> map { users -> EnginePeer.Presence? in
            guard let user = users.first, let presence = TelegramUserPresence(apiUser: user) else {
                return nil
            }
            return EnginePeer.Presence(presence)
        }
        |> `catch` { _ -> Signal<EnginePeer.Presence?, NoError> in
            return .single(nil)
        }
    }
}
