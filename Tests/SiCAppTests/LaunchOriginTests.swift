import AppKit
import CoreServices
import Testing
@testable import SiCApp

private func openApplicationEvent(loginItem: Bool) -> NSAppleEventDescriptor {
    let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
                                       targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                       transactionID: AETransactionID(kAnyTransactionID))
    if loginItem {
        event.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: AEKeyword(keyAEPropData))
    }
    return event
}

@Test func loginLaunchIsDetectedFromTheOpenApplicationEvent() {
    #expect(LaunchOrigin.isLoginLaunch(event: openApplicationEvent(loginItem: true), arguments: []))
    #expect(!LaunchOrigin.isLoginLaunch(event: openApplicationEvent(loginItem: false), arguments: []))
    #expect(!LaunchOrigin.isLoginLaunch(event: nil, arguments: []))
}

@Test func loginArgumentForcesLoginLaunch() {
    #expect(LaunchOrigin.isLoginLaunch(event: nil, arguments: ["app", LaunchOrigin.loginArgument]))
}
