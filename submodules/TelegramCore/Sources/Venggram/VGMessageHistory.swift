import Foundation
import Postbox
import VenggramCore

// Венграм: сохранение удалённых сообщений и история правок. Всё хранится только на этом устройстве, в самой базе
// сообщений (как атрибуты сообщения), и ничего не отправляет на сервер.

/// Сообщение удалено собеседником (или в канале), но Венграм оставил его на устройстве.
public final class VGDeletedMessageAttribute: MessageAttribute {
    /// Когда пришло удаление (unixtime).
    public let date: Int32

    public init(date: Int32) {
        self.date = date
    }

    required public init(decoder: PostboxDecoder) {
        self.date = decoder.decodeInt32ForKey("d", orElse: 0)
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt32(self.date, forKey: "d")
    }
}

/// Прежние версии текста сообщения, от старой к новой.
public final class VGEditHistoryAttribute: MessageAttribute {
    public struct Entry: Equatable {
        public let text: String
        /// Когда этот текст был актуален: время отправки для первой версии, время правки для следующих.
        public let date: Int32
    }

    public let entries: [Entry]

    /// Сколько версий хранить на одно сообщение.
    static let maxEntries = 20

    public init(entries: [Entry]) {
        self.entries = Array(entries.suffix(VGEditHistoryAttribute.maxEntries))
    }

    required public init(decoder: PostboxDecoder) {
        let texts = decoder.decodeStringArrayForKey("t")
        let dates = decoder.decodeInt32ArrayForKey("d")
        var entries: [Entry] = []
        for i in 0 ..< texts.count {
            entries.append(Entry(text: texts[i], date: i < dates.count ? dates[i] : 0))
        }
        self.entries = entries
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeStringArray(self.entries.map { $0.text }, forKey: "t")
        encoder.encodeInt32Array(self.entries.map { $0.date }, forKey: "d")
    }
}

public extension Message {
    var vgDeletedAttribute: VGDeletedMessageAttribute? {
        for attribute in self.attributes {
            if let attribute = attribute as? VGDeletedMessageAttribute {
                return attribute
            }
        }
        return nil
    }

    var vgEditHistory: VGEditHistoryAttribute? {
        for attribute in self.attributes {
            if let attribute = attribute as? VGEditHistoryAttribute {
                return attribute
            }
        }
        return nil
    }
}

/// Сохраняет Венграм-атрибуты прежней версии сообщения, когда сервер присылает новую, и дописывает историю правок.
func vgMergedServerMessage(previous: Message, updated: StoreMessage) -> StoreMessage {
    var attributes = updated.attributes
    var changed = false

    if let deleted = previous.vgDeletedAttribute, !attributes.contains(where: { $0 is VGDeletedMessageAttribute }) {
        attributes.append(deleted)
        changed = true
    }

    var entries = previous.vgEditHistory?.entries ?? []
    if VGSettings.shared.bool(.messagesSaveEdits) && previous.text != updated.text && !previous.text.isEmpty {
        // Пока сообщение не правили, его текст актуален с момента отправки.
        let date = previous.editedTime ?? previous.timestamp
        if entries.last?.text != previous.text {
            entries.append(VGEditHistoryAttribute.Entry(text: previous.text, date: date))
        }
    }
    if !entries.isEmpty {
        attributes.removeAll(where: { $0 is VGEditHistoryAttribute })
        attributes.append(VGEditHistoryAttribute(entries: entries))
        changed = true
    }

    if !changed {
        return updated
    }
    return updated.withUpdatedAttributes(attributes)
}

/// Можно ли оставить это сообщение, когда сервер говорит, что его удалили.
private func vgShouldKeepDeletedMessage(_ message: Message) -> Bool {
    guard message.id.namespace == Namespaces.Message.Cloud else {
        return false
    }
    // Свои сообщения, удалённые с другого устройства, удаляются как обычно.
    guard message.flags.contains(.Incoming) else {
        return false
    }
    if message.vgDeletedAttribute != nil {
        return true
    }
    for attribute in message.attributes {
        // Исчезающие сообщения и медиа «на один просмотр» не удерживаем: отправитель явно ограничил их срок.
        if attribute is AutoremoveTimeoutMessageAttribute || attribute is AutoclearTimeoutMessageAttribute {
            return false
        }
    }
    for media in message.media {
        if media is TelegramMediaAction || media is TelegramMediaExpiredContent {
            return false
        }
    }
    return true
}

/// Помечает удалённые на сервере сообщения вместо удаления. Возвращает id сообщений, которые остались на устройстве.
func vgKeepDeletedMessages(transaction: Transaction, ids: [MessageId]) -> Set<MessageId> {
    guard VGSettings.shared.bool(.messagesSaveDeleted) else {
        return Set()
    }
    let now = Int32(Date().timeIntervalSince1970)
    var kept = Set<MessageId>()
    for id in ids {
        guard let message = transaction.getMessage(id), vgShouldKeepDeletedMessage(message) else {
            continue
        }
        kept.insert(id)
        if message.vgDeletedAttribute != nil {
            continue
        }
        transaction.updateMessage(id, update: { currentMessage in
            let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
            var attributes = currentMessage.attributes
            attributes.append(VGDeletedMessageAttribute(date: now))
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
        })
    }
    return kept
}
