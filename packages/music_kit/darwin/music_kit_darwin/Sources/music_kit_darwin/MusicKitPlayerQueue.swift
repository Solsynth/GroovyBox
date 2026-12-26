//
//  MusicKitPlayerQueue.swift
//  music_kit
//
//  Created by Longjiang Lv on 2022/5/27.
//

import Foundation
import MusicKit
import Combine

#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif

@available(macOS 14.0, iOS 15.0, *)
extension ApplicationMusicPlayer.Queue: JSONEncodable {
  enum CodingKeys: String, CodingKey {
    case entries
    case currentEntry
  }
  
  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(entries.filter { !$0.id.contains("_PLACEHOLDER_TAIL_") }.map { $0 }, forKey: .entries)
    try container.encode(currentEntry, forKey: .currentEntry)
  }
}

@available(macOS 14.0, iOS 15.0, *)
extension MusicPlayer.Queue.Entry: Encodable {
  enum CodingKeys: String, CodingKey {
    case artwork
    case id
    case item
    case title
    case subtitle
  }
  
  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(artwork, forKey: .artwork)
    try container.encode(id, forKey: .id)
    try container.encode(item, forKey: .item)
    try container.encode(title, forKey: .title)
    try container.encode(subtitle, forKey: .subtitle)
  }
}

@available(macOS 14.0, iOS 15.0, *)
extension MusicKitPlugin {
  class MusicPlayerQueueStreamHandler: MusicKitPluginStreamHandler, FlutterStreamHandler {
    let musicPlayer: ApplicationMusicPlayer
    private var cancellable: AnyCancellable?
    private var pollCancellable: AnyCancellable?
    private var pendingEmit: DispatchWorkItem?
    private var lastEmittedData: Data?
    private var lastEntrySignature: String?

    init(musicPlayer: ApplicationMusicPlayer) {
      self.musicPlayer = musicPlayer
      super.init()
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
      eventSink = events
      lastEmittedData = nil
      lastEntrySignature = nil

      // `objectWillChange` publishes before the queue's properties mutate.
      // Defer the read to the main run loop so the snapshot is the settled
      // post-mutation state rather than the value being replaced.
      cancellable = musicPlayer.queue
        .objectWillChange
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in self?.scheduleEmit() }

      // `currentEntry` can advance without a publisher event on the queue
      // object this subscription captured, and replacing `queue` creates a
      // new observable object. Watch the entry identity explicitly so an
      // advance is neither missed nor emitted with the previous entry.
      pollCancellable = Timer.publish(every: 0.25, on: .main, in: .common)
        .autoconnect()
        .sink { [weak self] _ in self?.pollCurrentEntry() }

      return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
      eventSink = nil
      pendingEmit?.cancel()
      pendingEmit = nil
      cancellable?.cancel()
      cancellable = nil
      pollCancellable?.cancel()
      pollCancellable = nil
      lastEmittedData = nil
      lastEntrySignature = nil
      return nil
    }

    private func entrySignature() -> String {
      let queue = musicPlayer.queue
      let ids = queue.entries.map { $0.id }.joined(separator: ",")
      return "\(queue.currentEntry?.id ?? "-")|\(ids)"
    }

    private func pollCurrentEntry() {
      let signature = entrySignature()
      guard signature != lastEntrySignature else { return }
      emitIfChanged()
    }

    /// Waits one turn of the main run loop after a will-change notification
    /// so the queue has actually stored the new entries/currentEntry.
    private func scheduleEmit() {
      pendingEmit?.cancel()
      let work = DispatchWorkItem { [weak self] in self?.emitIfChanged() }
      pendingEmit = work
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(30), execute: work)
    }

    private func emitIfChanged() {
      guard let sink = eventSink else { return }
      let queue = musicPlayer.queue
      lastEntrySignature = entrySignature()
      guard let json = queue.jsonObject(),
            let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
      else { return }
      if data == lastEmittedData { return }
      lastEmittedData = data
      sink(json)
    }
  }
}
