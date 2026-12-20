import CoreFoundation

// IOReport（非公開 API）の宣言。公開ヘッダがないため @_silgen_name で宣言し、
// SDK の usr/lib/libIOReport.tbd に Package.swift の linkedLibrary("IOReport") でリンクする（dlopen はしない）。
// 引数はすべてポインタか整数なので、C の呼び出し規約と食い違わない（macOS 27.3 / M4 で動作確認）。
// 所有権: Create / Copy は +1（takeRetainedValue）、Get は +0（takeUnretainedValue）。

@_silgen_name("IOReportCreateSubscription")
func IOReportCreateSubscription(
    _ allocator: UnsafeMutableRawPointer?,
    _ desiredChannels: CFMutableDictionary,
    _ subscribedChannels: UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>,
    _ channelID: UInt64,
    _ options: CFTypeRef?
) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOReportCreateSamples")
func IOReportCreateSamples(
    _ subscription: CFTypeRef,
    _ subscribedChannels: CFMutableDictionary,
    _ options: CFTypeRef?
) -> Unmanaged<CFDictionary>?

@_silgen_name("IOReportCreateSamplesDelta")
func IOReportCreateSamplesDelta(
    _ previous: CFDictionary,
    _ current: CFDictionary,
    _ options: CFTypeRef?
) -> Unmanaged<CFDictionary>?

@_silgen_name("IOReportChannelGetChannelName")
func IOReportChannelGetChannelName(_ channel: CFDictionary) -> Unmanaged<CFString>?

@_silgen_name("IOReportChannelGetUnitLabel")
func IOReportChannelGetUnitLabel(_ channel: CFDictionary) -> Unmanaged<CFString>?

@_silgen_name("IOReportSimpleGetIntegerValue")
func IOReportSimpleGetIntegerValue(_ channel: CFDictionary, _ index: Int32) -> Int64

/// IOReport の辞書で使うキー。
enum IOReportKey {
    static let channels = "IOReportChannels"
    static let driverID = "DriverID"
    static let driverName = "DriverName"
    static let groupName = "IOReportGroupName"
    static let subGroupName = "IOReportSubGroupName"
    static let channelInfo = "IOReportChannelInfo"
    static let channelUnit = "IOReportChannelUnit"
    static let legendChannel = "LegendChannel"
}
