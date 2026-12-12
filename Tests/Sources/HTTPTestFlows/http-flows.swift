import TestFlows

enum HTTPFlowSuite: TestFlowRegistry {
    static let title = "HTTP Test Flows"

    static let flows: [TestFlow] = [
        httpCookieRegressionFlow,
        httpProtocolBaselineRegressionFlow,
        httpProtocolHardeningRegressionFlow,
        httpRequestLineGrammarRegressionFlow,
        httpRequestTargetGrammarRegressionFlow,
        httpQueryParametersRegressionFlow,
        httpHeaderFieldGrammarRegressionFlow,
        httpStatusLineGrammarRegressionFlow,
        httpRequestModelParsingRegressionFlow,
        httpResponseModelParsingRegressionFlow,
        httpTypedTransportRegressionFlow,
        httpEndpointContractRegressionFlow,
        httpRequestParserRegressionFlow,
        httpResponseParserRegressionFlow,
        httpResponseBuilderRegressionFlow,
        httpResponseFramingRegressionFlow,
        httpHeaderAccessRegressionFlow,
        httpResponseConstructorRegressionFlow,
        httpFramingRegressionFlow,
        httpClientIPRegressionFlow,
        httpMethodStatusRegressionFlow,
        httpQueryMethodSemanticsRegressionFlow,
        httpSecurityScanRegressionFlow
    ]
}
