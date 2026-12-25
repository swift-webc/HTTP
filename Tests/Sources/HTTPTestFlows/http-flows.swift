import TestFlows

enum HTTPFlowSuite {
    static let suite = TestSuite("http", title: "HTTP Test Flows", tests: [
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
    ])
}
