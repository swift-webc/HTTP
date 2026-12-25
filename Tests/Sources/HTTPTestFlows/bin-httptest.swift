import TestFlows

@main
enum HTTPTestFlowMain {
    static func main() async {
        await TestFlowCLI.run(HTTPFlowSuite.suite)
    }
}
