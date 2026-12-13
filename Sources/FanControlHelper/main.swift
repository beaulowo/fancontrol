import FanControlContracts
import FanControlCore
import Foundation

let service = HelperService(smc: try SMCClient())
let listener = NSXPCListener(machServiceName: FanControlConstants.helperMachServiceName)
listener.delegate = service
let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + 2, repeating: 2)
timer.setEventHandler { service.checkTimeout() }
timer.resume()
let signals = [SIGTERM, SIGINT].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { service.shutdown() }
    source.resume()
    return source
}
listener.resume()
dispatchMain()
